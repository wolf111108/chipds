# English revision 2 — argument and evidence map

Central thesis: VLA exposes low-precision shared-zero opportunities. Efficient DSP mapping makes digit computation practical; decoupled dataflow is needed to retain its latency benefits as sparsity grows.

```mermaid
flowchart TD
 A["I. Repeated VLA planning: reduce GEMM latency"] --> B["II. Short M, large K/N; low-bit digit opportunity"]
 B --> C["Exact compensated BG + shared zero predicate"]
 C --> D["III. Six-product DSP packing"]
 D --> E["ACC16 per plane: bounded partial sum"]
 E --> F["Four drains per tile; fixed output work"]
 C --> G["Skip reduces compute, exposes load"]
 F --> H["IV. L64 and ACC snapshot"]
 G --> I["Weight-resident traversal"]
 H --> J["Load / compute / drain overlap"]
 I --> J
 J --> K["V. Matched B0-B3 controlled sparsity"]
 J --> L["Representative expert replay"]
 K --> M["Implementation and evidence boundaries"]
 L --> M
 M --> N["VI. Kernel result; system and energy remain to verify"]
```

## Section contracts

| Section | Question | Deliverable | Handoff |
|---|---|---|---|
| I | Why accelerate expert GEMMs? | Deployment scope, literature gap, three contributions | Quantify exploitable workload |
| II | Why this arithmetic and dataflow? | Shape/intensity, compensated digit, joint skip and plane imbalance | Map exact small products |
| III | How can digit products be computed economically? | Six slots, DSP count, prefix-sum bound | Four plane drains expose overhead |
| IV | How to turn fewer issues into latency savings? | Architecture, cycle identity, L64, snapshot, resident weights | Matched causal tests |
| V | Does each change work and at what cost? | Implementation, controlled ablation, real workload, energy and comparative scope | Calibrated conclusion |
| VI | What is demonstrated? | Kernel results; unresolved system claims | Next experiments |

## Two coupled bottleneck paths

```mermaid
flowchart LR
 BG["Higher shared BG skip"] --> CC["Fewer compute cycles"]
 CC --> DD["Fixed drain exposed"]
 CC --> LL["Input bandwidth exposed"]
 ACC["Single-plane ACC16"] --> DD
 DD --> L64["L64: 71 to 39 cycles/plane"]
 L64 --> SS["Snapshot overlap"]
 LL --> WR["Weight resident: 7 token tiles"]
 SS --> DONE["Less exposed overhead"]
 WR --> DONE
```

## Evaluation logic

```mermaid
flowchart TD
 B0["B0 Packed dense + reload + L64"] --> B1["B1 enable skip"]
 B1 --> B2["B2 retain weight tile"]
 B2 --> B3["B3 add ACC snapshot"]
 B3 --> R["Fixed input, workload and input-service budget"]
 R --> X["Controlled: 23.91 / 50 / 90.58%"]
 R --> Y["Native expert block: 9 GEMMs"]
 X --> C["Cycles / dense-equivalent GOPS"]
 Y --> C
 C --> P["Resource and timing cost"]
 C --> Q["Matched energy pending"]
```

The ideal 1/(1-rho) curve is an issue-count reference only. Normalize to the same architecture's dense result for the isolated skip gain, and to B0 for cumulative architecture gain. Report both once the factorial sweep is available. The native and synthetic experiments answer different questions.

## Figure mapping

| Figure | Mechanism or result | Replacement condition |
|---|---|---|
| 1 | Deployment context, native plane-specific shared BG skip | Add matched quality data and broader trace distribution |
| 2 | Exact packing and independent ACC16 lanes | Add matched packing DSE |
| 3 | Original, implemented ChipDS datapath | Replace with verified local Visio drawing after adaptation |
| 4 | Snapshot timing and seven-tile reuse | Add actual timeline where useful; keep illustration label |
| 5 | Three archived control points and causal cycle breakdown | Replace after 17-point sweep passes; add matched energy panel |
| 6 | All nine operator GOPS and weighted block aggregate | Broader native VLM/expert coverage; matched layouts |
| I | Register-wrapped implementation | Update to latest timing-closed, matched revision |
| II | As-reported comparative metrics | Full-workload aggregate and matched energy; scope explicit |

[Paragraph-level map](paragraph_map.md) | [Evidence ledger](../EVIDENCE.md) | [Experimental completion](../EXPERIMENT_PLAN.md)
