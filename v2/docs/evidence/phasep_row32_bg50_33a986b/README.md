# Phase P 派生输入：50% 共享 BG 跳过率回放（`33a986b`）

EN: Raw results of the row32 streaming replay on the derived input that targets a
    50% shared-BG skip rate. `rtl_cycles.csv`, `rtl_plane_cycles.csv`,
    `bg_injection_audit.json` and `summary.json` are unedited tool output; this
    file only indexes them and repeats the printed numbers.
CN: 回放工具按 50% 目标跳过率派生输入后的原始结果。`rtl_cycles.csv`、
    `rtl_plane_cycles.csv`、`bg_injection_audit.json` 与 `summary.json` 为工具原始
    输出；本文件只做索引并复述终端打印值。

## 派生规则

对每个最多 8 个有效 token 的组固定一个 K 位置和一个 digit 平面，把组内该平面的
系数一起置零。K=720 时每组有 `4 × 720 = 2,880` 次发射机会，50% 对应 1,440 个零组。
工具保留数据中已有的零组，随机补足差额，再重建合法 A8。dense 与 skip 共用同一份
派生输入、原始 W4 与双缓冲调度，ACC32 与反量化输出均用新输入重新校验。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@33a986b` |
| trace | `data/2026-11-24_phaseP_expert-gate-inputs/trace/`（29 MB，不入库） |
| 模块 / 形状 | `expert.layers.0.mlp.gate_proj`，M=50 K=720 N=2048 |
| 阵列 / 调度 | P=8、C=256、K_MAX=768、row32 L32、`--schedule streaming` |
| 派生参数 | `--target-bg-sparsity 0.50 --seed 42` |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9 |
| 命令 | 见下 |

```bash
bash v2/scripts/run_phasep.sh survey --target-bg-sparsity 0.50 --seed 42
bash v2/scripts/run_phasep.sh full   --sim vcs --target-bg-sparsity 0.50 --seed 42
```

`survey` 输出目录 `build/phasep-survey-6gqhcscl`，`full` 输出目录
`build/phasep-full-s3947vt6`。

## 文件

| 文件 | 内容 |
| --- | --- |
| `summary.json` | `full` 汇总：三指标、逐阶段周期总量、装载重叠分解、`stream_timing`、源码哈希 |
| `rtl_cycles.csv` | 逐 tile 原始记录，1,120 行（表头 1 行 + 560 tile × 2 模式） |
| `rtl_plane_cycles.csv` | 逐 tile、逐平面发射数与计算周期 |
| `bg_injection_audit.json` | 派生过程审计：目标/实际跳过率、逐平面零组数、`changed_a8_elements`、逐 token 组明细 |
| `console.log` | `full` 的完整标准输出 |
| `survey_summary.json`、`survey_issue_prediction.csv` | `survey` 的汇总与逐 tile/平面预测 |

## 原文摘要（不作为结论替代）

`console.log` 与 `summary.json`：

```
measured_skip_fraction = 0.500000
compute_speedup        = 1.942483
streaming_core_speedup = 1.899184
PASS
```

`survey`：`predicted_skip_fraction = 0.500000`，`status = PASS`。

| 量 | dense | skip | dense/skip |
| --- | ---: | ---: | ---: |
| `issued_groups` | 1,612,800 | **806,400** | 2.0000 |
| `compute_cycles` | 1,632,960 | 840,656 | **1.9425** |
| `end_to_end_cycles` | 1,673,441 | 881,137 | **1.8992** |
| `local_load_cycles` | 403,200 | 403,200 | 1.0000 |
| `drain_cycles` | 39,760 | 39,760 | 1.0000 |
| `output_beats` | 35,840 | 35,840 | 1.0000 |
| `pe_group_shifts` | 35,840 | 35,840 | 1.0000 |
| `scale_loads` | 4,480 | 4,480 | 1.0000 |
| `pe_stall_cycles` | 0 | 0 | — |
| `load_compute_overlap_cycles` | 363,420 | 363,420 | 1.0000 |
| `load_drain_overlap_cycles` | 39,060 | 39,060 | 1.0000 |
| `load_unoverlapped_cycles` | 720 | 720 | 1.0000 |

`stream_timing`：

| 模式 | `first_drain_done` | `last_drain_done` | 冷启动 tile | 相邻完成间隔均值 |
| --- | ---: | ---: | ---: | ---: |
| dense | 3,968 | 1,673,701 | 3,708 | 2,987.00 |
| skip | 2,547 | 881,397 | **2,287** | **1,572.18** |

功能核对：10 步 × 56 tile，两种模式各 1,024,000 个有效输出与重建输入下的
`normal_i32` 逐元素相等。

`bg_injection_audit.json` 的关键字段：

| 字段 | 值 |
| --- | --- |
| `target_skip_fraction` / `achieved_skip_fraction` | 0.5 / **0.5** |
| `issue_opportunities` | 1,612,800 |
| `native_skip_fraction` | 0.2702380952380952 |
| `native_zero_groups_by_plane` | 5,336 / 9,408 / 42,864 / 378,232（平面 0…3） |
| `derived_zero_groups_by_plane` | 45,560 / 175,560 / 195,704 / 389,576 |
| `changed_a8_elements` | 178,285 |
| `rng` / `seed` / `numpy_version` | `numpy.PCG64` / 42 / 2.3.5 |

`by_token_group` 逐项记录每个 token 组的 `total_groups=2880`、
`target_zero_groups=1440`，以及派生前后逐平面零组数，可用于复核补足逻辑。

## 与原始采集的对照（前者 27.02%，后者 50%）

| 输入 | `measured_skip_fraction` | `compute_speedup` | `streaming_core_speedup` |
| --- | ---: | ---: | ---: |
| 真实 `gate_proj` 轨迹（`d6957a0`） | 0.270238 | 1.3524 | 1.3410 |
| 匹配 50% 的派生输入（本目录） | 0.500000 | 1.9425 | **1.8992** |

发射数从 1,176,960 再降到 806,400，即比原始采集少发射 370,560 次，与设计预期一致。

## 测量边界

只覆盖 `v2_gemm_core` 与本地双 bank SRAM 接口，行为级 DSP，输出端持续就绪。
DDR 传输、3 MiB 共享缓冲装载器与整策略调度不在该边界内。派生输入回答的是
「同一硬件在 50% 稀疏率下能加速多少」，逐层、逐平面的真实分布仍需全模型轨迹测量。
