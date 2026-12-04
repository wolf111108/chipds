# 实验设置（Experiment Setup）

- **实验名称**：`2026-12-03_pi05_10x256-200mhz-mqa-bg50`
- **状态**：`done`
- **负责人**：wolf111108
- **创建日期**：2026-12-03
- **相关前序实验**：[`2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128`](../../2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/docs/experiment_setup.md)

---

## 1. 实验目的

1. 将物理阵列扩展至 **`10×256`（2,560 PE，425 DSP，160 B IA 写窗口）**，同时消除动作块 `M=50` 的行尾填充并保留 `C=256` 的满通道吞吐。
2. 将 `HALF_BUFFERS` 的 `compute_bank` 扩展为 **24-bit 解耦控制（独立选择 `W_half` 与 `IA_half`）**，支持 π₀.₅ 的 **8:1 GQA/MQA** 将 8 个查询头沿 `M=400` 拼接，使 `K`/`V` 驻留在一个权重半区而 `Q`/`P` 在两个激活半区乒乓流转，把注意力 KV 权重搬运削减 **87.5%**。
3. 解决 `10×256` 放大后的两处关键时序违例（10-token IA BRAM 读出归约 + 40,960 个 `drain_q` 快照广播扇出），使 `serial` 与 `snapshot` 两套板级顶层在 VC709 **200 MHz（5.000 ns）** 下均一次布线收敛。

## 2. 环境与版本

| 项目 | 值 |
| :--- | :--- |
| 主机与环境 | `gpupro6000a` · Python 3.12 + NumPy |
| 仓库分支与提交 | `feat/v2-sparse-gemm-10x256` @ `96caf40` → `95193bd` → **`af5acbf`**（200 MHz 双收敛基线） |
| RTL 仿真器 | Synopsys VCS `P-2019.06-SP2-9` |
| 综合与布线工具 | Xilinx Vivado `2018.3`（`xc7vx690tffg1761-2`） |

## 3. 硬件配置与输入数据源

| 项目 | 值 |
| :--- | :--- |
| 物理阵列与排空通道 | `P=10, C=256, K_MAX=768, ROW_DRAIN_LANES=64, IA_WINDOW_WRITE=1`（24-bit 解耦半区） |
| 时钟周期与片外带宽 | `5.000 ns`（`200.0 MHz`） · 片外输入带宽 `16 GB/s` |
| 路由检查点（DCP）与 SHA256 | `serial` (`WNS +0.099 ns`): `b2c053cd58cecbbbad8a6aaec3cc399d860fd519893bbd117a225f1bacfee3b6`<br>`snapshot` (`WNS +0.166 ns`): `e59d3385186d86cff7df8d7d95c438585032d97b4c1932feda7f01f7286cbdb1` |
| 工作负载样本与 SHA256 | OpenPI `pi05=True` (`gemma_300m`) Action Expert 单层合成 `BG50`（`seed=20261203`，前缀 `F=968`，`S=1018`，含 2 个 `M=1` adaRMS 调制投影共 8 个融合作业，`1,079,853,056` MAC；见 [`../evidence/pi05_bg50_mqa_10x256_af5acbf/inputs_manifest.json`](../evidence/pi05_bg50_mqa_10x256_af5acbf/inputs_manifest.json)） |

## 4. 评测协议

| 项目 | 值 |
| :--- | :--- |
| 计时边界 | 各作业从首次输入写入至末次 `drain_done` 采样沿，覆盖全部 8 头 MQA `M=400` 连续流式执行 |
| 正确性校验 | 42 组 VCS 仿真全部 `BW_PASS`，逐元素核对 25 个逻辑矩阵乘的整数累加结果 |
| 核心指标 | 周期、延迟 (ms)、等效 GOPS、KV `weight_bytes`、板级 WNS/WHS、LUT/FF/BRAM/DSP |

## 5. 实验变量与分组

| 组名 | 配置 / 脚本 | 变量取值 | 固定项 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `route_serial_10x256` | `--registered-window-serial` | 单 ACC 寄存顶层 | `10×256`, 5.0 ns | 基准物理实现 |
| `route_snapshot_10x256` | `--registered-window-snapshot` | 双 ACC 快照（40,960 `drain_q`）+ 二级扇出 + IA `DOB_REG=1` | `10×256`, 5.0 ns | 高性能物理实现 |
| `pi05_bg50_mqa` | `run_experts_10x256.sh --workload pi05` | `dense_l64` / `skip_l64` / `skip_l64_snapshot_reuse` | 16 GB/s, `F=968` | 合成 BG50 MQA 三配置消融 |

## 6. 运行命令

```bash
S=experiments/2026-12-03_pi05_10x256-200mhz-mqa-bg50/scripts
O=outputs/2026-12-03_pi05_10x256-200mhz-mqa-bg50

# 1. BG50 分布与 8 头 MQA 分块单元测试
python3 -m unittest "$S/test_pi05_block.py" -v

# 2. VC709 10x256 板级 200 MHz 布局布线
bash v2/scripts/run_route.sh --registered-window-serial   "$O/route-serial"   10 256 768 5.0
bash v2/scripts/run_route.sh --registered-window-snapshot "$O/route-snapshot" 10 256 768 5.0

# 3. 合成 pi0.5 Expert MQA 三配置 VCS 回放（及可选门级功耗）
bash "$S/run_experts_10x256.sh" "$O/pi05-bg50" --workload pi05 --sim vcs
bash "$S/run_pi05_power_10x256.sh" --out "$O/pi05-bg50-power"
```

## 7. 输出与证据目录映射

| 类别 | 路径 | 入库策略 | 状态 |
| :--- | :--- | :---: | :---: |
| 大体积运行产物（含两份 200 MHz 收敛 DCP） | `outputs/2026-12-03_pi05_10x256-200mhz-mqa-bg50/`（当前本地亦保留于 `build/registered-*-10x256-af5acbf/`） | 不入库 | `done` |
| 10×256 板级 200 MHz 双收敛报告 | [`../evidence/registered_window_10x256_af5acbf/`](../evidence/registered_window_10x256_af5acbf/README.md) | 入库 | `done` |
| 200 MHz 收敛后 π₀.₅ MQA BG50 回放报告 | [`../evidence/pi05_bg50_mqa_10x256_af5acbf/`](../evidence/pi05_bg50_mqa_10x256_af5acbf/README.md) | 入库 | `done` |
| 前序未切分流水线对照记录 | [`../evidence/pi05_bg50_mqa_10x256_95193bd/`](../evidence/pi05_bg50_mqa_10x256_95193bd/) · [`../evidence/pi05_bg50_10x256_96caf40/`](../evidence/pi05_bg50_10x256_96caf40/) | 入库 | `done` |

## 8. 风险与引用限制

- 本实验性能结果基于**合成均匀 50% BG 稀疏（BG50）**输入，旨在验证 24-bit MQA 解耦半区功能与 200 MHz 时序切分后的周期开销（仅 `+0.41%`）；真实推理稀疏分布与门级实测功耗请引用下一实验 [`2026-12-04_pi05_captured-kv8-kv4-power-edap`](../../2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/experiment_setup.md)。
