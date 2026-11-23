# W4 按组清零寄存器后整核 npu_core + grouped_pipe 的 5 ns 证据（布线未完成）

本目录保存 2026-11-23 在 `gpupro6000a` 上对整核 `npu_core`（P8/C256、fabric ACC32、
器件 `xc7vx690tffg1761-2`、目标 5 ns）执行的 OOC 综合与布局布线原始报告。
读出结构为分组流水实现（`READER_DSE_TOP` + `READER_DSE_GROUPED`），与
[../npu_grouped_qparam_5ns/README.md](../npu_grouped_qparam_5ns/README.md) 记录的那一轮相同，
差别是本轮包含两个提交 `5118501` 与 `2f6bf84`。

**本轮 `route_design` 失败**：可布 193976 条网络中有 5938 条因拥塞未能布通，
留下 6656 个节点重叠，`dse/result_reader/implement.tcl` 的布线完整性断言触发，
流程在 `route_status.rpt` 之后中止。因此本目录**没有** `routed_timing.rpt`、
`routed_failing_endpoints.csv` 与 `routed_hold_reg_to_reg.rpt` 等布线后报告，
时序结论止于 `phys_opt_design`。

两个提交的目标是上一轮定位到的瓶颈：`rst` 派生的累加器清零信号扇出 90805，
占该轮最差路径布线延迟的 98%。

- `5118501`（Remove W4 product payload resets and report failing MAC pins）：
  `bg_pe_tile` 增加 `RESET_DATA` 参数，让 W4 实例只复位流水有效位而不复位乘积载荷；
  `routed_endpoints.tcl` 增加按引脚统计 setup 违例的 CSV。
- `2f6bf84`（Register W4 accumulator clears by row pair and column group）：
  `dsp_mac_array_w4` 每两行、每六列共享一个 `acc_clear_q` 寄存器
  （`CLEAR_COLUMNS=6`、`CLEAR_GROUPS=C/6`），在 CHECK 转 START 时预置，令所有累加器
  在 START 沿清零；`bg_pe_accumulate` 增加 `RESET_SHIFT` 参数，累加寄存器的复位
  改由该清零寄存器承担；`job_controller` 导出 `start_next`；新增定向测试
  `sim_board/w4/tb_w4_clear.sv`。

工具为 Vivado 2018.3。源码为 `docs/bsc-dsp-v2-spec` 分支 `2f6bf84`。报告都是工具
直接输出，未做编辑；本文中的数字可在对应文件里逐项核对。`vivado.log`（688 KB）不提交，
其中两段关键内容原样摘录在 `route_congestion_and_overlaps.txt`。

## 运行方式

```bash
repo="$PWD"
out="$repo/build/npu_grouped_clear_5ns"
mkdir -p "$out" && cd "$out"
vivado -mode batch -source "$repo/dse/result_reader/implement.tcl" \
  -tclargs npu grouped_pipe
```

约束来自 `dse/result_reader/clock.xdc`：5.000 ns、0.200 ns 不确定度、输入/输出延迟
1.000/0.000 ns。`config.txt` 是脚本写出的实际配置快照：

```
top=npu_core
variant=grouped_pipe
part=xc7vx690tffg1761-2
period_ns=5.000
defines=SYNTHESIS V2_P=8 V2_C=256 V2_W4_DSP_ACC=0 READER_DSE_TOP READER_DSE_GROUPED
threads=4
```

## 目录

| 路径 | 内容 |
|---|---|
| `config.txt` | 脚本写出的实际配置快照 |
| `timeline.log` | 阶段切换与报告落盘时刻 |
| `error.txt` | `implement.tcl` 抛出的 Tcl 错误栈（布线完整性断言） |
| `opt_timing.rpt` / `opt_util.rpt` | `opt_design` 后时序与资源 |
| `placed_timing.rpt` / `placed_util.rpt` | `place_design` 后时序与资源 |
| `placed_congestion.rpt` | 布局器报告的拥塞窗口 |
| `physopt_timing.rpt` / `physopt_util.rpt` | `phys_opt_design` 后时序与资源 |
| `physopt_paths.rpt` | `phys_opt_design` 后最差 10 条 setup 路径 |
| `route_status.rpt` | 布线状态（布通计数与冲突网络） |
| `route_congestion_and_overlaps.txt` | 从 `vivado.log` 摘录的路由器拥塞报告与前 10 个重叠节点 |

未提交：`*_hier.rpt`、`opt_paths.rpt`、`console.log`、`vivado.log`、`.dcp`。
本目录比惯例多保留了 `physopt_paths.rpt`，因为布线未完成，它是唯一能证明瓶颈转移
的时序明细。

## 阶段耗时

| 阶段 | 起止 | 耗时 |
|---|---|---:|
| `synth_design` | 00:10:58 → 00:16:29 | 5.5 分 |
| `opt_design` | 00:16:29 → 00:18:29 | 2 分 |
| `place_design` | 00:18:29 → 00:28:30 | 10 分 |
| `phys_opt_design` | 00:28:30 → 00:34:00 | 5.5 分 |
| `route_design` | 00:34:00 → 04:51:53 | **4 小时 18 分（失败）** |
| **总计** | 00:10:58 → 04:51:53 | **4 小时 41 分** |

布线器自身报告的 elapsed 为 04:17:56，其余为报告生成开销。上一轮同一流程全程
1 小时 12 分，其中布线 10.5 分。

## 布线结果：5938 条网络未布通

```
# of routable nets..................... : 193976
    # of fully routed nets............. : 188038
    # of nets with routing errors...... :   5938
```

96.9% 的网络布通，5938 条存在资源冲突（`route_status.rpt` 中每个冲突网络对应一个
冲突节点）。可布网络总数由上一轮的 199543 降到 193976，减少 5567 条，主要来自
移位链被吸收进 SRL 后网络合并（见下文）。

路由器的收敛过程（`route_congestion_and_overlaps.txt`）：

| 阶段 | 重叠节点数 |
|---|---:|
| Phase 3 初始布线结束 | 0 |
| Phase 4.1 Global Iteration 0 | 87371 |
| Phase 4.2 Global Iteration 1 | 19951 |
| Phase 9 校验 | **6656** |

上一轮同位置为 26400 → 1208 → 97 → … → 0（Iteration 0 即清零），Iteration 1 只有
163 → 0，全程 10.5 分。本轮 Iteration 0 的起点是上一轮的 3.3 倍，Iteration 1 起点
19951 仍比上一轮的 Iteration 0 起点低不了多少，单次全局迭代在 30 分钟量级，
累计 4 小时仍无法清零。路由器在 Iteration 0 就给出警告：

```
WARNING: [Route 35-447] Congestion is preventing the router from routing all nets.
The router will prioritize the successful completion of routing all nets over
timing optimizations.
```

布线结束时的路由器拥塞报告：

| 方向 | 区域 | Max Cong | 有效拥塞等级 |
|---|---|---:|---:|
| North | 16×16 | 92.645% | 5 |
| South | 32×32 | 98.4746% | 5 |
| East | 32×32 | 93.1555% | **6** |
| West | 16×16 | 96.6338% | 5 |

日志列出的前 10 个重叠节点全部位于 `INT_*_X53..X75 / Y67..Y99`，即 MAC 阵列所在的
区域；这些节点列出的 50 条互不相同的冲突网络**全部**是
`u_bsc_accel_v2/g_w4.u_dsp_mac_array/g_rows[*].g_columns[*].u_acc/sums[*]`。
日志只给出前 10 个节点（每节点最多 5 条信号），因此这不代表全部 5938 条冲突网络，
但没有任何一条被列出的冲突网络属于结果读出、操作数存储或前端。

## 时序

| 阶段 | Setup WNS | Setup TNS | Setup 失败端点 | Hold WHS | Hold THS | Hold 失败端点 |
|---|---:|---:|---:|---:|---:|---:|
| `opt` | -1.063 | -81.134 | 141 | -0.414 | -2847.147 | 69147 |
| `placed` | -0.935 | -5473.176 | 15769 | -0.489 | -1432.319 | 47043 |
| `physopt` | **-0.907** | **-5603.948** | **15794** | -0.489 | -1432.283 | 47042 |
| `routed` | — | — | — | — | — | — |

单位 ns。布线未完成，没有布线后数字。

hold 的 -0.489 ns 与前三轮完全相同，仍是 `set_input_delay -min 0` 产生的输入端口
路径（`imem_data[*]` → `instruction_q_reg[*]/D`），与 RTL 改动无关。

## 与上一轮（`rst` 扇出 90805）的对照

两轮的约束、变体、profile、工具版本与实现策略都相同，只差 `5118501` 和 `2f6bf84`。
左侧取自 [../npu_grouped_qparam_5ns/README.md](../npu_grouped_qparam_5ns/README.md)。

| 指标 | 上一轮 `1057ea7` | 本轮 `2f6bf84` | 变化 |
|---|---:|---:|---:|
| 可布网络 | 199543 | 193976 | -5567 |
| 已布通网络 | 199543（全部） | 188038（96.9%） | **未完成** |
| `opt` Setup WNS | -1.063 | -1.063 | 0 |
| `placed` Setup WNS | -2.932 | **-0.935** | **+1.997** |
| `placed` Setup 失败端点 | 89419 | **15769** | -73650 |
| `physopt` Setup WNS | -2.624 | **-0.907** | **+1.717** |
| `physopt` Setup TNS | -76487.799 | **-5603.948** | -70883.851 |
| `physopt` Setup 失败端点 | 89295 | **15794** | -73501 |
| `physopt` Hold WHS | -0.489 | -0.489 | 0 |
| `routed` Setup WNS | -2.442 | 无（布线失败） | — |
| Slice LUTs（`placed`） | 131878 | 132960 | +1082 |
| Slice Registers（`placed`） | 118986 | 114133 | -4853 |
| SRL16E | 1032 | **2744** | **+1712** |
| LUT as Memory（`placed`） | 2756 | **4464** | **+1708** |
| DSP48E1 | 340 | 340 | 0 |
| CARRY4 | 16737 | 16737 | 0 |

`opt` 阶段两轮完全相同（-1.063 ns / 141 端点 / -81.134 ns），符合预期：`opt_design`
用理想互连估算，清零寄存器的分组方式不改变逻辑级数。全部收益出现在布局之后。

### 目标达成：MAC 阵列完全退出关键路径

`physopt_paths.rpt` 的最差 10 条 setup 路径：

| 轮次 | 起点 | 终点 | slack |
|---|---|---|---:|
| 上一轮 | `rst` | `g_w4.u_dsp_mac_array/g_rows[6].g_columns[6].u_acc/g_row[0].g_col[2].g_soft.acc_reg[20]/R` 等 10 条 | -2.624 ~ -2.614 |
| 本轮 | `npu_cs_reg[3]/C` | `u_bsc_accel_v2/u_operand_store/qparam_mem_reg[93][25]/CE` 等 10 条 | -0.907 ~ -0.894 |

上一轮最差 10 条全部是 `rst` 到 MAC 阵列累加寄存器的复位端；本轮 10 条全部是
`npu_cs_reg[3]` 到操作数存储 QPARAM 存储体写使能，`rst` 与 MAC 阵列不再出现在其中。
按终点所属模块统计最差 10 条路径：

| 终点模块 | 上一轮 | 本轮 |
|---|---:|---:|
| `u_dsp_mac_array` | **10 / 10** | **0 / 10** |
| `u_operand_store` | 0 / 10 | **10 / 10** |

即 90805 扇出的清零网络已被拆成按组的分发树，上一轮的第一瓶颈消除。

### 新瓶颈：QPARAM 存储体写使能

本轮最差路径（`physopt_timing.rpt`）：

```
Slack:        -0.907 ns   (required 5.074 - arrival 5.981)
Source:       npu_cs_reg[3]/C
Destination:  u_bsc_accel_v2/u_operand_store/qparam_mem_reg[93][25]/CE
Data path:    5.444 ns = logic 0.481 (8.8%) + route 4.963 (91.2%)
Logic levels: 6  (LUT2=2 LUT5=1 LUT6=3)
```

路径明细中最长的两段网络：

```
net (fo=707,  estimated)   0.354 ns   u_bsc_accel_v2/u_job_controller/rst
net (fo=30,   estimated)   2.520 ns   u_operand_store/qparam_mem[127][127]_i_2_n_0
```

即控制器的 `rst` 扇出 707，经 `load_enable` 进入 QPARAM 存储体，最后一段是一个
扇出 30、被复制成多个 LUT6 的写使能优先级链。由于布线未完成，这里的 route 延迟
是布局后的估算值，实际布线后通常还会恶化。

## 资源变化与 SRL 推断

清零寄存器本身的代价应当很小：`dse/result_reader/README.md` 记录 P8/C256 在 RTL 中
有 172 个清零寄存器。但实测寄存器减少 4853 个、SRL16E 增加 1712 个，需要用层次资源
（`placed_hier.rpt`）逐实例核对。

按实例类型的分布（`placed_hier.rpt`，SRL 列为 SRL16E，FF 列为 Slice Registers）：

| 实例 | 数量 | 上一轮 SRL / FF | 本轮 SRL / FF | ΔSRL | ΔFF |
|---|---:|---:|---:|---:|---:|
| `...u_acc`（常规列） | 340 | 3 / 201 | 3 / 198 | 0 | -1020 |
| `...u_acc`（尾列） | 4 | 3 / 73 | 3 / 67 | 0 | -24 |
| `...u_tile`（常规列） | 340 | **0 / 79** | **5 / 69** | **+1700** | -3400 |
| `...u_tile`（尾列） | 4 | **0 / 61** | **3 / 55** | **+12** | -24 |
| 合计 | 688 | | | **+1712** | **-4468** |

阵列级实测为 SRL16E 1032 → 2740（+1708）、FF 95740 → 91444（-4296）。上一轮的
1032 恰好等于 344 个 `u_acc` 各 3 个，即改动前的阵列 SRL 全部来自累加器；本轮
新增的 1708 与 `u_tile` 的 1712 只差 4 个，说明增量几乎全部来自 `u_tile`。

寄存器方面，四类实例合计为 95736 → 91268（-4468），与阵列级的 95740 → 91444
（-4296）相比，差值由 +4 变为 +176，即阵列内多出 **172** 个寄存器。这与
`dse/result_reader/README.md` 记载的"P8/C256 在 RTL 中有 172 个清零寄存器，完整组
覆盖 384 个 ACC32 存储位"完全一致，说明清零寄存器确实被综合出来，且没有附带额外
的寄存器开销。

因此寄存器减少的实际原因是 `5118501` 去掉 `d_q/mag_q/sign_*/neg_*/active_*` 的复位后，
`bg_pe_tile` 中 `sign_q→sign_m→sign_p`、`neg_q→neg_m→neg_p`、`active_m→active_p`
三组纯移位链被推断成 SRL16E：常规列每实例 5 个（`R=2` 与 `C=2` 时 2+2+1），尾列
3 个。340×5 + 4×3 = 1712，与实测增量完全对应。这是 `5118501` 的副作用，不是清零
寄存器的设计意图。

## 布局拥塞

`placed_congestion.rpt`（`report_design_analysis -congestion`）：

| 方向 | 上一轮 | 本轮 |
|---|---|---|
| North | 104%（等级 3） | **112%（等级 5）** |
| East | 123%（等级 4） | **153%（等级 5）** |
| South | 101%（等级 5） | **145%（等级 4）** |
| West | 104%（等级 2） | **119%（等级 5）** |

三个方向同时升到等级 5，East 峰值 153%。窗口主导单元：North/East/West 都是
`g_w4.u_dsp_mac_array`（占窗口 79%–81%），只有 South 是 `u_operand_store`（65%）。
窗口内的构成（East）：LUT 87%、Flop 32%、DSP 21%、MUXF 10%、SRL 7%。

SRL 只能映射到 SLICEM，而 SLICEM 在器件中是固定分布的列资源。1712 个新增 SRL 全部
落在 MAC 阵列这片区域（阵列窗口 SRL 占比 6%–7%），占用原本可放寄存器的 SLICEM
slice，把累加器与乘积寄存器挤到更远的 slice，同时让 `sums` 网络变长、集中。
这与布线失败时日志列出的 50 条冲突网络全部落在 `u_acc/sums[*]` 上的现象一致。

**需要说明的是，这只是与数据吻合的机制解释，尚未用对照实验证明。**确认方法是保持
其余改动不变、在 `bg_pe_tile` 对三组移位链加 `(* srl_style = "register" *)`，让
SRL16E 回到 1032，再看布局拥塞与布线是否回到上一轮水平。本轮未做该实验。

## 功能验证

整核 W4 功能仿真（VCS，`sim_board/w4/tb_npu_w4.sv`，8/8 通过，`REGRESSION_FAIL=0`）：

| 用例 | 累加器后端 | skip | 结果 |
|---|---|---|---|
| `npu_fabric_skip` | fabric | 开 | PASS cycles=5534 zero_groups=128 skipped=128 weights=128 outputs=2048 |
| `npu_fabric_dense` | fabric | 关 | PASS cycles=5662 zero_groups=128 skipped=0 weights=256 outputs=2048 |
| `npu_dspacc_skip` | DSP48E1 | 开 | PASS cycles=5534 zero_groups=128 skipped=128 weights=128 outputs=2048 |
| `npu_dspacc_dense` | DSP48E1 | 关 | PASS cycles=5662 zero_groups=128 skipped=0 weights=256 outputs=2048 |
| `tb_acc_dsp` | DSP48E1 原语累加器 | — | PASS |
| `reader` P8/C256、P4/C48、P2/C16 | 三个读出变体 | — | PASS |

四个 NPU 用例的 `STATE`/`LOAD`/`EVENT` 输出与上一轮（`1057ea7`）的日志逐行一致，
包括每个事件的起止拍。因此按组清零的改造没有改变任何 job 的时序与输出。

新增定向测试 `sim_board/w4/tb_w4_clear.sv` 直接驱动
`dsp_mac_array_w4 #(.GROUP_ACC_CLEAR(1))`，覆盖连续 job、全跳过 job（必须读出零累加
值）、START 预置，以及流水各级中止（含与 START 同拍）。四个 profile 全部通过：

| profile | DSP ACC32 | 结果 |
|---|---|---|
| P=4 C=16 | 0 | `W4_CLEAR_PASS P=4 C=16 DSP_ACC=0` |
| P=4 C=16 | 1 | `W4_CLEAR_PASS P=4 C=16 DSP_ACC=1` |
| P=8 C=256 | 0 | `W4_CLEAR_PASS P=8 C=256 DSP_ACC=0` |
| P=8 C=256 | 1 | `W4_CLEAR_PASS P=8 C=256 DSP_ACC=1` |

UVM 单元：`v2_job_controller_test`（494 次 DUT 检查）与
`v2_job_controller_completion_test` 均 PASS，`UVM_ERROR 0`、`UVM_FATAL 0`。

## 已知问题

### 1. UVM 单元构建缺少 BRAM 源文件（既有）

`python3 sim_v2/run.py uvm --sim vcs --target units` 在该分支任何提交上都无法完成
elaboration：`sim_v2/filelists/units.f` 未列出 `rtl_v2/memory/bram_sdp_128*.v`，而
`sim_v2/tb/rtl_v2_compile.sv` 引入的 `operand_store.v` 实例化 6 个 `bram_sdp_128`。
已在 `f2990ce` 上用 `git worktree` 复现同样的错误，确认不是本轮引入。本轮结果是在
编译命令中追加三个 BRAM 源文件后取得的。

### 2. UVM 单元套件不编译本轮改动的模块（本轮发现）

`sim_v2/tb/rtl_v2_compile.sv` 与 `sim_v2/filelists/units.f` 对 `bg_pe_tile` 和
`dsp_mac_array_w4` 的引用数都是 0：

```bash
grep -c 'bg_pe_tile\|dsp_mac_array_w4' sim_v2/tb/rtl_v2_compile.sv sim_v2/filelists/units.f
# sim_v2/tb/rtl_v2_compile.sv:0
# sim_v2/filelists/units.f:0
```

即 UVM 单元回归没有覆盖 `5118501`/`2f6bf84` 改动的任何模块，`v2_job_controller_test`
的通过只说明 `start_next` 的导出没有破坏控制器自身。本轮对改动模块的功能覆盖完全
依赖 `tb_npu_w4`（整核）和 `tb_w4_clear`（定向），二者都是 VCS 直跑，不在 UVM 套件内。

## 结论边界

- 本目录证明的是：`2f6bf84` 的按组清零寄存器把 `rst` 派生的 90805 扇出网络拆成
  分组分发树，MAC 阵列从 `phys_opt_design` 的最差 10 条 setup 路径中完全消失
  （上一轮占 10/10，本轮占 0/10），setup WNS 由
  -2.624 ns 改善到 -0.907 ns，TNS 由 -76487.799 ns 改善到 -5603.948 ns，失败端点
  由 89295 降到 15794；同时 172 个清零寄存器在层次资源中可精确核对，
  功能回归与定向测试全部通过。
- 本目录**不**证明该轮实现可用：`route_design` 因拥塞失败，没有布线后时序，
  5 ns 目标是否可达在本轮无法判定。
- 本目录**不**证明 SRL 推断就是拥塞的唯一原因。数据上 SRL16E +1712 与实例级合计
  完全吻合、`LUT as Memory` +1708、日志列出的 50 条冲突网络全部是 `u_acc/sums[*]`、
  拥塞窗口由 MAC 阵列主导，这些都指向该机制，但缺少
  `(* srl_style = "register" *)` 的对照实验。
- hold 的 -0.489 ns 全部来自输入端口路径，是 `set_input_delay -min 0` 的结果；
  寄存器到寄存器 hold 在上一轮实测为 +0.049 ns（MET），本轮无布线后数据。
- 只覆盖一个变体（`grouped_pipe`）、一个 profile（P8/C256、fabric ACC32）与
  OOC 综合。DSP ACC32 后端、其他 P/C 组合与整板顶层未覆盖。
