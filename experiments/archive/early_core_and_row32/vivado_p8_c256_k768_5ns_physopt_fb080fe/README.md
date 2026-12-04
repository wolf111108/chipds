# VC709 P8/C256/K768 5 ns 布线后 phys_opt_design（`fb080fe`）

EN: Raw Vivado reports for a post-route `phys_opt_design` pass run on the
    existing routed checkpoint. Files are unedited tool output.
CN: 在已有布线后检查点上执行 `phys_opt_design` 的原始报告，文件未经编辑。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@fb080fe` |
| 输入检查点 | `build/v2f-tests/route-registered/v2_buffered_registered_routed.dcp` |
| 顶层 | `v2_buffered_registered` |
| 参数 | `P=8 C=256 K_MAX=768 SHARED_WORDS=183552` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟约束 | `sys_clk_p/n` 差分 5.000 ns，不确定性 0.200 ns（沿用检查点内的约束） |
| 优化指令 | `phys_opt_design -directive ExploreWithHoldFix` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-24 16:15–16:19；`phys_opt_design` 本身 elapsed 1 分 23 秒 |
| 命令 | 见下 |

```bash
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh
vivado -mode batch -source v2/impl/physopt_postroute.tcl -tclargs \
  <out_dir> <source_dcp> ExploreWithHoldFix 183552
```

脚本打开检查点后先写 `preroute_*`、再执行 `phys_opt_design`、随后写
`physopt_postroute_*` 与 `routed_*`，并保存 `v2_buffered_registered_physopt_routed.dcp`
（65 MiB，未提交）。`stage.txt` 在本轮为 `complete`。

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行结果：顶层、指令、DSP 数、网络数、路由错误、WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `stage.txt` | 流程最终阶段（`complete` 表示 setup、hold、pulse width 均达标） |
| `config.txt` | 工具版本、源检查点绝对路径、顶层、指令、线程数 |
| `preroute_timing.rpt`、`preroute_util.rpt` | 优化前的全局时序与资源（对读入检查点的复核） |
| `physopt_postroute_timing.rpt`、`physopt_postroute_util.rpt` | `phys_opt_design` 完成后的时序与资源 |
| `routed_timing.rpt`、`routed_util.rpt`、`routed_hierarchy.rpt` | 最终报告阶段的时序、资源与层级归属 |
| `routed_bram.csv` | 整核与 `u_shared_loader` 的 RAMB36E1/RAMB18E1 数量 |
| `route_status.rpt` | 可布网络、完整布通与路由错误计数 |
| `setup_{internal,input,output,through}.rpt` | 20 条最差 setup 路径，按端点位置分组 |
| `hold_{internal,input,output,through}.rpt` | 20 条最差 hold 路径，按端点位置分组 |
| `routed_drc.rpt`、`routed_fanout.rpt` | DRC 与高扇出网络 |
| `vivado.log`、`run.out` | 工具日志与标准输出（原文件） |

分组的 `setup_*`/`hold_*` 文件名沿用本轮调用的写法（无 `routed_` 前缀），内容为工具
`report_timing` 原始输出；`v2/impl/physopt_postroute.tcl` 现在写出带 `routed_` 前缀
的名称，与 `v2/impl/route.tcl` 一致。

## 原文摘要（不作为结论替代）

`summary.csv`：

```
v2_buffered_registered,ExploreWithHoldFix,2388,151653,0,0.009,0.0,0,0.0,0.0,0,1.732,0
```

| 阶段 | WNS | TNS | setup 失败 | WHS | THS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `preroute_timing.rpt` | −0.004 | −0.004 | 1 | 0.000 | 0.000 | 0 | 1.732 |
| `physopt_postroute_timing.rpt` | +0.009 | 0.000 | 0 | 0.000 | 0.000 | 0 | 1.732 |
| `routed_timing.rpt` | +0.009 | 0.000 | 0 | 0.000 | 0.000 | 0 | 1.732 |

三者时序分析均覆盖 195,269 个端点；脉宽覆盖 49,891 个端点。

- `route_status.rpt`：151,653 个可布网络全部布通，0 路由错误。
- 八组分组报告的首条 slack：

| 分组 | setup | 分组 | hold |
| --- | ---: | --- | ---: |
| internal | +0.009 | internal | +0.050 |
| input | +0.310 | input | +0.054 |
| output | +1.990 | output | +0.000 |
| through | +1.849 | through | +0.186 |

- 上一轮唯一的失败路径 `remaining_q[1]/C → g_lane[1]...u_mm_tile_ram_act/memory_reg/ENARDEN`
  在本轮为 MET +0.025 ns。当前最差路径是同组反向的
  `u_mm_tile_ram_act/memory_reg/CLKARDCLK → remaining_q[1]/D`，+0.009 ns，
  数据路径 4.623 ns（逻辑 1.972 ns / 4 级，布线 2.651 ns）。
- 资源：Slice LUT 37,443（8.64%）、Slice Register 45,728（5.28%）、
  Block RAM Tile 749.5（50.99%）、DSP48E1 2,388（66.33%）；
  `routed_bram.csv` 记录整核 705 RAMB36E1 + 89 RAMB18E1，`u_shared_loader` 632 + 88。

## 相关目录

- `../vivado_p8_c256_k768_5ns_registered_fb080fe/` — 本轮输入检查点对应的布线运行
  （WNS −0.004 ns，1 个 setup 失败端点）
- `../vivado_p8_c256_k768_5ns_buffered_fb080fe/` — 同源码的 OOC 接口运行
- `../vivado_p8_c256_k768_5ns_timing_fix/`、`../vivado_p8_c256_k768_5ns/` — 更早的两轮
