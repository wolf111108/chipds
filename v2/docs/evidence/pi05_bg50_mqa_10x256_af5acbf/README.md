# π₀.₅ Expert · 10×256 · synthetic BG50 · 200 MHz-closed RTL (`af5acbf`)

RTL and replay source: [af5acbf](https://github.com/wolf111108/chipds/commit/af5acbf33e8118b4d486242c6cd4e7ec4c25b447). Synopsys VCS P-2019.06-SP2-9, behavioral DSP (`BG_PE_BEHAVIORAL`), 16 GB/s aggregate IA+RHS, 5 ns/cycle (matching the 200 MHz board-level registered closure in [`registered_window_10x256_af5acbf`](../registered_window_10x256_af5acbf/README.md)). GOPS are dense-equivalent (`2·M·K·N`).

```bash
bash v2/scripts/run_experts_10x256.sh build/pi05-10x256 --workload pi05 --sim vcs
```

Default seed `20261203`, prefix 968, suffix 50 (all 25 operator NPZ SHA256s match [`pi05_bg50_10x256_96caf40`](../pi05_bg50_10x256_96caf40/inputs_manifest.json) bit-for-bit). Stacking the 8 query heads along `M=400` (`reuse_tiles=40`) on decoupled W/IA halves cuts KV `weight_bytes` (`qk + pv`) by **87.50%** (`4,182,016 B → 522,752 B`). All 42 RTL scoreboard runs reported `BW_PASS` and sum to 1,079,853,056 MACs per profile. Compared with unpipelined [`95193bd`](../pi05_bg50_mqa_10x256_95193bd/README.md), the IA BRAM output register adds exactly 1 cycle per plane (`1,128 tiles × 4 = +4,512` cycles) and staged snapshot fanout adds `+30` exposed tail cycles across 14 K groups (`+0.41%` total).

| Profile | Cycles | Latency @ 200 MHz (ms) | Effective GOPS | Speedup vs dense | Speedup vs `181b135` dense | KV `weight_bytes` |
|---|---:|---:|---:|---:|---:|---:|
| dense_l64 | 2,378,378 | 11.891890 | 181.612 | 1.0000 | 1.0046 | 20,910,080 |
| skip_l64 | 1,326,666 | 6.633330 | 325.584 | 1.7927 | 1.8009 | 20,910,080 |
| skip_l64_snapshot_reuse | 1,119,834 | 5.599170 | 385.719 | 2.1239 | 2.1336 | 522,752 |

[Block totals](block.csv) · [operator counters](operators.csv) · [K-group counters](groups.csv) · [run settings](workload.json) · [input hashes and BG rates](inputs_manifest.json).
