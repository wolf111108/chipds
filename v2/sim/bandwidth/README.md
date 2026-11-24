# Shared BRAM input bandwidth sweep

Use the full streaming Phase P replay directory that produced the 1.8992× result. Keep its summary.json, sim/{act,weight}.mem and sim/{dense,skip}/rtl_outputs.mem. When regeneration is needed, use the original trace, steps, BG target and seed. For the default full BG50 seed-42 experiment:

```bash
bash v2/scripts/run_phasep.sh full --sim vcs --target-bg-sparsity 0.50 --seed 42 --out build/bg50
```

For all four plots, source your VCS and Vivado settings, install matplotlib, and run from the repository root. Use a fresh results directory. Reuse a routed core-only checkpoint with the same RTL, dimensions and 5 ns constraint if available.

```bash
bash v2/scripts/run_route.sh --row32 --acc-column-placement build/bw-core 8 256 768 5.0
python3 v2/sim/bandwidth/sweep.py build/bg50 build/bw-sweep --core-dcp build/bw-core/v2_gemm_core_routed.dcp
```

Omit --core-dcp for the latency, PE utilization and throughput plots. Each point runs one continuous replay per mode, comparing all output beats and total issues to the original verified stream. Descriptors copy A and W sequentially for every tile and preload an available ping-pong bank during compute/drain. Only host preload and scale initialization occur outside the timing window. Output ready stays high. Scale exponent is zero as in the reference replay.

Rates are decimal GB/s on shared reads. At 200 MHz the allowance is 5 bytes/cycle per GB/s. Each A read costs 16 physical bytes (8 useful), each aligned W read costs 128. Fractional service carries between requests. The ports cap at one request per cycle, so the 32, 64 and 128 GB/s configurations all saturate the loader.

sweep.csv contains inclusive first descriptor acceptance to last drain completion latency, issued groups, speedup relative to dense at the same bandwidth and PE issue utilization (issues divided by elapsed cycles). One issue supplies one K position of one digit plane to the full array. Zero-valued and padded lanes within an issued vector count as occupied. The effective_macs column counts K MACs per valid output in the replay, excluding tile padding and counting the four digit planes together. throughput_gmac_s is effective_macs divided by elapsed nanoseconds (GMAC/s), over the same full interval as latency_ms. throughput_gmac_s.svg compares dense and skip with a common numerator. The SVG charts plot dense and skip against the bandwidth cap.

Power uses the same timing window and vectors in XSim with the functional routed core netlist at 200 MHz. The atomic result is core dynamic watts from Vivado report_power, excluding shared BRAM and device static power. This functional activity estimate omits delay-induced glitches. Review each SAIF matching report, Vivado SAIF annotation summary, checkpoint timing and routing before using the plots in a paper. XSim must pass the same output scoreboard and reproduce the RTL timing and issue count. Full netlist runs and SAIFs can require substantial time and disk space.
