# Author: wolf111108
# 中文：用手算的三块 K 维分块时序验证双缓冲和带宽模型。
# English: Check the bandwidth and bank schedule against a three-tile hand calculation.
import unittest

from bandwidth import schedule


def measured_tiles():
    # P2/C3 includes one padded high nibble on every W row: 4 B/row.
    return {
        "p": 2, "c": 3, "output_bytes": 24,
        "mode": {"skip": {"drain_cycles": 8, "tiles": [
            {"k": 2, "input_bytes": 8, "compute_cycles": 7},
            {"k": 3, "input_bytes": 12, "compute_cycles": 3},
            {"k": 1, "input_bytes": 4, "compute_cycles": 2},
        ]}},
    }


class BandwidthTest(unittest.TestCase):
    def test_compute_bound_waits_for_reused_bank(self):
        native = schedule(measured_tiles(), "skip", 384, True)
        intervals = [(t["fill_start"], t["fill_end"], t["compute_start"], t["compute_end"])
                     for t in native["tiles"]]
        self.assertEqual(intervals, [(0, 2, 2, 9), (2, 5, 9, 12), (9, 10, 12, 14)])
        self.assertEqual((native["drain_start"], native["drain_end"],
                          native["writeback_cycles"], native["total_cycles"]), (14, 22, 1, 23))
        self.assertEqual(native["logical_macs"], 36)
        self.assertEqual(native["input_bytes"], 24)
        ideal = schedule(measured_tiles(), "skip", 384, False)
        self.assertEqual(ideal["total_cycles"], 22)

    def test_bandwidth_bound(self):
        native = schedule(measured_tiles(), "skip", 1, True)
        self.assertEqual(native, schedule(measured_tiles(), "skip", 1, False))
        self.assertEqual([t["compute_start"] for t in native["tiles"]], [8, 20, 24])
        self.assertEqual(native["total_cycles"], 58)

    def test_full_size_tile(self):
        case = {"p": 8, "c": 256, "output_bytes": 8192,
                "mode": {"dense": {"drain_cycles": 10, "tiles": [
                    {"k": 768, "input_bytes": 104448, "compute_cycles": 2000},
                ]}}}
        ideal = schedule(case, "dense", 384, False)
        native = schedule(case, "dense", 384, True)
        self.assertEqual((ideal["tiles"][0]["fill_end"], native["tiles"][0]["fill_end"],
                          native["writeback_cycles"]), (272, 768, 22))


if __name__ == "__main__":
    unittest.main()
