# Phase P 真实输入回放结果（`817e6f6`）

EN: Raw results of the Phase P Expert trace replay through `v2_gemm_core`.
    `rtl_cycles.csv` and `summary.json` are unedited tool output; this file only
    indexes them and repeats the printed numbers.
CN: Phase P Expert trace 在 `v2_gemm_core` 上回放的原始结果。`rtl_cycles.csv` 与
    `summary.json` 为工具原始输出；本文件只做索引并复述终端打印值。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@817e6f6` |
| trace | `data/2026-11-24_phaseP_expert-gate-inputs/trace/`（29 MB，未入库） |
| `manifest_sha256` | `88c22affdab034869a9bdd2d81ca272720b31559f361121007fafe715f2890ab` |
| 模块 / 形状 | `expert.layers.0.mlp.gate_proj`，M=50 K=720 N=2048 |
| 阵列 | P=8，C=256，K_MAX=768 |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9 |
| DUT 边界 | `v2_gemm_core` 直连本地 SRAM；行为级 DSP；输出端持续就绪 |
| 主机 / 时间 | gpupro6000c，2026-11-24 18:59（survey/smoke）与 19:00–19:28（full） |
| 命令 | `bash v2/scripts/run_phasep.sh {survey,smoke,full} --sim vcs` |

`summary.json` 中的 `source_sha256` 记录了参与仿真的每个 RTL 文件与
`profile.py`、`tb_v2_gemm.sv` 的哈希。

## 文件

| 文件 | 内容 |
| --- | --- |
| `summary.json` | `full` 的完整汇总：形状、参数、三指标、逐阶段周期总量、源码哈希 |
| `rtl_cycles.csv` | `full` 的逐命令原始记录，4,481 行（表头 1 行 + 10 步 × 56 tile × 4 平面 × 2 模式共 4,480 条） |
| `issue_prediction.csv` | `survey` 的发射数预测，281 行（表头 1 行 + 10 步 × 4 平面 × 7 个 `m0` 行块），按 `n_tiles` 汇总 N 方向，作为 RTL 发射计数的独立参考 |
| `survey_summary.json` | `survey` 的汇总量与三指标中的 `predicted_skip_fraction` |
| `smoke/summary.json`、`smoke/rtl_cycles.csv` | `smoke`（第 0 步两个 tile）的原始输出 |

## `rtl_cycles.csv` 列

| 列 | 含义 |
| --- | --- |
| `step`、`m0`、`n0` | trace 步号与该输出 tile 的起始坐标 |
| `valid_m`、`valid_n` | 该 tile 的有效行数与列数（尾块 `valid_m=2`） |
| `plane` | 本命令采样的 digit 平面 0…3 |
| `mode` | `dense`（`skip_enable=0`）或 `skip`（`skip_enable=1`） |
| `issued_groups` | PE 接受的共享 BG 数 |
| `compute_cycles` | 接受 compute 至 `compute_done` 的拍数 |
| `local_load_cycles` | 本地 SRAM 写满该 tile 的拍数 |
| `drain_cycles` | `drain` 握手至 `drain_done` 的拍数 |
| `end_to_end_cycles` | 首次本地 SRAM 写入至 `drain_done`（含两端） |
| `output_beats` | 排出并接收的结果数，P8/C256 每个平面恒为 2,048 |

## 原文摘要（不作为结论替代）

`summary.json` 的三项指标与总量：

```
measured_skip_fraction  = 0.2702380952380953
compute_speedup         = 1.3524150268336315
serialized_core_speedup = 1.0572865620523646
status                  = PASS
```

| 量 | dense | skip | dense/skip |
| --- | ---: | ---: | ---: |
| `issued_groups` | 1,612,800 | 1,176,960 | 1.3703 |
| `compute_cycles` | 1,632,960 | 1,207,440 | 1.3524 |
| `local_load_cycles` | 1,612,800 | 1,612,800 | 1.0000 |
| `drain_cycles` | 4,605,440 | 4,605,440 | 1.0000 |
| `end_to_end_cycles` | 7,853,440 | 7,427,920 | 1.0573 |
| `output_beats` | 4,587,520 | 4,587,520 | 1.0000 |

功能核对：`output_tiles=560`、`unique_outputs_checked_per_mode=1,024,000`、
`plane_commands_per_mode=2240`，两个模式均与 `normal_i32` 逐元素相等。

## 由原始行汇总的分布（本次计算，非工具输出）

逐平面发射数（对 10 步、56 tile 求和）：

| 平面 | dense | skip | 跳过率 |
| --- | ---: | ---: | ---: |
| 0 | 403,200 | 397,864 | 1.32% |
| 1 | 403,200 | 393,792 | 2.33% |
| 2 | 403,200 | 360,336 | 10.63% |
| 3 | 403,200 | 24,968 | 93.81% |

把 `issue_prediction.csv` 的 `dense_issues` / `predicted_sparse_issues` 按平面相加，
与上表 `rtl_cycles.csv` 的 `issued_groups` 逐平面相等（dense 均为 403,200；
skip 分别为 397,864 / 393,792 / 360,336 / 24,968），总量同为
1,612,800 / 1,176,960，即 `measured_skip_fraction` 与预测值 0.270238 一致。

逐步骤加速比：

| 步 | `compute_cycles` 比 | `end_to_end_cycles` 比 |
| --- | ---: | ---: |
| 0 | 1.3231 | 1.0535 |
| 1 | 1.3252 | 1.0538 |
| 2 | 1.3290 | 1.0543 |
| 3 | 1.3303 | 1.0544 |
| 4 | 1.3358 | 1.0552 |
| 5 | 1.3417 | 1.0559 |
| 6 | 1.3479 | 1.0567 |
| 7 | 1.3644 | 1.0588 |
| 8 | 1.3930 | 1.0623 |
| 9 | 1.4430 | 1.0682 |

`valid_m` 直方图：`{2: 640, 8: 3840}`，即每步 56 个 tile 中有 8 个是仅 2 个有效
token 的尾块（M=50 对 P=8 的最后一个余块与其 padding），其余 48 个为满 8 token。

## 测量边界

上述周期只覆盖 `v2_gemm_core` 与本地双 bank SRAM 接口。DDR 传输、3 MiB 共享缓冲
装载器、UART 与整策略调度不在该边界内，需另行测量。`drain_cycles` 在两种模式下
相同，是 `serialized_core_speedup` 远低于 `compute_speedup` 的直接原因：P8/C256
每个平面都要排出 2,048 个物理结果。
