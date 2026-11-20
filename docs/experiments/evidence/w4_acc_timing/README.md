# W4 NPU 累加器后端时序与资源证据

本目录保存 2026-11-20 在 `gpupro6000a` 上对 P8/C256 W4 NPU 核（顶层 `npu_core`，
器件 `xc7vx690tffg1761-2`，OOC，目标 5 ns）执行综合与布局布线得到的原始报告，
用于对照 `V2_W4_DSP_ACC=0`（fabric ACC32）与 `V2_W4_DSP_ACC=1`（每 lane 一颗
DSP48E1 累加器）两种实现。

工具为 Vivado 2018.3。源码为 `docs/bsc-dsp-v2-spec` 分支 `36c2f1c`。所有报告都是
工具直接输出，未做编辑；表中数字可在对应文件里逐项核对。

## 目录

| 路径 | 内容 |
|---|---|
| `fabric/synthesis_timing.rpt` | `V2_W4_DSP_ACC=0`，`Synthesis + opt_design` 后 `report_timing_summary` |
| `fabric/synthesis_top_paths.rpt` | 同上检查点最差 20 条 setup 路径摘要 |
| `fabric/synthesis_utilization.rpt` | 同上检查点扁平资源表 |
| `dspacc/synthesis_timing.rpt` | `V2_W4_DSP_ACC=1`，同阶段时序 |
| `dspacc/synthesis_top_paths.rpt` | 同上最差 20 条 setup 路径 |
| `dspacc/synthesis_utilization.rpt` | 同上扁平资源表 |
| `place_route_fabric/timing.rpt` | fabric 版 `place_design + phys_opt_design` 后的时序（该版 `route_design` 失败） |
| `place_route_fabric/route_status.rpt` | fabric 版布线状态，记录全部可布网络均未布线 |
| `place_route_fabric/congestion.rpt` | fabric 版 `report_design_analysis -congestion` |
| `place_route_fabric/utilization.rpt` | fabric 版布局后扁平资源表 |

以下内容未提交：`utilization_opt.rpt` 层次表（各约 240 KB，可由脚本重新生成）、
`unmatched.rpt`（130 MB，SAIF 逐网匹配明细）和全部 `.dcp` 检查点。

## 资源对照

`opt_design` 后扁平资源，P8/C256：

| 资源 | fabric (`=0`) | DSP 累加 (`=1`) | 差值 | 690T 占比（`=0` → `=1`） |
|---|---:|---:|---:|---|
| Slice LUTs | 130191 | 93310 | −36881（−28.3%） | 30.05% → 21.54% |
| Slice Registers | 115754 | 50218 | −65536 | 13.36% → 5.80% |
| CARRY4 | 16739 | 355 | −16384 | — |
| DSP48E1 | 340 | 2388 | +2048 | 9.44% → 66.33% |
| F7 Muxes | 11108 | 11108 | 0 | 5.13% |
| F8 Muxes | 5416 | 5416 | 0 | 5.00% |
| Block RAM Tile | 38.5 | 38.5 | 0 | 2.62% |

DSP 增量正好是 `P*C=2048`，寄存器增量正好是 `2048*32=65536`，CARRY4 减少量正好是
`2048*32/4=16384`，说明 32 位累加寄存器与进位链完整搬入 DSP 的 PREG 与 ALU，
没有留下影子寄存器。综合脚本对此有硬性断言：`=1` 时必须恰有 2048 个名字匹配
`*u_acc_dsp` 的 DSP48E1，`=0` 时必须为 0，否则报错退出。

## 时序对照（综合后，未布局）

| 指标 | fabric | DSP 累加 |
|---|---:|---:|
| Setup WNS | −1.062 ns | −1.062 ns |
| Setup TNS | −89.638 ns | −89.638 ns |
| Setup 失败端点 | 179 | 179 |
| Hold WHS | −0.414 ns | −0.414 ns |
| Hold THS | −2828.427 ns | −992.287 ns |
| Hold 失败端点 | 66935 | 13687 |
| 总端点 | 322071 | 227863 |

两组的 setup 关键路径逐位相同，均为 Softmax 迭代除法器：

```
Source:      u_softmax_row/row_mem_reg/CLKBWRCLK          (RAMB18E1)
Destination: u_softmax_row/u_npu_divider/g_rtl.u_udiv_iter/remainder_reg[42]/D
Slack:       -1.062 ns
Data path:   5.863 ns = logic 3.430 (58.5%) + route 2.433 (41.5%)
Logic:       17 levels (CARRY4=12, LUT6=2, LUT5=1, LUT3=1, LUT2=1)
```

即累加器不在 setup 关键路径上。最差 20 条 setup 路径里 16 条属于
`u_udiv_iter` 的 `remainder_reg`/`quotient_q_reg`，4 条为
`instruction_q_reg[217] → error_code_reg[*]/CE`（−0.978 ns）。

Hold 违例端点减少 80% 是寄存器总数减少 57% 的直接结果，与累加器结构无关。

## 布局后结果（仅 fabric 版）

fabric 版在 5 ns 约束下完成 `place_design` 与 `phys_opt_design`，`route_design`
在三种 directive 下均失败：

```
ERROR: [Route 35-3] Design is not routable as its congestion level is 6.
# of routable nets : 193404
    # of unrouted nets : 193404
```

拥塞热点全部落在 MAC 阵列模块内（`u_bsc_accel_v2/g_w4.u_dsp_mac_array` 占窗口
78–84%），四向拥塞率 North 109%、East 124%、South 136%、West 135%，窗口内 LUT
占用 90–96%。全芯片 LUT 仅 30%、DSP 仅 9.4%，因此限制因素是局部密度而非容量。

布局后时序：Setup WNS −4.591 ns（TNS −142219.797 ns，失败端点 119233），
Hold WHS −0.489 ns。布局后关键路径与综合后不同：

```
Source:      npu_cs_reg[4]_rep/C
Destination: u_bsc_accel_v2/u_result_reader/qin_payload_reg[88]/D
Slack:       -4.591 ns
Data path:   9.395 ns = logic 1.199 (12.8%) + route 8.196 (87.2%)
```

该路径的高延迟来自 `rtl_v2/output/result_reader.v` 里
`sum_tile[read_acc_bit_offset +: 32]` 的变量索引：65536 bit 的 `sum_tile` 需综合成
32 个 2048:1 MUX，报告中可见扇出 991 的网络（1.870 ns）与扇出 154 的网络
（1.920 ns）。这与累加器后端无关，DSP 累加版同样存在。

DSP 累加版未做布局布线，因此本目录不包含该版本的布线结论。

## 复现

本目录的 `synth_acc.tcl` 可重新生成 `fabric/` 与 `dspacc/` 下的全部报告与检查点。
脚本会断言累加器 DSP 数量，两组分别运行（`<outdir> P C dsp_acc`）：

```bash
vivado -mode batch -source synth_acc.tcl -tclargs fabric 8 256 0
vivado -mode batch -source synth_acc.tcl -tclargs dspacc 8 256 1
```

脚本内的关键步骤为：

```tcl
synth_design -top npu_core -mode out_of_context -flatten_hierarchy none
create_clock -name npu_clk -period 5.0 [get_ports clk]
set_clock_uncertainty 0.2 [get_clocks npu_clk]
opt_design
report_utilization -file <outdir>/utilization_flat.rpt
report_timing_summary -delay_type min_max -report_unconstrained -file <outdir>/timing_opt.rpt
report_timing -delay_type max -sort_by slack -max_paths 20 -nworst 1 -path_type summary \
    -file <outdir>/top_paths.rpt
```

源文件列表取自 `rtl_board/filelist.f`，`include_dirs` 为 `rtl_v2`，编译宏为
`SYNTHESIS V2_P=8 V2_C=256 V2_W4_DSP_ACC=<0|1>`。行为级 DSP 宏不参与综合，
综合使用 `DSP48E1` 原语。

布局布线用的是仓库内 `sim_board/w4/power.tcl` 的同类流程（同为 5 ns、OOC、
`-flatten_hierarchy none`），额外在每个阶段后写检查点，以便中断后从
`post_opt.dcp` 续跑。

## 结论边界

- 本目录证明的是：DSP 累加器把 32 位累加进位链和寄存器完整移出 fabric，
  消除了 fabric 版布局拥塞的直接来源；setup 关键路径与累加器后端无关。
- 本目录不证明 DSP 累加版可布线。DSP 用量升至 66.33%，而 690T 的 DSP 列是
  局部资源，2388 个 DSP 的分布会直接影响可布通性，需实测。
- 两组都未满足 5 ns。两条未解决的关键路径（Softmax 除法器的 48 位单周期
  比较加减法、`result_reader` 的 2048:1 变量索引 MUX 树）需要单独修改 RTL，
  不属于累加器后端切换的范围。
