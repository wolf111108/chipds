# Comparison table placement (layout-only revision)

## Source inspection

All page numbers below refer to the supplied PDFs, not the journal's printed page numbers.

| Supplied paper | Comparison table | Physical placement |
|---|---|---|
| Dynamic DSP Packing (TCAS-II 2024) | Table I | Page 5, left column, just above Experimental Results text; Conclusion and References follow. |
| OBS (TCAS-II 2023) | Table IV | Page 5, left-column top, followed by comparison and Conclusion. |
| PUSH (TCAS-II 2024) | Table III | Page 5, left column, below Fig. 9 and before comparison and Conclusion. |
| BSMP (TCAS-II 2025) | Table IV | Page 4, full-width top, followed by experimental analysis; Conclusion on p. 5. |
| HEAT (TCAS-II 2025) | Table IV | Page 5, left-column top; experimental results below, Conclusion and References in the right column. |
| PredLM (TCAS-II 2026) | Table II | Page 5, left-column top; comparison text and Conclusion below. |
| BETA (TCAS-II 2025) | Table I | Page 5, left-column top; remaining results below, Conclusion and References in the right column. |
| Zhao bipolar (TCAS-I 2025) | Table II | Page 8, full-width top, before Conclusion on p. 9. |

## Current manuscript

The previous compiled main.pdf (65269ce) starts Conclusion and References on p. 4, and places Table II alone on p. 5. This is a late double-column float, not a content-order issue.

The six-column comparison table is retained at full width, following BSMP's placement strategy. The float declaration is moved after Table I in Section V-A so IEEEtran can place it at an earlier top-of-page slot. The Section V-D discussion and table number remain unchanged. The physical PDF audit requires both Table II's caption and final metric row to precede Conclusion and References in both the normal and annotated copies. This does not change any experimental values.

The latest repository revision also contains a newly archived 17-point sparsity sweep. Updating the results with that new experiment is a separate content revision and is not included in this layout-only change.
