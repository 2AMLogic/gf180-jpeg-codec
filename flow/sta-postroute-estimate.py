#!/usr/bin/env python3
"""Validate and summarize the preliminary OpenROAD STA sessions."""
import argparse
import gzip
import json
import math
import re
import sys
from pathlib import Path

SRAM_PAIR = {'ss_125C_3v00': 'ss_125C_2v97', 'ss_n40C_3v00': 'ss_n40C_2v97',
             'tt_025C_3v30': 'tt_025C_3v30', 'ff_n40C_3v60': 'ff_n40C_3v63',
             'ff_125C_3v60': 'ff_125C_3v63'}
# rtl/jpeg_codec_top.v instance prefixes -> RTL module (the archived DEF keeps
# hierarchical instance names). The sram_wrap rows are split per macro.
MODULES = {
    'u_cfg': 'jc_cfg_regs', 'u_tl': 'jc_table_load', 'u_omux': 'jc_out_mux',
    'u_hdr': 'jc_header_gen', 'u_ds': 'jc_downsample', 'u_mb': 'jc_mb_ctrl',
    'u_qoi': 'jc_qoi', 'u_dct': 'jc_dct', 'u_zz': 'jc_zigzag', 'u_quant': 'jc_quant',
    'u_huff': 'jc_huff', 'u_pack': 'jc_bitpack',
    'u_arb0': 'jc_sram_arb#2', 'u_arb1': 'jc_sram_arb#4', 'u_arb2': 'jc_sram_arb#3',
    'u_m0': 'jc_sram_wrap#M0', 'u_m1': 'jc_sram_wrap#M1', 'u_m2': 'jc_sram_wrap#M2',
}
DECISION_0007_MODULES = ['jc_bitpack', 'jc_header_gen', 'jc_huff', 'jc_qoi', 'jc_table_load']
HIGH_FANOUT = 8
SUMMARY_ROW = re.compile(r'^\s*(\S+)\s+(?:\([^)]*\)\s+)?(\S+)\s+(?:\([^)]*\)\s+)?(-?[\d.]+)\s*$')
# Timing and pulse-width rows name a cell or edge in parentheses; slew and
# capacitance rows go straight from the pin to the numeric limit.
VIOL_ROW = re.compile(r'^\s*\S+\s+(?:\([^)]*\)\s+)?(?:-?[\d.]+\s+){2,}-?[\d.]+\s+\(VIOLATED\)')
PATH_ROW = re.compile(
    r'^\s*(?:(\d+|-)\s+)?(?:(-?[\d.]+)\s+)?(-?[\d.]+)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+(\^|v)\s+(\S+)\s+\((\S+)\)\s*$')
CLK_DELAY = re.compile(r'^\s+(-?[\d.]+)\s+(-?[\d.]+)\s+clock network delay \(propagated\)')


def attribute(pin):
    """inst_path/pin -> (kind, label); kind is sram | module | top | unmapped."""
    if '/' not in pin:
        return 'top', 'TOP:' + pin
    inst = pin.rsplit('/', 1)[0]
    for i in range(3):
        if inst == 'u_m%d/u_macro' % i or inst.startswith('u_m%d/u_macro/' % i):
            return 'sram', 'SRAM:M%d' % i
    head = inst.split('/')[0]
    if head in MODULES:
        return 'module', MODULES[head]
    # jpeg_codec_top's own glue (the RTL top has one always block; Yosys named
    # its cells _NNN_) or a CTS buffer, which is never a launch or a capture.
    return 'module', 'jpeg_codec_top'


def path_type(launch, capture):
    lk, ck = launch[0], capture[0]
    if lk == 'unmapped' or ck == 'unmapped':
        return 'unmapped'
    if lk == 'sram' and ck == 'sram':
        return 'sram_to_sram'
    if ck == 'sram':
        return 'into_sram'
    if lk == 'sram':
        return 'out_of_sram'
    if lk == 'top' or ck == 'top':
        return 'io'
    return 'intra_module' if launch[1] == capture[1] else 'inter_module'


def open_text(path):
    """Open a required plain-text or gzip-compressed report."""
    path = Path(path)
    if path.is_file():
        return path.open()
    return gzip.open(str(path) + '.gz', 'rt')


def read_summary(path):
    with open_text(path) as stream:
        return [(m[1], m[2], float(m[3])) for line in stream
                if (m := SUMMARY_ROW.match(line))]


def read_viol_rows(path):
    """Read capture pin and slack from report_check_types -format end."""
    row = re.compile(r'^(\S+)\s+\(\S+\)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+(-?[\d.]+)')
    with open_text(path) as stream:
        return [(m[1], float(m[4])) for line in stream if (m := row.match(line))]


def count_viol(path):
    with open_text(path) as stream:
        rows = [line for line in stream if 'VIOLATED' in line]
    require(all(VIOL_ROW.match(line) for line in rows), f'{path}: unrecognized violation row')
    return len(rows)


def full_reports(path):
    """Yield path blocks from a full report, including their headers."""
    block = []
    with open_text(path) as stream:
        for line in stream:
            if line.startswith(('Startpoint:', 'Launch ', 'No paths found')):
                if block:
                    yield ''.join(block)
                block = []
            if block or line.startswith('Startpoint:'):
                block.append(line)
    if block:
        yield ''.join(block)


def parse_full_report(text):
    """Full-format path -> the numbers the record quotes (ns, pF)."""
    d = {'launch_clk': None, 'capture_clk': None, 'check_time': None,
         'data_arrival': None, 'required': None, 'slack': None,
         'startpoint': None, 'endpoint': None, 'data_rows': []}
    seen_clk = 0
    for line in text.split('\n'):
        if line.startswith('Startpoint:'):
            d['startpoint'] = line.split(None, 1)[1].strip()
        if line.startswith('Endpoint:'):
            d['endpoint'] = line.split(None, 1)[1].split(' (')[0].strip()
        if d['data_arrival'] is None:
            m = PATH_ROW.match(line)
            if m:
                fanout, cap, slew, delay, time, edge, pin, cell = m.groups()
                d['data_rows'].append({'fanout': int(fanout) if fanout not in (None, '-') else None,
                                       'cap_pf': float(cap) if cap else None, 'slew_ns': float(slew),
                                       'delay_ns': float(delay), 'time_ns': float(time),
                                       'edge': edge, 'pin': pin, 'cell': cell, 'net': None})
            elif line.rstrip().endswith(' (net)') and d['data_rows']:
                d['data_rows'][-1]['net'] = line.strip().removesuffix(' (net)')
        m = CLK_DELAY.match(line)
        if m:
            seen_clk += 1
            d['launch_clk' if seen_clk == 1 else 'capture_clk'] = float(m.group(1))
        if 'library setup time' in line or 'library hold time' in line:
            d['check_time'] = float(line.split()[0])
        if line.strip().endswith('data arrival time') and d['data_arrival'] is None:
            d['data_arrival'] = float(line.split()[0])
        if line.strip().endswith('data required time') and d['required'] is None:
            d['required'] = float(line.split()[0])
        if 'slack (' in line:
            d['slack'] = float(line.split()[0])
    return d


def breakdown(d):
    data_rows = [r for r in d['data_rows'] if r['fanout'] is not None]
    hi = [r for r in data_rows if r['fanout'] >= HIGH_FANOUT]
    top = sorted(data_rows, key=lambda r: -r['delay_ns'])[:4]
    skew = None
    if d['launch_clk'] is not None and d['capture_clk'] is not None:
        skew = d['capture_clk'] - d['launch_clk']
    return {
        'data_arrival_ns': d['data_arrival'], 'required_ns': d['required'],
        'data_path_ns': (d['data_arrival'] - d['launch_clk']
                         if d['data_arrival'] is not None and d['launch_clk'] is not None else None),
        'launch_clk_delay_ns': d['launch_clk'], 'capture_clk_delay_ns': d['capture_clk'],
        'clock_skew_ns': skew, 'check_time_ns': d['check_time'],
        'cell_stages': len(data_rows),
        'max_fanout': max((r['fanout'] or 0) for r in data_rows) if data_rows else 0,
        'driver_arc_delay_sum_ns': sum(r['delay_ns'] for r in data_rows),
        'high_fanout_delay_sum_ns': sum(r['delay_ns'] for r in hi),
        'high_fanout_nets': hi, 'largest_delay_rows': top,
    }


def group_of(startpoint, endpoint):
    launch, capture = attribute(startpoint), attribute(endpoint)
    return path_type(launch, capture), launch[1], capture[1]


def safe(name):
    return re.sub(r'[^A-Za-z0-9]+', '_', name).strip('_')


def load_metrics(path):
    with open(path) as stream:
        return {k: v for k, v in json.load(stream).items() if not k.startswith('global_route__fastroute')}


def parse_log(path):
    out = {'into': {}, 'out': {}, 's2s': {}, 'sram_nets': [], 'wen': [], 'dropped': None,
           'gr_wirelength': None, 'gr_vias': None, 'warnings': [], 'version': None, 'undriven': None,
           'io_inputs': [], 'io_outputs': [], 'complete': False}
    for line in Path(path).read_text().splitlines():
        if out['version'] is None and line.startswith('OpenROAD'):
            out['version'] = line.strip()
        if line.startswith('KLT_BLOCKAGES_DROPPED_BEFORE_GR'):
            out['dropped'] = int(line.split()[1])
        elif line.startswith('KLT_INTO'):
            p = line.split()
            out['into']['%s|%s' % (p[1], p[2])] = {'setup_endpoints': int(p[3].split('=')[1]),
                                         'worst_setup_slack_ns': p[4].split('=')[1],
                                         'hold_endpoints': int(p[5].split('=')[1]),
                                         'worst_hold_slack_ns': p[6].split('=')[1]}
        elif line.startswith('KLT_OUT'):
            p = line.split()
            kv = dict(t.split('=', 1) for t in p[4:] if '=' in t)
            out['out']['%s|%s' % (p[1], p[3])] = {'endpoints': int(kv['endpoints']), 'worst_slack_ns': kv['worst_slack']}
        elif line.startswith('KLT_SRAM_TO_SRAM'):
            p = line.split()
            out['s2s'][p[1]] = int(p[2].split('=')[1])
        elif line.startswith('KLT_SRAM_NET '):
            out['sram_nets'].append(line.strip().split(' ', 1)[1])
        elif line.startswith('KLT_WEN_DRIVER '):
            out['wen'].append(line.strip().split(' ', 1)[1])
        elif line.startswith('KLT_UNDRIVEN '):
            out['undriven'] = line.strip()
        elif 'Total wirelength' in line:
            out['gr_wirelength'] = int(line.split(':')[1].split()[0])
        elif 'Final number of vias' in line:
            out['gr_vias'] = int(line.split(':')[1])
        elif line.startswith('KLT_IO_INPUTS '):
            out['io_inputs'] = [name.strip('{}') for name in line.split()[1:]]
        elif line.startswith('KLT_IO_OUTPUTS '):
            out['io_outputs'] = [name.strip('{}') for name in line.split()[1:]]
        elif line == 'KLT_SESSION_COMPLETE':
            out['complete'] = True
        elif line.startswith(('[WARNING', '[ERROR')):
            out['warnings'].append(line.strip())
    return out


def parse_annotation(base):
    """Unannotated and partially annotated driver counts, with connectivity."""
    with open_text(base / 'parasitic_annotation.rpt') as stream:
        found = dict((partial or '', int(count)) for count, partial in
                     re.findall(r'^Found (\d+) (partially )?unannotated drivers',
                                stream.read(), re.M))
    require(set(found) == {'', 'partially '}, f'{base}: incomplete parasitic annotation report')
    with open_text(base / 'parasitic_connectivity.txt') as stream:
        kinds = {key: int(value) for key, value in (line.split() for line in stream)}
    require(sum(kinds.values()) == found[''],
            f'{base}: connectivity counts differ from the unannotated drivers')
    return dict(kinds, unannotated=found[''], partial=found['partially '])


def parse_check_setup(path):
    out = {}
    key = None
    for line in Path(path).read_text().splitlines():
        m = re.match(r'^Warning: There (?:is|are) (\d+) (.*)\.$', line.strip())
        if m:
            # One offender prints in the singular; key both forms alike.
            key = re.sub(r'\b(port|endpoint|pin|clock)\b', r'\1s', m.group(2))
            out[key] = {'count': int(m.group(1)), 'items': []}
        elif key and line.startswith('  '):
            out[key]['items'].append(line.strip())
        elif line.strip():
            require(not line.startswith('Warning'), f'{path}: unrecognized warning: {line}')
            key = None
    return out


def head(path, n):
    with open_text(path) as stream:
        return [line.rstrip() for _, line in zip(range(n), stream)]


def f(x, nd=4):
    if x is None:
        return 'n/a'
    if isinstance(x, str):
        return x
    return ('%.' + str(nd) + 'f') % x


REPORT_HALF_ULP_NS = 0.00005


def require(condition, message):
    if not condition:
        raise ValueError(message)


def path_record(start, end, slack):
    kind, launch, capture = group_of(start, end)
    return {'startpoint': start, 'endpoint': end, 'slack_ns': slack,
            'path_type': kind, 'launch': launch, 'capture': capture,
            'group': f'{kind} :: {launch} -> {capture}'}


def compact(path):
    return {key: value for key, value in path.items() if key not in ('report', 'details')}


def group_paths(paths):
    groups = {}
    for path in paths:
        group = groups.setdefault(path['group'], {'paths': {}, 'worst': path})
        ep = path['endpoint']
        previous = group['paths'].get(ep)
        if previous is None or path['slack_ns'] < previous['slack_ns']:
            group['paths'][ep] = compact(path)
        if path['slack_ns'] < group['worst']['slack_ns']:
            group['worst'] = path
    for group in groups.values():
        group['endpoints'] = len(group['paths'])
        group['worst_slack_ns'] = group['worst']['slack_ns']
        group['tns_ns'] = math.fsum(path['slack_ns'] for path in group['paths'].values())
    return groups


def metric(metrics, key):
    result = metrics[key]
    require(isinstance(result, (float, int)) and math.isfinite(result), f'invalid metric {key}')
    return result


def close_to_report(printed, actual, rows=1):
    # Reports print four decimals. JSON metrics print at least six significant
    # digits, so the metric's rounding budget scales with magnitude.
    metric_error = 0 if actual == 0 else 0.5 * 10 ** (math.floor(math.log10(abs(actual))) - 5)
    return abs(printed - actual) <= rows * REPORT_HALF_ULP_NS + metric_error + 1e-9


def analyse_kind(base, kind, metrics):
    label = f'{base}/{kind}'
    ct = read_viol_rows(base / f'ct_{kind}_end.txt')
    summary = read_summary(base / f'viol_{kind}_summary.txt')
    ct_slacks = dict(ct)
    summary_slacks = {ep: slack for _, ep, slack in summary}
    require(len(ct_slacks) == len(ct) and len(summary_slacks) == len(summary),
            f'{label}: duplicate endpoint')
    require(ct_slacks == summary_slacks, f'{label}: endpoint or slack lists disagree')
    require(all(slack <= 0 for slack in ct_slacks.values()), f'{label}: positive violating slack')
    tns = metric(metrics, f'timing__{kind}__tns')
    ws = metric(metrics, f'timing__{kind}__ws')
    ct_sum = math.fsum(ct_slacks.values())
    if not ct:
        require(tns == 0 and ws >= 0, f'{label}: empty endpoint reports with failing metrics')
    require(close_to_report(ct_sum, tns, len(ct)), f'{label}: endpoint TNS {ct_sum} differs from {tns}')
    if ct:
        require(close_to_report(min(ct_slacks.values()), ws), f'{label}: worst endpoint differs from {ws}')
    worst = parse_full_report((base / f'worst_{kind}_full.rpt').read_text())
    require(worst['slack'] is not None and close_to_report(worst['slack'], ws),
            f'{label}: worst-path report differs from {ws}')
    paths = [path_record(*row) for row in summary]
    check_detail(parse_paths(base / f'viol_{kind}_full.rpt'), ct_slacks.items(),
                 f'{label}: full path report differs from endpoint list')
    return {'worst_slack_ns': ws, 'tns_ns': tns, 'failing_endpoints': len(ct),
            'paths': paths, 'groups': group_paths(paths),
            'tns_residual_ns': ct_sum - tns, 'lists_agree': True, 'worst_report_matches': True}


def check_detail(paths, expected, message):
    """Each streamed path must take one distinct expected (endpoint, slack) pair."""
    remaining = set(expected)
    for path in paths:
        key = (path['endpoint'], path['slack_ns'])
        require(key in remaining, message)
        remaining.remove(key)
    require(not remaining, message)


def parse_paths(report):
    """Yield each path of a full report with its raw block and parsed rows."""
    for raw in full_reports(report):
        details = parse_full_report(raw)
        rows = details['data_rows']
        require(rows and details['slack'] is not None, f'{report}: malformed path block')
        start = rows[0]['pin']
        clock_pin = None
        if start.endswith('/CLK'):
            clock_pin = start
            start = rows[1]['pin']
        path = path_record(start, rows[-1]['pin'], details['slack'])
        path.update(report=raw, clock_pin=clock_pin, details=details)
        yield path


def launch_blocks(report):
    """Yield (launch set, paths) after checking each query block is complete."""
    with open_text(report) as stream:
        lines = stream.read().split('\n')
    manifest, key, block, seen = None, None, [], []
    for line in lines:
        if line.startswith('Launch manifest: '):
            manifest = [name.strip('{}') for name in line.split()[2:]]
        elif line.startswith('Launch set: '):
            require(key is None, f'{report}: unterminated launch query {key}')
            key, block = line.split()[2].strip('{}'), []
        elif line.startswith('Launch end: '):
            end = line.split()
            require(key is not None and end[2].strip('{}') == key, f'{report}: unmatched launch end')
            expected = int(end[-1].split('=')[1])
            starts = sum(row.startswith('Startpoint:') for row in block)
            require(starts == expected,
                    f'{report}: launch query {key} holds {starts} paths, expected {expected}')
            require(expected or any(row.startswith('No paths found') for row in block),
                    f'{report}: launch query {key} has no result')
            seen.append(key)
            yield key, block
            key = None
        elif key is not None:
            block.append(line)
    require(key is None, f'{report}: unterminated launch query {key}')
    require(manifest is not None and seen == manifest, f'{report}: launch queries differ from manifest')
    require(len(seen) == len(set(seen)), f'{report}: duplicate launch queries')


def independent_groups(base, kind, probes, ports):
    """Group the per-launch searches; `probes` are the separate SRAM CLK queries."""
    report = base / f'launch_{kind}.rpt'
    worst = {}
    for key, block in launch_blocks(report):
        slacks = [float(line.split()[0]) for line in block if 'slack (' in line]
        worst[key] = min(slacks) if slacks else None
    required = {'u_m0', 'u_m1', 'u_m2', 'TOP_REGISTERS'} | {f'PORT:{port}' for port in ports}
    require(required.issubset(worst), f'{report}: missing launch queries')
    for i in range(3):
        probe = float(probes[f'm{i}|{kind}']['worst_slack_ns'])
        found = worst[f'u_m{i}']
        # A probe that prints as zero at four decimals may fall either side.
        agrees = (found is None and probe >= 0) or (found is not None and
                                                    abs(found - probe) <= 2 * REPORT_HALF_ULP_NS)
        require(agrees, f'{report}: u_m{i} launch result {found} differs from SRAM probe {probe}')
    return group_paths(parse_paths(report))


def comparison_name(group, kind):
    return f'{safe(group)}.{kind}.rpt'


def cell_queries(base):
    log = parse_log(base.parent / 'main.log')
    ports = parse_check_setup(base / 'check_setup.txt')
    ports = ports.get('input ports missing set_input_delay', {}).get('items', [])
    for kind, delay in (('setup', 'max'), ('hold', 'min')):
        for name, group in sorted(independent_groups(base, kind, log['out'], ports).items()):
            path = group['worst']
            start = path['clock_pin'] or path['startpoint']
            edge = 'rise' if path['details']['data_rows'][-1]['edge'] == '^' else 'fall'
            print(f'report_checks -from {{{start}}} -to {{{path["endpoint"]}}} '
                  f'-path_delay {delay}_{edge} -format full -endpoint_path_count 1 -group_path_count 1 '
                  '-fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 '
                  f'> [file join $klt_out {comparison_name(name, kind)}]')


def signature(path):
    return [(row['pin'], row['edge']) for row in path['data_rows']]


def compare_paths(main, cell):
    """Measure the change in data-path delay for an identical pin sequence."""
    if not cell['data_rows'] or signature(main) != signature(cell):
        return {}
    main_path = breakdown(main)['data_path_ns']
    cell_path = breakdown(cell)['data_path_ns']
    if main_path is None or cell_path is None or main_path <= 0:
        return {}
    delta = main_path - cell_path
    return {'cellonly_slack_ns': cell['slack'], 'cellonly_data_path_ns': cell_path,
            'wire_delay_ns': delta, 'wire_fraction': delta / main_path,
            'wire_to_cell_ratio': delta / cell_path if cell_path > 0 else None}


def require_winners(timing, groups, label):
    """The launch searches must recover every design-wide winner and no worse slack."""
    scoped = {(p['group'], p['endpoint'], p['slack_ns'])
              for group in groups.values() for p in group['paths'].values()}
    for path in timing['paths']:
        require((path['group'], path['endpoint'], path['slack_ns']) in scoped,
                f'{label}: launch queries missed global winner at {path["endpoint"]}')
    for group in groups.values():
        require(group['worst_slack_ns'] > timing['worst_slack_ns'] or
                close_to_report(group['worst_slack_ns'], timing['worst_slack_ns']),
                f'{label}: launch query found slack below global minimum')


def analyse_view(rec, view):
    v = {'view': view}
    for sess in ('main', 'cellonly', 'io'):
        base = rec / view / sess
        log = parse_log(rec / view / f'{sess}.log')
        s = {'metrics': load_metrics(rec / view / f'{sess}.metrics.json'), 'log': log}
        require(log['complete'] and log['version'] and not any(line.startswith('[ERROR') for line in log['warnings']),
                f'{base}: OpenROAD session did not complete cleanly')
        require(metric(s['metrics'], 'flow__errors__count') == 0, f'{base}: OpenROAD errors')
        for kind in ('setup', 'hold'):
            s[kind] = analyse_kind(base, kind, s['metrics'])
        s['check_setup'] = parse_check_setup(base / 'check_setup.txt')
        s['unconstrained_paths'] = len(read_summary(base / 'unconstrained_summary.txt'))
        s['unconstrained_sample'] = head(base / 'unconstrained_summary.txt', 40)
        for check in ('min_pulse_width', 'max_slew', 'max_capacitance'):
            s[f'{check}_violators'] = count_viol(base / f'ct_{check}.txt')
            if check != 'max_capacitance':
                s[f'{check}_sample'] = head(base / f'ct_{check}.txt', 12 if check == 'min_pulse_width' else 6)
        v[sess] = s
    io = v['io']['log']
    for direction in ('input', 'output'):
        missing = f'{direction} ports missing set_{direction}_delay'
        unconstrained = v['main']['check_setup'][missing]
        ports = io[f'io_{direction}s']
        require(missing not in v['io']['check_setup'] and
                len(ports) == unconstrained['count'] and set(ports) == set(unconstrained['items']),
                f'{view}/io: incomplete {direction} delay coverage')
    main = v['main']
    ports = main['check_setup']['input ports missing set_input_delay']['items']
    for kind in ('setup', 'hold'):
        groups = independent_groups(rec / view / 'io', kind, io['out'], ports)
        require_winners(v['io'][kind], groups, f'{view}/io/{kind}')
        for group in groups.values():
            del group['worst']['report']
            del group['worst']['details']
        v['io'][kind]['groups'] = groups
    for kind in ('setup', 'hold'):
        groups = independent_groups(rec / view / 'main', kind, main['log']['out'], ports)
        require_winners(main[kind], groups, f'{view}/{kind}')
        for name, group in groups.items():
            path = group['worst']
            details = path['details']
            group['report'] = path['report']
            del path['report']
            del path['details']
            group['breakdown'] = breakdown(details)
            group['report_file'] = 'groups/' + comparison_name(name, kind)
            group['cellonly_report_file'] = '../cellonly/' + comparison_name(name, kind)
            cell_report = rec / view / 'cellonly' / comparison_name(name, kind)
            cell_text = cell_report.read_text()
            cell = parse_full_report(cell_text)
            require(cell_text.strip() == 'No paths found.' or
                    (cell['data_rows'] and cell['slack'] is not None),
                    f'{cell_report}: incomplete cell-only path report')
            group.update(compare_paths(details, cell))
        main[kind]['groups'] = groups
    main['annotation'] = parse_annotation(rec / view / 'main')
    main['sram_reports'] = {}
    log = main['log']
    for i in range(3):
        for pin in ('A*', 'D*', 'WEN*', 'CEN', 'GWEN'):
            require(f'm{i}|{pin}' in log['into'], f'{view}: missing SRAM M{i} {pin} coverage')
        for kind in ('setup', 'hold'):
            require(log['out'].get(f'm{i}|{kind}', {}).get('endpoints', 0) > 0,
                    f'{view}: missing SRAM M{i} {kind} launch coverage')
        require(all(f'm{i}->m{j}' in log['s2s'] for j in range(3)),
                f'{view}: missing SRAM M{i} to SRAM coverage')
        for name in ('clk_to_q_setup', 'clk_to_q_hold', 'into_D_setup', 'into_D_hold', 'into_A_setup'):
            d = parse_full_report((rec / view / 'main' / f'sram_m{i}_{name}.rpt').read_text())
            require(d['slack'] is not None, f'{view}: missing SRAM M{i} {name} path')
            main['sram_reports'][f'm{i}_{name}'] = {
                'slack_ns': d['slack'], 'data_arrival_ns': d['data_arrival'],
                'check_time_ns': d['check_time'], 'startpoint': d['startpoint'], 'endpoint': d['endpoint'],
                'sram_pins_on_path': [row for row in d['data_rows'] if 'u_macro' in row['pin']]}
    return v


def archived_baselines(archive):
    klt = archive / 's00/files/build/pnr/klt'
    filenames = {view: f'jpeg_codec_top_route_corner_{view}_metrics.json' for view in SRAM_PAIR}
    filenames['route_stage'] = 'jpeg_codec_top_route_metrics.json'
    base = {}
    for view, filename in filenames.items():
        d = json.loads((klt / filename).read_text())
        base[view] = {'setup_ws': metric(d, 'timing__setup__ws'), 'hold_ws': metric(d, 'timing__hold__ws'),
                      'setup_tns': metric(d, 'timing__setup__tns')}
        if view == 'route_stage':
            base[view].update(gr_wirelength=d.get('global_route__wirelength'),
                              gr_vias=d.get('global_route__vias'))
    return base


def write_evidence(rec, data, markdown):
    for view, result in data['views'].items():
        main = rec / view / 'main'
        (main / 'groups').mkdir()
        for kind in ('setup', 'hold'):
            timing = result['main'][kind]
            with (main / f'paths_{kind}.json').open('x') as stream:
                json.dump(timing['paths'], stream, sort_keys=True, separators=(',', ':'))
            for group in timing['groups'].values():
                with (main / group['report_file']).open('x') as stream:
                    stream.write(group.pop('report'))
    with (rec / 'summary.json').open('x') as stream:
        json.dump(data, stream, indent=1, sort_keys=True)
    with (rec / 'summary.md').open('x') as stream:
        stream.write(markdown)


def render_summary(data, views, archive):
    out = []
    w = out.append
    w('# Preliminary wire-aware STA of the archived route: summary\n')
    w('Generated by `flow/sta-postroute-estimate.sh` (OpenROAD `-metrics`, `report_check_types')
    w('-format end`, `report_checks -format summary/full`). Physical database rebuilt from the')
    w('archived routed DEF of `%s` with every `+ ROUTED` clause removed;' % archive)
    w('interconnect is `estimate_parasitics -global_routing` on a fresh `global_route` of the')
    w('archived placement (the original GCell guides did not survive in DEF). 20 ns clock on')
    w('`clk`, propagated; the `main` and `cellonly` sessions carry the saved sweep\'s constraints')
    w('(no I/O delays); the `io` session adds 2 ns input and output delays on the non-clock ports.')
    w('OpenROAD: %s.\n' % data['views'][views[0]]['main']['log']['version'])
    w('**Preliminary: SRAM views come from reduced-array schematic characterisation; parasitics')
    w('are estimates, not extracted. Not signoff, not T1 item 5 (#34).**\n')
    w('Counting rule: a failing endpoint is a distinct capture pin whose worst path misses the')
    w('check (`-endpoint_path_count 1`), counted separately for setup and hold; TNS is the sum of')
    w('those worst slacks. `report_check_types -format end` and `report_checks -format summary`')
    w('must list the same endpoints at the same slacks (`lists agree`), and their sum must match')
    w('OpenROAD\'s TNS metric (`residual`). A zero in the tables below is a measured zero; `n/a`')
    w('is absent coverage.\n')

    w('## Per view, main session (paired SRAM Liberty, wire-aware estimate)\n')
    w('| view | SRAM Liberty | setup WS (ns) | setup TNS (ns) | setup failing endpoints | hold WS (ns) | hold TNS (ns) | hold failing endpoints | fmax (MHz) | setup skew (ns) | lists agree setup/hold | TNS residual setup/hold (ns) | worst-path report == WS setup/hold |')
    w('|' + '---|' * 13)
    for view in views:
        v, m = data['views'][view]['main'], data['views'][view]['main']['metrics']
        w('| `%s` | `sram_256x32__%s` | **%s** | %s | %d | %s | %s | %d | %s | %s | %s / %s | %s / %s | %s / %s |' % (
            view, SRAM_PAIR[view], f(v['setup']['worst_slack_ns']), f(v['setup']['tns_ns']),
            v['setup']['failing_endpoints'], f(v['hold']['worst_slack_ns']), f(v['hold']['tns_ns']),
            v['hold']['failing_endpoints'], f(m['timing__fmax'] / 1e6, 2) if m.get('timing__fmax') else 'n/a', f(m.get('clock__skew__setup')),
            v['setup']['lists_agree'], v['hold']['lists_agree'], f(v['setup']['tns_residual_ns']),
            f(v['hold']['tns_residual_ns']), v['setup']['worst_report_matches'], v['hold']['worst_report_matches']))
    w('')
    w('Global-route reconstruction and run health per session:\n')
    w('| view | session | GR wirelength (um) | GR vias | blockages dropped before GR | unclocked registers | warnings / errors |')
    w('|---|---|---:|---:|---:|---:|---|')
    for view in views:
        for sess in ('main', 'cellonly', 'io'):
            s, m = data['views'][view][sess], data['views'][view][sess]['metrics']
            w('| `%s` | %s | %s | %s | %s | %s | %s / %s |' % (
                view, sess, s['log']['gr_wirelength'], s['log']['gr_vias'], s['log']['dropped'],
                m.get('timing__unclocked__registers'), m.get('flow__warnings__count'), m.get('flow__errors__count')))
    rs = data['baselines'].get('route_stage', {})
    w('')
    w('Archived route-stage wirelength %s µm. Its via metric (%s) counts a different quantity '
      'from this build’s `Final number of vias`.\n' % (rs.get('gr_wirelength'), rs.get('gr_vias')))

    w('## Parasitic annotation (main session)\n')
    w('From `report_parasitic_annotation -report_unannotated` after the estimate. The last four '
      'columns classify each unannotated driver by its database connectivity; `loaded` drivers '
      'share a net with another terminal.\n')
    w('| view | unannotated drivers | partially annotated | alone on net | no net | loaded | unresolved |')
    w('|---|---:|---:|---:|---:|---:|---:|')
    for view in views:
        a = data['views'][view]['main']['annotation']
        w('| `%s` | %d | %d | %d | %d | %d | %d |' % (
            view, a['unannotated'], a['partial'], a['alone_on_net'], a['no_net'],
            a['loaded'], a['unresolved']))
    w('')

    w('## SRAM coverage (main session)\n')
    w('Endpoints are timing paths found by `find_timing_paths`, one per endpoint; slacks in ns.')
    w('`in` counts paths ending at that pin group of the macro (worst setup / worst hold);')
    w('`CLK out` counts paths leaving the macro clock pin, i.e. clock-to-Q through the SRAM.\n')
    w('| view | macro | A* in | D* in | WEN* in | CEN in | GWEN in | CLK out setup | CLK out hold | SRAM->SRAM (9 pairs) |')
    w('|---|---|---|---|---|---|---|---|---|---:|')
    for view in views:
        lg = data['views'][view]['main']['log']
        for i in range(3):
            def cell(p):
                e = lg['into'].get('m%d|%s' % (i, p))
                return 'n/a' if e is None else '%d (%s / %s)' % (e['setup_endpoints'], e['worst_setup_slack_ns'], e['worst_hold_slack_ns'])
            outs, outh = lg['out'].get('m%d|setup' % i, {}), lg['out'].get('m%d|hold' % i, {})
            s2s = sum(lg['s2s'].get('m%d->m%d' % (i, j), 0) for j in range(3))
            w('| `%s` | M%d | %s | %s | %s | %s | %s | %d (%s) | %d (%s) | %d |' % (
                view, i, cell('A*'), cell('D*'), cell('WEN*'), cell('CEN'), cell('GWEN'),
                outs.get('endpoints', 0), outs.get('worst_slack_ns'), outh.get('endpoints', 0),
                outh.get('worst_slack_ns'), s2s))
    w('')
    lg = data['views'][views[0]]['main']['log']
    w('Cells are `endpoints (worst setup / worst hold)`. Connectivity of one pin of each kind per')
    w('macro, read from the database (`%s`):\n' % views[0])
    for line in lg['sram_nets']:
        w('- `%s`' % line)
    w('')
    w('WEN nets and their drivers (`%s`), per macro: bits, driver cell types, first and last bit:\n' % views[0])
    by_macro = {}
    for line in lg['wen']:
        mm = re.match(r'^(m\d)/WEN\[\d+\]=(\S+?):(.*)$', line)
        if not mm:
            continue
        e = by_macro.setdefault(mm.group(1), {'n': 0, 'cells': set(), 'first': line, 'last': line})
        e['n'] += 1
        e['cells'].update(re.findall(r'\((\w+)\)', mm.group(3)))
        e['last'] = line
    for mac in sorted(by_macro):
        e = by_macro[mac]
        w('- `%s`: %d bits, driver cells %s; e.g. `%s`' % (mac, e['n'], sorted(e['cells']), e['first']))
    w('')
    w('`u_tl/_4206_/D`, the one register endpoint `check_setup` reports unconstrained: `%s`\n' % lg['undriven'])
    w('Clock-to-Q through each SRAM at each view (worst path leaving `CLK`, setup check):\n')
    w('| view | macro | endpoints | worst slack (ns) | SRAM Q delay (ns) | Q load (pF) / fanout | capture |')
    w('|---|---|---:|---:|---:|---|---|')
    for view in views:
        sr = data['views'][view]['main']['sram_reports']
        lg = data['views'][view]['main']['log']
        for i in range(3):
            r = sr.get('m%d_clk_to_q_setup' % i)
            if not r:
                continue
            q = [p for p in r['sram_pins_on_path'] if '/Q' in p['pin']]
            qw = q[0] if q else {}
            w('| `%s` | M%d | %s | %s | %s | %s / %s | `%s` |' % (
                view, i, lg['out'].get('m%d|setup' % i, {}).get('endpoints'), f(r['slack_ns']),
                f(qw.get('delay_ns')), f(qw.get('cap_pf')), qw.get('fanout'), r['endpoint']))
    w('')
    w('Worst path into each SRAM\'s D bus at each view (setup):\n')
    w('| view | macro | worst slack (ns) | arrival (ns) | launch | endpoint | SRAM setup time (ns) |')
    w('|---|---|---:|---:|---|---|---:|')
    for view in views:
        sr = data['views'][view]['main']['sram_reports']
        for i in range(3):
            r = sr.get('m%d_into_D_setup' % i)
            if r:
                w('| `%s` | M%d | %s | %s | `%s` | `%s` | %s |' % (
                    view, i, f(r['slack_ns']), f(r['data_arrival_ns']), r['startpoint'], r['endpoint'], f(r['check_time_ns'])))
    w('')

    w('## Unconstrained and un-timed (main session)\n')
    w('The sweep and these sessions constrain only the clock, so the IO ports carry no arrival or required time (the `io` session below times them with 2 ns delays). An empty `ct_min_pulse_width`/`ct_max_slew`/`ct_max_capacitance` file is OpenROAD\'s output when that check has no violator.\n')
    w('| view | input ports w/o set_input_delay | output ports w/o set_output_delay | unconstrained endpoints (check_setup) | endpoints listed by -unconstrained search | min-pulse-width violators | max-slew violators | max-capacitance violators |')
    w('|---|---:|---:|---:|---:|---:|---:|---:|')
    for view in views:
        v = data['views'][view]['main']
        cs = v['check_setup']

        def c(k):
            return cs[k]['count'] if k in cs else 0
        w('| `%s` | %d | %d | %d | %d | %s | %s | %s |' % (
            view, c('input ports missing set_input_delay'), c('output ports missing set_output_delay'),
            c('unconstrained endpoints'), v['unconstrained_paths'], v['min_pulse_width_violators'] or 0,
            v['max_slew_violators'] or 0, v['max_capacitance_violators'] or 0))
    w('')
    v0 = data['views'][views[0]]['main']
    cs = v0['check_setup']
    for key in ('unconstrained endpoints', 'input ports missing set_input_delay', 'output ports missing set_output_delay'):
        if key in cs:
            w('%s (`%s`): %s\n' % (key.capitalize(), views[0], ', '.join('`%s`' % x for x in cs[key]['items'])))
    if v0['min_pulse_width_violators']:
        w('Min-pulse-width violators (`%s`; the SRAM views give `CLK` rise 6 ns / fall 4 ns), first lines:\n' % views[0])
        for line in v0['min_pulse_width_sample']:
            w('    ' + line)
        w('')
    if v0['max_slew_violators']:
        w('Max-slew violators (`%s`), first lines:\n' % views[0])
        for line in v0['max_slew_sample']:
            w('    ' + line)
        w('')
    w('`report_checks -unconstrained` (`%s`): the worst path to every register and SRAM endpoint, sorted by slack, the first lines of `%s/main/unconstrained_summary.txt`:\n' % (views[0], views[0]))
    for line in v0['unconstrained_sample'][:20]:
        w('    ' + line)
    w('')

    w('## Failing setup groups ranked by required slack recovery at 20 ns\n')
    w('OpenROAD searches each launch hierarchy independently, including SRAM clock pins and '
      'non-clock inputs. The paths are then grouped by capture module. Counts are distinct '
      'within each pair, so an endpoint can contribute to several groups. Design-wide totals '
      'and TNS use one winner per capture pin. The largest miss across the views run sets the '
      'required recovery. Cells show failing endpoints and worst slack in ns.\n')
    rank = {}
    for view in views:
        for gname, g in data['views'][view]['main']['setup']['groups'].items():
            r = rank.setdefault(gname, {'recovery': 0.0, 'views': {}, 'worst_view': None})
            r['views'][view] = {'endpoints': g['endpoints'], 'worst_slack_ns': g['worst_slack_ns'], 'tns_ns': g['tns_ns']}
            if -g['worst_slack_ns'] > r['recovery']:
                r['recovery'], r['worst_view'] = -g['worst_slack_ns'], view
    ordered = sorted(rank.items(), key=lambda kv: (-kv[1]['recovery'], kv[0]))
    w('| rank | group | required recovery (ns) | binding view | views failing | ' + ' | '.join(views) + ' |')
    w('|---|---|---:|---|---:|' + '---|' * len(views))
    for n, (gname, r) in enumerate(ordered, 1):
        cells = ['%d / %s' % (r['views'][v]['endpoints'], f(r['views'][v]['worst_slack_ns'])) if v in r['views'] else '0 (met)' for v in views]
        w('| %d | `%s` | **%s** | `%s` | %d | %s |' % (n, gname, f(r['recovery']), r['worst_view'], len(r['views']), ' | '.join(cells)))
    w('')
    hold_groups = {}
    for view in views:
        for gname, g in data['views'][view]['main']['hold']['groups'].items():
            hold_groups.setdefault(gname, {})[view] = g
    w('Hold, main session: ' + ('failing groups per view (`endpoints / worst slack (ns)`):\n' if hold_groups else 'no failing group at any view run.\n'))
    if hold_groups:
        w('| group | ' + ' | '.join(views) + ' |')
        w('|---|' + '---|' * len(views))
        for gname, per in sorted(hold_groups.items()):
            w('| `%s` | %s |' % (gname, ' | '.join(
                ('%d / %s' % (per[v]['endpoints'], f(per[v]['worst_slack_ns']))) if v in per else '0 (met)' for v in views)))
        w('')

    w('## The five modules decision 0007 left open\n')
    w('Failing setup paths (`endpoints / worst slack (ns)`) launched by each module (`launched`)')
    w('and captured by it (`captured`), per view. Counts deduplicate capture pins across the '
      'matching groups for each role. `0 (met)` means that role has no failing paths.\n')
    w('| module | role | ' + ' | '.join(views) + ' |')
    w('|---|---|' + '---|' * len(views))
    for mod in DECISION_0007_MODULES:
        for role in ('launched', 'captured'):
            cells = []
            for view in views:
                side = 'launch' if role == 'launched' else 'capture'
                paths = [p for group in data['views'][view]['main']['setup']['groups'].values()
                         if group['worst'][side] == mod for p in group['paths'].values()]
                cells.append('%d / %s' % (len({p['endpoint'] for p in paths}),
                                          f(min(p['slack_ns'] for p in paths))) if paths else '0 (met)')
            w('| `%s` | %s | %s |' % (mod, role, ' | '.join(cells)))
    w('')

    w('## Worst path of every failing group, per view (main session)\n')
    w('Clock columns give propagated launch and capture insertion and capture-minus-launch '
      'skew. Data delay excludes launch insertion. The wire effect compares data delay with '
      'interconnect RC (metals and vias) enabled and zeroed, including changes in cell delay from wire load and slew. '
      'Only identical pin sequences and transitions qualify. `n/a` means the comparison is '
      'unavailable. The full reports include data-pin transitions, nets, fanout, capacitance '
      'and slew. Driver delay at fanout ≥ %d includes the cell arc into each driver.\n' % HIGH_FANOUT)
    for view in views:
        v = data['views'][view]['main']
        w('### `%s`\n' % view)
        groups = sorted(v['setup']['groups'].items(), key=lambda kv: kv[1]['worst_slack_ns'])
        if not groups:
            w('No failing setup group at this view.\n')
        else:
            w('| group | endpoints | worst slack (ns) | startpoint -> endpoint | clk l/c (skew) | data delay (ns) | stages | max fanout | high-fanout driver delay (ns) | wire effect (ns) | cell-only slack (ns) | report |')
            w('|---|---:|---:|---|---|---:|---:|---:|---:|---:|---:|---|')
            for gname, g in groups:
                b = g.get('breakdown', {})
                w('| `%s` | %d | %s | `%s` -> `%s` | %s / %s (%s) | %s | %s | %s | %s | %s | %s | %s |' % (
                    gname, g['endpoints'], f(g['worst_slack_ns']), g['worst']['startpoint'], g['worst']['endpoint'],
                    f(b.get('launch_clk_delay_ns')), f(b.get('capture_clk_delay_ns')), f(b.get('clock_skew_ns')),
                    f(b.get('data_path_ns')), b.get('cell_stages'), b.get('max_fanout'),
                    f(b.get('high_fanout_delay_sum_ns')), f(g.get('wire_delay_ns')), f(g.get('cellonly_slack_ns')),
                    g.get('report_file', 'n/a')))
        hg = sorted(v['hold']['groups'].items(), key=lambda kv: kv[1]['worst_slack_ns'])
        if hg:
            w('\nHold:\n')
            w('| group | endpoints | worst slack (ns) | startpoint -> endpoint | arr | report |')
            w('|---|---:|---:|---|---:|---|')
            for gname, g in hg:
                b = g.get('breakdown', {})
                w('| `%s` | %d | %s | `%s` -> `%s` | %s | %s |' % (
                    gname, g['endpoints'], f(g['worst_slack_ns']), g['worst']['startpoint'], g['worst']['endpoint'],
                    f(b.get('data_arrival_ns')), g.get('report_file', 'n/a')))
        w('')

    w('## The three groups with the largest recovery: delay and fanout breakdown\n')
    w('The tables list the four largest wire-aware driver arcs and each driver with '
      'fanout ≥ %d in the binding view. Net names are in the linked full reports.\n' % HIGH_FANOUT)
    for n, (gname, r) in enumerate(ordered[:3], 1):
        view = r['worst_view']
        g = data['views'][view]['main']['setup']['groups'][gname]
        b = g.get('breakdown', {})
        w('### %d. `%s` at `%s`: %s ns, `%s` -> `%s`\n' % (
            n, gname, view, f(g['worst_slack_ns']), g['worst']['startpoint'], g['worst']['endpoint']))
        fraction = g.get('wire_fraction')
        w('Data delay %s ns, matched cell-only data delay %s ns, cell-only slack %s ns. '
          'Wire effect %s ns (%s of data delay). Launch/capture insertion %s/%s ns. '
          '%d driver stages and %s ns of high-fanout driver-arc delay.\n' % (
              f(b['data_path_ns']), f(g.get('cellonly_data_path_ns')), f(g.get('cellonly_slack_ns')),
              f(g.get('wire_delay_ns')), f(100 * fraction, 1) + '%' if fraction is not None else 'n/a',
              f(b['launch_clk_delay_ns']), f(b['capture_clk_delay_ns']), b['cell_stages'],
              f(b['high_fanout_delay_sum_ns'])))
        w('| driver pin | net | cell | fanout | cap (pF) | slew (ns) | driver delay (ns) |')
        w('|---|---|---|---:|---:|---:|---:|')
        for row in b.get('largest_delay_rows', []):
            w('| `%s` | `%s` | `%s` | %s | %s | %s | %s |' % (
                    row['pin'], row['net'] or 'n/a', row['cell'], row['fanout'],
                    f(row['cap_pf']), f(row['slew_ns']), f(row['delay_ns'])))
        w('')
        w('Nets with fanout >= %d on this path:\n' % HIGH_FANOUT)
        if b.get('high_fanout_nets'):
            w('| driver pin | net | cell | fanout | cap (pF) | slew (ns) | driver delay (ns) |')
            w('|---|---|---|---:|---:|---:|---:|')
            for row in b['high_fanout_nets']:
                w('| `%s` | `%s` | `%s` | %s | %s | %s | %s |' % (
                    row['pin'], row['net'] or 'n/a', row['cell'], row['fanout'],
                    f(row['cap_pf']), f(row['slew_ns']), f(row['delay_ns'])))
        else:
            w('None.')
        w('')

    w('## Nominal replay against the saved sweep\n')
    w('The saved 15-corner sweep read the nominal SRAM Liberty at every view, so its')
    w('`tt_025C_3v30` row is the only one with the prescribed pairing; the route-stage STA')
    w('(`jpeg_codec_top_route_metrics.json`, same session as the route, `set_wire_rc` absent) is')
    w('the second nominal baseline. Deltas are replay minus saved, in ns; the other views are')
    w('shown for scale only, since their saved rows used the nominal SRAM view. The nominal '
      'comparison changes both the guides and the OpenROAD build, so their contributions '
      'to the replay delta are unresolved.\n')
    w('| view | SRAM Liberty | replay setup WS | saved sweep setup WS | delta | replay hold WS | saved sweep hold WS | delta | replay setup TNS | saved setup TNS |')
    w('|---|---|---:|---:|---:|---:|---:|---:|---:|---:|')
    for view in views:
        v, b = data['views'][view]['main'], data['baselines'].get(view, {})
        ds = f(v['setup']['worst_slack_ns'] - b['setup_ws']) if b.get('setup_ws') is not None else 'n/a'
        dh = f(v['hold']['worst_slack_ns'] - b['hold_ws']) if b.get('hold_ws') is not None else 'n/a'
        w('| `%s` | `sram_256x32__%s` | %s | %s (nominal SRAM) | %s | %s | %s | %s | %s | %s |' % (
            view, SRAM_PAIR[view], f(v['setup']['worst_slack_ns']), f(b.get('setup_ws')), ds,
            f(v['hold']['worst_slack_ns']), f(b.get('hold_ws')), dh, f(v['setup']['tns_ns']), f(b.get('setup_tns'))))
    rs = data['baselines'].get('route_stage', {})
    if 'tt_025C_3v30' in views:
        v = data['views']['tt_025C_3v30']['main']
        w('')
        w('Nominal against the route-stage STA instead: setup %s vs %s (delta %s ns), hold %s vs %s (delta %s ns).\n' % (
            f(v['setup']['worst_slack_ns']), f(rs.get('setup_ws')),
            f(v['setup']['worst_slack_ns'] - rs['setup_ws']) if rs.get('setup_ws') is not None else 'n/a',
            f(v['hold']['worst_slack_ns']), f(rs.get('hold_ws')),
            f(v['hold']['worst_slack_ns'] - rs['hold_ws']) if rs.get('hold_ws') is not None else 'n/a'))

    w('## `cellonly` and `io` sessions\n')
    w('`cellonly` zeroes metal RC and via resistance before the estimate (pin capacitance only); `io`')
    w('is the main session plus 2 ns input and output delays on the non-clock ports. '
      'I/O groups come from independent launch searches in the `io` session, so they count every '
      'violating capture pin per launch. The summary requires the logged delay port lists to match the ports missing delay '
      'in the main session, and the I/O session to report zero ports missing delay.\n')
    w('| view | session | setup WS (ns) | setup TNS (ns) | setup endpoints | hold WS (ns) | hold TNS (ns) | hold endpoints |')
    w('|---|---|---:|---:|---:|---:|---:|---:|')
    for view in views:
        for sess in ('main', 'cellonly', 'io'):
            v = data['views'][view][sess]
            w('| `%s` | %s | %s | %s | %d | %s | %s | %d |' % (
                view, sess, f(v['setup']['worst_slack_ns']), f(v['setup']['tns_ns']), v['setup']['failing_endpoints'],
                f(v['hold']['worst_slack_ns']), f(v['hold']['tns_ns']), v['hold']['failing_endpoints']))
    w('')
    for view in views:
        v = data['views'][view]['io']
        w('`%s` applied delays to %d inputs and %d outputs.\n' %
          (view, len(v['log']['io_inputs']), len(v['log']['io_outputs'])))
        if v['hold']['groups'] or v['setup']['groups']:
            w('`io` session at `%s`, failing groups (setup, then hold):\n' % view)
            for kind in ('setup', 'hold'):
                for gname, g in sorted(v[kind]['groups'].items(), key=lambda kv: kv[1]['worst_slack_ns']):
                    w('- %s: `%s`, %d endpoints, worst %s ns (`%s` -> `%s`)' % (
                        kind, gname, g['endpoints'], f(g['worst_slack_ns']), g['worst']['startpoint'], g['worst']['endpoint']))
            w('')
    w('OpenROAD messages logged in the main sessions, deduplicated per view:\n')
    for view in views:
        seen = []
        for line in data['views'][view]['main']['log']['warnings']:
            key = re.sub(r'line \d+', 'line N', line)
            key = re.sub(r'\[(WARNING|ERROR) ([A-Z]+-\d+)\].*', r'\2', key)
            if key not in [s[0] for s in seen]:
                seen.append((key, line))
        w('- `%s`: %s' % (view, '; '.join('`%s`' % s[1] for s in seen) or 'none'))

    return '\n'.join(out) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    queries = commands.add_parser('cell-queries')
    queries.add_argument('base', type=Path)
    summary = commands.add_parser('summarize')
    summary.add_argument('--archive', required=True, type=Path)
    summary.add_argument('--check', action='store_true', help='validate without writing')
    summary.add_argument('record', type=Path)
    summary.add_argument('views', nargs='+', choices=SRAM_PAIR)
    args = parser.parse_args()
    try:
        if args.command == 'cell-queries':
            cell_queries(args.base)
            return
        require(len(set(args.views)) == len(args.views), 'duplicate views')
        data = {'archive': str(args.archive), 'baselines': archived_baselines(args.archive),
                'views': {view: analyse_view(args.record, view) for view in args.views}}
        if not args.check:
            require(not any((args.record / name).exists() for name in ('summary.json', 'summary.md')),
                    f'{args.record}: a summary already exists')
            write_evidence(args.record, data, render_summary(data, args.views, args.archive))
    except (OSError, ValueError, KeyError) as error:
        sys.exit(f'STA evidence error: {error}')


if __name__ == '__main__':
    main()
