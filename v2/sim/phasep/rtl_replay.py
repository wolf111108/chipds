"""Replay one Phase P tile on the direct-SRAM v2_gemm_core testbench."""
import importlib.util
from itertools import chain, repeat
from pathlib import Path
from types import SimpleNamespace

import numpy as np

from operands import pack_words


class Replay:
    """Compile once per run. Reuse one vector directory for all tiles and modes."""

    def __init__(self, repo, work, sim, p, c, k_max):
        self.work = Path(work).resolve()
        self.work.mkdir(parents=True, exist_ok=True)
        self.args = SimpleNamespace(sim=sim, unisim_src=None, p=p, c=c)
        self.k_max = k_max
        if p < 2 or p % 2 or c < 1 or k_max < 1:
            raise ValueError("Expected even P >= 2 and positive C/K_MAX")
        if sim not in ("iverilog", "verilator", "vcs"):
            raise ValueError(f"Unknown simulator: {sim}")
        # The existing quick runner owns the tool flags, file list, scoreboard
        # and counter definitions. Load it from the checkout being simulated.
        path = Path(repo).resolve() / "v2/sim/quick/profile.py"
        spec = importlib.util.spec_from_file_location("chipds_quick_profile", path)
        self.bench = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.bench)
        self.exe = self.bench.compile_bench(
            self.args, self.work, "tb_v2_gemm",
            {"TB_P": p, "TB_C": c, "TB_K": k_max, "TB_TILES": 1},
        )

    def run_tile(self, a8, weight, plane_sums, keep):
        """Return eight dictionaries; acc is the signed P x C array read from RTL."""
        p, c = self.args.p, self.args.c
        if a8.ndim != 2 or a8.shape[0] != p:
            raise ValueError(f"Expected A8 shape [{p},K]")
        k = a8.shape[1]
        if not 0 < k <= self.k_max or weight.shape != (c, k):
            raise ValueError(f"Unsupported operand shapes: {a8.shape}, {weight.shape}")
        if np.shape(plane_sums) != (4, p, c) or np.shape(keep) != (4,):
            raise ValueError("Expected four P x C references and four issue counts")
        for name, rows, bits in (("act", a8.T, 8), ("weight", weight.T, 4)):
            words = chain(pack_words(rows, bits), repeat(0, self.k_max - k))
            self.bench.write_words(self.work / f"{name}.mem", words, bits * rows.shape[1])

        records = []
        for plane in range(4):
            # The exponent is zero: compare pure integer partial sums, including
            # zeros on padded rows. Model scales and bias belong to the caller.
            expected = np.asarray(plane_sums[plane])
            self.bench.write_expected(self.work, expected.ravel().tolist(), [0] * c)
            for mode in ("dense", "skip"):
                result = self._run_plane(plane, mode, k, int(keep[plane]), expected)
                records.append(result)
        return records

    def _run_plane(self, plane, mode, k, keep, expected):
        log = self.work / f"{mode}_plane{plane}.log"
        capture = self.work / f"rtl_outputs_plane{plane}.mem"
        capture.unlink(missing_ok=True)
        self.bench.run(
            [*self.exe, f"+last_k={k}", f"+plane={plane}", f"+skip={int(mode == 'skip')}",
             "+stall=0", "+capture_outputs"],
            self.work, log,
        )
        summary = self.bench.summarize(log, self.args, mode, [k], [keep])
        tile = summary["tiles"][0]
        with capture.open(encoding="ascii") as stream:
            values = np.fromiter((int(line.split()[0], 16) for line in stream), dtype=np.uint32)
        acc = values.view(np.int32).reshape(self.args.p, self.args.c)
        if not np.array_equal(acc, expected):
            raise ValueError(f"Captured RTL ACC mismatch for plane {plane}, mode {mode}: {capture}")
        return {
            "mode": mode, "plane": plane, "acc": acc, "issued_groups": tile["issued_groups"],
            "compute_cycles": tile["compute_cycles"], "local_load_cycles": tile["load_cycles"],
            "drain_cycles": summary["drain_cycles"], "end_to_end_cycles": summary["end_to_end_cycles"],
            "output_beats": summary["output_beats"],
        }
