# Revision 4 Follow-Up Experiment Plan (`EXPERIMENT_PLAN.md`)

This plan inventories the exact experimental alignments needed to close every remaining scope gap before final TCAS-II camera-ready / submission, ordered by priority and execution cost.

---

## Priority 1 — Unify the 17-Point Controlled Sparsity Sweep onto `10×256` RTL (~10 min, VCS only)

- **Current state in `v4_en` (§IV-B, Fig. 7a)**:
  - Uses the archived 17-point (`10%–90%`, step `5%`) controlled `[50, 720] × [720, 2048]` `gate_proj` RTL sweep from `/home/lfwang/lrn/chipds/build/gate-sparsity-sweep/metrics.csv`, which was measured on the earlier **`8×256` (`P=8`, 170.0-GOPS dense reload)** array rather than the final **`10×256` (`P=10`, 425-DSP)** core used in §IV-B Fig. 7b.
- **Required experiment**:
  1. Port `gate_sparsity_sweep.py` to `P=10, C=256` (5 full token tiles for `M=50` instead of 7 padded tiles; or run directly on $\pi_{0.5}$ `gate_up_proj` `[50, 1024, 8192]` / `gate_proj` `[50, 1024, 4096]`).
  2. Generate nested `10%–90%` (step `5%`, 17 points) $P=10$ shared BG zero masks sharing a single W4 matrix.
  3. Run pure VCS RTL replay across **D1** (`dense_l64`), **D2** (`skip_l64`), and **D3** (`skip_l64_snapshot_reuse`).
- **Deliverable**: `experiments/2026-12-XX_pi05_17pt-sparsity-sweep-10x256/evidence/metrics.csv` → update exact tick values in §IV-B and Visio redraw of Fig. 7(a).

---

## Priority 2 — Exact Quantization Protocol Alignment (`SmolVLA_qtrsc` ↔ `chipds_new`, ~2–4 h GPU + 15 min VCS)

- **Current state in `v4_en` (§I, Fig. 2 vs. §IV)**:
  - Software closed-loop accuracy (`SmolVLA_qtrsc` `feat/pi05-quant-eval` @ `d400856b`, 100 LIBERO Goal episodes: `FP 96.0%`, `kv8_a8w4 96.0%`, `kv4_a8w4 98.0%`, `kv4_a4w4 33.0%`) quantized the **968-token VLM prefix KV cache** to INT4 while keeping the **50-token Expert action-suffix KV** at INT8 and retaining a **1% floating-point outlier sidepath** (`fp_sidepath_ratio = 1.998%`).
  - Hardware replay (`pi05_captured.py`) symmetrically quantized **all 1018 KV columns** (`968 + 50`) to per-column INT4 without an FP sidepath, and recomputed $P=10$ BG2 skip ratios on exported NPZ tensors whose 1% outlier positions were zeroed (`~1 pp` difference vs. $P=8$ live rollout counters).
- **Required experiments**:
  1. **Software closed-loop check (`SmolVLA_qtrsc`)**: Run 100 LIBERO Goal episodes with **full-1018 KV-INT4** (both 968 prefix + 50 suffix quantized per-column to INT4) AND export `pa_values=(8, 10)` live BG2 counters directly in `EpisodeCollector`.
  2. **Outlier handling accounting**: Either (a) verify 100-episode Goal task success without the 1% FP sidepath (clipped per-channel/per-token scale), OR (b) measure the exact CPU/GPU or tiny sparse-LUT sidepath latency/energy cost of the 1.998% outlier elements so system-level claims remain airtight.

---

## Priority 3 — Matched `10×256` Core-Level Packing DSE (`425` DSP vs. `640` DSP vs. `Soft`, ~1.5 h Vivado + VCS SAIF)

- **Current state in `v4_en` (§II-B, Fig. 3b)**:
  - The 7-candidate W4 packing Pareto curve (`soft`, `2×2`, `3×2`, `2×3`, `4×2`, `6×2`, `8×2`) comes from `/home/lfwang/lrn/chipds/dse/bg_pe/out/xc7vx690tffg1761-2_5.0ns_route/compare/saif_w4_p8_gkbi4k1p/comparison.csv`, which is a matched **2,048 products/cycle (`8×256`) multiplier-array microbenchmark** (`1.203 W` at `2×3` vs. `1.790 W` at `soft` and `1.354 W` at `2×2`).
- **Optional strengthening experiment** (if reviewers ask for `10×256` core-level rather than `8×256` PE-array DSE):
  - Synthesize, route, and run 1-operator SAIF (`qkv_proj_k256`) at `10×256` (`2,560` products/cycle) for `soft (0 DSP)`, `2×2 (640 DSP)`, and `2×3 (425 DSP + 10 tail lanes)` to confirm the exact `u_dut`-level Eq.LUT and dynamic-power Pareto curve at `P=10`.

---

## Priority 4 — Literature Exact LUT Verification & Multi-Head Attention Capture

1. **Table II exact LUT counts for OBS [obs], PUSH [push], and DDP [ddp]**:
   - Currently Table II reports exact $\text{EDAP}/N_{\rm MAC}^2 = 16.47$ for HEAT (`128.3k LUT, 768 DSP`) and strict mathematical DSP-only lower bounds (`>13.89`, `>2.17*`, `>6.12` setting $\text{LUT}=0$) for OBS, PUSH, and DDP.
   - Plug in the exact LUT numbers from the original IEEE Xplore PDFs of OBS (Table I/IV), PUSH (Table I/III), and DDP (Table I) using $\text{EDAP}/N_{\rm MAC}^2 = 4(\text{LUT} + 72\times\text{DSP}) / (\text{GOPS}\times\text{GOPS/W})$ to replace the `>` bounds with exact values.
2. **All-8-query-head native export (`SmolVLA_qtrsc` Phase Q)**:
   - Current captured Block 9 replicates `head 0` across the 8 MQA query heads (`head0_replicated_mqa_shared_kv_rtl`). Exporting all 8 distinct query heads (`q_heads = 0..7`) from `phaseq` (`pi05_captured.py` already supports multi-head `entries` natively at lines 139–150!) removes the single-head replication caveat.
3. **Extended LIBERO suites (optional)**:
   - Run `kv4_a8w4` on `libero_spatial`, `libero_object`, and `libero_10` to generalize the zero-loss quantization claim beyond `libero_goal`.
