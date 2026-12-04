# π₀.₅ Expert · 10×256 · synthetic BG50 · decoupled W/IA + 8-head MQA KV reuse

RTL and replay source: [95193bd](https://github.com/wolf111108/chipds/commit/95193bd481438d54a30cb2814a189a144a04f7fe). Synopsys VCS P-2019.06-SP2-9, behavioral DSP (`BG_PE_BEHAVIORAL`), 16 GB/s aggregate IA+RHS, 5 ns/cycle. These are RTL simulation cycles and dense-equivalent GOPS. The physical timing and area of 10×256 with the 24-bit `compute_bank` require a separate Vivado implementation run.

```bash
bash v2/scripts/run_experts_10x256.sh build/pi05-10x256 --workload pi05 --sim vcs
```

Default seed `20261203`, prefix 968, suffix 50 (all 25 operator NPZ SHA256s match [`pi05_bg50_10x256_96caf40`](../pi05_bg50_10x256_96caf40/inputs_manifest.json) bit-for-bit). The 8 query heads stack along `M=400` (`reuse_tiles=40`) to share one physical K/V load across all heads while IA ping-pongs one M-tile at a time across the decoupled IA halves. The input manifest records 25 logical GEMMs fused into 8 replay jobs (14 K groups per profile). All 42 RTL scoreboard runs reported `BW_PASS` and sum to 1,079,853,056 MACs per profile. Under `skip_l64_snapshot_reuse`, KV `weight_bytes` (`qk + pv`) drop by 87.50% from `4,182,016 B` to `522,752 B`.

| Profile | Cycles | Latency (ms) | Effective GOPS | Speedup vs dense | Speedup vs `181b135` dense | KV `weight_bytes` |
|---|---:|---:|---:|---:|---:|---:|
| dense_l64 | 2,373,866 | 11.869330 | 181.957 | 1.0000 | 1.0065 | 20,910,080 |
| skip_l64 | 1,322,154 | 6.610770 | 326.695 | 1.7955 | 1.8071 | 20,910,080 |
| skip_l64_snapshot_reuse | 1,115,292 | 5.576460 | 387.290 | 2.1285 | 2.1423 | 522,752 |

[Block totals](block.csv) · [operator counters](operators.csv) · [K-group counters](groups.csv) · [run settings](workload.json) · [input hashes and BG rates](inputs_manifest.json).
