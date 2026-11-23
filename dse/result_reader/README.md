# VC709 result_reader 三方案 DSE

比较 W4 NPU 的 2,048 路 ACC32 如何串行为量化器每拍接收的一笔 QIN。默认器件为 `xc7vx690tffg1761-2`、P8/C256、5.000 ns、时钟不确定度 0.200 ns。三个点使用相同 XDC、I/O 延迟、线程数和 Vivado 默认实现策略，独立启动 Vivado。选择实验实现只发生在该实验的 filelist 内。

| 实现 | ACC32 数据通路 | 首笔握手 | 满 tile 稳态 |
|---|---|---:|---:|
| `whole_shift` | 沿用旧 `rtl/quantizer.v` 的整块并行装入、每次固定右移一个字。适配当前 32 位累加、QPARAM 和反压协议 | E2 | 1 笔/拍 |
| `global_mux` | 直接编译生产版 `rtl_v2/output/result_reader.v`，从 2,048 路中按索引选出一个字 | E1 | 1 笔/拍 |
| `grouped_pipe` | 64 组各做 32:1 局部选择并寄存，再做 64:1 选择进入输出槽。QPARAM、坐标和分组地址随数据对齐 | E2 | 1 笔/拍 |

E0 是 EMIT 有效后的第一个上升沿，表中假设下游持续 ready。整体移位组需要一份 65,536 bit 的 tile 快照；分组流水的组间数据寄存器为 64×32 = 2,048 bit。这是 RTL 位数，实际 FF 由 Vivado 统计。对于 M×N 的短行 tile，整体移位每跨行消耗 C−N 个填充拍，最后一行在最后一个有效通道结束；两个索引方案可直接跳到下一行。

分组流水的每组各有 5 位组内地址寄存器（P8/C256 共 320 位），在 `advance` 时推进。
跨行时从下一行物理起点的低 5 位开始，在 C=48 和 C=16 时起点交替为 0、16。

## 运行

从仓库根目录执行。运行环境为 Python 3.8+，物理实现需要加载支持 Virtex-7 的 Vivado。RTL 对照已用 Icarus 12 验证，目标 profile 为 P8/C256，另覆盖 P4/C48 和 P2/C16。

```bash
python3 dse/result_reader/run.py sim
python3 dse/result_reader/run.py impl --scope reader --out build/reader_5ns
```

`reader` 范围只实现读出模块与公共输入寄存器。ACC 和 QPARAM 各 bit 有独立输入，用 OOC 寄存器提供物理启动点。综合会裁掉无用的 QPARAM 位。CSV 的 LUT 和 FF 是顶层资源，包含公共寄存器；在对应阶段的 `*_hier.rpt` 中查看 `u_result_reader` 自身的资源。这里的拥塞反映独立读出电路。

要检验结果读出与 MAC 阵列在同一片器件上的布线竞争，使用整核入口。顶层为 `npu_core`，沿用 `rtl_board/filelist.f`，三组都固定 `V2_W4_DSP_ACC=0`（fabric ACC32）。两种范围分别比较。既有 5 ns 整核报告见 [W4 累加器证据](../../docs/experiments/evidence/w4_acc_timing/README.md)。

```bash
python3 dse/result_reader/run.py impl --scope npu --out build/reader_npu_5ns
```

复测整核 `grouped_pipe` 单点时，可从仓库根目录执行以下命令。每次使用新的输出目录。

```bash
repo=$(pwd)
mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/npu-grouped-5ns.XXXXXXXX")
(cd "$out" && vivado -mode batch -source "$repo/dse/result_reader/implement.tcl" -tclargs npu grouped_pipe)
```

整核布线后，`routed_failing_endpoints.csv` 按终点所属模块分别汇总 setup 和 hold。
每个检查取各违例端点的最差 slack，列出端点数、最差 slack 和负 slack 总和（ns）。
`routed_w4_setup_pins.csv` 将 W4 MAC 的 setup 违例再按末端引脚（如 R、D、CE）汇总，便于比较各版的清零、数据与使能路径。
可将各模块计数之和与 `routed_timing.rpt` 中同一检查的 Failing Endpoints 核对。
`routed_hold_reg_to_reg.rpt` 和 `routed_hold_input_to_reg.rpt` 分别列出两类路径中最差的 20 条 hold 路径。

最新 W4 实现中，每两行、每六列共享一个累加器清零寄存器。控制器在 CHECK 转入 START 时预置该寄存器，所有累加器在 START 沿清零，全跳过的作业也能读出零累加值。外部同步复位当拍取消流水有效位，下一沿清除累加值。P8/C256 在 RTL 中有 172 个清零寄存器，完整组覆盖 384 个 ACC32 存储位。`routed_w4_clear_fanout.csv` 列出布局布线后找到的清零寄存器及其实际叶级输入引脚数，可与 RTL 分组核对。

从仓库根目录可运行 W4 定向测试，检查连续作业、无 MAC 输入的作业，以及流水各级复位后首个非零移位乘积的提交。

```bash
iverilog -g2012 -s tb_w4_clear -Irtl_v2 -DV2_P=4 -DV2_C=16 -DBG_PE_BEHAVIORAL \
  -o /tmp/tb_w4_clear rtl/bg_pe/bg_pe_{dsp,tile,accumulate}.sv \
  rtl_v2/compute/dsp_mac_array_w4.sv sim_board/w4/tb_w4_clear.sv
vvp /tmp/tb_w4_clear
```

早期 `npu grouped_pipe` 对照在 VC709 上完成 5 ns 布局布线，199676 条可布网络全部布通，
布线后 setup WNS -2.380 ns，布局拥塞最差方向从生产版读出的等级 6 降到 4。报告与
关键路径分析见 [整核分组读出证据](../../docs/experiments/evidence/npu_grouped_reader_5ns/README.md)。
本轮清零改动的直接对照为 `be55a4e`，routed WNS 为 −2.442 ns，W4 MAC 有 100,824 个 setup 违例端点。见 [清零改动前的端点统计](../../docs/experiments/evidence/npu_grouped_qparam_5ns/routed_failing_endpoints.csv)。

`2f6bf84` 把累加器清零改为按行对与列组共享寄存器后，MAC 阵列不再是关键路径：
`phys_opt_design` 后 setup WNS -0.907 ns（上一轮 -2.624 ns），最差 10 条路径全部由
`u_operand_store` 的 QPARAM 写使能承担。但 `bg_pe_tile` 的移位链被推断成 1712 个
SRL16E，布局拥塞升到等级 5，`route_design` 有 5938 条网络未能布通，该轮没有布线后
时序。见 [按组清零轮次](../../docs/experiments/evidence/npu_grouped_clear_5ns/README.md)。

## 读取结果

每完成一个点会更新输出目录内的 `summary.csv`，原始报告在方案同名子目录。省略 `--out` 时自动创建带时间戳的新目录。

| 指标 | 来源与口径 |
|---|---|
| LUT / FF | `*_util.rpt` 中的 Slice LUTs 和 Register as Flip Flop |
| 拥塞 | `placed_congestion.rpt` 中布局器报告的最坏窗口等级与各方向峰值百分比。CSV 空白表示没有可提取的窗口值，可回看原报告 |
| WNS | `*_timing.rpt` 中设计级 setup WNS（ns）；`*_paths.rpt` 保留最差 10 条 setup 路径 |
| 阶段 | `opt` 为综合优化后，`placed` 为布局后，`physopt` 为物理优化后，`routed` 为完整布线后 |

若某组布线失败，脚本保留该组的布局指标、日志及可用的 `route_status.rpt`，继续执行后续组。只有全部可布网络已布通且路由错误为零才报告 routed WNS。完整布线后的负 WNS 仍是有效测量。失败或缺失数据的组会使运行器返回非零状态。可单独重新汇总：

```bash
python3 dse/result_reader/run.py report build/reader_5ns
```
