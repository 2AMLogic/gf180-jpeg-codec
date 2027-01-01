#!/usr/bin/env python3
"""Regression checks for evidence validation and matched path accounting."""
import importlib.util
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location(
    'sta_postroute_estimate', Path(__file__).with_name('sta-postroute-estimate.py'))
STA = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(STA)


def path_report(source='u_cfg/_655_', clock=6.0, arrival=24.0, edge='^'):
    return f"""Startpoint: {source} (rising edge-triggered flip-flop clocked by clk)
Endpoint: u_ds/_4841_ (rising edge-triggered flip-flop clocked by clk)
Path Group: clk
Path Type: max

                              {clock:.4f}    {clock:.4f}   clock network delay (propagated)
                    0.8000    0.0000    {clock:.4f} ^ {source}/CLK (dffq)
     2    0.0300    1.0000    2.0000   {clock + 2:.4f} ^ {source}/Q (dffq)
                    1.0000    0.0100   {arrival:.4f} {edge} u_ds/_4841_/D (dffq)
                                       {arrival:.4f}   data arrival time
                                       23.5000   data required time
                                       {23.5 - arrival:.4f}   slack (VIOLATED)
"""


class EvidenceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.endpoints = self.base / 'ct_setup_end.txt'
        self.endpoints.write_text('u_ds/_4841_/D (dffq) 23.5000 24.0000 -0.5000 (VIOLATED)\n')
        (self.base / 'viol_setup_summary.txt').write_text('u_cfg/_655_/Q u_ds/_4841_/D -0.5000\n')
        for name in ('viol_setup_full.rpt', 'worst_setup_full.rpt'):
            (self.base / name).write_text(path_report())
        self.metrics = {'timing__setup__ws': -0.50002, 'timing__setup__tns': -0.50002}

    def test_reconciles_at_report_precision(self):
        result = STA.analyse_kind(self.base, 'setup', self.metrics)
        self.assertEqual(result['failing_endpoints'], 1)
        self.assertAlmostEqual(result['tns_residual_ns'], 0.00002)

    def test_missing_endpoint_report_is_an_error(self):
        self.endpoints.unlink()
        with self.assertRaisesRegex(FileNotFoundError, 'ct_setup_end'):
            STA.analyse_kind(self.base, 'setup', self.metrics)

    def test_endpoint_slack_mismatch_is_an_error(self):
        self.endpoints.write_text('u_ds/_4841_/D (dffq) 23.4000 24.0000 -0.6000 (VIOLATED)\n')
        with self.assertRaisesRegex(ValueError, 'slack lists disagree'):
            STA.analyse_kind(self.base, 'setup', self.metrics)

    def test_tns_outside_rounding_budget_is_an_error(self):
        self.metrics['timing__setup__tns'] = -0.51
        with self.assertRaisesRegex(ValueError, 'endpoint TNS'):
            STA.analyse_kind(self.base, 'setup', self.metrics)

    def test_missing_full_report_is_an_error(self):
        (self.base / 'viol_setup_full.rpt').write_text('')
        with self.assertRaisesRegex(ValueError, 'full path report differs'):
            STA.analyse_kind(self.base, 'setup', self.metrics)

    def test_duplicated_path_block_is_an_error(self):
        (self.base / 'viol_setup_full.rpt').write_text(path_report() * 2)
        with self.assertRaisesRegex(ValueError, 'full path report differs'):
            STA.analyse_kind(self.base, 'setup', self.metrics)

    def launch_report(self, body, end=1):
        keys = ['TOP_REGISTERS', 'u_m0', 'u_m1', 'u_m2']
        text = 'Launch manifest: ' + ' '.join(keys) + '\n'
        for key in keys:
            paths = body if key == 'u_m1' else 'No paths found.\n'
            count = end if key == 'u_m1' else 0
            text += f'Launch set: {key} (1 pins)\n{paths}Launch end: {key} paths={count}\n'
        (self.base / 'launch_setup.rpt').write_text(text)
        probes = {f'm{i}|setup': {'worst_slack_ns': '1.0000'} for i in range(3)}
        probes['m1|setup']['worst_slack_ns'] = '-0.5000'
        return probes

    def test_complete_launch_evidence_is_accepted(self):
        probes = self.launch_report(path_report(source='u_m1/u_macro'))
        groups = STA.independent_groups(self.base, 'setup', probes, [])
        self.assertEqual(len(groups), 1)

    def test_groups_keep_full_detail_only_for_the_first_worst_path(self):
        body = (path_report(source='u_m1/u_macro/Q[4]') + path_report(source='u_m1/u_macro/Q[5]')
                + path_report(source='u_m1/u_macro/Q[6]', arrival=23.8))
        probes = self.launch_report(body, end=3)
        groups = STA.independent_groups(self.base, 'setup', probes, [])
        group = groups['out_of_sram :: SRAM:M1 -> jc_downsample']
        member = group['paths']['u_ds/_4841_/D']
        self.assertEqual(set(member), {'startpoint', 'endpoint', 'slack_ns', 'path_type',
                                       'launch', 'capture', 'group', 'clock_pin'})
        self.assertEqual((member['startpoint'], member['slack_ns']), ('u_m1/u_macro/Q[4]/Q', -0.5))
        self.assertEqual((group['worst']['startpoint'], group['worst']['slack_ns']),
                         ('u_m1/u_macro/Q[4]/Q', -0.5))
        self.assertEqual(group['worst']['clock_pin'], 'u_m1/u_macro/Q[4]/CLK')
        self.assertIn('report', group['worst'])
        self.assertIn('details', group['worst'])

    def test_heading_without_its_paths_is_an_error(self):
        probes = self.launch_report('')
        with self.assertRaisesRegex(ValueError, 'holds 0 paths, expected 1'):
            STA.independent_groups(self.base, 'setup', probes, [])

    def test_launch_result_must_match_the_sram_probe(self):
        probes = self.launch_report('No paths found.\n', end=0)
        with self.assertRaisesRegex(ValueError, 'differs from SRAM probe'):
            STA.independent_groups(self.base, 'setup', probes, [])

    def test_missing_port_query_is_an_error(self):
        probes = self.launch_report(path_report(source='u_m1/u_macro'))
        with self.assertRaisesRegex(ValueError, 'missing launch queries'):
            STA.independent_groups(self.base, 'setup', probes, ['rst_n'])

    def test_singular_missing_delay_warning_is_counted(self):
        report = self.base / 'check_setup.txt'
        report.write_text('Warning: There is 1 input port missing set_input_delay.\n  rst_n\n')
        self.assertEqual(STA.parse_check_setup(report),
                         {'input ports missing set_input_delay': {'count': 1, 'items': ['rst_n']}})

    def test_slew_and_capacitance_rows_are_counted(self):
        report = self.base / 'ct_max_slew.txt'
        report.write_text('Pin      Limit    Slew   Slack\n'
                          'u_a/Z   0.5000  0.6000  -0.1000 (VIOLATED)\n'
                          'u_b/CLK (high)  6.0000  5.0000  -1.0000 (VIOLATED)\n')
        self.assertEqual(STA.count_viol(report), 2)
        report.write_text('u_a/Z unexpected (VIOLATED)\n')
        with self.assertRaisesRegex(ValueError, 'unrecognized violation row'):
            STA.count_viol(report)

    def test_launch_groups_keep_paths_to_the_same_capture(self):
        scoped = STA.group_paths([
            STA.path_record('u_tl/_3968_/Q', 'u_tl/_3966_/D', -9.0),
            STA.path_record('u_m1/u_macro/Q[4]', 'u_tl/_3966_/D', -2.2119),
            STA.path_record('u_m1/u_macro/Q[5]', 'u_tl/_3966_/D', -1.0),
        ])
        self.assertEqual(len(scoped), 2)
        sram = scoped['out_of_sram :: SRAM:M1 -> jc_table_load']
        self.assertEqual(sram['endpoints'], 1)
        self.assertEqual(sram['worst_slack_ns'], -2.2119)


class PathComparisonTests(unittest.TestCase):
    def test_subtracts_launch_insertion_in_both_sessions(self):
        main = STA.parse_full_report(path_report())
        cell = STA.parse_full_report(path_report(clock=4.0, arrival=20.0))
        result = STA.compare_paths(main, cell)
        self.assertEqual(result['wire_delay_ns'], 2.0)
        self.assertEqual(result['cellonly_slack_ns'], 3.5)
        self.assertAlmostEqual(result['wire_fraction'], 2 / 18)

    def test_unmatched_launch_or_transition_is_unavailable(self):
        main = STA.parse_full_report(path_report())
        for report in (path_report(source='u_cfg/_656_'), path_report(edge='v')):
            with self.subTest(report=report):
                self.assertEqual(STA.compare_paths(main, STA.parse_full_report(report)), {})


if __name__ == '__main__':
    unittest.main()
