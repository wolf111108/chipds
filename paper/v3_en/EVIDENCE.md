# Revision 3 Evidence Ledger

Frozen repository state: `7eb83e1` on `feat/v2-sparse-gemm-10x256` (`/home/lfwang/lrn/chipds_new`).
**Strict core-only (`u_dut`) metric policy**: every resource, power, energy, efficiency, and EDAP number in Revision 3 comes exclusively from the `u_dut` core hierarchy (`routed_hierarchy.rpt` and `report_power`), excluding top-level register-wrapper logic (`2,394 LUT / 6,572 FF`) and static chip power.

| ID | Source | Supports / boundary |
|---|---|---|
| E1 | `v2/rtl/{mm_tile_frontend,v2_pe_dsp,v2_pe_cluster,v2_pe_array,v2_pe_acc,v2_gemm_core}.sv` | Compensated 2-bit digits, shared skip, 2×3 DSP48E1 packing (425 DSPs + 10 fabric tail lanes vs 640 in 2×2), signed ACC16, `V2_ROW_ZERO_GATE` (E1–E3 pair CE + E4–E6 row CE). |
| E2 | `experiments/2026-12-03_pi05_10x256-200mhz-mqa-bg50/evidence/registered_window_10x256_af5acbf/{serial,snapshot}/routed_hierarchy.rpt` | 200-MHz VC709 `u_dut` core resources: Serial (`70,073 LUT / 93,853 FF / 425 DSP / 328 BRAM36-eq / 100,673 Eq.LUT`, `WNS +0.099 ns`); Snapshot (`88,773 LUT / 134,934 FF / 425 DSP / 328 BRAM36-eq / 119,373 Eq.LUT`, `WNS +0.166 ns`, `10/20` CRs). |
| E3 | `experiments/2026-12-05_power_row-zero-gating-10x256/evidence/full_block/{rzg_unconstrained,rzg_pblock_6cr}/audit/routed_hierarchy.rpt` & `route/cr_audit.txt` | 200-MHz VC709 `u_dut` core resources: `+ RZG` (`88,901 LUT / 143,417 FF / 425 DSP / 119,501 Eq.LUT`, `WNS +0.196 ns`, `12/20` CRs, `425/425` DSP `CEM` gated); `+ RZG + 6-CR` (`88,850 LUT / 144,395 FF / 425 DSP / 119,450 Eq.LUT`, `WNS +0.011 ns`, `6/20` CRs, `425/425` DSP `CEM` gated). |
| E4 | `experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/{edap_summary.csv,README.md}` | Captured $\pi_{0.5}$ Action Expert Block 9 (`1,073,561,600` MACs, 6 GEMM groups, 8-head MQA, 16 GB/s, 200 MHz, 97% SAIF net match, High confidence): KV8 dense (`11.327 ms`, `189.56 GOPS`, `3.569 W`, `40.422 mJ`, `53.12 GOPS/W`, Core $\text{EDAP}/N_{\rm MAC}^2 = 39.994$), KV8 skip (`6.488 ms`, `28.180 mJ`, `15.969`), KV8 snapshot+reuse (`5.185 ms`, `414.11 GOPS`, `24.545 mJ`, `13.181`), KV4 snapshot+reuse (`4.523 ms`, `474.75 GOPS`, `21.549 mJ`, `10.094`). Off-chip input traffic: `69.18 MB -> 13.11 MB` (`-81.0%`). |
| E5 | `experiments/2026-12-05_power_row-zero-gating-10x256/evidence/full_block/{block_comparison.csv,rzg_pblock_6cr/kv_int4/power/{operators_power.csv,component_power.csv,calibration.csv}}` | Final design (`KV-INT4 + rzg_pblock_6cr`) 46/46 gate-level SAIF replay (0.0% cycle change, 97% net match, High confidence, `-0.012%` differential calibration error): `4.523 ms`, `474.75 GOPS` (operator range `360.32–2187.23 GOPS`), `4.567 W` core dynamic, `20.657 mJ` core energy (`-4.14%` vs ungated KV4, `-48.90%` vs KV8 dense), `103.94 GOPS/W`, Core $\text{EDAP}/N_{\rm MAC}^2 = 9.683$ (`-4.08%` vs ungated KV4, `4.130×` better than KV8 dense). Core power breakdown: PE array `3.198 W (70.0%)`, Weight buffer `1.085 W (23.8%)`, Sparse frontend `0.089 W (2.0%)`, Drain/FIFO `0.073 W (1.6%)`, Dequantizers `0.063 W (1.4%)`, IA buffer `0.059 W (1.3%)`. |
| E6 | `experiments/2026-12-05_power_row-zero-gating-10x256/docs/results.md` | Single-operator RZG core (`u_dut`) dynamic power reductions (`rzg_unconstrained` / `rzg_pblock_6cr`): `qkv_proj_k256` `-1.50% / -4.11%` (15.40% issued row-pair zeros), `down_proj_k256` `-3.07% / -5.84%` (22.02%), `pv_kv4_k768` `-14.82% / -22.10%` (39.09%; PE array `-8.07%` to `-38.64%`). |
| E7 | `/home/lfwang/lrn/chipds/v2/docs/evidence/{gate_acc_snapshot_6a37d3b/metrics.csv,gate_snapshot_bg50_35238ba/README.md}` | Controlled 56-tile gate bottleneck-transition sweep (`8×256`, 16 GB/s) at 23.91%, 50.00%, 90.58% shared BG skip: B0 `173,481` cycles; B1/B2/B3 at 90.58% = `69,045 / 29,785 / 21,311` cycles (`8.14×` over B0). |

## Table II $\text{EDAP}/N_{\rm MAC}^2$ Exact Derivation

$$\frac{\text{EDAP}}{N_{\rm MAC}^2} = \frac{E\cdot T\cdot A_{\rm Eq.LUT}}{N_{\rm MAC}^2} = \frac{4(\text{LUT} + 72\times\text{DSP})}{\text{GOPS}\times(\text{GOPS/W})} \quad \left[\frac{\text{J}\cdot\text{s}\cdot\text{Eq.LUT}}{\text{GMAC}^2}\right]$$

- **This work (core `u_dut`, exact)**: $4\times 119{,}450 / (474.7505 \times 103.9414) = 9.6826 \approx \mathbf{9.68}$.
- **HEAT [heat] (exact)**: $4\times(128{,}300 + 72\times 768)/(1023.3\times 43.58) = 734{,}384 / 44{,}595.414 = \mathbf{16.47}$.
- **OBS [obs] (DSP-only lower bound, $\text{LUT}=0$)**: $> 4\times(72\times 2048)/(728.3\times 58.31) = \mathbf{>13.89}$.
- **PUSH [push] (DSP-only lower bound, INT8-normalized)**: $> 4\times(72\times 3072)/(2820\times 144.54) = \mathbf{>2.17^*}$.
- **DDP [ddp] (DSP-only lower bound, ResNet-50 mixed)**: $> 4\times(72\times 840)/(330.2\times 119.64) = \mathbf{>6.12}$.
