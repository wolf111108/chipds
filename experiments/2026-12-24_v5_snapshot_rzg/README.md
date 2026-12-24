# V5 π0.5 Block 9 with snapshot and row zero gating

| Configuration | Cycles | ms | Effective dense GOPS | FPGA dynamic W | FPGA dynamic mJ |
|---|---:|---:|---:|---:|---:|
| D1 dense, reload | 1,848,466 | 9.24233 | 232.31 | 4.924 | 45.505 |
| D2 BG skip, reload | 1,081,980 | 5.40990 | 396.89 | 6.517 | 35.255 |
| D3 BG skip, reuse, Warm | 895,591 | 4.477955 | 479.49 | 5.392 | 24.145 |

[Block totals](board_energy.csv) · [RTL operator data](block9_j1/operators.csv) · [Power by operator](board_operators.csv) · [Energy breakdown](board_breakdown.csv) · [Figures](figures/) · [MIG sweep](mig_sparsity.csv)

All stages use packed DSPs, ACC snapshots and row zero gating. D1 and D2 share one new implementation. Both reload weights per M slab and include IA transfer. Only BG skip changes between them. D3 reuses the [December 15 archive](../2026-12-15_v5_fig7/) with IA fill windows excluded. D2 to D3 combines weight reuse and IA residency.

## Method and checks

* Host gpupro6000c, December 23–24, 2026. Source baseline 9a19f39 with experiment-specific [prepared RTL](fresh/prepared_rtl/), [compile flags](src/compile.sh) and [implementation script](fresh/build.tcl). VC709 J1, 200 MHz, Vivado 2018.3 and VCS P-2019.06-SP2-9. [Checkpoint and netlist hashes](fresh/gate.sha256) and [input hashes](inputs.sha256) retain original paths.
* [Post-route timing](summary.csv) passed with WNS +0.018 ns, WHS +0.022 ns and zero routing or DRC errors. [Utilization](fresh/routed_util.rpt) was 93,687 LUTs, 130,009 FFs, 173 BRAM tiles and 425 DSPs.
* [Block replay](block9_j1/block.log) passed 18/18. The nine independent operator times are summed. Throughput counts two operations per effective MAC, 1,073,561,600 MACs including 1,018 valid attention positions. No imposed bandwidth cap on the official MIG and DDR3 tests.
* [Power replay](gate.log) passed 18/18. Every new post-route cycle count matched RTL. All 27 power reports including reused D3 were High confidence. Functional SAIF with FAST MIG excludes SDF, FPGA static power and external DRAM power. These are estimates, not bench measurements.
* [Gate sweep](mig.log) passed 34/34 new cases. [Core sweep](core.log) passed 162/162 new operator points. The right panel of Fig. 7 uses modeled bandwidth and Q→K→V and Gate→Up prefetch. It is separate from the J1 block results.
* No failed jobs in the completed run. The paused gpupro6000b run and prior serial D1/D2 results are excluded.

## Reproduction

The original working directory was v5/build/fig7_snapshot_rzg_c.p2jLZUwC. The background commands used setsid nohup with bash run.sh in that directory and bash run_block.sh in block9_j1 after MIG compilation. The launchers are run records and depend on the original local build tree, licensed vendor models, generated testbenches, input vectors and tools. Large timing reports, DCPs, waveforms, SAIFs and compiled simulators remain outside Git.

From this directory run `bash replot.sh` with Python 3, NumPy and Matplotlib. It uses the earlier D3 archive and a temporary copy. SHA256SUMS lists the 227 original files checked with cmp (227 OK, 0 BAD). The chipds environment reproduced all four PNGs and the CSVs byte for byte. Rendering hashes may vary with library versions.
