# QPARAM 流水与分组读地址寄存后整核 npu_core + grouped_pipe 的 5 ns 证据

本目录保存 2026-11-22 在 `gpupro6000a` 上对整核 `npu_core`（P8/C256、fabric ACC32、
器件 `xc7vx690tffg1761-2`、目标 5 ns）执行的 OOC 综合与完整布局布线的原始报告。
读出结构为分组流水实现（`READER_DSE_TOP` + `READER_DSE_GROUPED`），与
[../npu_grouped_run_clear_5ns/README.md](../npu_grouped_run_clear_5ns/README.md)
记录的那一轮相同，唯一差别是本轮包含 `1057ea7`
（Pipeline QPARAM checks and localize grouped reader addresses）。

该提交做了两处 RTL 改动：`job_controller` 的 QPARAM 检查改为预取加寄存校验，
分组读出把共享的 9 位 lane 索引换成每组本地 5 位计数器。上一轮的最差路径正是
`u_job_controller` 的 `check_channel_q` 到状态机使能，以及
`u_result_reader/g_groups.local_word_q_reg`。本目录用于量化这两处改动的效果。

工具为 Vivado 2018.3。源码为 `docs/bsc-dsp-v2-spec` 分支 `1057ea7`。报告都是工具
直接输出，未做编辑；本文中的数字可在对应文件里逐项核对。

## 运行方式

```bash
repo="$PWD"
out="$repo/build/npu_grouped_qparam_5ns"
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

`1057ea7` 起 `implement.tcl` 在 `scope=npu` 完成布线后会额外调用
`dse/result_reader/routed_endpoints.tcl`，产出本目录的两项诊断文件。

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
| `routed_timing.rpt` / `routed_paths.rpt` / `routed_util.rpt` | 布线后时序、最差 10 条 setup 路径、资源 |
| `routed_failing_endpoints.csv` | 布线后按目标模块统计的 setup/hold 违例端点 |
| `routed_hold_reg_to_reg.rpt` | 寄存器到寄存器的最差 20 条 hold 路径 |
| `routed_hold_input_to_reg.rpt` | 输入端口到寄存器的最差 20 条 hold 路径 |

未提交：`*_hier.rpt`、中间阶段的 `*_paths.rpt`、`console.log`、`vivado.log`。

## 阶段耗时

| 阶段 | 起止 | 耗时 |
|---|---|---:|
| `synth_design` | 20:13:49 → 20:20:20 | 6.5 分 |
| `opt_design` | 20:20:20 → 20:22:20 | 2 分 |
| `place_design` | 20:22:20 → 21:03:53 | 41.5 分 |
| `phys_opt_design` | 21:03:53 → 21:14:24 | 10.5 分 |
| `route_design` | 21:14:24 → 21:24:55 | 10.5 分 |
| **总计** | 20:13:29 → 21:25:25 | **1 小时 12 分** |

比上一轮的 1 小时 28 分快 16 分钟，主要来自布局（59 分 → 41.5 分）。

## 布线结果

```
# of routable nets..................... : 199543
    # of fully routed nets............. : 199543
    # of nets with routing errors...... :      0
```

可布 199543 条，全部布通，路由错误为零。相对上一轮的 199785 减少 242 条。

## 时序

| 阶段 | Setup WNS | Setup TNS | Setup 失败端点 | Hold WHS | Hold THS | Hold 失败端点 |
|---|---:|---:|---:|---:|---:|---:|
| `opt` | -1.063 | -81.134 | 141 | -0.414 | -2830.830 | 66978 |
| `placed` | -2.932 | -78541.540 | 89419 | -0.489 | -1852.146 | 49015 |
| `physopt` | -2.624 | -76487.799 | 89295 | -0.489 | -1852.887 | 49010 |
| `routed` | **-2.442** | -109710.563 | 129128 | -0.489 | -1076.867 | 3162 |

单位 ns。脉冲宽度违例为零（`PW` 1.732 ns 余量）。

5 ns 目标未达到：布线后 setup 最差 slack 为 -2.442 ns，即当前实现可跑周期约
7.44 ns（约 134 MHz）。

## 与上一轮（无 QPARAM 流水、共享 lane 索引）的对照

两轮的约束、变体、profile 与工具版本都相同，只差 `1057ea7`。左侧取自
[../npu_grouped_run_clear_5ns/README.md](../npu_grouped_run_clear_5ns/README.md)。

| 指标 | 上一轮 | 本轮 | 变化 |
|---|---:|---:|---:|
| 可布网络 | 199785 | 199543 | -242 |
| 已布通网络 | 199785 | 199543 | 全部布通 |
| `opt` Setup WNS | -1.063 | -1.063 | 0 |
| `placed` Setup WNS | -2.659 | **-2.932** | -0.273 |
| `physopt` Setup WNS | -2.188 | **-2.624** | -0.436 |
| `routed` Setup WNS | -1.882 | **-2.442** | **-0.560** |
| `routed` Setup TNS | -63489.606 | **-109710.563** | 变差 73% |
| `routed` Hold WHS | -0.489 | -0.489 | 0 |
| `routed` Hold THS | -1345.272 | **-1076.867** | +20% |
| `routed` Hold 失败端点 | 3891 | **3162** | -729 |
| `place` 耗时 | 59 分 | 41.5 分 | -17.5 分 |

`opt` 阶段完全不变，说明两处改动在综合后的逻辑深度上没有可测差别；差异从布局开始
出现，并随阶段推进扩大。

资源（`opt_util.rpt`）：

| 资源 | 上一轮 | 本轮 | 变化 |
|---|---:|---:|---:|
| Slice LUTs | 131678 | 131927 | +249 |
| Slice Registers | 117917 | 118294 | +377 |
| DSP48E1 | 340 | 340 | 0 |
| CARRY4 | 16737 | 16737 | 0 |
| SRL16E | 1032 | 1032 | 0 |
| Block RAM Tile | 38.5 | 38.5 | 0 |
| Bonded IOB | 0 | 0 | 0 |

布局后（`placed_util.rpt`）为 131878 LUT / 118986 FF。
层次资源（`placed_hier.rpt`）：

| 模块 | 上一轮 | 本轮 | 变化 |
|---|---:|---:|---:|
| `u_job_controller` | 2477 LUT / 282 FF | 2389 LUT / 321 FF | -88 LUT / +39 FF |
| `u_result_reader` | 21696 LUT / 2424 FF | 22035 LUT / 2596 FF | +339 LUT / +172 FF |

`u_job_controller` 的 LUT 减少与寄存器增加符合"预取一份 QPARAM 加 last 标志"的预期；
`u_result_reader` 增加 172 FF，接近 64 组 × 5 位 = 320 位预期的一半，说明部分组的
计数器被综合合并或与原有寄存器共享。

拥塞（`placed_congestion.rpt`）：

| 方向 | 上一轮 | 本轮 |
|---|---|---|
| North | 111%（等级 4） | **104%（等级 3）** |
| East | 112%（等级 2） | **123%（等级 4）** |
| South | 106%（等级 1） | **101%（等级 5）** |
| West | 111%（等级 2） | **104%（等级 2）** |

四个方向的峰值更接近（101%–123%），但 East 的峰值从 112% 升到 123%，South 的等级
从 1 升到 5。热点窗口的主导单元仍为 `g_w4.u_dsp_mac_array`，占窗口 84%–91%。

## 两处改动都达到了目标

上一轮最差 10 条路径的位置在本轮全部消失：

| 上一轮最差路径 | 上一轮 slack | 本轮 |
|---|---:|---|
| `run_valid` → reader CE（已由 `dd6f7e3` 消除） | -2.380 | 不在 top-10 |
| `check_channel_q` → `FSM_onehot_job_cs_reg[5]/CE` | -1.882 | 不在 top-10 |
| `g_groups.local_word_q_reg[*][*]/D` | -1.790 / -1.705 | 不在 top-10 |

`routed_failing_endpoints.csv` 按模块给出精确分布，`u_job_controller` 从最差模块
降到只剩 259 个 setup 违例端点（最差 -1.749），`u_result_reader` 为 4352 个（最差
-2.203），都不再是全局最差点。

## 新瓶颈：`rst` 分发的扇出 90805 网络

布线后最差 setup 路径（`routed_timing.rpt`）：

```
Slack:        -2.442 ns
Source:       rst                                   (input port, 1.000 ns input delay)
Destination:  g_w4.u_dsp_mac_array/g_rows[6].g_columns[216].u_tile/
              g_output_row[1].g_output_col[1].products_reg[29]/R
Data path:    6.436 ns = logic 0.129 (2.0%) + route 6.307 (98.0%)
Logic:        3 levels (LUT2=2, LUT6=1)
```

路径明细中唯一的高延迟网络是 MAC 阵列的复位分发：

```
LUT2 g_rows[6].g_columns[255].u_acc_i_1/O
net (fo=90805, routed)   4.067 ns   g_rows[6].g_columns[216].u_tile/rst
```

即 `child_rst` 派生的清除信号同时驱动 90805 个负载，覆盖 344 个 tile 的乘积寄存器
与 fabric 尾列的累加寄存器。

`routed_paths.rpt` 的最差 10 条路径全部起点都是 `rst`：

| 条数 | Slack | 终点 |
|---:|---:|---|
| 8 | -2.442 ~ -2.436 | `.../u_acc/g_row[*].g_col[*].g_soft.acc_reg[*]/R` |
| 2 | -2.437 | `.../u_tile/g_output_row[*].g_output_col[*].products_reg[*]/R` |

终点是 FDRE 的同步复位端 `R`，逻辑本身正确；代价是布线，占 98%。这条路径上一轮
已经存在（上一轮最差 10 条中的 -1.688 即属此类），只是当时被 `run_valid` 与 reader
的路径盖住。本轮那两条消除后它成为最差点，并且由于 East 拥塞从 112% 升到 123%，
路由延迟进一步变长。

## 按模块的 setup 违例分布

`routed_failing_endpoints.csv`，各模块取每个违例端点的最差 slack：

| 模块 | 违例端点 | 最差 slack | 负 slack 总和 |
|---|---:|---:|---:|
| `g_w4.u_dsp_mac_array` | 100824 | -2.442 | -89974.592 |
| `u_operand_store` | 16869 | -2.025 | -10347.814 |
| `u_result_reader` | 4352 | -2.203 | -3897.143 |
| `u_operand_join` | 4243 | -1.806 | -3705.877 |
| `u_bsc_frontend` | 1346 | -1.633 | -695.828 |
| `npu_core`（顶层端口） | 676 | -1.947 | -530.189 |
| `u_job_controller` | 259 | -1.749 | -148.295 |
| `u_sparse_issue` | 233 | -1.282 | -154.239 |
| `u_pot_quantizer` | 176 | -1.226 | -99.881 |
| `u_softmax_row` | 150 | -1.504 | -156.529 |

setup 合计 129128 个端点，与 `routed_timing.rpt` 的 Failing Endpoints 一致。
MAC 阵列占 78% 的端点和 82% 的负 slack 总量，是唯一的主要来源。

hold 只有一行 `hold,npu_core,3162,-0.489,-1076.218`：全部 3162 个 hold 违例端点都
归到顶层 `npu_core`，即输入端口路径。

## hold 违例全部来自输入端口

`routed_hold_reg_to_reg.rpt` 的最差路径 slack 为 **+0.049 ns（MET）**，
`routed_hold_input_to_reg.rpt` 列出 20 条违例。所以本设计**寄存器到寄存器的 hold
全部满足**，3162 个 hold 违例全部是输入端口到寄存器。

最差 hold 路径（`routed_timing.rpt`）：

```
Slack:      -0.489 ns
Source:     imem_data[0]        (input port)
Dest:       instruction_q_reg[0]/D
Path type:  Hold (Min at Fast Process Corner)
```

这是 `dse/result_reader/clock.xdc` 里 `set_input_delay -clock dse_clk -min 0.000`
的产物：最小输入延迟为 0 允许数据与时钟同沿到达，而时钟树延迟 0.537 ns 必然产生
约 0.5 ns 的 hold 违例。三轮实验中这个数字始终为 -0.489 ns，与 RTL 改动无关。
真实板上输入由寄存器驱动时不会出现该违例，但若要以 OOC 结果做门禁，这条约束需要
按上游时钟关系重新设定。

## 功能验证

整核 W4 功能仿真（VCS，`sim_board/w4/tb_npu_w4.sv`）：

| 用例 | 累加器后端 | skip | 结果 |
|---|---|---|---|
| `npu_fabric_skip` | fabric | 开 | PASS cycles=5534 skipped=128 weights=128 outputs=2048 |
| `npu_fabric_dense` | fabric | 关 | PASS cycles=5662 skipped=0 weights=256 outputs=2048 |
| `npu_dspacc_skip` | DSP48E1 | 开 | PASS cycles=5534 skipped=128 weights=128 outputs=2048 |
| `npu_dspacc_dense` | DSP48E1 | 关 | PASS cycles=5662 skipped=0 weights=256 outputs=2048 |

四个用例的 `STATE`/`LOAD`/`EVENT` 输出与上一轮（`dd6f7e3`）的日志逐行一致，
包括 `STATE 9` 的 2482/2610 与每个事件的首末拍。因此 QPARAM 预取寄存虽然把校验
改为读已寄存的字，但没有改变 CHECK 阶段的拍数，也没有改变任何事件时序。

单元回归：

| 用例 | profile / 范围 | 结果 |
|---|---|---|
| `v2_job_controller_test` | UVM 单元，含延迟非法 QPARAM | PASS，`UVM_ERROR 0`、`UVM_FATAL 0` |
| `v2_job_controller_completion_test` | UVM 单元 | PASS，`UVM_ERROR 0`、`UVM_FATAL 0` |
| `tb_acc_dsp` | DSP48E1 原语累加器 | PASS |
| `tb_reader` | P8/C256、P4/C48、P2/C16 三个读出变体 | PASS |

`1057ea7` 在 `v2_control_memory_tests.svh` 中新增两个用例，验证预取寄存后的错误
排序与停止位置：把最后一个通道的 QPARAM 置为非法时必须在第 C 个通道才返回
`CODE_QPARAM`；把通道 2 起的 QPARAM 置为未初始化时必须在第 2 个通道就返回。
`bad_command` 的断言也从"`busy_cycles>0`"改为精确等于期望的检查拍数，因此这条
断言直接覆盖了预取是否多算拍数。

## 已知问题：UVM 单元构建缺少 BRAM 源文件

`python3 sim_v2/run.py uvm --sim vcs --target units` 在当前分支任何提交上都无法
完成 elaborated：

```
Error-[CFCILFBI] Cannot find cell in liblist
rtl_v2/memory/operand_store.v, 221
  Cell 'bram_sdp_128' cannot be found in liblist for binding instance
  'tb_units.dut_store.u_bram_sdp_128_sign'
```

`sim_v2/filelists/units.f` 未列出 `rtl_v2/memory/bram_sdp_128*.v`，而
`sim_v2/tb/rtl_v2_compile.sv` 只 include 了 `operand_store.v`，后者实例化 6 个
`bram_sdp_128`。用 `git worktree` 在上一提交 `f2990ce` 上执行同一命令得到完全相同
的错误，且 `git diff f2990ce..1057ea7` 未触及这两个文件，因此该缺口不是本轮引入。

本目录的单元测试结果是在编译命令中追加三个 BRAM 源文件后取得的，其余参数与
`run.py` 一致：

```bash
vcs -full64 -sverilog -timescale=1ns/1ps -ntb_opts uvm-1.2 \
  +define+SIM_V2_P=8 +define+SIM_V2_C=256 -f sim_v2/filelists/units.f \
  rtl_v2/memory/bram_sdp_128_model.v rtl_v2/memory/bram_sdp_128_ip.v \
  rtl_v2/memory/bram_sdp_128.v \
  -top tb_units -Mdir=<dir>/csrc -o <dir>/simv
```

修复只需在 `units.f` 加三行，或在 `rtl_v2_compile.sv` 加三个 `` `include `` 以与
其它 RTL 保持一致。

## 与相邻两轮的共同结论

三轮实验（`a8e3fa7`、`dd6f7e3`、`1057ea7`）在同一器件、同一约束、同一变体下均完成
布线，布线后 setup WNS 分别为 -2.380、-1.882、-2.442 ns。三次的最差路径依次是：

| 轮次 | 最差路径 | slack |
|---|---|---:|
| `a8e3fa7` | `run_valid` → reader 使能（扇出 2104）与 MAC 复位 | -2.380 |
| `dd6f7e3` | `check_channel_q` → `job_controller` 状态机使能 | -1.882 |
| `1057ea7` | `rst` → MAC 阵列复位端（扇出 90805） | -2.442 |

每轮消除当前瓶颈后，下一轮的瓶颈都是原本就存在、但被盖住的路径。当前还剩的
主要目标即 `child_rst` 的 90805 扇出。

## 结论边界

- 本目录证明的是：QPARAM 预取寄存与每组独立读地址计数器两处改动后，整核仍可布线
  （199543/199543，零错误），两处改动针对的路径都不再进入最差 10 条，
  `u_job_controller` 与 `u_result_reader` 都不再是全局最差点。
- 本目录不证明这两处改动改善了整体时序。布线后 setup WNS 从 -1.882 ns 变为
  -2.442 ns，TNS 从 -63489.606 ns 变为 -109710.563 ns。原因不是改动本身有问题，
  而是原本被盖住的 `rst` 分发路径浮出水面，同时 East 方向拥塞从 112% 升到 123%。
- hold 的 -0.489 ns 全部来自输入端口路径，是 `set_input_delay -min 0` 的结果，
  寄存器到寄存器 hold 的最差 slack 为 +0.049 ns。
- 只覆盖一个变体、一个 profile。其他 P/C 组合、DSP ACC32 后端与整板顶层未覆盖。

## 后续轮次

针对本轮定位的 `rst` 扇出 90805，`2f6bf84` 把累加器清零改为每两行、每六列共享一个
寄存器。该轮在 `phys_opt_design` 把 setup WNS 改善到 -0.907 ns，MAC 阵列完全退出
最差 10 条路径，但新增的 1712 个 SRL16E 使布局拥塞升到等级 5、`route_design` 未能
布通（5938 条网络冲突），因此没有布线后 WNS。见
[../npu_grouped_clear_5ns/README.md](../npu_grouped_clear_5ns/README.md)。
