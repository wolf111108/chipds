# Legacy row32 direct GEMM core input bandwidth sweep

For the soft16 plane-per-drain design use [the soft16 measurement suite](../soft16/README.md).

Use the full streaming Phase P replay directory that produced the 1.8992× result. Keep its summary.json, sim/{act,weight}.mem and sim/{dense,skip}/rtl_outputs.mem. When regeneration is needed, use the original trace, steps, BG target and seed. For the default full BG50 seed-42 experiment:

```bash
bash v2/scripts/run_phasep.sh full --sim vcs --target-bg-sparsity 0.50 --seed 42 --out build/bg50
```

For all four plots, source your VCS and Vivado settings, install matplotlib, and run from the repository root. Use a fresh results directory. Reuse a routed core-only checkpoint with the same RTL, dimensions and 5 ns constraint if available.

```bash
bash v2/scripts/run_route.sh --row32 --acc-column-placement build/bw-core 8 256 768 5.0
python3 v2/sim/bandwidth/sweep.py build/bg50 build/bw-sweep --core-dcp build/bw-core/v2_gemm_core_routed.dcp
```

Omit --core-dcp for the latency, PE utilization and throughput plots. Each point runs one continuous replay per mode, comparing all output beats and total issues to the original verified stream. The testbench streams act.mem and weight.mem directly to the two local memory write ports. It alternates ping-pong banks, releases a bank after its fourth compute completion, and holds output ready high. This supports the complete 560-tile workload without an external storage capacity requirement.

The external input budget covers both operands together. For each K row the core accepts 8 bytes of A8 and 128 bytes of W4 on the same edge. At 200 MHz the testbench accrues 5 bytes/cycle per decimal GB/s while a bank is available, carries fractional service between consecutive rows, and issues at most one 136-byte row per cycle. Idle bank waits earn no credit. The physical input ceiling is 27.2 GB/s. The 32, 64 and 128 GB/s cases exercise unrestricted delivery and must match the original replay's elapsed cycles for each mode exactly. Golden results and issue counts are checked at every rate.

sweep.csv contains latency from the first input service cycle (including waiting for the first row) through the final drain completion inclusive, issued groups, speedup relative to dense at the same bandwidth and PE issue utilization (issues divided by elapsed cycles). One issue supplies one K position of one digit plane to the full array. Zero-valued and padded lanes within an issued vector count as occupied. The effective_macs column counts K MACs per valid output in the replay, excluding tile padding and counting the four digit planes together. throughput_gmac_s is effective_macs divided by elapsed nanoseconds (GMAC/s), over the same full interval as latency_ms. throughput_gmac_s.svg compares dense and skip with a common numerator. The SVG charts plot dense and skip against the bandwidth cap.

Power uses the same timing window and vectors in XSim with the functional routed core netlist at 200 MHz. The atomic result is core dynamic watts from Vivado report_power, excluding shared BRAM and device static power. This functional activity estimate omits delay-induced glitches. Review each SAIF matching report, Vivado SAIF annotation summary, checkpoint timing and routing before using the plots in a paper. XSim must pass the same output scoreboard and reproduce the RTL timing and issue count. Full netlist runs and SAIFs can require substantial time and disk space.
