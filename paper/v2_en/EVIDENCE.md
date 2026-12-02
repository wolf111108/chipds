# Revision 2 evidence ledger

Frozen repository state: 7ba86ebbdd168f4ddc2a375890693b31836bbbd4. Earlier experiments retain their individual RTL versions and scope. Paths refer to the repository root unless noted.

| ID | Source | Supports / boundary |
|---|---|---|
| E1 | [INTERFACE](../../v2/docs/INTERFACE.md), [front end](../../v2/rtl/mm_tile_frontend.sv), [cluster](../../v2/rtl/v2_pe_cluster.sv), [ACC](../../v2/rtl/v2_pe_acc.sv), [core](../../v2/rtl/v2_gemm_core.sv) | Compensated digits, shared skip, packed products, signed ACC16 and drain contract. |
| E2 | [Native gate evidence](../../v2/docs/evidence/phasep_full_817e6f6), [historical summary](../data/raw/native_summary.json) | 10 steps, 560 tiles, 27.0238% shared skip, plane ratios 1.32/2.33/10.63/93.81%, highest plane 86.78% of skipped groups. Historical row32 1.341x is not current architecture performance. |
| E3 | [Gate extremes](../../v2/docs/evidence/gate_acc_snapshot_6a37d3b/metrics.csv) | 23.9087% and 90.5804% matched gate; 56 tiles; 200-MHz conversion, 16-GB/s input service, ready output. |
| E4 | [BG50 matched suite](../../v2/docs/evidence/gate_snapshot_bg50_35238ba/README.md) | 50% matched cycles 92,841 / 93,273 / 84,799. Do not mix with Phase-P archival BG50 94,057 / 94,489 / 86,015. |
| E5 | [Weight reuse](../../v2/docs/evidence/gate_wreuse_22b173a) | Weight writes 40,320 to 5,760; W bytes 5,160,960 to 737,280; IA bytes 322,560; total 5,483,520 to 1,059,840 bytes. |
| E6 | [L64](../../v2/docs/evidence/soft16_l64_a4d9244), [L32](../../v2/docs/evidence/soft16_stream_5303e3a) | Earlier BG50 560-tile RTL run; L32/L64 71/39 cycles per plane; 1.0003x at 2 GB/s, 1.8506x at 16 GB/s. |
| E7 | [200 MHz wrapped top](../../v2/docs/evidence/registered_window_200m_a6c094b), [failed 300 MHz](../../v2/docs/evidence/gate_snapshot_300m_d0cf23d) | Register-wrapped P&R meets 5 ns; snapshot WNS +0.005 ns. Bare OOC did not close. Source revision taken from run-start HEAD; source_revision.txt was absent. |
| E8 | [Paired PV block](../../v2/docs/evidence/phaseq_pv_paired_17e4a80/expert_paired) | Expert block 6; separate Q/K/V, paired PV for all variants, sample head 0 scaled 15x; 335,136,000 logical MACs. 1,018,254 / 697,427 / 623,507 cycles. |
| E9 | [Older two-tile power](../data/raw/power_2tile.csv) | Serial-L64 BG50 dynamic SAIF estimate. 3.331/3.738 W, 122.863935/84.75915 uJ, -31.0%. |
| E10 | [PV power failure](../../v2/docs/evidence/pv_window_power_5d7b2f6) | Proxy RTL passed 5,737 cycles; gate-level early_refill scoreboard failure. 1.102 W only in first_load; no energy.json, not steady-state power. |
| E11 | [QKV fusion](../../v2/docs/evidence/phaseq_linear_fused_d24f201) | Full variant 1.0401x gain in a separate linear-only run; not combined numerically with E8. |
| E12 | [17-point script](../../v2/sim/soft16/gate_sparsity_sweep.py) | 17 rates x 4 schedules x 2 modes, fixed nested masks and shared weights, BG50 archival hash verification. Results not archived at freeze. |
| E13 | [Packing DSE](../../dse/dsp_packing/README.md), E1 | Structural 512 -> 340 DSP with 8 fabric tail lanes. Net matched resources/energy remain unverified; old overlap pack layouts differ from deployed magnitude pack. |

## Recomputed values

- Gate logical operations = 2*50*720*2048 = 147,456,000. B0 = 173,481 cycles. B3 high = 21,311 cycles, 8.14044x common baseline, 1383.85 GOPS at 200 MHz. B3 own dense = 165,439 / 21,311 = 7.76308x.
- At 90.58%: B1 = 19,392 + 8,736 + 40,916 + 1 = 69,045 cycles; B2 = 19,392 + 8,736 + 1,656 + 1 = 29,785; B3 = 19,392 + 262 + 1,656 + 1 = 21,311.
- B3 expert aggregate = 2*335,136,000*0.2/623,507 = 215.0006 GOPS. Speedup = 1,018,254/623,507 = 1.6331x. Real operator range 79.0209–292.5656 GOPS.
- Snapshot overhead = 22.98% LUT and 39.21% FF.
- E9 dynamic energy uses each mode's own duration and estimated average power, never cross-architecture throughput/power division.

## External source review

The supplied original papers establish the related-work context. Zhao bipolar (2025), DOI 10.1109/TCSI.2025.3601717, establishes inherited representation and sparse architecture; Ou DDP Table I gives 330.2 GOPS, 119.64 GOPS/W (source evaluation caveat); OBS Table IV gives 728.3, 58.31, and has VC707/VC709 label inconsistency between table and description; PUSH Table III gives 2.82 TOPS and **144.54 GOPS/W**, INT8-normalized; HEAT Table IV gives 1023.3 GOPS, 43.58 GOPS/W, 128.3k LUT and 113.8k FF. These correct the earlier figure-kit HEAT resource and PUSH efficiency transcriptions. The comparison table does not assert superiority across incompatible scopes. First-page author metadata and DOI provenance follow the supplied papers and paper/sources.md. Verify complete SmolVLA/DiTPA author and venue metadata before submission.

## Missing evidence

Matched quantization success, native p scan, strong packing baselines, full-design SAIF power, native VLM and all expert layers/heads, finite sink and external integer reconstruction, actual GPU/FPGA stage timings. These are experimental prerequisites, not measured claims.
