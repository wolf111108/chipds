# 实验设置（Experiment Setup）

- **实验名称**：`2026-12-04_pi05_captured-kv8-kv4-power-edap`
- **状态**：`done`
- **负责人**：wolf111108
- **创建日期**：2026-12-04
- **相关前序实验**：[`2026-12-03_pi05_10x256-200mhz-mqa-bg50`](../../2026-12-03_pi05_10x256-200mhz-mqa-bg50/docs/experiment_setup.md)

---

## 1. 实验目的

1. 在 VC709 200 MHz 已布线收敛的两份 `10×256` 板级寄存检查点（`serial` 与 `snapshot`）上，使用**真实推理抓取的 π₀.₅ Action Expert 单层样本（Block 9，`1.0736 GMAC`）**，通过 VCS 原生门级 SAIF + Vivado `report_power` 完成高置信度（`Design Nets Matched = 97%`）功耗与能耗签核。
2. 对比 **原始 `INT8 KV`**（`qk` 双趟串行 W4、`pv` 高低半字节并排）与 **按列对称量化 `INT4 KV`（Scheme A，`[-8, 7]`）** 在三组硬件配置下的周期、片外流量、分算子/分模块能耗收益。
3. 引入计入双 ACC 快照额外资源开销（+18,700 LUT / +40,960 FF）的 **$\text{EDAP} = E_{\text{block}} \times D_{\text{block}} \times (\text{LUT} + 72 \times \text{DSP})$** 与消除工作负载规模影响的 **$\text{EDAP} / N_{\text{MAC}}^2$**，定量裁决双 ACC 快照与 `INT4 KV` 的综合能效-延迟-面积收益。

## 2. 环境与版本

| 项目 | 值 |
| :--- | :--- |
| 主机与环境 | `gpupro6000a` · Python 3.12 + NumPy（临时 SAIF 置于 `/dev/shm` 用完即删） |
| 仓库分支与提交 | `feat/v2-sparse-gemm-10x256` @ **`fb22ccb`**（DCP 布线提交 `af5acbf`） |
| RTL / 门级仿真器 | Synopsys VCS `P-2019.06-SP2-9`（`$set_gate_level_monitoring("on")` + `$toggle_report`） |
| 功耗签核工具 | Xilinx Vivado `2018.3`（`report_power` + `read_saif`） |

## 3. 硬件配置与输入数据源

| 项目 | 值 |
| :--- | :--- |
| 物理阵列与面积换算 | `P=10, C=256, K_MAX=768, L64, DSP=425`<br>纯核 `u_dut`：`serial 70,073 LUT`（`100,673 Eq.LUT`）/ `snapshot 88,773 LUT`（`119,373 Eq.LUT`）<br>全片顶层：`serial 72,466 LUT`（`103,066 Eq.LUT`）/ `snapshot 91,166 LUT`（`121,766 Eq.LUT`） |
| 时钟周期与片外带宽 | `5.000 ns`（`200.0 MHz`） · 输入带宽 `16 GB/s` |
| 路由检查点与 SHA256 | `serial`: `b2c053cd58cecbbbad8a6aaec3cc399d860fd519893bbd117a225f1bacfee3b6`<br>`snapshot`: `e59d3385186d86cff7df8d7d95c438585032d97b4c1932feda7f01f7286cbdb1` |
| 真实抓取样本与 SHA256 | `pi05_phaseq_gemm_samples.zip`（SHA256 `2d2861c4059cb201add3954e6cd7600be14422a236016736f7cc1dd4e793bbb1`；原始 `manifest.json` SHA256 `1dcaba826ab15b461696855bd8cd390854298fff02ca739cb5ce92871e225f04`；Block 9，`logical_macs = 1,073,561,600`） |

## 4. 评测协议

| 项目 | 值 |
| :--- | :--- |
| 门级功耗与差分校准 | ≤65,000 拍作业直接跑全量门级 SAIF；大作业采用两前缀精确差分（消去 `w_group<2` 启动与收尾瞬态），并在 50-tile `qkv_proj K=256` 上对全量 SAIF 做交叉校准（实测误差 `+0.0039%–+0.105%`） |
| 正确性校验 | 门级 `metrics.txt` 与行为 RTL 逐字段相等，全部门级与 RTL 任务输出 `BW_PASS` |
| 核心指标 | 周期、延迟、GOPS、片外输入 MB、`u_dut` 核动态功率/能量、全片总能量、`EDAP`、$\text{EDAP}/N_{\text{MAC}}^2$ |

## 5. 实验变量与分组

| 轮次 | KV 量化方案 | 硬件配置（各轮 3 组） | 固定项 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `kv_int8` | 原始 INT8 KV（`qk` 双趟串行，`pv` 配对） | `dense_l64` / `skip_l64` / `skip_l64_snapshot_reuse` | `10×256`, 200 MHz, 16 GB/s | 真实采样基线轮 |
| `kv_int4` | Scheme A 按列对称 INT4 KV（单趟 W4） | 同上 | 同上（4 个 W4 线性层不变） | 验证注意力 KV 减半的延迟/能耗/EDAP 跃升 |

## 6. 运行命令

```bash
S=experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/scripts
O=outputs/2026-12-04_pi05_captured-kv8-kv4-power-edap

# 1. 数据集归一化与 Scheme A INT4 量化单元测试
python3 -m unittest "$S/test_pi05_captured.py" -v

# 2. 串行跑完 kv_int8 + kv_int4 的 VCS RTL 与 200 MHz 门级 SAIF 功耗套件
bash "$S/run_pi05_captured_suite.sh" pi05_phaseq_gemm_samples.zip "$O/suite"

# 3. 复算整层与逐算子 EDAP 及 EDAP / MAC^2
python3 "$S/compute_edap.py" --suite-dir "$O/suite" --out-dir "$O/suite"
```

## 7. 输出与证据目录映射

| 类别 | 路径 | 入库策略 | 状态 |
| :--- | :--- | :---: | :---: |
| 大体积运行产物 | `outputs/2026-12-04_pi05_captured-kv8-kv4-power-edap/`（原运行目录 `build/pi05-captured-suite-10x256/`） | 不入库 | `done` |
| 76 份完整原始报告、CSV 与 EDAP 表 | [`../evidence/pi05_captured_power_10x256_fb22ccb/`](../evidence/pi05_captured_power_10x256_fb22ccb/README.md) | 入库（`cmp` `OK=74, BAD=0`） | `done` |

## 8. 风险与引用限制

- 功耗实测基于 VC709 板级寄存顶层 `v2_resident_registered`，不含片外 DRAM 读写功耗；引用时须区分纯核 `u_dut` 动态能耗与含静态漏电的全片总能耗。
- 本实验基于真实抓取 π₀.₅ 轨迹，严禁与合成 `BG50` 混画稀疏趋势曲线；`INT4 KV` 为硬件评估，未包含端到端机器人策略成功率回归。
