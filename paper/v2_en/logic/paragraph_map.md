# Paragraph-level review map

Use annotated.tex to display paragraph IDs in the manuscript. Each row maps a claim to its evidence and the next logical step.

| ID | Function / claim | Evidence | Required handoff or update |
|---|---|---|---|
| A-P1 | State VLA problem, two hardware contributions, controlled/native results | E1,E3,E4,E7,E8 | Replace energy claim only after matched power; no policy claim |
| I-P1 | Deployment and replanning motivation; serial latency | SmolVLA, DiTPA; symbolic model | Need GPU/transfer/remaining expert timing |
| I-P2 | Establish gap: bit sparsity vs actual dataflow throughput | bipolar, DDP, BSMP, BETA, OBS, PUSH, HEAT | Attribute inherited methods; motivate co-design |
| I-P3 | Three contributions and scope | E1,E3,E7,E8 | III/IV/V each answer one contribution |
| II-P1 | Short M, large K/N, arithmetic intensity | E2, equation (1) | Matched quantization success before robustness claim |
| II-P2 | Exact compensated digits and shared-zero definition | E1, bipolar | Use compensated, valid-token groups in every skip count |
| II-P3 | Nonuniform plane sparsity and P trade-off | E2, conditional independence model | P=8 implemented; sweep P and native layers |
| III-A-P1 | Prove six nonoverlapping product fields | E1 | Explain magnitude and sign recovery |
| III-A-P2 | Map 340 DSPs + 8 fabric lanes | E1,E13 | Same-contract baselines for net resource and energy savings |
| III-B-P1 | Prove ACC16 bound and explain four drains | E1 | Motivate output optimization; account external reconstruction |
| IV-A-P1 | Data path and exclusive cycle model | E1,E3,E4 | Use the exact cycle model in evaluation |
| IV-B-P1 | Parallel drain and snapshot overlap | E6,E7,E3 | Report resource overhead and backpressure |
| IV-C-P1 | Weight residency reduces service cost | E5,E3 | Explain seven-token-tile reuse and startup cost |
| V-A-P1 | Physical implementation and resource cost | E7 | 200 MHz constraint, wrapped top only |
| V-A-P2 | Timing and metrics; B0–B3 | E3,E4,E8 | Distinguish common baseline and matched dense; valid MAC count |
| V-B-P1 | Matched controlled rates, high-sparsity transition | E3,E4 | 8.14x common, 7.76x own; 17-point sweep replaces three |
| V-B-P2 | Residency break-even and bandwidth evidence | E3,E4,E6,E12 | Compare exact masks/distributions; no mixing experiments |
| V-C-P1 | Representative expert block GEMM result | E8 | Separate QKV, paired PV, head scaling; full coverage pending |
| V-C-P2 | Legacy energy evidence and new failure | E9,E10 | Loading-only power cannot represent full trace |
| V-D-P1 | Related FPGA comparison with boundaries | source tables, E7,E8 | Full model and matched energy pending |
| VI-P1 | Summarize supported findings | E1,E3,E7,E8 | Close abstract, no extra claims |

## Changes from Chinese v1

- Separate arithmetic mapping and dataflow into two contribution sections. ACC16's four-drain output contract connects them causally.
- Add L64/snapshot/residency, same-workload cycle decomposition, resource costs, and low-sparsity startup penalty.
- Replace unsupported numerical system scenario and old predicted native speedup with the representative expert replay.
- Keep native and synthetic inputs separate. Report both common-base cumulative acceleration and matched-dense skip acceleration.
- Add actual literature citations and a scoped comparison table; keep energy pending for the full design.
