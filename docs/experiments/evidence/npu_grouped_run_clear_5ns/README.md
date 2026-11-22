# RUN 清零寄存后整核 npu_core + grouped_pipe 的 5 ns 布局布线证据

本目录保存 2026-11-22 在 `gpupro6000a` 上对整核 `npu_core`（P8/C256、fabric ACC32、
器件 `xc7vx690tffg1761-2`、目标 5 ns）执行的 OOC 综合与完整布局布线的原始报告。
读出结构为分组流水实现（`READER_DSE_TOP` + `READER_DSE_GROUPED`），
与 [../npu_grouped_reader_5ns/README.md](../npu_grouped_reader_5ns/README.md)
记录的那一轮相同，唯一差别是本轮包含 `dd6f7e3`
（Register the NPU RUN clear during the first instruction fetch）。

该提交把 `npu_core` 的子模块清零从组合的 `run_valid && run_ready` 改为寄存后的
`run_clear_q`，并在 `S_IDLE` 中改用 `run_fire` 判定接受。上一轮的最差 setup 路径
正是外部输入 `run_valid` 当拍穿透到读出使能与 MAC 复位，本目录用于量化该改动的效果。

工具为 Vivado 2018.3。源码为 `docs/bsc-dsp-v2-spec` 分支 `dd6f7e3`。报告都是工具
直接输出，未做编辑；本文中的数字可在对应文件里逐项核对。

## 运行方式

```bash
repo="$PWD"
out="$repo/build/npu_grouped_fix_5ns"
mkdir -p "$out" && cd "$out"
vivado -mode batch -source "$repo/dse/result_reader/implement.tcl" \
  -tclargs npu grouped_pipe
```

约束与上一轮相同，来自 `dse/result_reader/clock.xdc`：5.000 ns、0.200 ns
不确定度、输入/输出延迟 1.000/0.000 ns。`config.txt` 是脚本写出的实际配置快照：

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
| `opt_timing.rpt` / `opt_util.rpt` | `opt_design` 后时序与资源 |
| `placed_timing.rpt` / `placed_util.rpt` | `place_design` 后时序与资源 |
| `placed_congestion.rpt` | 布局器报告的拥塞窗口 |
| `physopt_timing.rpt` | `phys_opt_design` 后时序 |
| `route_status.rpt` | 布线状态 |
| `routed_timing.rpt` / `routed_paths.rpt` / `routed_util.rpt` | 布线后时序、最差 10 条路径、资源 |

未提交：`*_hier.rpt`、中间阶段的 `*_paths.rpt`、`console.log`、`vivado.log`。

## 阶段耗时

| 阶段 | 起止 | 耗时 |
|---|---|---:|
| `synth_design` | 17:13:58 → 17:19:58 | 6 分 |
| `opt_design` | 17:19:58 → 17:21:59 | 2 分 |
| `place_design` | 17:21:59 → 18:21:03 | 59 分 |
| `phys_opt_design` | 18:21:03 → 18:32:34 | 11.5 分 |
| `route_design` | 18:32:34 → 18:41:05 | 8.5 分 |
| **总计** | 17:13:29 → 18:41:35 | **1 小时 28 分** |

## 布线结果

```
# of routable nets..................... : 199785
    # of fully routed nets............. : 199785
    # of nets with routing errors...... :      0
```

可布 199785 条，全部布通，路由错误为零。相对上一轮的 199676 增加 109 条，来自
`run_clear_q` 及其扇出复制带来的额外单元。脚本对这三项有硬性检查，因此
`state.txt` 的 `complete` 同时意味着布通性已校验。

## 时序

| 阶段 | Setup WNS | Setup TNS | Setup 失败端点 | Hold WHS | Hold THS | Hold 失败端点 |
|---|---:|---:|---:|---:|---:|---:|
| `opt` | -1.063 | -81.134 | 141 | -0.414 | -2830.866 | 66977 |
| `placed` | -2.659 | -64341.693 | 81818 | -0.489 | -2207.436 | 51199 |
| `physopt` | -2.188 | -44545.624 | 67949 | -0.489 | -2207.433 | 51199 |
| `routed` | **-1.882** | -63489.606 | 103934 | -0.489 | -1345.272 | 3891 |

单位 ns。脉冲宽度违例为零（`PW` 1.732 ns 余量）。

5 ns 目标仍未达到：布线后 setup 最差 slack 为 -1.882 ns，即当前实现可跑周期约
6.88 ns（约 145 MHz）。

## 与上一轮（无 RUN 清零寄存）的对照

两轮的约束、变体、profile 与工具版本都相同，只差 `dd6f7e3`。下表左侧取自
[../npu_grouped_reader_5ns/README.md](../npu_grouped_reader_5ns/README.md)。

| 指标 | 上一轮 | 本轮 | 变化 |
|---|---:|---:|---:|
| 可布网络 | 199676 | 199785 | +109 |
| 已布通网络 | 199676 | 199785 | 全部布通 |
| `opt` Setup WNS | -1.063 | -1.063 | 0 |
| `placed` Setup WNS | -2.742 | **-2.659** | +0.083 |
| `physopt` Setup WNS | -2.616 | **-2.188** | +0.428 |
| `routed` Setup WNS | -2.380 | **-1.882** | **+0.498** |
| `routed` Setup TNS | -81432.780 | **-63489.606** | +17943（22%） |
| `routed` Hold WHS | -0.489 | -0.489 | 0 |
| `routed` Hold 失败端点 | 3198 | 3891 | +693 |
| `place` 耗时 | 44 分 | 59 分 | +15 分 |

综合与 `opt` 阶段完全不变，说明改动不影响逻辑规模；改善全部来自布局与物理优化阶段，
其中 `phys_opt` 的 0.428 ns 最明显——上一轮外部输入当拍穿透到大面积使能/复位网络，
物理优化没有作用空间。

资源（`opt_util.rpt`）：

| 资源 | 上一轮 | 本轮 | 变化 |
|---|---:|---:|---:|
| Slice LUTs | 131665 | 131678 | +13 |
| Slice Registers | 117916 | 117917 | +1 |
| DSP48E1 | 340 | 340 | 0 |
| CARRY4 | 16737 | 16737 | 0 |
| SRL16E | 1032 | 1032 | 0 |
| Block RAM Tile | 38.5 | 38.5 | 0 |
| Bonded IOB | 0 | 0 | 0 |

布局后（`placed_util.rpt`）为 131651 LUT / 119119 FF。读出模块自身
（`placed_hier.rpt` 中的 `u_result_reader`）与上一轮相同：21696 LUT / 2424 FF。

拥塞（`placed_congestion.rpt`）：

| 方向 | 上一轮 | 本轮 |
|---|---|---|
| North | 106%（等级 1） | **111%（等级 4）** |
| East | 100%（等级 3） | **112%（等级 2）** |
| South | 111%（等级 3） | **106%（等级 1）** |
| West | 118%（等级 4） | **111%（等级 2）** |

峰值从 118% 降到 112%，但 North 方向的等级从 1 升到 4。整体仍远低于导致上一版
生产读出布线失败的 136% / 等级 6。

## 关键路径

上一轮最差的两条路径都以顶层输入端口 `run_valid` 为起点：

```
-2.380 ns  run_valid -> g_groups.local_word_q_reg[*]/CE      (扇出 2104, 3.607 ns)
-2.324 ns  run_valid -> g_w4.u_dsp_mac_array/.../products_reg[*]/R
```

本轮这两条消失。新的最差路径（`routed_timing.rpt`）：

```
Slack:        -1.882 ns
Source:       u_bsc_accel_v2/u_job_controller/check_channel_q_reg[2]_rep__3/C
Destination:  u_bsc_accel_v2/u_job_controller/FSM_onehot_job_cs_reg[5]/CE
Data path:    6.419 ns = logic 0.992 (15.5%) + route 5.427 (84.5%)
Logic:        8 levels (LUT6=4, MUXF7=2, MUXF8=2)
```

起点从输入端口变成内部寄存器，这是清零寄存生效的直接证据。该路径仍在
`u_job_controller` 内部，最高扇出网络为
`check_channel_q_reg[2]_rep__3_n_0`（118 个负载，1.838 ns），不再是上一轮的 2104。

`routed_paths.rpt` 的最差 10 条路径已经分散到四个位置：

| 条数 | Slack | 终点 |
|---:|---:|---|
| 1 | -1.882 | `u_job_controller/FSM_onehot_job_cs_reg[5]/CE` |
| 2 | -1.790 / -1.705 | `u_result_reader/g_groups.local_word_q_reg[*][*]/D` |
| 1 | -1.688 | `g_w4.u_dsp_mac_array/g_rows[2].g_columns[171].u_acc/.../g_soft.acc_reg[29]/D` |
| 6 | -1.684 | `u_operand_join/slot_weight_q_reg_0_3_444_449/RAM*/WE` |

`local_word_q_reg` 的违例点从上一轮的 `/CE` 变成 `/D`，说明使能网络不再是瓶颈，
数据选择成为新的局部限制。`u_operand_join` 的 6 条共享写使能网络，终点是分布式 RAM（`RAMD32`）的 WE 引脚，
是集中度最高的一处。

## 功能验证

改动后按三种方式验证，全部通过。

整核 W4 功能仿真（VCS，`sim_board/w4/tb_npu_w4.sv`，含新增的 `child_rst` 断言）：

| 用例 | 累加器后端 | skip | 结果 |
|---|---|---|---|
| `npu_fabric_skip` | fabric | 开 | PASS cycles=5534 skipped=128 weights=128 outputs=2048 |
| `npu_fabric_dense` | fabric | 关 | PASS cycles=5662 skipped=0 weights=256 outputs=2048 |
| `npu_dspacc_skip` | DSP48E1 | 开 | PASS cycles=5534 skipped=128 weights=128 outputs=2048 |
| `npu_dspacc_dense` | DSP48E1 | 关 | PASS cycles=5662 skipped=0 weights=256 outputs=2048 |

新增断言检查三点：接受 RUN 的当拍 `child_rst` 为 0、下一拍 `child_rst` 为 1 且与
首条取指（`imem_en=1`、`imem_addr=0`）同拍、再下一拍回落为 0。

逐行比对 `STATE`/`LOAD`/`EVENT` 输出，两组与改动前的日志**完全一致**，包括
`STATE 9` 的 2482/2610 和每个事件的首末拍。因此该改动只影响时序结构，不改变
周期数与流水延迟。

单元回归：

| 用例 | profile / 范围 | 结果 |
|---|---|---|
| `tb_acc_dsp` | DSP48E1 原语累加器 | PASS |
| `tb_reader` | P8/C256，三个读出变体 | PASS |
| `tb_reader` | P4/C48，三个读出变体 | PASS |
| `tb_reader` | P2/C16，三个读出变体 | PASS |

`tb_reader` 用同一组输入并行驱动生产版 `result_reader` 与 `dse_reader`
（`GROUPED=0`/`1`），逐拍比对完整 154 位 payload、反压持稳、`reader_empty` 时序、
事务计数与首拍延迟。

## 复现功能验证

VCS 需要 Xilinx UNISIM 才能解析 `DSP48E1`。`+define+BG_PE_BEHAVIORAL` 是必需的：
`rtl/bg_pe/bg_pe_dsp.sv` 用 `` `ifdef BG_PE_BEHAVIORAL `` 选择行为模型，缺这个宏会
去绑定 `DSP48E1` 原语。

```bash
XIL=$XILINX_VIVADO/data/verilog/src
vcs -full64 -sverilog -timescale=1ns/1ps -Mdir=obj \
  +incdir+rtl_v2 +define+DBG_PE_BEHAVIORAL +define+BG_PE_BEHAVIORAL \
  +define+V2_P=8 +define+V2_C=256 +define+V2_W4_DSP_ACC=0 +define+PROFILE_SKIP=1 \
  +define+PROFILE_K=64 +define+PROFILE_WORDS=804 +define+PROFILE_DEST=10816 \
  -f rtl_board/filelist.f sim_board/w4/tb_npu_w4.sv \
  -top tb_npu_w4 -o simv
```

DSP 累加器后端（`V2_W4_DSP_ACC=1`）额外需要 unisims 与 `glbl`：

```bash
vcs -full64 -sverilog -timescale=1ns/1ps -Mdir=obj \
  -y "$XIL/unisims" +libext+.v ... tb_npu_w4.sv "$XIL/glbl.v" \
  -top tb_npu_w4 -top glbl -o simv
```

缺少 `-top glbl` 会报 `Error-[XMRE]`：UNISIM 的 `DSP48E1` 含
`assign GSR = glbl.GSR`。

## 后续轮次

本轮的后续提交 `1057ea7` 把 `job_controller` 的 QPARAM 检查改为预取加寄存校验，
并给分组读出的每个 32 字组各配一个 5 位地址计数器，消除了本目录指出的
`check_channel_q` 到状态机使能、以及 `local_word_q_reg` 数据端两条路径。
同一约束下的实现结果记录在
[../npu_grouped_qparam_5ns/README.md](../npu_grouped_qparam_5ns/README.md)：
两处路径都不再进入最差 10 条，但布线后 setup WNS 从 -1.882 ns 变为 -2.442 ns，
因为原本被这两条盖住的 `rst` 分发路径（扇出 90805）浮出水面。

## 结论边界

- 本目录证明的是：把 NPU 的子模块清零从组合的 `run_valid && run_ready` 改为寄存后的
  `run_clear_q` 后，整核仍可布线（199785/199785，零错误），布线后 setup WNS 从
  -2.380 ns 改善到 -1.882 ns，TNS 改善 22%，且功能与周期数完全不变。
- 本目录不证明 5 ns 收敛。剩余差距集中四处：`job_controller` 的
  `check_channel_q` 到状态机使能、`u_operand_join` 分布式 RAM 的写使能、
  `g_soft.acc_reg`（fabric 尾部列），以及 `local_word_q_reg` 的数据端。
- 布局后拥塞在 North 方向从等级 1 升到 4，说明改善 WNS 的代价部分转移到局部布线资源。
- 只覆盖一个变体、一个 profile。其他 P/C 组合、DSP ACC32 后端与整板顶层未覆盖。
