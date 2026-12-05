import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import pi05_captured as suite
import run_gated_block as exp
from replay_lib import compile_rtl_pair


class GatedBlockTest(unittest.TestCase):
    def test_archived_accounting_and_workload(self):
        for bits in (8, 4):
            data = exp.REFERENCE / f'kv_int{bits}' / 'power'
            off, groups = exp.reference(bits)
            edap, = (r for r in exp.profile_rows(exp.REFERENCE / 'edap_summary.csv')
                     if int(r['kv_bits']) == bits)
            for key in ('core_edap_j_s_eqlut', 'core_edap_per_gmac2',
                        'on_chip_edap_j_s_eqlut', 'on_chip_edap_per_gmac2'):
                self.assertAlmostEqual(off[key], float(edap[key]))
            self.assertEqual(sum(int(g['cycles']) for g in groups), off['block_cycles'])
            self.assertAlmostEqual(sum(float(g['core_dynamic_energy_uj']) for g in groups) / 1000,
                                   off['core_dynamic_energy_mj'])
            block, = exp.profile_rows(data / 'block_power.csv')
            area = {s: (off[s + '_lut'], off[s + '_dsp']) for s in ('core', 'top')}
            row = exp.compare(bits, 'self-check', block, area, groups, False)
            self.assertEqual(row['operators'], 6)
            for k in exp.METRICS:
                self.assertEqual(row[k + '_change_pct'], 0.0)
            with self.assertRaisesRegex(ValueError, 'groups differ'):
                exp.verify_schedule(groups, groups[:-1], False)
            with self.assertRaisesRegex(ValueError, 'slice_spec'):
                exp.verify_schedule(groups, [dict(groups[0], slice_spec='other')] + groups[1:], False)

    def test_physical_area_and_gated_compile(self):
        with tempfile.TemporaryDirectory() as tmp, patch('replay_lib.command') as vcs:
            root = Path(tmp)
            exp_area = root / 'report'
            exp_area.write_text('| Instance | Module | Total LUTs | DSP48 Blocks |\n'
                                '| v2_resident_registered | (top) | 91,295 | 425 |\n'
                                '| (u_dut) | core | 2 | 0 |\n'
                                '| u_dut | v2_gemm_core | 88,900 | 425 |\n')
            self.assertEqual(exp.parse_area(exp_area), {'core': (88900, 425), 'top': (91295, 425)})
            compile_rtl_pair(root, snapshots=(True,), row_zero_gate=True)
            vcs.assert_called_once()
            argv = vcs.call_args.args[0]
            self.assertIn('+define+V2_ROW_ZERO_GATE', argv)
            self.assertIn('+define+V2_ACC_SNAPSHOT', argv)

    def test_snapshot_only_engine_without_serial_dcp(self):
        # Smoke the real scheduler, aggregator and component output with one small fixture.
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dcp = root / 'snapshot.dcp'
            dcp.touch()
            inputs = root / 'inputs'
            inputs.mkdir()
            suite.write_json(inputs / 'manifest.json', dict(
                kv_bits=4, layers=18, input_kind='fixture', source_manifest_sha256='test',
                kv_quant_scheme='test', jobs={'pv': ['pv']}, operators={
                    'pv': dict(operator='pv', rhs_bits=4, m=10, k=4, n=256)}))
            out = root / 'power'
            vectors = out / 'vectors/pv'
            vectors.mkdir(parents=True)
            suite.write_json(vectors / 'groups.json', [dict(k=4, tiles=1, reuse_tiles=1,
                             dense_issues=16, skip_issues=8, skip_mapped_slots=900)])
            metrics = {k: 0 for k in ('compute_cycles', 'drain_cycles', 'compute_drain_overlap',
                       'load_only_cycles', 'control_cycles', 'load_compute_overlap', 'load_drain_overlap',
                       'ia_writes', 'weight_writes', 'ia_bytes', 'weight_bytes')}
            metrics.update(cycles=100, issues=8, metrics_raw='fixture')
            def gate(task, *_):
                return dict(id=task['id'], u_dut_dynamic_w=2, core_dynamic_energy_uj=1,
                            device_dynamic_w=2.5, device_static_w=0.5, total_on_chip_w=3,
                            total_on_chip_energy_uj=1.5, match_pct=97, matched_nets=97,
                            total_nets=100, confidence='High',
                            components_uj=dict.fromkeys(suite.COMPONENT_ORDER, 1))
            with patch.dict(os.environ, XILINX_VIVADO=str(root)), \
                    patch.object(suite, 'compile_rtl_pair', return_value={True: 1}) as rtl, \
                    patch.object(suite, 'compile_gate_pair', return_value={True: 1}) as netlist, \
                    patch.object(suite, 'run_rtl_trace', return_value=metrics), \
                    patch.object(suite, 'run_single_gate_power', side_effect=gate):
                block, = suite.run_power_on_prepared_inputs(
                    inputs, out, None, dcp, 16, 1, 1, root, gated_snapshot_only=True)
            rtl.assert_called_once_with(root, row_zero_gate=True, snapshots=(True,))
            self.assertEqual(netlist.call_args.args[1:3], (None, dcp))
            self.assertEqual(block['profile'], exp.PROFILE)
            self.assertEqual(block['mean_core_dynamic_w'], 2)
            self.assertEqual(block['block_cycles'], 100)
