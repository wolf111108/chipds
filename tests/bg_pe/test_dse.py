import csv
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'dse/bg_pe'))
from generate import catalog, layouts, plan
from report import load_csvs, number, reduction, normalized_work
from activity import make_tb


class BgPeDse(unittest.TestCase):
    def test_dense_layouts(self):
        l = layouts()
        self.assertEqual(l['w4_r4c2']['residual_bits'], [0]+[1]*7)
        self.assertEqual(l['w2_r2c5']['residual_total'], 0)
        self.assertTrue(l['w2_r2c5']['unsigned_b_fix'])
        self.assertEqual(l['w2_r6c2']['residual_max'], 1)
        self.assertEqual(l['w2_r6c2b']['residual_total'], 8)

    def test_every_array_covers_each_output_once(self):
        for s in catalog(all_compositions=True):
            outputs = [(t['row']+r, t['col']+c) for t in s['tiles']
                       for r in range(t['r']) for c in range(t['c'])]
            self.assertEqual(len(outputs), len(set(outputs)), s['name'])
            self.assertEqual(len(outputs), s['r']*s['c'], s['name'])
            if s['scope'] == 'array':
                self.assertEqual(len(outputs), 2048)

    def test_explicit_tail_cost(self):
        candidates = {s['name']: s for s in catalog()}
        self.assertEqual(candidates['bg4_a8c256_p2_2_2_2']['expected_dsp'], 512)
        self.assertEqual(candidates['bg4_a8c256_p3_3_2']['expected_dsp'], 384)
        self.assertEqual(candidates['bg2_a8c256_r2c5']['expected_dsp'], 204)
        self.assertEqual(candidates['bg2_a8c256_r2c5']['soft_products'], 8)

    def test_w8_capacity_and_all_legacy_kernels(self):
        cases = [s for s in catalog() if s['wb']==8 and s['r']==8 and s['c']==256]
        self.assertEqual(len(cases), 13)
        counts = {s['strategy']:s['expected_dsp'] for s in cases}
        self.assertEqual([counts[k] for k in ('soft','p2_2_2_2','p3_3_2','p4_4','p6_2','p8')],
                         [0,512,384,256,256,128])
        for s in cases:
            self.assertEqual(s['products_per_cycle'],2048)
            for t in s['tiles']:
                self.assertTrue((ROOT/'dse/dsp_packing'/(t['module']+'.sv')).is_file())

    def test_full_weight_normalization(self):
        for wb, w4, w8 in ((8,512,512),(4,512,256),(2,256,128)):
            row=dict(wb=wb, products_per_cycle=2048, dynamic_pj_per_product='2')
            normalized_work(row)
            self.assertEqual(row['a8w4_dense_mac_per_cycle'],w4)
            self.assertEqual(row['a8w8_dense_mac_per_cycle'],w8)
            self.assertEqual(float(row['a8w8_dynamic_pj_per_mac_equivalent']),4096/w8)
        row=dict(wb=8,products_per_cycle=2048,dynamic_pj_per_product='NA')
        normalized_work(row)
        self.assertEqual(row['a8w8_dynamic_pj_per_mac_equivalent'],'NA')

    def test_w8_activity_accepts_both_weight_modes(self):
        spec=next(s for s in catalog() if s['name']=='bg8_a8c256_soft')
        for mode in ('w4','w8'):
            tb=make_tb(dict(spec,boundary='products'),5,32,0,0,mode)
            self.assertIn('w_signed[j]=(j%1==0)',tb)
            self.assertNotIn('j%0',tb)
        self.assertIn("8'hf0",make_tb(dict(spec,boundary='products'),5,32,0,0,'w4'))

    def test_reduction_retains_regressions_and_missing(self):
        self.assertEqual(reduction('100', '125'), '-25.00')
        self.assertEqual(reduction('100', '75'), '25.00')
        self.assertEqual(reduction('NA', '75'), 'NA')
        self.assertEqual(reduction('0', '0'), 'NA')
        self.assertIsNone(number('<0.001'))

    def test_conflicting_environment(self):
        with tempfile.TemporaryDirectory() as tmp:
            paths=[]
            for i, period in enumerate((5, 6)):
                p=Path(tmp)/f'{i}.csv'
                p.write_text(f'case,part,period_ns\nx{i},xc7vx690tffg1761-2,{period}\n')
                paths.append(p)
            with self.assertRaises(ValueError):
                load_csvs(paths)

    def test_duplicate_conflict(self):
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)/'x.csv'
            p.write_text('case,part,period_ns,lut_cells\nx,part,5,10\nx,part,5,11\n')
            with self.assertRaises(ValueError):
                load_csvs([p])

    def test_activity_same_input_sequence_for_matched_tops(self):
        candidates={s['name']:s for s in catalog()}
        soft=candidates['bg4_a8c256_soft']
        packed=candidates['bg4_a8c256_p4_4']
        soft=dict(soft, boundary='products')
        packed=dict(packed, boundary='products')
        a=make_tb(soft,5,4096,50,50,'w4').replace(soft['name'],'TOP')
        b=make_tb(packed,5,4096,50,50,'w4').replace(packed['name'],'TOP')
        self.assertEqual(a,b)


if __name__ == '__main__':
    unittest.main()
