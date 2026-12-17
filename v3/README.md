# `v3/`: Full-Integer End-to-End BG-Sparse GEMM + On-Chip Softmax Core

`v3/` extends the proven `v2/` $10\times 256$ DSP-packed BG-sparse core (reusing `v2/rtl/` frontend & PE array primitives without modifying `v2/`) with the complete full-integer backend dataflow:

1. **`v3/rtl/v3_row_drain.sv`**: Lightweight 64-lane vertical bottom-row shift drain outputting raw `64 × signed [15:0]` single-plane partial sums (removes the 64 × FP32 `v2_dequant` converters, saving ~10.3k LUT / ~10.5k FF).
2. **`v3/rtl/v3_psum_accum_requant.sv`**:
   - **7.5 KiB 24-bit Output/Psum Buffer** (`40 × 1,536-bit`, inferred as 21.5 BRAM36-eq) + **64-lane ACC24 shift-accumulator** (`S_g << 2g`) for lossless `BG0–BG3` and multi-$K$-tile accumulation (covers up to $K=4096$ with 2× headroom).
   - **64-lane PoT Right-Shift Requantizer** (`>> pot_shift`, full 5-bit `sh ∈ [0..31]` support via trimmed 9-bit barrel selector, round-half-up, saturate to `[-128, 127]`, **0 DSPs**) triggered online on the final plane (`BG3` of the final $K$-tile).
3. **`v3/rtl/v3_int8_out_buf_softmax.sv`**:
   - **20 KiB Ping-Pong Double-Buffered INT8 Output Buffer** (`2 × 160 × 512-bit`, `BUF_DEPTH = 512`, inferred as 8 SDP RAMB36).
   - **Bypass mode** (`softmax_en = 0`) for linear GEMMs (`QKV / PV / O / Gate / Up / Down`).
   - **16-lane Multiplier-Free Base-2 Integer Softmax** (`softmax_en = 1`, for `QK`): online row-max during write (0 extra cycles) → 16-lane `2^(15-diff)` sum → 1-cycle 256-entry reciprocal ROM (0 dividers, 0 DSPs) → 16-lane shift-only normalization to `INT8 [0, 127]`.
4. **`v3/rtl/v3_gemm_core.sv`**: Top-level integrating the `v2` frontend + `10×256` snapshot PE array with the `v3` full-integer backend.

## Verification
```bash
python3 v3/sim/run_sim.py
```
Runs VCS end-to-end functional verification for both **Linear GEMM (4 planes × 2 K-tiles → PoT INT8 bypass)** and **QK + On-Chip Softmax (4 column tiles, `N_seq = 1018`)** against an independent bit-exact Python golden model.
