# P1: 10×256 17-Point Controlled BG Sparsity Sweep (10%–90%, Step 5%)

Unifies the 17-point controlled `[50, 720] × [720, 2048]` gate-projection sparsity sweep onto the final **`10×256` (`P=10, C=256, L64`)** RTL across **D1** (`dense_l64`), **D2** (`skip_l64`), and **D3** (`skip_l64_snapshot_reuse`) at `16 GB/s`, `200 MHz`.

## Run with `nohup`

```bash
cd /home/lfwang/lrn/chipds_new
nohup bash experiments/2026-12-07_pi05_17pt-sparsity-sweep-10x256/run.sh \
  > /tmp/p1_17pt_10x256.log 2>&1 < /dev/null &
```

## Outputs

- `evidence/metrics.csv` — All 51 VCS RTL runs (17 sparsity points × 3 profiles) with exact cycle breakdowns.
- `evidence/pivot_gops.csv` — 17-row table (`bg_pct, D1_dense_gops, D2_skip_gops, D3_full_gops, D2_speedup, D3_speedup`) ready for Fig. 7(a).
- `evidence/summary.json` — Complete metadata and summary.
