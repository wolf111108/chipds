"""Continuous row32 replay with cycle accounting from actual RTL transfers."""
from bisect import bisect_right
from pathlib import Path
from types import SimpleNamespace

from operands import pack_words
from rtl_replay import load_driver, read_channel_output


def _intersections(loads, windows):
    """For each load, count occupied write edges inside disjoint, ordered [start, end) windows."""
    ends = [end for _, end in windows]
    for first, stop in loads:
        i = bisect_right(ends, first)
        count = 0
        while i < len(windows) and windows[i][0] < stop:
            start, end = windows[i]
            count += min(end, stop) - max(start, first)
            i += 1
        yield count


def _read_timing(path, count, k, p, c, lanes):
    """Read measured global-clock events and assign overlaps to the tile being loaded."""
    groups = (c + lanes - 1) // lanes
    records = []
    compute_windows, drain_windows, loads = [], [], []
    bank_released = [0, 0]
    previous_done = previous_write = 0
    with path.open(encoding="ascii") as stream:
        for tile, line in enumerate(stream):
            fields = line.split()
            if len(fields) != 24 or fields[0] != "TILE":
                raise ValueError(f"{path}: malformed event record for tile {tile}")
            values = list(map(int, fields[1:]))
            tile_id, bank, first, last = values[:4]
            if (tile_id != tile or bank != tile % 2 or first < bank_released[bank]
                    or first <= previous_write or last - first + 1 != k):
                raise ValueError(f"{path}: tile {tile} load/bank ownership mismatch")
            planes = []
            earliest = max(previous_done, last + 1)
            for g in range(4):
                start, done, issued = values[4+3*g:7+3*g]
                if start < earliest or done <= start or not 0 <= issued <= k:
                    raise ValueError(f"{path}: tile {tile} plane {g} invalid compute interval/issues")
                planes.append(dict(plane=g, compute_start=start, compute_done=done,
                                   compute_cycles=done-start, issued_groups=issued))
                compute_windows.append((start, done))
                earliest = done
            drain_start, last_out, drain_done, beats, shifts, scale_loads, pe_stalls = values[16:]
            if (drain_start < earliest or last_out <= drain_start or drain_done != last_out + 1
                    or beats != p*groups or shifts != beats or scale_loads != groups or pe_stalls != 0):
                raise ValueError(f"{path}: tile {tile} invalid drain interval/handshake counts")

            # Completion deltas add up exactly to last drain_done - first write + 1.
            contribution = drain_done - previous_done if tile else drain_done - first + 1
            records.append(dict(tile_id=tile, bank=bank, load_start=first, load_end=last,
                                compute_start=planes[0]["compute_start"], compute_done=earliest,
                                drain_start=drain_start, last_out=last_out, drain_done=drain_done,
                                local_load_cycles=k, compute_cycles=sum(v["compute_cycles"] for v in planes),
                                issued_groups=sum(v["issued_groups"] for v in planes), planes=planes,
                                drain_cycles=drain_done-drain_start, output_beats=beats,
                                pe_group_shifts=shifts, scale_loads=scale_loads, pe_stall_cycles=pe_stalls,
                                end_to_end_cycles=contribution))
            loads.append((first, last+1))
            drain_windows.append((drain_start, drain_done))
            previous_done, previous_write = drain_done, last
            bank_released[bank] = earliest

    if len(records) != count:
        raise ValueError(f"{path}: expected {count} tiles, got {len(records)}")
    for record, compute, drain in zip(records, _intersections(loads, compute_windows),
                                      _intersections(loads, drain_windows)):
        record.update(load_compute_overlap_cycles=compute, load_drain_overlap_cycles=drain,
                      load_unoverlapped_cycles=k-compute-drain)
    return records


class StreamReplay:
    top = "tb_v2_row_stream"

    def __init__(self, repo, work, sim, p, c, k_max, lanes, k):
        self.work = Path(work).resolve()
        self.work.mkdir(parents=True, exist_ok=True)
        self.p, self.c, self.lanes, self.k = p, c, lanes, k
        self.count = 0
        if p < 2 or p % 2 or c < 1 or lanes < 2 or not 1 <= k <= k_max:
            raise ValueError("Expected positive C, even P >= 2, at least two lanes, 1 <= K <= K_MAX")
        quick = Path(repo).resolve() / "v2/sim/quick"
        self.bench = load_driver(quick / "profile.py")
        args = SimpleNamespace(sim=sim, unisim_src=None)
        params = dict(TB_P=p, TB_C=c, TB_K=k_max, TB_LANES=lanes)
        self.exe = self.bench.compile_bench(args, self.work, self.top, params)

    def stage_tiles(self, operands):
        """Append compact runtime-K A/W rows once. Both modes use these exact files."""
        with (self.work / "act.mem").open("w", encoding="ascii") as act_file, \
                (self.work / "weight.mem").open("w", encoding="ascii") as weight_file:
            self.count = 0
            for a, w in operands:
                if a.shape != (self.p, self.k) or w.shape != (self.c, self.k):
                    raise ValueError(f"Tile {self.count}: invalid A/W shapes: {a.shape}, {w.shape}")
                for stream, rows, bits in ((act_file, a.T, 8), (weight_file, w.T, 4)):
                    width = (bits * rows.shape[1] + 3) // 4
                    stream.writelines(f"{word:0{width}x}\n" for word in pack_words(rows, bits))
                self.count += 1
        if not self.count:
            raise ValueError("The stream requires at least one output tile")

    def run_mode(self, mode):
        if mode not in ("dense", "skip") or self.count < 1:
            raise ValueError("Stage a nonempty stream, then select dense or skip")
        directory = self.work / mode
        directory.mkdir()
        for name in ("act.mem", "weight.mem"):
            (directory / name).symlink_to(Path("..") / name)
        log = directory / "run.log"
        self.bench.run([*self.exe, f"+tiles={self.count}", f"+last_k={self.k}",
                        f"+skip={int(mode == 'skip')}"], directory, log)
        with log.open(errors="replace") as stream:
            if sum(line.strip() == "GEMM_PASS" for line in stream) != 1:
                raise ValueError(f"{log}: missing unique stream completion")

    def records(self, mode, references):
        """Pair measured results with independent (ACC32 array, 4 sparse issue counts) references."""
        directory = self.work / mode
        records = _read_timing(directory / "tile_metrics.txt", self.count, self.k,
                               self.p, self.c, self.lanes)
        references = iter(references)
        with (directory / "rtl_outputs.mem").open(encoding="ascii") as stream:
            for i, record in enumerate(records):
                reference = next(references, None)
                if reference is None:
                    raise ValueError(f"Missing reference for tile {i}")
                expected, kept = reference
                if expected.shape != (self.p, self.c) or len(kept) != 4:
                    raise ValueError(f"Invalid reference geometry for tile {i}")
                for g, command in enumerate(record["planes"]):
                    want = self.k if mode == "dense" else kept[g]
                    if command["issued_groups"] != want:
                        raise ValueError(f"{mode} tile {i} plane {g}: expected {want} PE issues, "
                                         f"got {command['issued_groups']}")
                record["mode"] = mode
                read_channel_output(stream, expected, self.lanes, tile_id=i)
                if i + 1 == self.count and (stream.read(1) or next(references, None) is not None):
                    raise ValueError(f"{directory}: extra RTL output or reference after final tile")
                yield record
