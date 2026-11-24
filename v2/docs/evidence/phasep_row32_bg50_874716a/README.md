# Phase P 50% 派生输入回放（`874716a`，移位控制寄存器化）

EN: Raw results of the row32 streaming replay after the per-column shift control
    registers were added. Files are unedited tool output.
CN: 每列移位控制寄存器化之后的 row32 streaming 回放原始结果，文件未经编辑。

## 目的

`874716a` 把 `u_row_drain` 的移位使能从单个高扇出触发器改为每输出列一个独立寄存器
（本版本 `physopt_acc_shift_controls.csv` 显示 256 列、每列 1 个触发器驱动本列 8 个
ACC）。本目录记录该改动**不影响功能与周期**的验证结果。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@874716a` |
| trace | `data/2026-11-24_phaseP_expert-gate-inputs/trace/`（29 MB，不入库） |
| 模块 / 形状 | `expert.layers.0.mlp.gate_proj`，M=50 K=720 N=2048 |
| 阵列 / 调度 | P=8、C=256、K_MAX=768、row32 L32、`--schedule streaming` |
| 派生参数 | `--target-bg-sparsity 0.50 --seed 42` |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9 |
| 命令 | `bash v2/scripts/run_phasep.sh full --sim vcs --target-bg-sparsity 0.50 --seed 42` |

## 文件

| 文件 | 内容 |
| --- | --- |
| `summary.json` | 三指标、逐阶段周期总量、装载重叠分解、`stream_timing`、源码哈希 |
| `rtl_cycles.csv` | 逐 tile 记录，1,120 行 |
| `rtl_plane_cycles.csv` | 逐 tile、逐平面发射数与计算周期 |
| `bg_injection_audit.json` | 派生审计：目标/实际跳过率、逐平面零组、70 个 token 组明细 |
| `console.log` | 完整标准输出 |

## 原文摘要（不作为结论替代）

```
measured_skip_fraction = 0.500000
compute_speedup        = 1.942483
streaming_core_speedup = 1.899184
PASS
```

## 与 `33a986b` 的逐字段比对（本次计算）

| 字段 | `33a986b` | `874716a` | 相同 |
| --- | --- | --- | --- |
| `measured_skip_fraction` | 0.5 | 0.5 | 是 |
| `compute_speedup` | 1.9424830132658304 | 1.9424830132658304 | 是 |
| `streaming_core_speedup` | 1.8991836683739305 | 1.8991836683739305 | 是 |
| `totals`（全部字段） | — | — | **完全相同** |

即加入 256 个移位控制触发器后，`issued_groups`、`compute_cycles`、`drain_cycles`、
`end_to_end_cycles`、装载重叠分解均未变化。前一次实测的 `drain_cycles=71`（每个 tile）
与"64 个向量连续输出、跨通道组无气泡"的结论仍然成立。

## 相关目录

- `../phasep_row32_bg50_33a986b/` — 同一派生输入、改动前的回放（数值相同）
- `../phasep_row32_d6957a0/` — 原始 trace（27.02%）的 streaming 回放
- `../vivado_p8_c256_k768_5ns_row32_shift_874716a/` — 同源码的 5 ns 布线结果
