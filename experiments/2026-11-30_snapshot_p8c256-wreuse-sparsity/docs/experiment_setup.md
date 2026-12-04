# 实验设置（Experiment Setup）

- **实验名称**：`2026-11-30_snapshot_p8c256-wreuse-sparsity`
- **状态**：`done`
- **负责人**：wolf111108
- **创建日期**：2026-11-30
- **相关前序实验**：[`2026-11-26_phaseP_p8c256-soft16-baseline`](../../2026-11-26_phaseP_p8c256-soft16-baseline/docs/experiment_setup.md)

---

## 1. 实验目的

1. 验证 **128 B IA 窗口写入（`IA_WINDOW_WRITE=1`）+ 片上权重跨 M-tile 驻留（`resident`）+ 双 ACC 快照寄存器（`V2_ACC_SNAPSHOT`）** 三项微架构机制在不同稀疏区间下的独立收益与拐点。
2. 在同一份 W4 权重与同一 IA 采样器（`matched-suite`）控制下，测定低（`23.91%`）、中（`50.00%`）、高（`90.58%`）三档 BG 稀疏率的精确周期分解（`compute` / `exposed_drain` / `compute_drain_overlap` / `load_only`）。
3. 验证 `8×256` 宽 IA 窗口单寄存器版（`--registered-window-serial`）与双 ACC 快照版（`--registered-window-snapshot`）在 VC709 板级 200 MHz（5.000 ns）下的布局布线时序收敛与面积代价。

## 2. 环境与版本

| 项目 | 值 |
| :--- | :--- |
| 主机与环境 | `gpupro6000c` · Python 3.12 + NumPy |
| 仓库分支与提交 | `feat/v2-minimal-sparse-gemm` @ `0252bae` / `22b173a` / `6a37d3b` / `35238ba` / `a6c094b` |
| RTL 仿真器 | Synopsys VCS `P-2019.06-SP2-9` |
| 综合与布线工具 | Xilinx Vivado `2018.3`（`xc7vx690tffg1761-2`） |

## 3. 硬件配置与输入数据源

| 项目 | 值 |
| :--- | :--- |
| 物理阵列与排空通道 | `P=8, C=256, K_MAX=768, ROW_DRAIN_LANES=64, IA_WINDOW_WRITE=1` |
| 时钟周期与片外带宽 | `5.000 ns`（`200.0 MHz`） · 固定 `16 GB/s`（另含高稀疏端 16–32 GB/s 扫描） |
| 路由检查点（DCP） | 板级 `v2_resident_registered` @ `a6c094b`（`serial` 与 `snapshot` 两份均 200 MHz 收敛） |
| 工作负载样本与 SHA256 | 单步 `gate_proj` `[50, 720] × [720, 2048]` = 56 tiles，`seed=20261130`，共享 `resident_w.mem`（SHA256 `87f9770a…`，见 [`../evidence/gate_acc_snapshot_6a37d3b/`](../evidence/gate_acc_snapshot_6a37d3b/)） |

## 4. 评测协议

| 项目 | 值 |
| :--- | :--- |
| 计时边界 | 首次输入写入至末块排空完成；额外包含 512 拍输出反压回归 |
| 正确性校验 | 逐拍记分板校验 + 快照复位安全性定向测试（`tb_snapshot_reset.sv`） |
| 核心指标 | 端到端周期、`compute_drain_overlap`、`exposed_drain`、板级 WNS/WHS、LUT/FF 增量 |

## 5. 实验变量与分组

| 组名 | 调度与硬件特性 | 稀疏率档位 | 固定项 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `reload` | 每 tile 重装 W + 单 ACC | 23.91% / 50% / 90.58% | `8×256`, 16 GB/s | 无驻留基线 |
| `resident` | 每 7 个 M-tile 共享 1 次 W + 单 ACC | 同上 | 同上 | 隔离权重驻留收益与首装代价 |
| `snapshot_resident` | 权重驻留 + **双 ACC 快照（+32,768 FF）** | 同上 | 同上 | 隐藏排空周期的完整方案 |

## 6. 运行命令

```bash
S=experiments/2026-11-30_snapshot_p8c256-wreuse-sparsity/scripts
O=outputs/2026-11-30_snapshot_p8c256-wreuse-sparsity

# 1. 两端稀疏率（23.91% / 90.58%）× 三配置 × dense/skip
python3 "$S/weight_reuse.py" prepare-suite "$O/acc-snapshot16"
python3 "$S/weight_reuse.py" rtl-suite     "$O/acc-snapshot16" --sim vcs

# 2. 受控 50% 中间点（复用同一份 resident_w.mem）
python3 "$S/average_snapshot.py" prepare "$O/matched-bg50" --matched-suite "$O/acc-snapshot16"
python3 "$S/average_snapshot.py" rtl     "$O/matched-bg50" --sim vcs

# 3. 板级 200 MHz 布局布线（serial 与 snapshot）
bash v2/scripts/run_route.sh --registered-window-serial   "$O/route-serial"
bash v2/scripts/run_route.sh --registered-window-snapshot "$O/route-snapshot"
```

## 7. 输出与证据目录映射

| 类别 | 路径 | 入库策略 | 状态 |
| :--- | :--- | :---: | :---: |
| 大体积运行产物 | `outputs/2026-11-30_snapshot_p8c256-wreuse-sparsity/` | 不入库 | `done` |
| 板级 200 MHz 双配置收敛报告 | [`../evidence/registered_window_200m_a6c094b/`](../evidence/registered_window_200m_a6c094b/README.md) | 入库 | `done` |
| 快照 × 两端稀疏率套件结果 | [`../evidence/gate_acc_snapshot_6a37d3b/`](../evidence/gate_acc_snapshot_6a37d3b/) | 入库 | `done` |
| 受控 50% 中间点结果 | [`../evidence/gate_snapshot_bg50_35238ba/`](../evidence/gate_snapshot_bg50_35238ba/) | 入库 | `done` |
| 权重驻留基线与高稀疏带宽扫描 | [`../evidence/gate_wreuse_22b173a/`](../evidence/gate_wreuse_22b173a/) · [`../evidence/soft16_bg_bandwidth_0252bae/`](../evidence/soft16_bg_bandwidth_0252bae/) | 入库 | `done` |

## 8. 风险与引用限制

- 三档趋势对比必须使用同一 `matched-suite` 合成输入；真实 Phase P trace 因非零 K 位置分布不同会相差 `1,216` 拍 `compute`，两套数据严禁混在同一张趋势图上。
- `a6c094b` 的 200 MHz 收敛属于 VC709 板级寄存顶层（`snapshot` `WNS +0.005 ns` 为擦边收敛），裸核 OOC 在 `core_ooc.xdc` `-min 0.000` 假设下未收敛。
