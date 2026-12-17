# 2026-12-09: Post-Route Gate-Level SAIF Power & Energy at 4 GB/s and 8 GB/s ($\pi_{0.5}$ Block 9, `10×256`)

## Goal
Measure exact post-route 200-MHz gate-level VCS SAIF core dynamic power (`u_dut`) and energy on captured $\pi_{0.5}$ Action Expert Block 9 (`KV-INT4 / A8W4`, 1,073,561,600 MACs) for D1 (`dense_l64`), D2 (`skip_l64`), and D3 (`skip_l64_snapshot_reuse` on `rzg_pblock_6cr`) under **4 GB/s** (20 B/cycle) and **8 GB/s** (40 B/cycle) external input bandwidths, directly matching the archived **16 GB/s** (80 B/cycle) protocol.

## Routed DCPs Used (Identical to 16 GB/s)
- **D1 / D2**: `build/registered-serial-10x256-af5acbf/v2_resident_registered_routed.dcp` (`70,073 LUT, 425 DSP, 100,673 Eq.LUT`)
- **D3**: `outputs/2026-12-05_power_row-zero-gating-10x256/route/rzg_pblock_6cr/v2_resident_registered_routed.dcp` (`88,850 LUT, 425 DSP, 119,450 Eq.LUT`)

## Run
```bash
bash experiments/2026-12-09_pi05_bw4-bw8-saif-power-10x256/run.sh
```
