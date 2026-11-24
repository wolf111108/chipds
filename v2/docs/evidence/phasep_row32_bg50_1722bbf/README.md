# Phase P 50% 派生输入回放（`1722bbf`，lane 连续通道映射）

EN: Raw results of the row32 streaming replay after each drain lane was remapped
    to a contiguous block of output channels. Files are unedited tool output.
CN: 每个排空 lane 改为负责一段连续输出通道之后的 row32 streaming 回放原始结果，
    文件未经编辑。

## 目的

`1722bbf` 把 `v2_row_drain` 的通道分配从交错改为连续：lane j 负责通道
`8*j` 至 `8*j+7`（`C=256`、`LANES=32`、`GROUPS=8`）。逐列移位、scale 查表与输出
坐标改用同一通道槽位，使用方按 `channel = lane*8 + out_col` 还原列坐标，尾 lane 与
空 lane 分别掩码。

该改动只影响哪个 lane 搬哪一列，不改变发射数、计算量或排空拍数。本目录记录这一点
的实测依据。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@1722bbf`（`local_git_head` 字段为该完整哈希） |
| trace | `data/2026-11-24_phaseP_expert-gate-inputs/trace/`（29 MB，不入库） |
| 模块 / 形状 | `expert.layers.0.mlp.gate_proj`，M=50 K=720 N=2048 |
| 阵列 / 调度 | P=8、C=256、K_MAX=768、row32 L32、`--schedule streaming` |
| 通道映射 | `channels_per_lane=8`，`drain_order` 见 `summary.json` |
| 派生参数 | `--target-bg-sparsity 0.50 --seed 42` |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9 |
| 命令 | `bash v2/scripts/run_phasep.sh full --sim vcs --target-bg-sparsity 0.50 --seed 42` |
| 输出目录 | `build/phasep-full-96l85t12`（工具生成） |

## 文件

| 文件 | 内容 |
| --- | --- |
| `summary.json` | 三指标、逐阶段周期总量、装载重叠分解、`stream_timing`、源码哈希 |
| `rtl_cycles.csv` | 逐 tile 记录，1,120 行 |
| `rtl_plane_cycles.csv` | 逐 tile、逐平面发射数与计算周期，4,480 行 |
| `bg_injection_audit.json` | 派生审计：目标/实际跳过率、逐平面零组、70 个 token 组明细 |
| `console.log` | 完整标准输出 |

## 原文摘要（不作为结论替代）

```
measured_skip_fraction = 0.500000
compute_speedup        = 1.942483
streaming_core_speedup = 1.899184
PASS
```

`summary.json` 的 `status` 为 `PASS`：10 个 step 各 56 个输出 tile 在 dense 与 skip
两种模式下全部通过，每种模式核对 1,024,000 个唯一输出。

## 周期总量

| 字段 | dense | skip |
| --- | ---: | ---: |
| `issued_groups` | 1,612,800 | 806,400 |
| `compute_cycles` | 1,632,960 | 840,656 |
| `local_load_cycles` | 403,200 | 403,200 |
| `drain_cycles` | 39,760 | 39,760 |
| `end_to_end_cycles` | 1,673,441 | 881,137 |
| `output_beats` | 35,840 | 35,840 |
| `pe_group_shifts` | 35,840 | 35,840 |
| `scale_loads` | 4,480 | 4,480 |
| `pe_stall_cycles` | 0 | 0 |
| `load_compute_overlap_cycles` | 363,420 | 363,420 |
| `load_drain_overlap_cycles` | 39,060 | 39,060 |
| `load_unoverlapped_cycles` | 720 | 720 |

dense 与 skip 的排空、装载与重叠计数完全相同，差异只在 `issued_groups` 与
`compute_cycles`——这正是共享零跳过的定义。

## 与 `874716a` 的逐字段比对（本次计算）

| 字段 | `874716a` | `1722bbf` | 相同 |
| --- | --- | --- | --- |
| `measured_skip_fraction` | 0.5 | 0.5 | 是 |
| `compute_speedup` | 1.9424830132658304 | 1.9424830132658304 | 是 |
| `streaming_core_speedup` | 1.8991836683739305 | 1.8991836683739305 | 是 |
| `totals`（全部字段） | — | — | **完全相同** |

`totals` 的 24 个字段逐项相同，说明 lane 连续映射只是物理搬运关系的重排。

## 相关目录

- `../phasep_row32_bg50_874716a/` — 改动前（交错映射）的同一回放
- `../phasep_row32_bg50_33a986b/` — ACC 列布局版本的同一回放
- `../phasep_row32_d6957a0/` — 原始 trace（27.02%）的 streaming 回放
- `../vivado_p8_c256_k768_5ns_row32_lane_1722bbf/` — 同源码的 5 ns 布线结果
