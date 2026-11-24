"""Replay one Phase P tile on the direct-SRAM v2_gemm_core testbench."""
import importlib.util
from itertools import chain, repeat
from pathlib import Path
from types import SimpleNamespace

import numpy as np

from operands import issue_count, pack_words, signed_digits


def load_driver(path):
    spec = importlib.util.spec_from_file_location("chipds_quick_" + path.stem, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def read_channel_output(stream, expected, lanes, tile_id=None):
    """Reconstruct one tile from physical row32 handshakes; a continuous stream also tags the tile."""
    p, c = expected.shape
    words = np.empty((p, c, 2), dtype=np.uint32)
    prefix = () if tile_id is None else (tile_id,)
    channels_per_lane = (c + lanes - 1) // lanes
    for slot in range(channels_per_lane):
        for token in reversed(range(p)):
            # In lane order, each beat carries the same slot from successive lane blocks.
            for channel in range(slot, c, channels_per_lane):
                coord = prefix + (token, channel)
                record = stream.readline().split()
                if len(record) != len(coord)+2 or tuple(map(int, record[:-2])) != coord:
                    raise ValueError(f"Expected output {coord}, got {record} in {stream.name}")
                words[token, channel] = int(record[-2], 16), int(record[-1], 16)
    acc = words[:, :, 0].view(np.int32)
    if not np.array_equal(acc, expected):
        raise ValueError(f"Captured RTL ACC mismatch in {stream.name}, tile {tile_id}")
    if not np.array_equal(words[:, :, 1], expected.astype(np.float32).view(np.uint32)):
        raise ValueError(f"Captured RTL FP32 mismatch at exponent zero in {stream.name}, tile {tile_id}")
    return acc


class Replay:
    """Compile once per run. Reuse one vector directory for all tiles and modes."""

    def __init__(self, repo, work, sim, p, c, k_max, lanes=None):
        self.work = Path(work).resolve()
        self.work.mkdir(parents=True, exist_ok=True)
        self.args = SimpleNamespace(sim=sim, unisim_src=None, p=p, c=c)
        self.k_max = k_max
        self.lanes = lanes
        if p < 2 or p % 2 or c < 1 or k_max < 1:
            raise ValueError("Expected even P >= 2 and positive C/K_MAX")
        if sim not in ("iverilog", "verilator", "vcs"):
            raise ValueError(f"Unknown simulator: {sim}")
        # The existing quick runner owns the tool flags, file list, scoreboard
        # and counter definitions. Load it from the checkout being simulated.
        quick = Path(repo).resolve() / "v2/sim/quick"
        self.bench = load_driver(quick / "profile.py")
        self.top = "tb_v2_gemm" if lanes is None else "tb_v2_row_gemm"
        params = {"TB_P": p, "TB_C": c, "TB_K": k_max, "TB_TILES": 1}
        if lanes is not None:
            self.row_profile = load_driver(quick / "row_profile.py")
            params["TB_LANES"] = lanes
        self.exe = self.bench.compile_bench(self.args, self.work, self.top, params)

    def _write_inputs(self, a8, weight):
        p, c = self.args.p, self.args.c
        if a8.ndim != 2 or a8.shape[0] != p:
            raise ValueError(f"Expected A8 shape [{p},K]")
        k = a8.shape[1]
        if not 0 < k <= self.k_max or weight.shape != (c, k):
            raise ValueError(f"Unsupported operand shapes: {a8.shape}, {weight.shape}")
        for name, rows, bits in (("act", a8.T, 8), ("weight", weight.T, 4)):
            words = chain(pack_words(rows, bits), repeat(0, self.k_max - k))
            self.bench.write_words(self.work / f"{name}.mem", words, bits * rows.shape[1])
        return k

    def run_tile(self, a8, weight, plane_sums, keep):
        """Return eight records for the baseline's four independent plane replays."""
        k = self._write_inputs(a8, weight)
        p, c = self.args.p, self.args.c
        if np.shape(plane_sums) != (4, p, c) or np.shape(keep) != (4,):
            raise ValueError("Expected four P x C references and four issue counts")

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
        acc = self._read_acc(capture, expected)
        return {
            "mode": mode, "plane": plane, "acc": acc, "issued_groups": tile["issued_groups"],
            "compute_cycles": tile["compute_cycles"], "local_load_cycles": tile["load_cycles"],
            "drain_cycles": summary["drain_cycles"], "end_to_end_cycles": summary["end_to_end_cycles"],
            "output_beats": summary["output_beats"],
        }

    def _read_acc(self, capture, expected):
        with capture.open(encoding="ascii") as stream:
            values = np.fromiter((int(line.split()[0], 16) for line in stream), dtype=np.uint32)
        acc = values.view(np.int32).reshape(self.args.p, self.args.c)
        if not np.array_equal(acc, expected):
            raise ValueError(f"Captured RTL ACC mismatch in {capture}")
        return acc

    def run_resident_tile(self, a8, weight):
        """Replay a resident A/W tile in each mode. Its only drain returns the full dot."""
        k = self._write_inputs(a8, weight)
        expected = a8.astype(np.int32) @ weight.astype(np.int32).T
        kept = [issue_count(signed_digits(a8, g)) for g in range(4)]
        self.bench.write_expected(self.work, expected.ravel().tolist(), [0] * self.args.c)
        capture = self.work / "rtl_outputs.mem"
        records = []
        for mode in ("dense", "skip"):
            log = self.work / f"{mode}_row.log"
            capture.unlink(missing_ok=True)
            self.bench.run([*self.exe, f"+last_k={k}", f"+skip={int(mode == 'skip')}",
                            "+stall=0", "+capture_outputs"], self.work, log)
            stats = self.row_profile.summarize(log, [k], [kept], self.args.p, self.args.c,
                                               self.lanes, skip=(mode == "skip"))
            tile, = stats["tiles"]
            planes = tile["compute"]
            with capture.open(encoding="ascii") as stream:
                acc = read_channel_output(stream, expected, self.lanes)
                if stream.read().strip():
                    raise ValueError(f"Unexpected extra output in {capture}")
            records.append(dict(mode=mode, acc=acc, planes=planes,
                                issued_groups=sum(cmd["issued_groups"] for cmd in planes),
                                compute_cycles=sum(cmd["compute_cycles"] for cmd in planes),
                                local_load_cycles=tile["load_cycles"], output_beats=stats["output_beats"],
                                pe_group_shifts=stats["pe_group_shifts"], scale_loads=stats["scale_loads"],
                                pe_stall_cycles=stats["pe_stall_cycles"],
                                drain_cycles=stats["drain_cycles"], end_to_end_cycles=stats["end_to_end_cycles"]))
        return records
