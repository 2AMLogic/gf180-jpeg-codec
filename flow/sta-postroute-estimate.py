#!/usr/bin/env python3
"""Summarise the OpenROAD sessions of flow/sta-postroute-estimate.sh.

Usage: sta-postroute-estimate.py <record dir> <view> [<view> ...]

Reads <record>/<view>/{main,cellonly,io}/ and writes <record>/summary.md,
<record>/summary.json, <record>/<view>/main/paths_{setup,hold}.json and the
per-group worst-path reports under <record>/<view>/main/groups/. It also
removes the cell-only per-endpoint reports that no group's worst path cites.

Counting rule, stated once: a failing endpoint is a distinct capture pin whose
worst path misses the check (`-endpoint_path_count 1`), counted separately for
setup and for hold; TNS is the sum of those worst slacks, so the endpoint list
must reconcile with OpenROAD's own TNS metric, and the residual is reported.
"""
import glob
import gzip
import json
import os
import re
import sys

RECORD_ROOT = 'flow/records/20261228T100121Z-heavylong-route-bcc08f0'
KLT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'records',
                       '20261228T100121Z-heavylong-route-bcc08f0', 's00', 'files', 'build', 'pnr', 'klt')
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
VIOL_ROW = re.compile(r'^\S+\s+\([^)]*\)\s+(-?[\d.]+)')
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
    """Open path, or its gzip'd form once the record is packed."""
    if os.path.exists(path):
        return open(path)
    if os.path.exists(path + '.gz'):
        return gzip.open(path + '.gz', 'rt')
    return None


def read_summary(path):
    rows = []
    fh = open_text(path)
    if fh:
        for line in fh:
            m = SUMMARY_ROW.match(line)
            if m:
                rows.append((m.group(1), m.group(2), float(m.group(3))))
    return rows


def read_viol_rows(path):
    """One line per violating endpoint from a report_check_types -format end file."""
    rows = []
    fh = open_text(path)
    if fh:
        for line in fh:
            m = re.match(r'^(\S+)\s+\((\S+)\)\s+(-?[\d.]+)\s+(-?[\d.]+)\s+(-?[\d.]+)', line)
            if m:
                rows.append((m.group(1), m.group(2), float(m.group(5))))
    return rows


def count_viol(path):
    fh = open_text(path)
    if not fh:
        return None
    return sum(1 for line in fh if VIOL_ROW.match(line))


def split_full_reports(path):
    """viol_*_full.rpt -> {endpoint pin: (startpoint pin, slack, report text)}.

    The full-format header names the endpoint's instance, not its pin, so the
    endpoint pin is the last data row before "data arrival time" and the
    startpoint pin is the first row after the launch clock pin."""
    blocks = {}
    fh = open_text(path)
    if not fh:
        return blocks

    def flush(ep, sp, slack, buf):
        if ep is not None:
            blocks[ep] = (sp, slack, ''.join(buf))

    buf, ep, sp, slack, arrived, started = [], None, None, None, False, False
    for line in fh:
        if line.startswith('Startpoint:'):
            flush(ep, sp, slack, buf)
            buf, ep, sp, slack, arrived = [], None, None, None, False
            started = True
            continue
        if not started:
            continue
        buf.append(line)
        if line.strip().endswith('data arrival time'):
            arrived = True
        m = PATH_ROW.match(line)
        if m and not arrived and 'clock network delay' not in line:
            pin = m.group(7)
            if pin.rsplit('/', 1)[-1] != 'CLK':
                ep = pin
                if sp is None:
                    sp = pin
        elif 'slack (' in line and slack is None:
            slack = float(line.split()[0])
    flush(ep, sp, slack, buf)
    return blocks


def parse_full_report(text):
    """Full-format path -> the numbers the record quotes (ns, pF)."""
    d = {'rows': [], 'launch_clk': None, 'capture_clk': None, 'check_time': None,
         'data_arrival': None, 'required': None, 'slack': None, 'hold_check': False,
         'startpoint': None, 'endpoint': None}
    seen_clk = 0
    for line in text.split('\n'):
        if line.startswith('Startpoint:'):
            d['startpoint'] = line.split(None, 1)[1].strip()
        if line.startswith('Endpoint:'):
            d['endpoint'] = line.split(None, 1)[1].split(' (')[0].strip()
        m = PATH_ROW.match(line)
        if m and 'clock network delay' not in line and 'reconvergence' not in line:
            try:
                fan, cap = m.group(1), m.group(2)
                d['rows'].append({'fanout': int(fan) if fan and fan != '-' else None,
                                  'cap_pf': float(cap) if cap else None,
                                  'slew_ns': float(m.group(3)), 'delay_ns': float(m.group(4)),
                                  'time_ns': float(m.group(5)), 'edge': m.group(6),
                                  'pin': m.group(7), 'cell': m.group(8)})
            except ValueError:
                pass
        m = CLK_DELAY.match(line)
        if m:
            seen_clk += 1
            d['launch_clk' if seen_clk == 1 else 'capture_clk'] = float(m.group(1))
        if 'library setup time' in line or 'library hold time' in line:
            d['check_time'] = float(line.split()[0])
            d['hold_check'] = 'hold time' in line
        if line.strip().endswith('data arrival time') and d['data_arrival'] is None:
            d['data_arrival'] = float(line.split()[0])
        if line.strip().endswith('data required time') and d['required'] is None:
            d['required'] = float(line.split()[0])
        if 'slack (' in line:
            d['slack'] = float(line.split()[0])
    return d


def breakdown(d):
    data_rows = [r for r in d['rows']
                 if r['pin'].rsplit('/', 1)[-1] != 'CLK' and r['delay_ns'] > 0.001]
    hi = [r for r in data_rows if (r['fanout'] or 0) >= HIGH_FANOUT]
    top = sorted(data_rows, key=lambda r: -r['delay_ns'])[:4]
    skew = None
    if d['launch_clk'] is not None and d['capture_clk'] is not None:
        skew = d['capture_clk'] - d['launch_clk']
    return {
        'data_arrival_ns': d['data_arrival'], 'required_ns': d['required'],
        'launch_clk_delay_ns': d['launch_clk'], 'capture_clk_delay_ns': d['capture_clk'],
        'clock_skew_ns': skew, 'check_time_ns': d['check_time'],
        'cell_stages': len(data_rows),
        'max_fanout': max((r['fanout'] or 0) for r in data_rows) if data_rows else 0,
        'sum_cell_delay_ns': sum(r['delay_ns'] for r in data_rows),
        'high_fanout_delay_sum_ns': sum(r['delay_ns'] for r in hi),
        'high_fanout_nets': hi, 'largest_delay_rows': top,
    }


def group_of(startpoint, endpoint):
    launch, capture = attribute(startpoint), attribute(endpoint)
    return path_type(launch, capture), launch[1], capture[1]


def safe(name):
    return re.sub(r'[^A-Za-z0-9]+', '_', name).strip('_')


def load_metrics(path):
    if os.path.exists(path):
        try:
            d = json.load(open(path))
            return {k: v for k, v in d.items() if not k.startswith('global_route__fastroute')}
        except ValueError:
            pass
    return {}


def parse_log(path):
    out = {'into': {}, 'out': {}, 's2s': {}, 'sram_nets': [], 'wen': None, 'dropped': None,
           'gr_wirelength': None, 'gr_vias': None, 'warnings': [], 'version': None, 'wen': [], 'undriven': None}
    if not os.path.exists(path):
        return out
    for line in open(path):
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
        elif line.startswith('[WARNING') or line.startswith('[ERROR'):
            out['warnings'].append(line.strip())
    return out


def parse_check_setup(path):
    out = {}
    fh = open_text(path)
    if not fh:
        return out
    key = None
    for line in fh:
        m = re.match(r'^Warning: There are (\d+) (.*)\.$', line.strip())
        if m:
            key = m.group(2)
            out[key] = {'count': int(m.group(1)), 'items': []}
        elif key and line.startswith('  '):
            out[key]['items'].append(line.strip())
        elif line.strip():
            key = None
    return out


def head(path, n):
    fh = open_text(path)
    if not fh:
        return []
    return [line.rstrip() for _, line in zip(range(n), fh)]


def f(x, nd=4):
    if x is None:
        return 'n/a'
    if isinstance(x, str):
        return x
    return ('%.' + str(nd) + 'f') % x


def analyse_kind(base, kind, metrics):
    ct = read_viol_rows(os.path.join(base, 'ct_%s_end.txt' % kind))
    summ = read_summary(os.path.join(base, 'viol_%s_summary.txt' % kind))
    paths, groups = [], {}
    for sp, ep, sl in summ:
        pt, launch, capture = group_of(sp, ep)
        name = '%s :: %s -> %s' % (pt, launch, capture)
        paths.append({'startpoint': sp, 'endpoint': ep, 'slack_ns': sl, 'path_type': pt,
                      'launch': launch, 'capture': capture, 'group': name})
        g = groups.setdefault(name, {'path_type': pt, 'launch': launch, 'capture': capture,
                                     'endpoints': 0, 'worst_slack_ns': None, 'worst': None, 'tns_ns': 0.0})
        g['endpoints'] += 1
        g['tns_ns'] += sl
        if g['worst_slack_ns'] is None or sl < g['worst_slack_ns']:
            g['worst_slack_ns'], g['worst'] = sl, {'startpoint': sp, 'endpoint': ep, 'slack_ns': sl}
    tns, ws = metrics.get('timing__%s__tns' % kind), metrics.get('timing__%s__ws' % kind)
    ct_sum = sum(r[2] for r in ct)
    return {'worst_slack_ns': ws, 'tns_ns': tns, 'failing_endpoints': len(ct),
            'paths': paths, 'groups': groups, 'tns_sum_of_endpoints_ns': ct_sum,
            'tns_residual_ns': (ct_sum - tns) if tns is not None else None,
            'lists_agree': sorted(r[0] for r in ct) == sorted(p['endpoint'] for p in paths),
            'slack_lists_agree': sorted((r[0], round(r[2], 4)) for r in ct)
            == sorted((p['endpoint'], round(p['slack_ns'], 4)) for p in paths),
            'min_ct_slack_ns': min((r[2] for r in ct), default=None)}


def analyse_view(rec, view):
    v = {'view': view}
    for sess in ('main', 'cellonly', 'io'):
        base = os.path.join(rec, view, sess)
        s = {'dir': base, 'metrics': load_metrics(os.path.join(rec, view, sess + '.metrics.json')),
             'log': parse_log(os.path.join(rec, view, sess + '.log'))}
        for kind in ('setup', 'hold'):
            s[kind] = analyse_kind(base, kind, s['metrics'])
        s['check_setup'] = parse_check_setup(os.path.join(base, 'check_setup.txt'))
        s['unconstrained_paths'] = len(read_summary(os.path.join(base, 'unconstrained_summary.txt')))
        s['unconstrained_sample'] = head(os.path.join(base, 'unconstrained_summary.txt'), 40)
        s['min_pulse_width_violators'] = count_viol(os.path.join(base, 'ct_min_pulse_width.txt'))
        s['max_slew_violators'] = count_viol(os.path.join(base, 'ct_max_slew.txt'))
        s['max_capacitance_violators'] = count_viol(os.path.join(base, 'ct_max_capacitance.txt'))
        s['min_pulse_width_sample'] = head(os.path.join(base, 'ct_min_pulse_width.txt'), 12)
        s['max_slew_sample'] = head(os.path.join(base, 'ct_max_slew.txt'), 6)
        v[sess] = s
    main = v['main']
    gdir = os.path.join(rec, view, 'main', 'groups')
    os.makedirs(gdir, exist_ok=True)
    for stale in glob.glob(os.path.join(gdir, '*.rpt')):
        os.remove(stale)
    cited = set()
    for kind in ('setup', 'hold'):
        blocks = split_full_reports(os.path.join(rec, view, 'main', 'viol_%s_full.rpt' % kind))
        for gname, g in main[kind]['groups'].items():
            ep = g['worst']['endpoint']
            if ep not in blocks:
                continue
            start, slack, text = blocks[ep]
            g['report'] = text
            g['breakdown'] = breakdown(parse_full_report(text))
            g['report_file'] = 'groups/%s.%s.rpt' % (safe(gname), kind)
            with open(os.path.join(gdir, '%s.%s.rpt' % (safe(gname), kind)), 'w') as fh:
                fh.write(text)
            tag = ep.replace('/', '_').replace('[', '_').replace(']', '_')
            co = os.path.join(rec, view, 'cellonly', 'ep_%s.%s.rpt' % (tag, kind))
            if os.path.exists(co):
                cd = parse_full_report(open(co).read())
                g['cellonly_data_arrival_ns'] = cd['data_arrival']
                g['cellonly_report_file'] = '../cellonly/ep_%s.%s.rpt' % (tag, kind)
                cited.add('ep_%s.%s.rpt' % (tag, kind))
                if cd['data_arrival'] is not None and g['breakdown']['data_arrival_ns'] is not None:
                    g['wire_delay_ns'] = g['breakdown']['data_arrival_ns'] - cd['data_arrival']
                    if g['breakdown']['data_arrival_ns']:
                        g['wire_fraction'] = g['wire_delay_ns'] / g['breakdown']['data_arrival_ns']
        worst_file = os.path.join(rec, view, 'main', 'worst_%s_full.rpt' % kind)
        main[kind]['worst_report_matches'] = None
        if os.path.exists(worst_file):
            wd = parse_full_report(open(worst_file).read())
            main[kind]['worst_report_slack_ns'] = wd['slack']
            main[kind]['worst_report_startpoint'] = wd['startpoint']
            main[kind]['worst_report_endpoint'] = wd['endpoint']
            main[kind]['worst_report_matches'] = (
                wd['slack'] is not None and main[kind]['worst_slack_ns'] is not None
                and abs(wd['slack'] - main[kind]['worst_slack_ns']) < 1e-3)
        with open(os.path.join(rec, view, 'main', 'paths_%s.json' % kind), 'w') as fh:
            json.dump(main[kind]['paths'], fh, sort_keys=True, separators=(',', ':'))
    # Only prune when the group reports were actually found; a parse that
    # cannot read them must not delete the evidence it failed to cite.
    if main['setup']['groups'] or main['hold']['groups']:
        for stale in glob.glob(os.path.join(rec, view, 'cellonly', 'ep_*.rpt')):
            if os.path.basename(stale) not in cited:
                os.remove(stale)
    main['sram_reports'] = {}
    for i in range(3):
        for name in ('clk_to_q_setup', 'clk_to_q_hold', 'into_D_setup', 'into_D_hold', 'into_A_setup'):
            p = os.path.join(rec, view, 'main', 'sram_m%d_%s.rpt' % (i, name))
            if os.path.exists(p):
                d = parse_full_report(open(p).read())
                rows = [{'pin': r['pin'], 'cell': r['cell'], 'delay_ns': r['delay_ns'], 'slew_ns': r['slew_ns'],
                         'fanout': r['fanout'], 'cap_pf': r['cap_pf']} for r in d['rows'] if 'u_macro' in r['pin']]
                main['sram_reports']['m%d_%s' % (i, name)] = {
                    'slack_ns': d['slack'], 'data_arrival_ns': d['data_arrival'],
                    'check_time_ns': d['check_time'], 'startpoint': d['startpoint'], 'endpoint': d['endpoint'],
                    'sram_pins_on_path': rows}
    return v


def archived_baselines():
    base = {}
    for view in SRAM_PAIR:
        p = '%s/jpeg_codec_top_route_corner_%s_metrics.json' % (KLT_DIR, view)
        if os.path.exists(p):
            d = json.load(open(p))
            base[view] = {'setup_ws': d.get('timing__setup__ws'), 'hold_ws': d.get('timing__hold__ws'),
                          'setup_tns': d.get('timing__setup__tns')}
    p = KLT_DIR + '/jpeg_codec_top_route_metrics.json'
    if os.path.exists(p):
        d = json.load(open(p))
        base['route_stage'] = {'setup_ws': d.get('timing__setup__ws'), 'hold_ws': d.get('timing__hold__ws'),
                               'setup_tns': d.get('timing__setup__tns'),
                               'gr_wirelength': d.get('global_route__wirelength'),
                               'gr_vias': d.get('global_route__vias')}
    return base


def main():
    rec = sys.argv[1]
    views = sys.argv[2:]
    data = {'views': {}, 'baselines': archived_baselines()}
    for view in views:
        data['views'][view] = analyse_view(rec, view)
    with open(os.path.join(rec, 'summary.json'), 'w') as fh:
        json.dump(data, fh, indent=1, sort_keys=True, default=str)

    out = []
    w = out.append
    w('# Preliminary wire-aware STA of the archived route: summary\n')
    w('Generated by `flow/sta-postroute-estimate.sh` (OpenROAD `-metrics`, `report_check_types')
    w('-format end`, `report_checks -format summary/full`). Physical database rebuilt from the')
    w('archived routed DEF of `%s` with every `+ ROUTED` clause removed;' % RECORD_ROOT)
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
    w('Archived route-stage global route (OpenROAD 26Q4-1310-g98c6045c72, on the CTS database before')
    w('antenna repair): wirelength %s um. Its via metric (%s) is not the same quantity as this' % (rs.get('gr_wirelength'), rs.get('gr_vias')))
    w('build\'s `Final number of vias`.\n')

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
    w('Group = path type :: launch module -> capture module, from the startpoint and endpoint of')
    w('each failing path. Required recovery is the largest shortfall over the views run (the')
    w('signoff view binds); `views failing` counts views with at least one failing endpoint in')
    w('the group. Cells are `failing endpoints / worst slack (ns)`; `0 (met)` is a measured zero.\n')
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
    w('and captured by it (`captured`), per view; paths launched by a module and captured in an')
    w('SRAM count under `launched` only. `0 (met)` is a measured zero: no failing path was')
    w('found for that role at that view.\n')
    w('| module | role | ' + ' | '.join(views) + ' |')
    w('|---|---|' + '---|' * len(views))
    for mod in DECISION_0007_MODULES:
        for role in ('launched', 'captured'):
            cells = []
            for view in views:
                sel = [p['slack_ns'] for p in data['views'][view]['main']['setup']['paths'] if p['launch' if role == 'launched' else 'capture'] == mod]
                cells.append('%d / %s' % (len(sel), f(min(sel))) if sel else '0 (met)')
            w('| `%s` | %s | %s |' % (mod, role, ' | '.join(cells)))
    w('')

    w('## Worst path of every failing group, per view (main session)\n')
    w('`clk l/c (skew)`: launch and capture clock network delay (ns, propagated) and their')
    w('difference; `arr`: data arrival (ns); `cell`: cell stages after the launch flop; `maxfan`:')
    w('largest fanout on the path; `hf`: delay sum (ns) of nets with fanout >= %d; `wire`: arrival' % HIGH_FANOUT)
    w('minus the cell-only arrival of the same endpoint (ns; `n/a` when not re-reported). Reports:')
    w('`<view>/main/groups/`.\n')
    for view in views:
        v = data['views'][view]['main']
        w('### `%s`\n' % view)
        groups = sorted(v['setup']['groups'].items(), key=lambda kv: kv[1]['worst_slack_ns'])
        if not groups:
            w('No failing setup group at this view.\n')
        else:
            w('| group | endpoints | worst slack (ns) | startpoint -> endpoint | clk l/c (skew) | arr | cell | maxfan | hf | wire | report |')
            w('|---|---:|---:|---|---|---:|---:|---:|---:|---:|---|')
            for gname, g in groups:
                b = g.get('breakdown', {})
                w('| `%s` | %d | %s | `%s` -> `%s` | %s / %s (%s) | %s | %s | %s | %s | %s | %s |' % (
                    gname, g['endpoints'], f(g['worst_slack_ns']), g['worst']['startpoint'], g['worst']['endpoint'],
                    f(b.get('launch_clk_delay_ns')), f(b.get('capture_clk_delay_ns')), f(b.get('clock_skew_ns')),
                    f(b.get('data_arrival_ns')), b.get('cell_stages'), b.get('max_fanout'),
                    f(b.get('high_fanout_delay_sum_ns')), f(g.get('wire_delay_ns')), g.get('report_file', 'n/a')))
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
    w('Rows are the four largest-delay nets of the binding view\'s worst path (wire-aware), then')
    w('every net on it with fanout >= %d. `wire share` is the cell-only comparison.\n' % HIGH_FANOUT)
    for n, (gname, r) in enumerate(ordered[:3], 1):
        view = r['worst_view']
        g = data['views'][view]['main']['setup']['groups'][gname]
        b = g.get('breakdown', {})
        w('### %d. `%s` at `%s`: %s ns, `%s` -> `%s`\n' % (
            n, gname, view, f(g['worst_slack_ns']), g['worst']['startpoint'], g['worst']['endpoint']))
        w('Arrival %s ns (cell-only %s: wire %s ns, share %s); clock network launch %s / capture %s ns; %d cell stages;\n' % (
            f(b.get('data_arrival_ns')), f(g.get('cellonly_data_arrival_ns')), f(g.get('wire_delay_ns')),
            ('%.1f%%' % (100 * g['wire_fraction'])) if g.get('wire_fraction') is not None else 'n/a',
            f(b.get('launch_clk_delay_ns')), f(b.get('capture_clk_delay_ns')), b.get('cell_stages', 0)))
        w('sum of cell-plus-wire delays %s ns, of which high-fanout nets %s ns.\n' % (
            f(b.get('sum_cell_delay_ns')), f(b.get('high_fanout_delay_sum_ns'))))
        w('| pin | cell | fanout | cap (pF) | slew (ns) | delay (ns) |')
        w('|---|---|---:|---:|---:|---:|')
        for row in b.get('largest_delay_rows', []):
            w('| `%s` | `%s` | %s | %s | %s | %s |' % (row['pin'], row['cell'], row['fanout'], f(row['cap_pf']), f(row['slew_ns']), f(row['delay_ns'])))
        w('')
        w('Nets with fanout >= %d on this path:\n' % HIGH_FANOUT)
        if b.get('high_fanout_nets'):
            w('| pin | cell | fanout | cap (pF) | slew (ns) | delay (ns) |')
            w('|---|---|---:|---:|---:|---:|')
            for row in b['high_fanout_nets']:
                w('| `%s` | `%s` | %s | %s | %s | %s |' % (row['pin'], row['cell'], row['fanout'], f(row['cap_pf']), f(row['slew_ns']), f(row['delay_ns'])))
        else:
            w('None.')
        w('')

    w('## Nominal replay against the saved sweep\n')
    w('The saved 15-corner sweep read the nominal SRAM Liberty at every view, so its')
    w('`tt_025C_3v30` row is the only one with the prescribed pairing; the route-stage STA')
    w('(`jpeg_codec_top_route_metrics.json`, same session as the route, `set_wire_rc` absent) is')
    w('the second nominal baseline. Deltas are replay minus saved, in ns; the other views are')
    w('shown for scale only, since their saved rows used the nominal SRAM view.\n')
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
    w('`cellonly` sets every layer\'s RC to 0 before the estimate (pin capacitance only); `io`')
    w('is the main session plus 2 ns input and output delays on the non-clock ports.\n')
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

    sys.stdout.write('\n'.join(out) + '\n')


if __name__ == '__main__':
    main()
