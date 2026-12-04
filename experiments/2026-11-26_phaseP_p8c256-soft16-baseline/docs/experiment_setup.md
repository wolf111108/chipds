# 实验设置（Experiment Setup）

- **实验名称**：`2026-11-26_phaseP_p8c256-soft16-baseline`
- **状态**：`done`
- **负责人**：wolf111108
- **创建日期**：2026-11-26
- **相关前序实验**：历史 `row32` DSP48 累加基线（见 [`../../archive/README.md`](../../archive/README.md)）

---

## 1. 实验目的

1. 验证将每 PE 累加器从 DSP48E1（`row32`，耗用 2,388 颗 DSP）改为 **16-bit LUT 单平面累加器（`V2_SOFT16_PLANE`）** 后，DSP 消耗大幅下降的同时能否在 VC709 上闭合 **200 MHz（5.000 ns）** 时序。
2. 将排空通道由 32 路升级为 **64 路（`ROW_DRAIN_LANES=64`）**，消除每平面排空尾部瓶颈（`71 → 39` 拍/平面），并在 2–128 GB/s 七档片外输入带宽下量化 560-tile `gate_proj` 的端到端稀疏加速比与端口物理上限。
3. 在唯一闭合 200 MHz 的裸核 OOC 检查点（`66a39ff`）上完成 2-tile 门级 SAIF 动态功耗验证。

## 2. 环境与版本

| 项目 | 值 |
| :--- | :--- |
| 主机与环境 | `gpupro6000c` · Python 3.12 + NumPy |
| 仓库分支与提交 | `feat/v2-minimal-sparse-gemm` @ `a4d9244`（板级 L64）/ `66a39ff`（裸核 OOC 收敛）/ `d843a93`（2-tile 裸核功耗） |
| RTL / 门级仿真器 | Synopsys VCS `P-2019.06-SP2-9` · Xilinx XSim `2018.3`（裸核 2-tile SAIF） |
| 综合 / 布线 / 功耗工具 | Xilinx Vivado `2018.3`（build 2405991，器件 `xc7vx690tffg1761-2`） |

## 3. 硬件配置与输入数据源

| 项目 | 值 |
| :--- | :--- |
| 物理阵列与排空通道 | `P=8, C=256, K_MAX=768` · `ROW_DRAIN_LANES=64`（对照 `32`） · `RESIDENT_TILES=2` |
| 时钟周期与片外带宽 | `5.000 ns`（`200.0 MHz`） · 带宽扫描 `2, 4, 8, 16, 32, 64, 128 GB/s`（窄写口上限 `136 B/拍 = 27.2 GB/s`） |
| 路由检查点（DCP） | 板级 `v2_resident_registered`（`a4d9244`）· 裸核 `v2_gemm_core`（`66a39ff`） |
| 工作负载样本与 SHA256 | Phase P 10 步 `expert.layers.0.mlp.gate_proj`（`M=50, K=720, N=2048`，560 tiles，派生 `BG50` `seed=42`；向量哈希见 [`../evidence/soft16_l64_a4d9244/workload.json`](../evidence/soft16_l64_a4d9244/workload.json)） |

## 4. 评测协议

| 项目 | 值 |
| :--- | :--- |
| 计时边界 | 首次输入 SRAM 写入周期至末次 `drain_done` 采样沿（含首块冷装载与末块排空） |
| 正确性校验 | 逐拍比对 64 路 `ACC32`、`FP32`、坐标及 `lane_mask`，并校验四平面按 `1/4/16/64` 加权精确还原整数点积（`BW_PASS`） |
| 核心指标 | 端到端周期、延迟 (ms)、`cycles_per_drain`、PE 利用率、等效 GMAC/s、WNS/WHS、2-tile 核动态功耗 (W) |

## 5. 实验变量与分组

| 组名 | 配置参数 | 自变量取值 | 固定控制项 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `soft16_l32` | `--lanes 32` | 32 路排空（每平面 64 有效拍） | `8×256`, BG50 | 排空对比基线 |
| `soft16_l64` | `--lanes 64` | 64 路排空（每平面 32 有效拍） | `8×256`, BG50 | 主线 64 路基线 |
| `bw_sweep` | `sweep` | `2..128 GB/s` × `{dense, skip}` | `8×256`, L64 | 14 点带宽与端口饱和测试 |
| `ooc_sync_clear` | `--soft16-core` | 移除 `valid_e5` 冗余 `!rst` | `8×256`, L64 | 裸核 OOC 200 MHz 收敛验证 |
| `bare_power2` | `power2 --bare-dcp` | 前 2 个 tile 连续门级回放 | 16 GB/s, `66a39ff` | 裸核门级 SAIF 功耗测量 |

## 6. 运行命令

```bash
# 1. 定向回归
python3 v2/sim/soft16/run.py --sim vcs

# 2. 生成 BG50 回放源并执行 560-tile 带宽扫描
bash experiments/2026-11-26_phaseP_p8c256-soft16-baseline/scripts/run_phasep.sh full \
  --sim vcs --target-bg-sparsity 0.50 --seed 42 \
  --out outputs/2026-11-26_phaseP_p8c256-soft16-baseline/bg50
python3 experiments/2026-11-26_phaseP_p8c256-soft16-baseline/scripts/measure.py sweep \
  outputs/2026-11-26_phaseP_p8c256-soft16-baseline/bg50 \
  outputs/2026-11-26_phaseP_p8c256-soft16-baseline/soft16-l64-bw

# 3. VC709 5 ns 板级与裸核实现
bash v2/scripts/run_route.sh --soft16-plane outputs/2026-11-26_phaseP_p8c256-soft16-baseline/route-registered
bash v2/scripts/route_standalone_core.sh outputs/2026-11-26_phaseP_p8c256-soft16-baseline/route-bare
```

## 7. 输出与证据目录映射

| 类别 | 路径 | 入库策略 | 状态 |
| :--- | :--- | :---: | :---: |
| 大体积运行产物 | `outputs/2026-11-26_phaseP_p8c256-soft16-baseline/` | 不入库 | `done` |
| L64 带宽扫描与板级 200 MHz 报告 | [`../evidence/soft16_l64_a4d9244/`](../evidence/soft16_l64_a4d9244/README.md) | 入库 | `done` |
| 裸核 OOC 200 MHz 收敛报告 | [`../evidence/soft16_sync_clear_priority_66a39ff/`](../evidence/soft16_sync_clear_priority_66a39ff/README.md) | 入库 | `done` |
| 裸核 2-tile 门级 SAIF 功耗报告 | [`../evidence/soft16_power_bare_2tile_d843a93/`](../evidence/soft16_power_bare_2tile_d843a93/README.md) | 入库 | `done` |
| L32 流式基线记录 | [`../evidence/soft16_stream_5303e3a/`](../evidence/soft16_stream_5303e3a/) | 入库 | `done` |

## 8. 风险与引用限制

- `66a39ff` 的裸核 OOC 200 MHz 收敛仅对「窄 IA 写口 + 单 ACC」RTL 成立，不可外推至后续宽 IA 窗口或双 ACC 快照版本。
- `3.331 W / 3.738 W` 为 **仅前 2 个 tile** 的裸核门级 SAIF 实测功耗；外推至 560 tile 属线性估算而非实测。
