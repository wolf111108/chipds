# 整核 npu_core + grouped_pipe 读出结构的 5 ns 布局布线证据

本目录保存 2026-11-22 在 `gpupro6000a` 上对整核 `npu_core`（P8/C256、fabric ACC32、
器件 `xc7vx690tffg1761-2`、目标 5 ns）执行的 OOC 综合与完整布局布线的原始报告。
读出结构使用 `dse/result_reader/reader_variants.sv` 的分组流水实现
（`READER_DSE_TOP` + `READER_DSE_GROUPED`，即 `READER_DSE_GROUPED` 选中的
`GROUPED=1` 分支）。

这是本设计在 VC709 5 ns 约束下第一次完成布线：全部可布网络布通，路由错误为零。

工具为 Vivado 2018.3。源码为 `docs/bsc-dsp-v2-spec` 分支 `a8e3fa7`。所有报告都是
工具直接输出，未做编辑；本文中的数字可在对应文件里逐项核对。

## 运行方式

单个点，从仓库根目录在空输出目录启动：

```bash
repo="$PWD"
out="$repo/build/npu_grouped_5ns"
mkdir -p "$out" && cd "$out"
vivado -mode batch -source "$repo/dse/result_reader/implement.tcl" \
  -tclargs npu grouped_pipe
```

`implement.tcl` 在 `scope=npu` 时选择 `npu_core` 顶层、读取 `rtl_board/filelist.f`，
把文件列表里的 `rtl_v2/output/result_reader.v` 替换成
`dse/result_reader/reader_variants.sv`，并强制 `V2_P=8`、`V2_C=256`、
`V2_W4_DSP_ACC=0`。约束来自 `dse/result_reader/clock.xdc`：5.000 ns、
0.200 ns 不确定度、输入/输出延迟 1.000/0.000 ns。

本目录的 `config.txt` 是脚本写出的实际配置快照：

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
| `config.txt` | 脚本写出的实际配置（顶层、变体、器件、周期、宏、线程） |
| `timeline.log` | 阶段切换与报告落盘时刻，由独立 watcher 记录 |
| `opt_timing.rpt` | `opt_design` 后 `report_timing_summary` |
| `opt_util.rpt` | `opt_design` 后扁平资源表 |
| `placed_timing.rpt` / `placed_util.rpt` | `place_design` 后时序与资源 |
| `placed_congestion.rpt` | 布局器报告的拥塞窗口（四向峰值与等级） |
| `physopt_timing.rpt` | `phys_opt_design` 后时序 |
| `route_status.rpt` | 布线状态，记录可布/已布通/错误网络数 |
| `routed_timing.rpt` | 布线后时序汇总与最差路径明细 |
| `routed_paths.rpt` | 布线后最差 10 条 setup 路径 |
| `routed_util.rpt` | 布线后扁平资源表 |

未提交：`*_hier.rpt`（各约 244 KB，层次资源表）、`*_paths.rpt` 中的中间阶段版本，
以及 `console.log`/`vivado.log`。它们都可由上面的命令重新生成。

## 阶段耗时

| 阶段 | 起止 | 耗时 |
|---|---|---:|
| `synth_design` | 12:40:21 → 12:46:21 | 6 分 |
| `opt_design` | 12:46:21 → 12:47:51 | 1.5 分 |
| `place_design` | 12:47:51 → 13:31:55 | 44 分 |
| `phys_opt_design` | 13:31:55 → 13:45:26 | 13.5 分 |
| `route_design` | 13:45:26 → 13:56:27 | 11 分 |
| **总计** | 12:39:55 → 13:56:27 | **1 小时 16 分** |

综合只用 6 分钟。作为对照，同一整核换用生产版 `result_reader` 时综合耗时 47 分 50 秒，
差别来自后者需要综合 65,536 bit `sum_tile` 的 2048:1 变量索引选择树。

## 布线结果

`route_status.rpt`：

```
# of logical nets.......................... : 377817
    # of nets not needing routing.......... : 178141
        # of internally routed nets........ : 176753
        # of nets with no loads............ :    894
        # of implicitly routed ports....... :    494
    # of routable nets..................... : 199676
        # of fully routed nets............. : 199676
        # of nets with routing errors...... :      0
```

可布 199676 条，全部布通，路由错误为零。脚本对这三项有硬性检查，任一项不满足就写
`error.txt` 并以非零状态退出，因此 `state.txt` 的 `complete` 同时意味着布通性已校验。

## 时序

| 阶段 | Setup WNS | Setup TNS | Setup 失败端点 | Hold WHS | Hold THS | Hold 失败端点 |
|---|---:|---:|---:|---:|---:|---:|
| `opt` | -1.063 | -82.709 | 146 | -0.414 | -2830.443 | 66982 |
| `placed` | -2.742 | -79619.807 | 92311 | -0.489 | -1910.605 | 49893 |
| `physopt` | -2.616 | -77030.731 | 91160 | -0.489 | -1911.161 | 49861 |
| `routed` | **-2.380** | -81432.780 | 113456 | -0.489 | -1098.198 | 3198 |

单位 ns。脉冲宽度违例为零（`PW` 1.732 ns 余量）。

5 ns 目标未达到：布线后 setup 最差 slack 为 -2.380 ns，即当前实现可跑周期约
7.38 ns（约 135 MHz）。这一结论只对本轮约束与这一版 netlist 成立。

资源（`opt_util.rpt`，`opt_design` 后）：

| 资源 | 用量 | 总量 | 占比 |
|---|---:|---:|---:|
| Slice LUTs | 131665 | 433200 | 30.39% |
| Slice Registers | 117916 | 866400 | 13.61% |
| DSP48E1 | 340 | 3600 | 9.44% |
| CARRY4 | 16737 | — | — |
| SRL16E | 1032 | — | — |
| Block RAM Tile | 38.5 | 1470 | 2.62% |
| Bonded IOB | 0 | 850 | 0.00% |

布局后（`placed_util.rpt`）为 131655 LUT / 118807 FF。OOC 模式下 IOB 为 0 是预期结果，
与 `docs/experiments/evidence/w4_acc_timing/place_route_fabric/utilization.rpt` 一致。

读出模块自身在整核里的层次资源（`placed_hier.rpt` 中的 `u_result_reader`）为
21696 LUT / 2441 FF；同一报告口径下生产版读出结构为 20303 LUT / 87 FF。
分组流水在整核里净增约 1393 LUT 与 2354 FF，与独立读出 DSE 中
`global_mux` → `grouped_pipe` 的 20382→21782 LUT、169→2422 FF 一致。

## 拥塞

`placed_congestion.rpt`，布局器报告的峰值窗口：

| 方向 | 等级 | 峰值拥塞 | 主导单元 | 窗口内 LUT | 窗口内 MUXF |
|---|---:|---:|---|---:|---:|
| North | 1 | 106% | `u_operand_store`(52%) | 50% | 50% |
| East | 3 | 100% | `g_w4.u_dsp_mac_array`(86%) | 100% | 10% |
| South | 3 | 111% | `g_w4.u_dsp_mac_array`(60%) | 81% | 10% |
| West | 4 | 118% | `g_w4.u_dsp_mac_array`(74%) | 90% | 11% |

热点仍集中在 MAC 阵列与操作数存储，但峰值从生产版读出结构的 136%（等级 6）降到
118%（等级 4），窗口内 LUT 从 90–96% 降到 50–100%，落在可布范围内。

## 关键路径

布线后最差 setup 路径（`routed_timing.rpt`）：

```
Slack:        -2.380 ns
Source:       run_valid                        (input port, 1.000 ns input delay)
Destination:  u_bsc_accel_v2/u_result_reader/g_groups.local_word_q_reg[45][0]/CE
Data path:    6.453 ns = logic 0.215 (3.3%) + route 6.238 (96.7%)
Logic:        5 levels (LUT6=2, LUT5=1, LUT4=1, LUT2=1)
```

路径上唯一的高延迟网络是 `advance` 的使能分发：

```
LUT4 g_groups.meta_q[81]_i_1/O
net (fo=2104, routed)  3.607 ns   g_groups.meta_q[81]_i_1_n_0
```

即 `advance` 同时驱动 64 组 × 32 位 = 2048 个 `local_word_q` 寄存器，加上
`meta_q`(82 bit)、`format_param_q`(40 bit)、`group_q` 的使能，合计 2104 个负载。
数据选择本身已被分组切分（每组 32:1 局部选择后寄存），但使能信号没有对应切分。

路径起点是顶层输入端口 `run_valid`，经 `done`/`out_ready`/`qin_ready` 的组合链到达
该使能网络，因此 6.238 ns 的布线延迟里有相当部分是从器件一侧的输入引脚跨到读出处
的全局距离。

`routed_paths.rpt` 的最差 10 条路径全部属于同一类：

| 条数 | 起点 | 终点 | 最差 slack |
|---:|---|---|---:|
| 5 | `run_valid` | `g_groups.local_word_q_reg[*][*]/CE` | -2.380 |
| 5 | `run_valid` | `g_w4.u_dsp_mac_array/.../products_reg[*]/R` | -2.324 |

后 5 条的终点是 MAC 乘积寄存器的异步复位端，说明 `run_valid` 派生出的清零网络在
整个核内也是长路径。两条路径共享同一根 `run_valid` 起点的组合链。

## 与生产版读出结构的对照

生产版 `result_reader` 在同一器件、同一 5 ns 约束下的结果取自
[../w4_acc_timing/README.md](../w4_acc_timing/README.md)，那一轮 `route_design` 失败。
下表把生产版的**布局**结果与本轮分组流水的**布局**结果并列，用于同口径比较；
布线后的数字只有分组流水有。

| 指标 | 生产版（布局后，布线失败） | 分组流水（布局后） | 分组流水（布线后） |
|---|---:|---:|---:|
| 可布网络 | 193404 | 199676 | 199676 |
| 已布通网络 | **0** | 199676 | 199676 |
| Setup WNS | -4.591 | -2.742 | -2.380 |
| Setup TNS | -142219.797 | -79619.807 | -81432.780 |
| Hold 失败端点 | 57140 | 49893 | 3198 |
| 拥塞等级（最差方向） | 6 | 4 | — |
| 拥塞峰值 | 136% | 118% | — |
| MAC 窗口内 LUT | 95–96% | 81–100% | — |
| Slice LUTs | 130191 | 131655 | 131655 |
| Slice Registers | 115754 | 118807 | 118807 |

同口径（均含布局、均未布线）比较：setup WNS 改善 1.849 ns，TNS 改善 44%，
拥塞等级从 6 降到 4，代价是 +1464 LUT、+3053 FF。生产版那条 -4.591 ns 路径是
`sum_tile` 的变量索引导致的 2048:1 选择树；本轮该路径消失，瓶颈换成了使能扇出。

## 独立读出 DSE 的对应数据

`dse/result_reader/run.py impl --scope reader` 在同一约束下实现了三个读出变体
（顶层 `reader_bench`，含一份 65536 bit 公共快照寄存器）。三组都布通，布线后
WNS 分别为：

| 变体 | routed WNS | 拥塞峰值 | 说明 |
|---|---:|---:|---|
| `whole_shift` | -0.056 | 50% | 另存一份 65536 bit 全 tile，FF 翻倍 |
| `global_mux` | -2.118 | 62% | 生产版逻辑，索引网络扇出 9443 |
| `grouped_pipe` | +0.501 | 48% | 本目录采用的变体 |

孤立场景下分组流水收敛，但整核里仍差 2.380 ns。差异来源是本目录关键路径分析指出的
`advance` 使能扇出：孤立场景中 `advance` 只驱动 `local_word_q` 与少量元数据寄存器，
整核中同一网络还要与 `qin_ready`、`out_ready` 的跨模块组合链串联。

## 已知问题

`dse/result_reader/run.py` 的 `summary.csv` 中 `opt_lut` 列为空。原因在
`run.py` 的 `resource(text, label)` 用 `cells[0] == label` 精确匹配，而
`*_util.rpt` 的 `opt` 阶段标签是 `Slice LUTs*`（带星号，表示含 LUT-as-memory 估算），
`placed`/`routed` 阶段报告里没有星号，所以只有 `opt` 列取不到值。本文中的
opt LUT 数字直接从 `opt_util.rpt` 读取。这是解析问题，不影响实现结果。

`run.py` 的 `sim` 子命令硬编码 `iverilog`；本机无 Icarus，RTL 对照改用 VCS 直接编译
同一套源文件完成（P8/C256、P4/C48、P2/C16 三个 profile 全部通过）。

## 后续轮次

本轮的后续提交 `dd6f7e3` 把 `npu_core` 的子模块清零从组合的
`run_valid && run_ready` 改为寄存后的 `run_clear_q`，消除了本目录指出的
`run_valid` 当拍穿透问题。同一约束下的实现结果记录在
[../npu_grouped_run_clear_5ns/README.md](../npu_grouped_run_clear_5ns/README.md)：
布线后 setup WNS 从 -2.380 ns 改善到 -1.882 ns，TNS 改善 22%，功能与周期数不变。

## 结论边界

- 本目录证明的是：把生产版的全局 2048:1 变量索引读出换成 64 组 32:1 寄存后再 64:1
  的分组流水后，整核在 VC709 5 ns 约束下可以完成布线（199676/199676 网络，零错误），
  布局态 WNS 从 -4.591 ns 改善到 -2.742 ns。
- 本目录不证明 5 ns 收敛。布线后 setup WNS 为 -2.380 ns，需继续处理 `advance` 的
  2104 扇出使能网络与 `run_valid` 派生的清零网络。
- 布线后的负 WNS 是有效测量值，不是失败标记；脚本只在布线不完整或存在路由错误时
  才判为失败。
- 本轮只实现了一个变体、一个 profile。其他 P/C 组合、DSP ACC32 后端
  （`V2_W4_DSP_ACC=1`）与整板顶层都未在本目录覆盖。
