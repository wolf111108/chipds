# Experimental completion plan

Prioritize the missing evidence needed for the central claims.

| Priority | Experiment | Fixed conditions / output | Replaces |
|---|---|---|---|
| P0 | Fix PV gate-level mismatch | Verify first output against golden, then refill/resident/full windows on same DCP | V-C-P2; enables full-design energy |
| P0 | 17-point synthetic gate scan | Run v2/scripts/run_gate_sparsity_sweep.sh --sim vcs --out build/gate-sparsity-sweep; 10–90%, step 5, 17 x 4 schedules x dense/skip, same masks/weights | Fig.5 and V-B |
| P0 | Matched packing baseline | Fixed P/C, digit range, W4, lanes, pipeline and accumulation; optimized fabric, ordinary DSP, 2x2 and 2x3; matched routing frequency, LUT/FF/Slice/DSP and energy/product | Fig.2, III-A-P2 |
| P0 | Quantization quality | Same LIBERO tasks/episodes, FP, A8W8, VLM A8W8/expert A8W4 including attention/outlier policy; successes/trials and CI | Fig.1, II-P1 |
| P0 | Native workload | All layers or explicit stratified sample; per-layer/operator/head shapes, valid logical MACs, cycles, golden output; QKV fusion and paired PV identical across variants | Fig.6, Table II |
| P1 | Power sweep | Representative low/medium/high and native windows, matched design; load-only, compute/drain, resident/refill and cold start/end weighting; E=sum(P_i*t_i) | Fig.5 energy, Table II |
| P1 | Sparse distributions | Uniform vs native-plane-shaped at same rate (30/60/90%), repeated seeds | II-P3, IV-B, Fig.5 |
| P1 | Output bandwidth | Finite sink budget, radix-4 and cross-K merge, integer reference, stalls and energy | IV-B, V-D |
| P2 | System timing | GPU VLM + FPGA expert, transfers, outliers, nonlinear ops; observed replanning rate | I, V, conclusion |

The current sweep script includes the extra snapshot_reload configuration. Keep this independent factorial arm for attribution; show B0, B1, B2, B3 in the primary compact figure. Add 0% as a separate dense reference if explicitly measured. The earlier 90.58% point differs from the new 90% target and must not be relabeled.

## Final metrics

Effective GOPS = sum(2*logical MACs)/sum(t)/1e9; GOPS/W = sum(2*logical MACs)/sum(E)/1e9. State precision, valid operation count, input budget, output contract, frequency, scope, and revision. The range in the main comparison table is a real-workload operator range, not a synthetic peak. Report raw LUT/FF/BRAM/DSP; any Eq. LUT normalization must specify its convention and comparison scope. A useful sensitivity analysis may report core-dynamic energy independently of total FPGA/board energy; do not conflate the two.

## Figure handoff

Current paper uses six compact original vector figures. After the user's local Visio edits, replace Fig.3 only with the verified ChipDS architecture. The prior Zhao ASIC reference remains a source template, not an original result. Add the energy plot only after matched measurements pass. Preserve explicit notes when transferring source tables or curves. 
