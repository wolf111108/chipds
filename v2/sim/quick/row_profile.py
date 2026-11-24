"""Exercise resident planes, weighted accumulation and vector row drain using direct local SRAM writes."""
import argparse
import json
from pathlib import Path


def summarize(path, lengths, counts, p, c, lanes, skip, stalled=False):
    """Validate raw event records. counts[t][g] is the independent sparse issue oracle."""
    records = [line.split() for line in Path(path).read_text().splitlines() if line.strip()]
    def fields(tag):
        return [list(map(int, words[1:])) for words in records if words[0] == tag]

    loads, computes, drains = fields("LOAD"), fields("COMPUTE"), fields("DRAIN")
    inputs = fields("DRAIN_INPUT")
    if (len(loads) != len(lengths) or len(computes) != 4*len(lengths) or len(drains) != 1
            or len(inputs) != 1 or records.count(["GEMM_PASS"]) != 1):
        raise ValueError(f"Incomplete RTL completion records in {path}")
    tiles = []
    prev_done = 0
    for t, (tile_id, first, last) in enumerate(loads):
        k = lengths[t]
        if tile_id != t or last-first+1 != k or (t and first <= loads[t-1][2]):
            raise ValueError(f"Invalid resident load record for tile {t}: {loads[t]}")
        commands = []
        for g in range(4):
            t_id, plane, start, done, issued = computes[4*t+g]
            expected = counts[t][g] if skip else k
            if (t_id != t or g != plane or issued != expected or start <= last
                    or start < prev_done or done <= start):
                raise ValueError(f"Invalid tile {t} plane {g} record {computes[4*t+g]}, expected {expected} issues")
            commands.append(dict(plane=plane, compute_start=start, compute_done=done,
                                 compute_cycles=done-start, issued_groups=issued))
            prev_done = done
        tiles.append(dict(k=k, load_start=first, load_end=last, load_cycles=k, compute=commands))
    start, done, last_out, beats, stalls = drains[0]
    first_in, last_in, shifts, scale_loads, input_stalls = inputs[0]
    groups = (c+lanes-1)//lanes
    if (shifts != p*groups or scale_loads != groups or not start < first_in <= last_in < last_out
            or last_in-first_in+1 != shifts+input_stalls or (not stalled and input_stalls)):
        raise ValueError(f"Invalid PE/dequant stream {inputs[0]} in {path}")
    if (start < prev_done or done <= start or done != last_out+1 or beats != p*groups
            or (stalled and stalls < 6*groups) or (not stalled and stalls != 0)):
        raise ValueError(f"Invalid drain record {drains[0]} in {path}")
    return dict(tiles=tiles, drain_start=start, drain_done=done, last_out=last_out, drain_cycles=done-start,
                output_beats=beats, output_stall_cycles=stalls, end_to_end_cycles=done-loads[0][1]+1,
                pe_group_shifts=shifts, scale_loads=scale_loads, pe_stall_cycles=input_stalls)


def main():
    # Access the adjacent quick runner only when invoked as a program, so
    # Phase P can import summarize() from a completely different directory.
    from profile import ROOT, compile_bench, generate, run, write_expected

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "build/v2-row-quick")
    parser.add_argument("--sim", choices=("iverilog", "verilator", "vcs"), default="iverilog")
    parser.add_argument("--unisim-src", type=Path, help="Vivado data/verilog/src for Icarus or VCS")
    parser.add_argument("--p", type=int, default=4)
    parser.add_argument("--c", type=int, default=9)
    parser.add_argument("--lanes", type=int, default=4)
    parser.add_argument("--k", type=int, default=17)
    parser.add_argument("--tiles", type=int, default=3)
    parser.add_argument("--last-k", type=int)
    parser.add_argument("--seed", type=int, default=20261124)
    parser.add_argument("--pattern", choices=("mixed", "half", "zero"), default="mixed")
    args = parser.parse_args()
    if args.p % 2 or min(args.p, args.c, args.k, args.tiles) < 1 or args.lanes < 2:
        parser.error("Require even P >= 2, positive C/K/tiles and at least two vector lanes")
    if args.last_k is not None and not 1 <= args.last_k <= args.k:
        parser.error("Require 1 <= last-k <= k")
    if args.unisim_src:
        args.unisim_src = args.unisim_src.resolve()
        if args.sim == "verilator" or not all((args.unisim_src / f).is_file()
                                              for f in ("glbl.v", "unisims/DSP48E1.v")):
            parser.error("--unisim-src requires Icarus/VCS and Vivado glbl.v plus unisims/DSP48E1.v")
    args.check_all_planes = True
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    metrics = out / "metrics.json"
    metrics.unlink(missing_ok=True)
    lengths, plane_counts, sums, exp, direct = generate(args, out)
    counts = [[plane_counts[g][t] for g in range(4)] for t in range(args.tiles)]
    params = dict(TB_P=args.p, TB_C=args.c, TB_K=args.k, TB_TILES=args.tiles, TB_LANES=args.lanes)
    exe = compile_bench(args, out, "tb_v2_row_gemm", params)
    result = {}
    write_expected(out, direct, exp)
    for mode in ("dense", "skip", "skip_stalled", "skip_remapped"):
        skip = mode != "dense"
        stalled = mode == "skip_stalled"
        command = [*exe, f"+last_k={lengths[-1]}", f"+skip={int(skip)}", f"+stall={int(stalled)}", "+check_pe_state"]
        if stalled:
            command.extend(["+reset_probe", "+scale_probe"])
        if mode == "skip_remapped":
            # Deliberately decouple the selected digit and weight code so that
            # accidentally wiring the PE shift to the digit pin is observable.
            command.append("+remap_weights")
            remapped = [sum(sums[g][i] << (2*(3-g)) for g in range(4)) for i in range(len(direct))]
            write_expected(out, remapped, exp)
        log = out / f"{mode}.log"
        run(command, out, log)
        result[mode] = summarize(log, lengths, counts, args.p, args.c, args.lanes, skip, stalled)
    write_expected(out, direct, exp)
    metrics.write_text(json.dumps(dict(p=args.p, c=args.c, lanes=args.lanes, tile_k=lengths,
                                       pattern=args.pattern, seed=args.seed, simulator=args.sim,
                                       dsp_model="UNISIM" if args.unisim_src else "behavioral",
                                       modes=result), indent=2) + "\n")
    for mode, data in result.items():
        print(f"{mode:14} drain_cycles={data['drain_cycles']} beats={data['output_beats']} "
              f"end_to_end_cycles={data['end_to_end_cycles']}")
    print(f"PASS {metrics}")


if __name__ == "__main__":
    main()
