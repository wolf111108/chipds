# chipds

Digit-sparsity-aware compute accelerator RTL and its algorithm, verification, and ASIC implementation collateral. The repository contains a C reference model, a Verilog top-level design, a SystemVerilog/UVM testbench, and scripts and reports for synthesis, place and route, timing, and power analysis.

> **Reproduction status:** The RTL and example input data are present, but the original simulation and ASIC flows depend on commercial EDA tools, technology libraries, and files referenced outside this repository. The checked-in Makefiles and Tcl scripts need environment-specific updates before they can be run in a new environment. No end-to-end run is claimed here.

## Design at a glance

The C reference model in [`alg/src/C_rm.c`](alg/src/C_rm.c) describes an example with eight input tokens, each with 768 elements, multiplied by a 768 × 256 weight matrix. It implements digit decomposition, sparsity-aware address generation, accumulation, and checks against a direct matrix-multiplication result. Example vectors, weights, biases, and expected output data live under [`alg/src/`](alg/src/).

The RTL top level is [`rtl/Accelerator_top.v`](rtl/Accelerator_top.v). It has separate 1 GHz compute/control and 200 MHz initialization clock inputs, serial configuration and SRAM-loading interfaces, and a 14-bit `Q_out` result with a validity signal. The main data path is:

```text
Input and weight initialization → SRAM/buffers
              ↓
Digit sparsity detector → address routing / digit selection
              ↓
       DAA / Digit_ACC array
              ↓
          Quantizer → Q_out
```

[`rtl/Controller.v`](rtl/Controller.v) sequences configuration, loading, computation, and quantization. [`rtl/Digit_Sparsity_Exploiting_Engine.v`](rtl/Digit_Sparsity_Exploiting_Engine.v) connects the digit-sparsity detector, two address routers, digit buffers, and multiplexers. The top level instantiates 16 `DAA` blocks, which use `Digit_ACC` units for digit accumulation. SRAM wrappers and memory models are also under [`rtl/`](rtl/).

The checked-in [`rtl/config1.v`](rtl/config1.v) defines `d=2` bits per input digit, `p=8` parallel inputs, `t=16` elements per segment, `s=768`, `b=256`, a 4-bit weight digit, and a 36-bit configuration register. These describe the checked-in configuration; they are not a guarantee that arbitrary parameter changes are supported.

## Repository map

| Path | Contents |
| --- | --- |
| [`alg/`](alg/) | C reference model, input/weight fixtures, and a small build Makefile |
| [`rtl/`](rtl/) | Accelerator RTL, configuration macros, SRAM wrappers and memory models |
| [`sim/`](sim/) | UVM testbench, `tc_00_000` example, VIP, and simulator Makefile |
| [`syn/`](syn/) | Design Compiler scripts, timing constraints, and archived reports |
| [`PR/`](PR/) | Innovus place-and-route Tcl scripts and setup files |
| [`PT_Power_sim/`](PT_Power_sim/) | PrimeTime timing/power scripts and archived reports |
| [`Multiplier_area_analysis/`](Multiplier_area_analysis/) | Separate 3-, 4-, and 12-bit multiplier RTL, mapped outputs, and area/power/timing reports |

## Starting points

### C reference model

From the repository root, compile with a C compiler and the math library, then run from `alg/run` so that the model's relative paths to `alg/src/*.txt` resolve:

```sh
cd alg/run
gcc ../src/C_rm.c -lm -o test
./test
```

The model uses checked-in text fixtures, including `8_input_tokens.txt`, `256_weight_columns.txt`, and `768_bias.txt`. Its `UVM_RM_MODEL` conditional is used when integrating the C source into the testbench. The `alg/run/Makefile` also has a build target; the command above puts `-lm` after the source file for conventional linker ordering.

### RTL simulation

[`sim/run/Makefile`](sim/run/Makefile) defines `irun` as the default target and a `vcs` target. It selects `tc_00_000` by default; the test loads the example input and weight files and drives the design through UVM. Invoke the flow from `sim/run` after supplying the required simulator/UVM installation and technology models:

```sh
cd sim/run
make irun        # Cadence irun
# or: make vcs   # Synopsys VCS
```

The Makefile references `../tcbn28hpcbwp12t30p140.v`, which is **not checked in**. Supply the licensed standard-cell model or adapt `LFILE` to the available library. The included SRAM models, simulator flags, and testbench must also be checked against the target tool/version. These commands document the existing targets; they have not been validated in a fresh environment.

### ASIC analysis

The synthesis Tcl entry is [`syn/script/syn.tcl`](syn/script/syn.tcl), with timing and multi-corner setup in the same directory. [`PR/script/`](PR/script/) contains placement, clock-tree, routing, and power-planning scripts; [`PT_Power_sim/script/`](PT_Power_sim/script/) contains time-based power analysis setup. [`syn/log/`](syn/log/) and [`PT_Power_sim/rpt/`](PT_Power_sim/rpt/) hold historical reports, not current measurements from a clean run.

These flows are tied to the original TSMC 28 nm PDK, SRAM macros, and local paths such as `/home/zhyzhao/...` and `/sec/pdk/...`. In addition, `syn/run/Makefile` invokes `../scr/dc.tcl`, while the checked-in synthesis sources are under `syn/script/`; the referenced entry file is absent. Update paths, scripts, library permissions, and tool setup before attempting to reproduce results. The absolute paths in `rtl/filelist.f` also require regeneration for a different checkout.

## Scope and provenance

This repository includes generated netlists/reports and files with third-party copyright notices. There is no root `LICENSE` file in the checked-in tree. Check the relevant file notices and your rights to the EDA models and PDK before reuse or redistribution.
