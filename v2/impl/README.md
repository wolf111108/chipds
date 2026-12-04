# VC709 核心布局布线

## 当前 gate projection 的 200 MHz 裸核回归

在已加载 Vivado 2018.3 的服务器上，从仓库根目录运行。先测双 ACC 版本。命令省略输出目录时，会在 `build/` 下为本次运行创建独立目录。

```bash
bash v2/scripts/route_standalone_core.sh --window-snapshot --postroute-opt build/gate-snapshot-200m
# 单 ACC 对照，采用同一写口、约束与优化策略
bash v2/scripts/route_standalone_core.sh --window-serial --postroute-opt build/gate-serial-200m
```

两组都实现 `v2_gemm_core`，器件为 `xc7vx690tffg1761-2`，P10/C256/K_MAX768、64 路输出、`RESIDENT_TILES=2`、`IA_WINDOW_WRITE=1`。对齐 16 个 K 行的 IA 写口为 1,280 bit，W 单行写口为 1,024 bit。每个 ping/pong 半区保留 16,384 行 IA 和 4,096 行 W，分别容纳 160 KiB 与 512 KiB。两个配置共同启用 `V2_SOFT16_PLANE` 和裸核物理写口缓冲 `V2_BARE_L64_WRITE_BUFFERS`。双 ACC 额外启用 `V2_ACC_SNAPSHOT`，每个 PE 有 16 bit 结果快照。综合后检查 IA 写口宽度、425 个乘法 DSP 和 BRAM 容量下限。每两个 token 共用 85 个 2×3 DSP pack，尾列走逻辑乘法。两次实现即可覆盖这组硬件对照，BG 稀疏率和 W 重载次数由[功能回放](../sim/soft16/README.md)选择。

OOC 单时钟约束为 5.000 ns，uncertainty 为 0.200 ns，输入和输出延迟均为 max 1.000 ns、min 0.000 ns。以 `config.txt` 确认宏和参数，以 `source_revision.txt` 确认源码版本。旧窄写口裸核 `66a39ff` 的 WNS +0.104 ns、WHS +0.049 ns 仅适用于该次实现。

宽口 OOC 的 `HD.CLK_SRC` 取自[同板寄存顶层的实际 BUFG 站点](../../experiments/2026-11-26_phaseP_p8c256-soft16-baseline/evidence/soft16_l64_a4d9244/route_routed_setup_input.rpt)。宽写使能按四个 IA stripe 分支，经组合缓冲在原写入沿到达 BRAM。快照所有权寄存器使用独立的同步复位引脚，PE 的 E4 valid 按八个 pack 同拍复制。

以下命令使用板载差分时钟、BUFG 及收发寄存器，分别实现同一个 1,280 bit IA 端口的两组配置。板级顶层使用真实寄存器间的路径，裸核输入延迟缓冲只在 OOC 中启用。两组各自以 `stage.txt=complete`、完整布通和 `summary.csv` 中 setup、hold、脉宽失败数全为零判断收敛。

```bash
bash v2/scripts/run_route.sh --registered-window-serial
bash v2/scripts/run_route.sh --registered-window-snapshot
# 按以下参数复现 8×256 的板级快照配置
bash v2/scripts/run_route.sh --registered-window-snapshot build/control-8x256 8 256 768 5.000
```

下文归档的历史时序和资源结果适用于各自标明的提交及旧阵列。本分支的 10×256 时序和资源以新布局布线报告为准。

| 运行结果 | 查看内容 |
|---|---|
| 布线中断 | `stage.txt` 指明阶段。布局后有 `placed_congestion.rpt`。完成布线前物理优化后有 `v2_gemm_core_physopt.dcp`，可重开检查拥塞和布局。 |
| 首次完整布线 | `summary.csv` 给出全局 WNS/TNS、WHS/THS、脉宽及失败端点数。`route_status.rpt` 给出布通计数。`routed_util.rpt`、`routed_hierarchy.rpt` 用于比较 LUT、FF、BRAM、DSP。 |
| 定位快照路径 | `routed_{setup,hold}_{internal,input,output}.rpt` 区分核内和接口路径。`snapshot_bank.txt` 记录按综合名称找到的快照触发器数。`snapshot_{setup,hold}_{to_bank,from_bank}.rpt` 列出进入和离开快照寄存器的最差路径，结合 `routed_fanout.rpt` 检查控制扇出。若寄存器被改名，查看 DCP 和全局报告。 |
| 布通后时序违例 | `--postroute-opt` 从本轮 routed DCP 运行一次 `ExploreWithHoldFix`。`postroute/summary.csv` 分别记录优化前后的 setup、hold、脉宽和布通计数。复验通过的 DCP 位于 `postroute/`。省略此开关可只测首次布线。 |

脚本将报告和日志汇入 `timing_evidence.tar.gz`，DCP 单独保留。命令成功退出表示首次布线或所选补救轮次满足时序，且所有可布网络均已布通。对照两组时应对齐阶段，例如比较两份根目录的 `summary.csv`。本实验验证裸核在给定片内接口预算下的实现；板级寄存边界和外接 DDR 需各自的实现结果。

`9ca27d5` 的两次运行已归档为[原始证据](../../experiments/archive/ooc_hold_and_timing_trials/gate_snapshot_200m_9ca27d5/README.md)：两组都完整布通（0 路由错误），但都未在 5 ns 闭合——单 ACC 为 WNS +0.017 / WHS −0.436，双 ACC 为 WNS −0.041 / WHS −0.436，补救轮后为 −0.010 / −0.436。快照银行自身的四向路径报告 0 违例；hold 缺口全部落在输入端口 `act_we`，与 `core_ooc.xdc` 的 `-min 0.000` 同源。引用这两个 DCP 时必须同时给出 setup 与 hold。

`3f25e4e` 的同一命令复验已归档为[原始证据](../../experiments/archive/ooc_hold_and_timing_trials/gate_snapshot_200m_3f25e4e/README.md)，结论是**负结果**：单 ACC 的 hold 从 64 条降到 **0**（WHS +0.033、THS 0.000），但 setup 从 +0.017 塌到 **−2.430 / 1,458 条**；双 ACC 的 hold 从 65 条降到 **2**，setup 从 −0.041 塌到 **−2.514 / 10,085 条**。塌陷点在 `route_design`（`phys_opt` 时单 ACC 仍为 −0.003 / 4）。量化原因是新增的 `HD.CLK_SRC` 让输入路径 DCD 从 0.537 ns 涨到 1.567–1.899 ns，而输入仍是 `-min 0.000`，布局阶段 hold 违例因此放大到 25,127→38,744（单 ACC）/ 32,836→75,580（双 ACC），`route_design` 耗时从 4 min 51 s 涨到 1 h 13 min 52 s，代价是一条 fo=64 的共享地址网络被拉到 3.403 ns。该目录同样不能作为 200 MHz 可运行的证据；`HD.CLK_SRC` 与输入保持预算是否需要配套调整仍未定论。

`a6c094b` 上用板级入口 `--registered-window-serial|--registered-window-snapshot` 实现了同一个 1,024 bit IA 端口的两组配置，已归档为[原始证据](../../experiments/2026-11-30_snapshot_p8c256-wreuse-sparsity/evidence/registered_window_200m_a6c094b/README.md)：板级顶层走 `vc709_registered.xdc`，用真实差分时钟与 `u_bufg`，**不含** `HD.CLK_SRC`，也不启用裸核写口缓冲。两组都在首次布线即收敛（`stage.txt=complete`、退出码 0）：单 ACC 的 WNS/WHS 为 **+0.162 / 0.000**，双 ACC 快照为 **+0.005 / 0.000**，setup、hold、脉宽失败端点全为 0，布通 114,493 / 114,493 与 147,095 / 147,095，0 路由错误、0 DRC error。资源为 60,682 / 84,246 与 74,627 / 117,277（LUT / FF），BRAM 320、DSP 340 不变。

这一组结果同时说明上轮 OOC 的负结果来自约束建模而不是 RTL：`HD.CLK_SRC` 把输入 DCD 抬到 1.57–1.90 ns 后，布局阶段产生 3.9 万–7.6 万条 hold 违例，布线器被迫用绕线换 hold；板级有真实收发寄存器对齐时钟通路，布线阶段反而把 snapshot 的 setup 从 `placed` 的 −0.221 / 836 收到 +0.005 / 0。OOC 里 704 个 IA 地址端点与 8,934 个 `drain_q` 端点在板级都是 0。下一处瓶颈变成权重 BRAM 与 PE 的通路：snapshot 最差路径为 `g_weight_group[6]/u_mm_tile_ram_weight/memory_reg_23/CLKBWRCLK → g_pair[3].g_pack[213]/g_abs_w4[2]/magnitude_e1_reg[8]/D`，RAM 侧 SCD 5.101 ns 比目标 FF 的 DCD 4.434 ns 深 0.667 ns。snapshot 的 +0.005 ns 属脆弱通过，**裸核 OOC 仍未收敛**，两者不可互换引用。

## 早期 soft16 与共享缓冲实验

窄 IA 写口的 soft16 采用 `--soft16-plane` 验证片内寄存边界，采用 `--soft16-core` 生成独立 core 的功耗测量 checkpoint。两者都使用核内 W/IA 双缓冲。参见 [soft16 实验说明](../sim/soft16/README.md)。

以下为历史布局实验记录。旧共享缓冲顶层的复现命令使用 [04e57f0](https://github.com/wolf111108/chipds/tree/04e57f0)。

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

加上 `--row32` 选择 `ROW_DRAIN_LANES=32`。默认 P8/C256/K768，使用同一块 VC709 的 5 ns 时钟约束和 3 MiB 操作数缓冲。每个反量化器从相邻 8 列的底行 ACC 中选取一个通道，例如 lane 16 连接列 128 至 135。32 路并行排出各自通道的第 7 至第 0 行，再各自切换到下一列。同一拍各路的逻辑列号相隔 8。每个有效拍带 32 个 ACC32、32 个 FP32、列掩码和坐标，所有数据在片内寄存。使用 `--buffered --row32` 可对同一缓冲核运行 OOC。`synth_hierarchy.rpt` 与 `routed_hierarchy.rpt` 分别保留综合、布线后的分层资源。比较两种模式时取寄存顶层的 `u_dut` 子树，整片指标还包括宽接口的采样触发器与反馈逻辑。

## row32 同列 ACC 相邻布局对照

上一轮 row32 的布局后报告显示，最差 setup 路径连接逻辑相邻的两个累加器，位置为 `DSP48_X14Y151` 和 `DSP48_X14Y55`，DSP 站点的纵向编号相差 96。南、北拥塞窗口达到 6 级，路由在完成前退出。[原始时序与拥塞报告](../../experiments/archive/early_core_and_row32/vivado_p8_c256_k768_5ns_row32_ed08666/README.md)

从同一提交分别执行以下命令。两次均使用 P8/C256/K768、32 路排出、3 MiB 操作数缓冲、5 ns 时钟以及相同的综合和布线流程。

```bash
# 基线：Vivado 自选 ACC 物理位置
bash v2/scripts/run_route.sh --buffered-registered --row32 build/v2r-row32-default
# 对照：同一输出列的八个 ACC 使用同一 DSP 列中纵向连续的站点
bash v2/scripts/run_route.sh --buffered-registered --row32 --acc-column-placement build/v2r-row32-adjacent
```

`--acc-column-placement` 在 `opt_design` 之后、`place_design` 之前设置累加器的 LOC；乘法 DSP 和其余逻辑交给布局器放置。运行目录的 `config.txt` 记录 `acc_placement=default` 或 `columns`，以及实现脚本路径。此实验保持相同的乘积位权、移位协议和 PE 数据通路，稀疏输入只影响功能仿真。

| 对照量 | 报告及解释 |
|---|---|
| 预期放置与实际邻接 | 约束运行的 `acc_placement_plan.csv` 列出各 ACC 的目标站点。两次运行的 `acc_adjacency_placed.csv`、`acc_adjacency_physopt.csv` 记录每条逻辑上下行连接的实际站点，各自的 `_summary.csv` 给出 `adjacent_edges`、`max_abs_dy` 和 `loc_mismatches`。P8/C256 目标为 1,792 条连接全部相邻且实际站点与计划一致。同一 DSP 列的 Y 站点编号相差 1 表示物理相邻。 |
| ACC 移位控制的实际驱动 | row32 在 `phys_opt_design` 后生成 `physopt_acc_shift_controls.csv`。每行给出同一通道所有 ACC 的 `OPMODE[0]` 时序起点、独立 FF 的站点、DSP 时钟区域以及 FF 是否位于该区域。P8/C256 应有 256 个不同的 FF，各自控制一列 8 个 ACC。结合布线后的 `routed_setup_internal.rpt`、`routed_setup_input.rpt` 和 `routed_fanout.rpt` 检查分发延迟。 |
| 局部拥塞和预估时序 | 对照 `placed_congestion.rpt` 的南北向等级、窗口主体及 DSP 密度，再对照 `physopt_timing.rpt` 的最差路径。约束版在路由前保存 `v2_buffered_registered_physopt.dcp`（其它顶层以其名称命名），可在路由失败后重开并检查现场。 |
| 最终可布性与时序 | 查 `route_status.rpt` 的实际布通计数，再查完整路由生成的 `summary.csv` 的 WNS、WHS 和失败端点。`stage.txt=complete` 表示通过时序验收。 |

RTL 通过 DSP 的 P 输出和下一行的 A:B 输入传值。约束缩短两个端点的物理距离，实际走线和延迟由布线报告给出。固定 2,048 个 ACC 后，可在同一报告中复核乘法 DSP 到 ACC、底行到反量化器的路径。

### 连续 8 通道的底行读出

每个 row32 lane 从连续 8 列的底行 ACC 读数。约束脚本先按原来的分位点选出 DSP 栈，再按时钟区域分配逻辑列。在 VC709 的 X0 区域带从 Y0 走到 Y9，进入 X1 后从 Y9 走回 Y0，各区域内部保留原有站点顺序。已有 LOC 固定的列沿用其站点。约束运行的 `config.txt` 记录 `acc_stack_order=serpentine_after_quantiles`。

在 `1722bbf` 的站点表上，这个顺序让通道 99 和 100 从 X0Y9 接到 X1Y9。lane 12 的 8 个底行输入的 DSP Y 跨度从 190 降到 10，32 路的最大跨度从 190 降到 30。这些数字取第 7 行 DSP 的坐标。5 ns 时序以新运行的 `summary.csv` 为准。[上一版站点表](../../experiments/archive/early_core_and_row32/vivado_p8_c256_k768_5ns_row32_lane_1722bbf/acc_placement_plan.csv)

在仓库根目录可用以下命令验证站点顺序，并和 `1722bbf` 的布线结果对照。

```bash
tclsh v2/impl/test_acc_column_placement.tcl
bash v2/scripts/run_route.sh --buffered-registered --row32 --acc-column-placement build/v2r-row32-serpentine
```

布线后的 `routed_setup_endpoints.tsv` 按负 setup 端点列出各自最差的路径，可按起点和终点统计底行读出、同步复位等路径。对于已有的 routed DCP，可单独导出同一份表。以下命令使用上一轮运行的目录名。

```bash
vivado -mode batch -source v2/impl/route.tcl -tclargs --setup-endpoints \
  build/v2r-row32-lane/v2_buffered_registered_routed.dcp \
  build/v2r-row32-lane/routed_setup_endpoints.tsv
```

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
