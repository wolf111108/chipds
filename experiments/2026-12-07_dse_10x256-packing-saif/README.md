# P3: 10×256 (2,560 Products/Cycle) W4 DSP Packing DSE & 200-MHz SAIF Power

Evaluates three matched **`10×256`** W4 multiplier-array candidates at **200 MHz (`5.0 ns`)** on `xc7vx690tffg1761-2`:
- `bg4_a10c256_soft`: `0` DSP (pure LUT)
- `bg4_a10c256_p2_2_2_2_2`: `640` DSP (`2×2` packing)
- `bg4_a10c256_r2c3`: `425` DSP + `10` fabric tail lanes (`2×3` packing, Ours)

Reuses `dse/bg_pe/run_dse.tcl` (OOC synth/opt/place/phys_opt/route) and `dse/bg_pe/run_activity.tcl` (4,096-cycle 50%-zero 10-token W4 RTL SAIF + `read_saif` + `report_power`).

## Run with `nohup`

```bash
cd /home/lfwang/lrn/chipds_new
nohup bash experiments/2026-12-07_dse_10x256-packing-saif/run.sh \
  > /tmp/p3_10x256_packing_dse.log 2>&1 < /dev/null &
```

## Outputs

- `evidence/comparison.csv` — Routed DSP, LUT, FF, Slice, Eq.LUT, WNS/WHS, SAIF dynamic power (W & pJ/product), and savings vs. `soft` and `2×2`.
- `evidence/summary.json` — Full run metadata and trace digest.
