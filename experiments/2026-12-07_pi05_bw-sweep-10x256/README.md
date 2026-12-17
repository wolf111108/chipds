# 10×256 External Bandwidth Sweep (`2–32 GB/s`)

Sweeps off-chip input bandwidth across **`2, 4, 8, 12, 16, 24, 32 GB/s`** on the **`10×256`** RTL comparing **D1 (`dense_l64`)**, **D2 (`skip_l64`)**, and **D3 (`skip_l64_snapshot_reuse`)** for:
1. Captured **$\pi_{0.5}$ Action Expert Block 9 (`KV-INT4`, 6 GEMM groups, `1.074 GMAC`)**;
2. High-sparsity **`bg90`** gate projection (`[50,720]×[720,2048]`, `90%` shared BG skip).

## Run with `nohup` (`tcsh` / `csh`)

```csh
cd /home/lfwang/lrn/chipds_new
setsid nohup bash experiments/2026-12-07_pi05_bw-sweep-10x256/run.sh >& /tmp/bw_sweep_10x256.log < /dev/null &
```

## Outputs

- `evidence/pi05_block9_bw_pivot.csv` — 7-rate pivot table (`D1 / D2 / D3` GOPS, ms, `D3/D2` speedup, `% of 32-GB/s peak`).
- `evidence/pi05_block9_bw_sweep.csv` — Full 21-row table with `input_mb` and `load_only_cycles`.
- `evidence/bg90_bw_pivot.csv` — 7-rate `bg90` high-sparsity bandwidth sensitivity table.
