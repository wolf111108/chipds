# π₀.₅ Expert · 10×256 · synthetic BG50

RTL and replay source: [96caf40](https://github.com/wolf111108/chipds/commit/96caf40c8af71eb1eef3edf453876eca3eebbb6e). Verilator 5.38, behavioral DSP, 16 GB/s aggregate IA+RHS, 5 ns/cycle. These are RTL simulation cycles and dense-equivalent GOPS. The physical timing and area of 10×256 require a separate implementation run.

```bash
bash v2/scripts/run_experts_10x256.sh build/pi05-10x256 --workload pi05 --sim verilator
```

Default seed 20261203, prefix 968, suffix 50. The 8 query heads share one K/V head. The two adaRMS modulation GEMMs each use one input row. The input manifest records 25 logical GEMMs and 22 replay jobs. Each profile executes 36 K groups, for 108 completed RTL scoreboards. All 108 logs reported BW_PASS. The 22 operators sum to 1,079,853,056 MACs in each profile.

| Profile | Cycles | Latency (ms) | Effective GOPS | Speedup vs dense |
|---|---:|---:|---:|---:|
| dense_l64 | 2,389,280 | 11.946400 | 180.783 | 1.0000 |
| skip_l64 | 1,337,568 | 6.687840 | 322.930 | 1.7863 |
| skip_l64_snapshot_reuse | 1,138,968 | 5.694840 | 379.239 | 2.0978 |

[Block totals](block.csv) · [operator counters](operators.csv) · [K-group counters](groups.csv) · [run settings](workload.json) · [input hashes and BG rates](inputs_manifest.json). Regenerate the NPZ and memory vectors from the command above. SmolVLA uses the original lab capture through the same suite entry point and has its own output directory.
