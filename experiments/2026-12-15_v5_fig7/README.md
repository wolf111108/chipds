# VC709 π0.5 Block 9 and Fig. 7

| Design | Time (ms) | Effective dense GOPS | FPGA dynamic energy (mJ) |
|---|---:|---:|---:|
| V4.1 D3 including DDR write tail | 4.56249 | 470.60 | 25.454 |
| V5 D1 including IA fills | 9.663395 | 222.19 | 47.376 |
| V5 D2 including IA fills | 5.72818 | 374.84 | 34.780 |
| V5 D3 including IA fills | 4.58260 | 468.54 | 24.581 |
| V5 D3 Warm excluding IA fills | 4.477955 | 479.49 | 24.145 |

[Figures](fig7_low.gFzrFHGk/figures) · [V5 summary](fig7_low.gFzrFHGk/board_energy.csv) · [Breakdown](fig7_low.gFzrFHGk/board_breakdown.csv) · [V4.1 summary](pi05_block_fast.Td3mohHC/block_summary.json)

VC709 at 200 MHz, Vivado 2018.3, VCS, host gpupro6000b. Source snapshot b652761 includes the previously untracked design files. Run-specific scripts and hashes accompany the reports. The runs predate the Git snapshot. D1/D2 use the fresh implementation, D3 uses close.ExtraTimingOpt.vQMFUzVJ. See fresh/gate.sha256 under fig7_low.gFzrFHGk and design.sha256 in each power run for checkpoint identities.

Performance uses 1,073,561,600 MACs per block. Post-route functional SAIF with FAST MIG and DDR3 models estimates FPGA dynamic energy without SDF, device static power or external DRAM power. D1/D2 reload weights and include IA transfers. D3 reuses weights and overlaps drain. Warm removes IA fill windows from board replay. V5 does no DDR writes. V4.1 uses 11 jobs and V5 uses nine operator measurements. These are aggregated replays with different schedules. They do not isolate a single optimization or establish end-to-end model latency.

The Gate panel shows only the 17 J1 MIG points per design. Block 9 uses nine modeled input rates with cross-operator prefetch. The core and extension sweeps passed 354 and 54 cases, the MIG sweep passed 51. All 27 ablation reports have High confidence. The resumed D1/D2 gate run passed 18/18. D2 has no separate Warm power result.

## Replot from a disposable copy

Run from this directory with Python 3, NumPy and Matplotlib. The original simulation launchers use host-specific build paths and require external tools, checkpoints and inputs. The following commands only regenerate plots and tables.

```bash
sha256sum -c --quiet SHA256SUMS
tmp=$(mktemp -d)
cp -R . "$tmp/"
cd "$tmp/fig7_low.gFzrFHGk"
export OLD="$tmp/pi05_power_b.ttOhteZV" WORK="$PWD"
python3 src/plot.py core
python3 src/plot.py board
python3 src/fig7_pies.py
```

All 228 archived files matched their originals with cmp (228 OK, 0 BAD). Three routed timing reports above 1 MiB remain local. See the summary CSVs for timing. The three plotting commands reproduced the four main PNGs and CSVs byte for byte in the chipds environment. SHA256SUMS lists all archived inputs and outputs. The archive excludes DCP, SAIF, simulator binaries and generated vendor models.
