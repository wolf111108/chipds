# VC709 核心布局布线

从仓库根目录运行。脚本调用环境中的 `vivado`，也可用 `VIVADO=/path/to/vivado` 指定程序。

```bash
bash v2/scripts/run_route.sh build/v2_route_small 2 16 64 5.0
bash v2/scripts/run_route.sh build/v2_route_full  8 256 768 5.0
bash v2/scripts/run_route.sh --buffered build/v2_route_3mib
bash v2/scripts/run_route.sh --buffered-registered build/v2_registered_3mib
bash v2/scripts/run_route.sh --buffered-registered --row32 build/v2_registered_row32
```

目标器件为 `xc7vx690tffg1761-2`。默认顶层 `v2_gemm_core` 使用 P2/C16/K64。添加 `--buffered` 后顶层为 `v2_buffered_gemm`，默认 P8/C256/K768。位置参数依次为输出目录、P、C、K_MAX、时钟周期（默认 5 ns）。每个输出目录保留一组实验。

`--buffered` 配置包含 183,552 个 128-bit 共享存储字（2,868 KiB）。目标配置的双 bank IA/W 有效容量合计 204 KiB，系统共 3 MiB。修改阵列或 K 深度会改变本地 bank 容量。

| 报告 | 可回答的问题 |
|---|---|
| `config.txt`、`core_ooc.xdc` 或 `vc709_registered.xdc` | 实际工具版本、芯片、参数、源码和约束是什么？ |
| `stage.txt`、`route_status.rpt`、`vivado.log` | 流程停在哪一步？所有网络是否布通？ |
| `placed_congestion.rpt`、`routed_fanout.rpt` | 拥塞集中在哪一块？哪些网络需要局部分发？ |
| `routed_util.rpt`、`routed_hierarchy.rpt` | 整核与子模块各占多少 LUT、FF、BRAM、DSP？ |
| `synth_bram.csv`、`routed_bram.csv`（两种带共享缓冲的顶层） | 整核以及实例名归属共享 loader 的 RAMB36E1、RAMB18E1 实际数量和等效 36 Kb 块数。 |
| `routed_timing.rpt`、`routed_{setup,hold}_{internal,input,output}.rpt` | 最差端点位于核心内部，还是位于 OOC 边界？ |
| `summary.csv`、`<top>_routed.dcp` | 完整布线后的全局 setup、hold、pulse width 与可重开的物理设计。 |
| `preroute_*`、`physopt_postroute_*`（`physopt_postroute.tcl`） | 布线后物理优化前后的时序与资源。 |

默认配置和 `--buffered` 先执行 OOC 综合，随后执行 opt、place、phys_opt、route。约束与原项目 `dse/result_reader/clock.xdc` 使用相同的预算，时钟不确定度为 0.2 ns，接口 max/min delay 为 1.0/0.0 ns。OOC 端口代表片内集成边界，时序分析覆盖同步复位和普通 I/O。报告只衡量核心与该接口预算；VC709 板级 I/O、真实 DDR 速率和外部控制器时序另行建模。

共享存储的综合与布线阶段均检查推断出的 BRAM。若整核全部 BRAM 的原始 bit 数尚低于共享存储容量，流程报错。若工具重建层级后只有部分实例名能归属到 `u_shared_loader`，脚本保留整核计数并提示查看层级报告。CSV 的等效块数按 `RAMB36E1 + RAMB18E1/2` 计算，实际占用的物理 tile 还可对照 `routed_util.rpt`。

脚本在布线失败时保留已完成阶段的报告并返回非零。所有网络布通后，脚本先保存报告、CSV 和 DCP。若时序违例，`stage.txt` 记为 `routed_timing_failed` 并返回非零；setup、hold、pulse-width 均达标时记为 `complete`。分组的 `internal/input/output` 报告分别给出寄存器之间、输入边界及输出边界的最差路径。

## 200 MHz 片内接口时序验证

`--buffered-registered` 在相同的 P/C/K 和共享容量下执行完整器件实现。VC709 的 H19/G18 差分 SYSCLK 经 IBUFDS 和 BUFG 驱动整个设计，周期固定为 5.000 ns，时钟不确定度 0.200 ns。顶层引出差分时钟和一个观察用 LED，唯一的例外约束落在无同步接收端的 LED 引脚。每个核心输入都有上游发射触发器，每个核心输出都有下游采样触发器；采样数据经反馈逻辑回到发射级。该电路用于检查实际触发器与时钟树之间的 setup/hold。功能回归使用仿真 testbench，UART/MIG 控制器的时序须在其与本核心集成后验收。

该模式的 `routed_{setup,hold}_{internal,input,output,through}.rpt` 分别覆盖核内、发射寄存器到核内、核内到采样寄存器，以及经核心组合逻辑直达采样寄存器的路径。缺少任一组路径会报错。全局 `routed_timing.rpt` 和 `summary.csv` 同时计入验证顶层自身的反馈路径。与 OOC 对照时分别记录两次运行的结果。

加上 `--row32` 选择 `ROW_DRAIN_LANES=32`。默认 P8/C256/K768，使用同一块 VC709 的 5 ns 时钟约束和 3 MiB 操作数缓冲。一个列组覆盖 32 个相邻通道。32 路接口先排出该列组第 7 至第 0 行，再切换到下一列组。每个有效拍带 32 个 ACC32、32 个 FP32、列掩码和坐标，所有数据在片内寄存。使用 `--buffered --row32` 可对同一缓冲核运行 OOC。`synth_hierarchy.rpt` 与 `routed_hierarchy.rpt` 分别保留综合、布线后的分层资源。比较两种模式时取寄存顶层的 `u_dut` 子树，整片指标还包括宽接口的采样触发器与反馈逻辑。

## 布线后 phys_opt_design

已有布线后检查点时，可跳过综合与布局，直接用实际布线延迟做局部优化，并同时复核 setup 与 hold。

```bash
vivado -mode batch -source v2/impl/physopt_postroute.tcl -tclargs \
  build/v2_physopt build/v2_registered_3mib/v2_buffered_registered_routed.dcp \
  ExploreWithHoldFix 183552
```

位置参数依次为输出目录、源检查点、`phys_opt_design` 指令（默认 `ExploreWithHoldFix`）、
共享存储字数（默认 183552，仅用于 BRAM 容量检查）。脚本打开检查点后依次写出
`preroute_*`、执行 `phys_opt_design`、写出 `physopt_postroute_*` 和 `routed_*`，
并保存 `<top>_physopt_routed.dcp`。

报告名称与 `route.tcl` 一致，两轮结果可逐文件对比。检查点若来自 `--buffered-registered`，
脚本自动使用 `registered_path_reports` 的八组分组报告；缺少任一组路径会报错。
`summary.csv` 增加 `top` 与 `directive` 两列。`phys_opt_design` 只改动被选中的路径，
不影响功能；其收益取决于布线延迟占比，仍需在完整布通过程中复验后才作为正式结论。
