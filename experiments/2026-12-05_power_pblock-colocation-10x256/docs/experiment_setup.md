# 实验设置（Experiment Setup）

- **实验名称**：`2026-12-05_power_pblock-colocation-10x256`
- **状态**：`done`
- **负责人**：wolf111108
- **创建日期**：2026-12-05
- **相关前序实验**：
  - [`2026-12-03_pi05_10x256-200mhz-mqa-bg50`](../../2026-12-03_pi05_10x256-200mhz-mqa-bg50/docs/experiment_setup.md)（`af5acbf` 10×256 200 MHz 收敛基线）
  - [`2026-12-04_pi05_captured-kv8-kv4-power-edap`](../../2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/experiment_setup.md)（实采 π₀.₅ 门级 SAIF 功耗与 EDAP 基线）

---

## 1. 实验目的

1. **定量检验通道组条带共置（Channel-Group Co-location Pblocks）对 `Signals`（`1.618 W`，占全片动态功耗 `34.2%`）与 `Clocks`（`0.867 W`）的降功耗效果**：
   对 `af5acbf` 已布线 DCP 的物理网格审计（[`../evidence/baseline_af5acbf_grid_audit.txt`](../evidence/baseline_af5acbf_grid_audit.txt)）表明，虽然同一 PE 内 `partial_q` 与 `drain_q` 间距均值仅 `1.86` 个 Slice，但整个设计散落在偏离中心时钟缓冲器（`BUFGCTRL_X0Y16`，位于 `Y4/Y5` 脊线）的 `X0Y0..X1Y4` 等 **12 个时钟区**内，且 8 个 32 通道组（权重 `RAMB36`、乘法 `DSP48`、PE 列、底行 `row_drain/u_dequant`）在 `222×250` Slice 范围内跨区混杂布放。
2. **探索紧凑度边界（8 时钟区 ~58% 密度 vs 6 时钟区 ~71% 密度）对 200 MHz 时序裕量（WNS/WHS）与互连电容的权衡**。
3. **检验物理共置与 Vivado `power_opt_design`（自动门控 328 块 BRAM 与流水寄存器的使能端）的正交叠加收益**，且全程 **零修改 `v2/rtl/` 源码**。

## 2. 环境与版本

| 项目 | 值 |
| :--- | :--- |
| 主机与环境 | `gpupro6000a` · Python 3.12 + NumPy（临时 `.saif` 与网表放 `/dev/shm` 用完即删） |
| 仓库分支与提交 | `feat/v2-sparse-gemm-10x256` @ `9b8350e`（RTL 与 `af5acbf` 完全一致） |
| RTL / 门级仿真器 | Synopsys VCS `P-2019.06-SP2-9` |
| 综合 / 布线 / 功耗工具 | Xilinx Vivado `2018.3`（`xc7vx690tffg1761-2`） |

## 3. 硬件配置与 Pblock 物理坐标设计依据

基于 [`baseline_af5acbf_grid_audit.txt`](../evidence/baseline_af5acbf_grid_audit.txt) 实测的 `xc7vx690t` 物理网格：
- 左半片 `X0Y0..X0Y9`：每区 `SLICE_X0..X105`（`5,300` Slices = `21,200` LUTs；`Y4/Y5` 为 `4,700` Slices = `18,800` LUTs）、`140` 颗 `DSP48`、`70` 块 `RAMB36`。
- 右半片 `X1Y0..X1Y9`：每区 `SLICE_X106..X221`（`5,550–5,800` Slices = `22,200–23,200` LUTs）、`220` 颗 `DSP48`、`75–80` 块 `RAMB36`。
- 全局时钟缓冲 `u_bufg` 位于 **`BUFGCTRL_X0Y16`（`Y4/Y5` 中心脊线）**，差分时钟输入位于 `X1Y8`。
- 每个 32 通道组 `g ∈ {0..7}` 精确含：**`32` 块权重 `RAMB36E1`**（`g_weight_group[g]`）+ **`50` 或 `55` 颗 `DSP48E1`** 及对应 PE 簇（`col_base / 32 == g`）+ **`32` 个移位使能 FF** + **`8` 路排空与反量化器（`g_lane[8g..8g+7]`）**，合计约 `~11,000 LUTs / ~16,800 FFs / 32 RAMB36 / 55 DSP`——恰好是 **1 个时钟区容量的 ~55%（LUT）/ 45%（BRAM）/ 39%（DSP）**！

## 4. 评测协议

1. **同源控制**：先运行一次 `synth_design + opt_design` 产出公共检查点 `v2_resident_registered_opt.dcp`，三个实验分支从**完全同一份逻辑网表**分叉执行布局布线，彻底消除综合随机差异。
2. **时序与物理验收**：检查 `route_status.rpt`（0 路由错误）与 `summary.csv`（`WNS >= 0, WHS >= 0`），并用 `query_fpga_grid.tcl` 统计激活时钟区数量及三类高频通路曼哈顿距离分布。
3. **门级全量 SAIF 功耗双工况实测**：对 `baseline_af5acbf` 及所有布通分支导出 `funcsim` 网表，在真实抓取 π₀.₅ 样本（`pi05_phaseq_gemm_samples.zip`，SHA256 `2d2861c4...`）的两个代表性全量工况上运行 VCS 原生 SAIF + Vivado `report_power`（校验 `BW_PASS` 与逐拍 `metrics.txt` 一致）：
   - **工况 A（计算密集线性层）**：`qkv_proj (K=256, 50 tiles, 41.23% BG skip, 17,484 cycles)` 全量 SAIF；
   - **工况 B（极高稀疏排空密集注意力层）**：`pv (K=768, 80 tiles, KV-INT4, 98.48% BG skip, 14,193 cycles)` 全量 SAIF。

## 5. 实验变量与分组

| 组名 | 外框 Pblock | 内部通道共置划分 | `power_opt_design` | 设计意图 |
| :--- | :--- | :--- | :---: | :--- |
| `baseline_af5acbf` | 无（散落 12 时钟区，`Y0..Y4`） | 无 | 否 | 现行已归档 200 MHz 基线 |
| `arm1_pblock_8grp_cr` | **`CLOCKREGION_X0Y2:CLOCKREGION_X1Y5`**（紧贴 `BUFGCTRL_X0Y16` 的 8 个区） | **蛇形 1 区/组**：`g=0..3 → X0Y2..X0Y5`，`g=4..7 → X1Y5..X1Y2`；共享 IA RAM 与顶层收发寄存器留外框 | 否 | 纯物理共置：将所有通道内权重/乘累加/排空连线锁在单时钟区内 |
| `arm2_pblock_6cr_compact` | **`CLOCKREGION_X0Y2:CLOCKREGION_X1Y4`**（高密度 6 个区，~71% LUT / 75% BRAM） | 左右半球共置：`g=0..3 → X0Y2:X0Y4`，`g=4..7 → X1Y2:X1Y4` | 否 | 检验更极限的面积压缩能否进一步降线长与时钟树，或触发拥塞 |
| `arm3_pblock_8grp_cr_pwropt` | 同 `arm1`（`X0Y2:X1Y5`） | 同 `arm1`（8 组蛇形 1 区/组） | **是** | 检验 8 单 CR 共置 + BRAM/FF 自动门控使能（诊断对照） |
| `arm4_pblock_6cr_compact_pwropt` | 同 `arm2`（`X0Y2:X1Y4`，已验证 200 MHz 收敛） | 同 `arm2`（左右半球共置：`g=0..3 → X0Y2:X0Y4`，`g=4..7 → X1Y2:X1Y4`） | **是** | **主力候选**：200 MHz 收敛的 6-CR 紧凑共置 + `power_opt_design` 联合降功耗 |

## 6. 运行命令（支持 `nohup` 独立后台运行）

```bash
setsid nohup bash experiments/2026-12-05_power_pblock-colocation-10x256/scripts/run_all.sh \
  > outputs/2026-12-05_power_pblock-colocation-10x256/nohup_run.log 2>&1 < /dev/null & disown
```

## 7. 输出与证据目录映射

| 类别 | 路径 | 入库策略 | 状态 |
| :--- | :--- | :---: | :---: |
| 大体积运行产物（`opt.dcp`、各组 `routed.dcp`、编译库） | `outputs/2026-12-05_power_pblock-colocation-10x256/` | 不入库 | `done` |
| 基线网格审计、各组时序/功耗报告与对比汇总 CSV | `experiments/2026-12-05_power_pblock-colocation-10x256/evidence/` | 入库 | `done` |

## 8. 风险与引用限制

- 若某分支布通后出现 `WNS < 0` 或 `WHS < 0`，其功耗数据仅作拥塞/线长机理对照，**不得作为 200 MHz 合规签核配置引用**。
- `power_opt_design` 可能改变部分寄存器使能网络命名，门级仿真必须通过 `tb_stream.sv` 逐拍 `BW_PASS` 与 `metrics.txt` 完全相等校验方可采信。
