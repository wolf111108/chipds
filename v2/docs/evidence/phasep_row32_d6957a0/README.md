# Phase P 真实输入连续回放（row32 + streaming，`d6957a0`）

EN: Raw results of the row32 channel-first drain replayed as one continuous
    simulation per mode. `rtl_cycles.csv`, `rtl_plane_cycles.csv` and
    `summary.json` are unedited tool output; this file only indexes them and
    repeats the printed numbers.
CN: row32 通道优先排出以「每模式一条仿真时间线」方式回放的原始结果。
    `rtl_cycles.csv`、`rtl_plane_cycles.csv` 与 `summary.json` 为工具原始输出；
    本文件只做索引并复述终端打印值。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@d6957a0` |
| trace | `data/2026-11-24_phaseP_expert-gate-inputs/trace/`（29 MB，不入库） |
| `manifest_sha256` | `88c22affdab034869a9bdd2d81ca272720b31559f361121007fafe715f2890ab` |
| 模块 / 形状 | `expert.layers.0.mlp.gate_proj`，M=50 K=720 N=2048 |
| 阵列 | P=8，C=256，K_MAX=768，row32 反量化通道数 32 |
| 调度 | `--schedule streaming`（默认）：全部 tile 共用一条时间线，SRAM bank 交替 |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9 |
| DUT 边界 | `v2_gemm_core` 直连本地 SRAM；行为级 DSP；输出端持续就绪 |
| 主机 / 时间 | gpupro6000c，2026-11-24 |
| 命令 | `bash v2/scripts/run_phasep.sh smoke` / `full`（均默认 row32 + streaming） |

`summary.json` 的 `source_sha256` 记录了参与仿真的全部 RTL 文件、
`tb_v2_row_stream.sv` 与 `profile.py` 的哈希；`local_git_head` 为 `d6957a0`。

## 文件

| 文件 | 内容 |
| --- | --- |
| `full/summary.json` | 完整汇总：三指标、逐阶段周期总量、装载重叠分解、`stream_timing` 边界、源码哈希 |
| `full/rtl_cycles.csv` | 逐 tile 原始记录，1,120 行（表头 1 行 + 560 tile × 2 模式） |
| `full/rtl_plane_cycles.csv` | 逐 tile、逐平面的发射数与计算周期，4,481 行 |
| `full/console.log` | 该次运行的完整标准输出（10 步逐行、三指标、PASS） |
| `smoke/summary.json`、`smoke/rtl_cycles.csv`、`smoke/rtl_plane_cycles.csv` | 第 0 步两个 tile 的同构输出 |
| `prior/row32_serialized_ed08666_summary.json` | 上一版 `ed08666` 的 row32 + `--schedule serialized` 汇总，仅作对照；其 RTL 与本目录不同 |

## `full/rtl_cycles.csv` 列

| 列 | 含义 |
| --- | --- |
| `step`、`m0`、`n0` | trace 步号与输出 tile 起始坐标 |
| `valid_m`、`valid_n` | 该 tile 的有效行数与列数 |
| `mode` | `dense`（`skip_enable=0`）或 `skip`（`skip_enable=1`） |
| `tile_id`、`bank` | 该模式时间线内的 tile 序号与所用 SRAM bank（0/1 交替） |
| `load_start`、`load_end` | 该 tile 首次与末次本地 SRAM 写入的绝对拍号 |
| `compute_start`、`compute_done` | compute 握手与 ACC 更新完成 |
| `drain_start`、`last_out`、`drain_done` | 排出起止与末个输出 |
| `issued_groups` | PE 接受的共享 BG 数 |
| `compute_cycles`、`local_load_cycles`、`drain_cycles` | 三段时长 |
| `end_to_end_cycles` | 本 tile 装载至排出的时长（流水下含重叠部分） |
| `output_beats`、`pe_group_shifts`、`scale_loads`、`pe_stall_cycles` | 输出拍数、局部列组移位次数、每反量化器 scale 锁存次数、PE 停顿拍数 |
| `load_compute_overlap_cycles`、`load_drain_overlap_cycles`、`load_unoverlapped_cycles` | 装载落在计算窗口、落在排出窗口、以及两者皆未覆盖的拍数 |

## 原文摘要（不作为结论替代）

`full/summary.json`：

```
measured_skip_fraction   = 0.2702380952380953
compute_speedup          = 1.3524150268336315
streaming_core_speedup   = 1.3409831231303904
schedule                 = "streaming"
simulator_runs_per_mode  = 1
status                   = "PASS"
```

`stream_timing`：

| 模式 | `first_load_start` | `first_drain_done` | `last_drain_done` | 冷启动 tile | 相邻完成间隔均值 |
| --- | ---: | ---: | ---: | ---: | ---: |
| dense | 261 | 3,968 | 1,673,701 | 3,708 | 2,987.0 |
| skip | 261 | 3,294 | 1,248,181 | 3,034 | 2,226.99 |

`totals`（本次计算，源自 `summary.json`）：

| 量 | dense | skip | dense/skip |
| --- | ---: | ---: | ---: |
| `issued_groups` | 1,612,800 | 1,176,960 | 1.3703 |
| `compute_cycles` | 1,632,960 | 1,207,440 | 1.3524 |
| `local_load_cycles` | 403,200 | 403,200 | 1.0000 |
| `drain_cycles` | 39,760 | 39,760 | 1.0000 |
| `end_to_end_cycles` | 1,673,441 | 1,247,921 | **1.3410** |
| `output_beats` | 35,840 | 35,840 | 1.0000 |
| `pe_group_shifts` | 35,840 | 35,840 | 1.0000 |
| `scale_loads` | 4,480 | 4,480 | 1.0000 |
| `pe_stall_cycles` | 0 | 0 | — |
| `load_compute_overlap_cycles` | 363,420 | 363,420 | 1.0000 |
| `load_drain_overlap_cycles` | 39,060 | 39,060 | 1.0000 |
| `load_unoverlapped_cycles` | **720** | **720** | 1.0000 |

功能核对：`output_tiles=560`、`unique_outputs_checked_per_mode=1,024,000`、
`sram_loads_per_mode=560`、`drains_per_mode=560`，两个模式均与 `normal_i32` 逐元素相等。

## 由原始行汇总的分布（本次计算，非工具输出）

逐步骤 `end_to_end_cycles` 比（dense/skip）：

| 步 | `compute_cycles` 比 | `end_to_end_cycles` 比 |
| --- | ---: | ---: |
| 0 | 1.3231 | 1.3113 |
| 1 | 1.3252 | 1.3150 |
| 2 | 1.3290 | 1.3187 |
| 3 | 1.3303 | 1.3199 |
| 4 | 1.3358 | 1.3252 |
| 5 | 1.3417 | 1.3309 |
| 6 | 1.3479 | 1.3369 |
| 7 | 1.3644 | 1.3527 |
| 8 | 1.3930 | 1.3801 |
| 9 | 1.4430 | 1.4279 |

装载被隐藏的程度（dense 模式逐 tile 统计）：`load_unoverlapped_cycles` 直方图为
`{0: 559, 720: 1}`，即 560 个 tile 中只有首块冷启动的 720 拍未与计算或排出重叠。
`load_compute_overlap_cycles` 为 363,420 拍（占总装载 403,200 拍的 90.1%），
其余 39,060 拍与上块的排出窗口重叠。

## 与上一版对照

| 版本 | 调度 | `measured_skip_fraction` | `compute_speedup` | 核级加速比 |
| --- | --- | ---: | ---: | ---: |
| scalar `817e6f6` | serialized | 0.270238 | 1.3524 | 1.0573（`serialized_core_speedup`） |
| row32 `ed08666` | serialized | 0.270238 | 1.3524 | 1.2577（`serialized_core_speedup`） |
| **row32 `d6957a0`** | **streaming** | 0.270238 | 1.3524 | **1.3410（`streaming_core_speedup`）** |

三者的发射数与计算周期完全一致，差别只在排出与装载如何计入。row32 把每 tile
的排出从 2,056 拍降到 71 拍；streaming 再把除首块外的装载全部隐藏。

## 测量边界

上述周期只覆盖 `v2_gemm_core` 与本地双 bank SRAM 接口。DDR 传输、3 MiB 共享缓冲
装载器、UART 与整策略调度不在该边界内。
