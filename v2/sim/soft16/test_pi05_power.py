"""Unit tests for 10x256 pi05 hierarchy parsing and exact differential energy accounting."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from phaseq_vectors import write_group
from pi05_block import bg50
from pi05_power import (COMPONENT_ORDER, parse_components, prefix_issues,
                        reconstruct_differential, slice_pair_tiles)


def _mock_report(pe=2.277, front=0.921, ia_each=0.002, w_each=0.104, drain=0.184, deq_each=0.002, total=3.382):
    lines = [
        '| Name | Power (W) |',
        f'| v2_resident_registered | {total + 0.068:.3f} |',
        f'|   u_dut | {total:.3f} |',
        f'|     g_row_drain.u_row_drain | {drain:.3f} |',
    ]
    for i in range(64):
        lines.append(f'|       g_lane[{i}].u_dequant | {deq_each:.3f} |')
    lines.append(f'|     u_mm_tile_frontend | {front:.3f} |')
    for i in range(16):
        lines.append(f'|       g_lane[{i}].g_present.u_mm_tile_ram_act | {ia_each:.3f} |')
    for i in range(8):
        lines.append(f'|       g_w_pipeline.g_weight_group[{i}].u_mm_tile_ram_weight | {w_each:.3f} |')
    lines.append(f'|     u_v2_pe_array | {pe:.3f} |')
    return '\n'.join(lines)


class Pi05PowerTest(unittest.TestCase):
    def test_parse_components_handles_1mw_table_rounding_and_sums_to_total(self):
        # 64 * 0.002 = 0.128 while drain rounded to 0.126 (-2 mW table rounding drift).
        rpt = _mock_report(pe=2.278, front=0.921, ia_each=0.002, w_each=0.104,
                           drain=0.126, deq_each=0.002, total=3.324)
        comps = parse_components(rpt, 3.324)
        self.assertAlmostEqual(comps['Core dynamic total'], 3.324, places=9)
        part_sum = sum(comps[k] for k in COMPONENT_ORDER if k != 'Core dynamic total')
        self.assertAlmostEqual(part_sum, 3.324, places=9)
        self.assertTrue(all(v >= 0 for v in comps.values()))

    def test_exact_differential_recovers_head_interior_tail_energy_with_zero_error(self):
        # Construct an exact 3-regime operator:
        # head = 1500 cyc @ 2.4 W, interior group = 1800 cyc @ 3.2 W each, tail = 1400 cyc @ 2.1 W.
        def make_obs(n_interior):
            c_head, c_int, c_tail = 1500, 1800 * n_interior, 1400
            cycles = c_head + c_int + c_tail
            e_core_ns_w = 2.4 * (c_head * 5) + 3.2 * (c_int * 5) + 2.1 * (c_tail * 5)
            w_core = e_core_ns_w / (cycles * 5)
            comps = {
                'PE array': 0.65 * w_core,
                'IA buffer': 0.03 * w_core,
                'Weight buffer': 0.20 * w_core,
                'Sparse frontend and operand control': 0.04 * w_core,
                'Dequantizers': 0.04 * w_core,
                'Output drain and FIFO': 0.02 * w_core,
                'Control, clocks and other residual': 0.02 * w_core,
                'Core dynamic total': w_core,
            }
            return dict(
                cycles=cycles,
                u_dut_dynamic_w=w_core,
                device_dynamic_w=w_core + 0.065,
                device_static_w=0.382,
                match_pct=97,
                matched_nets=325226,
                total_nets=334049,
                confidence='High',
                components_w=comps,
            )

        short_obs = make_obs(0)   # N_short: head + 0 interior + tail (2 groups)
        long_obs = make_obs(2)    # N_long:  head + 2 interior + tail (4 groups)
        true_full = make_obs(30)  # Full 32-group operator (head + 30 interior + tail)

        est = reconstruct_differential(true_full['cycles'], short_obs, long_obs)
        true_e_uj = true_full['u_dut_dynamic_w'] * (true_full['cycles'] * 5 / 1000.0)
        self.assertAlmostEqual(est['steady_interior_dynamic_w'], 3.2, places=9)
        self.assertAlmostEqual(est['u_dut_dynamic_w'], true_full['u_dut_dynamic_w'], places=9)
        self.assertAlmostEqual(est['core_dynamic_energy_uj'], true_e_uj, places=7)
        part_sum = sum(est['components_uj'][k] for k in COMPONENT_ORDER if k != 'Core dynamic total')
        self.assertAlmostEqual(part_sum, est['core_dynamic_energy_uj'], places=7)

    def test_slice_pair_tiles(self):
        self.assertEqual(slice_pair_tiles(12, 1), (4, 12))
        self.assertEqual(slice_pair_tiles(160, 5), (10, 20))
        self.assertEqual(slice_pair_tiles(320, 40), (80, 160))
        self.assertIsNone(slice_pair_tiles(80, 40))  # 2 groups total -> run full

    def test_prefix_issues_matches_make_reference(self):
        with TemporaryDirectory() as tmp:
            vec = Path(tmp)
            rng = np.random.default_rng(123)
            a = bg50(rng, 30, 32, 8)
            b = np.ascontiguousarray(bg50(rng, 256, 32, 4).T)
            rec = np.zeros((30, 256), dtype=np.int32)
            info = write_group(vec, a, b, 4, 32, rec, paired=False, p=10, c=256)
            self.assertEqual(prefix_issues(vec / 'act.mem', 32, 3, 0, 10), info['dense_issues'])
            self.assertEqual(prefix_issues(vec / 'act.mem', 32, 3, 1, 10), info['skip_issues'])
            p1 = prefix_issues(vec / 'act.mem', 32, 1, 1, 10)
            p2 = prefix_issues(vec / 'act.mem', 32, 2, 1, 10)
            self.assertTrue(0 < p1 < p2 < info['skip_issues'])


if __name__ == '__main__':
    unittest.main()
