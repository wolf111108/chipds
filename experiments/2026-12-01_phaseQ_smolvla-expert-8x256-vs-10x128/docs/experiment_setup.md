# 实验设置（Experiment Setup）

- **实验名称**：`2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128`
- **状态**：`done`
- **负责人**：wolf111108
- **创建日期**：2026-12-01
- **相关前序实验**：[`2026-11-30_snapshot_p8c256-wreuse-sparsity`](../../2026-11-30_snapshot_p8c256-wreuse-sparsity/docs/experiment_setup.md) · `VLA_tcs2` Phase Q 采样实验

---

## 1. 实验目的

1. 将真实闭环推理抓取的 **SmolVLA Action Expert 整层（Block 6，9 个算子）** 映射到 Soft16 L64 硬件核，量化两项算子映射优化的收益：
   - **共享 IA 线性层列拼接融合**：将共享同一量化激活输入的 `q+k+v` 与 `gate+up` 分别沿输出通道拼接为单一作业，消除尾通道零填充；
   - **PV 高低半字节并排（`paired`）**：针对 `PV` 右操作数 INT8 且输出列 `N=64 ≤ C/2` 的特性，将低/高 4 bit 并排装入同一 `256` 列或 `128` 列 tile，把两次左操作数扫描合并为一次。
2. 对比 `8×256`（2,048 PE）与 **`10×128`（1,280 PE，精确整除动作块 `M=50 = 5×10`）** 两种物理阵列在完整 SmolVLA Block 上的周期得失，并在 VC709 上验证 `10×128` 快照版的 **200 MHz** 一次布线收敛。

## 2. 环境与版本

| 项目 | 值 |
| :--- | :--- |
| 主机与环境 | `gpupro6000c` / `gpupro6000d` · Python 3.12 + NumPy |
| 仓库分支与提交 | `d24f201`（线性融合）· `17e4a80`（PV 配对）· `084f1e7`（8×256 整块）· `48844ae`（10×128 对照与 200 MHz 布线） |
| RTL 仿真器 | Synopsys VCS `P-2019.06-SP2-9` |
| 综合与布线工具 | Xilinx Vivado `2018.3`（`xc7vx690tffg1761-2`） |

## 3. 硬件配置与输入数据源

| 项目 | 值 |
| :--- | :--- |
| 物理阵列与排空通道 | `8×256`（2,048 PE，340 DSP） vs `10×128`（1,280 PE，215 DSP） · `K_MAX=768, ROW_DRAIN_LANES=64` |
| 时钟周期与片外带宽 | `5.000 ns`（`200.0 MHz`） · 片外输入带宽 `16 GB/s` |
| 路由检查点（DCP） | `10×128` 板级寄存顶层 `v2_resident_registered` @ `48844ae`（`WNS +0.044 ns / WHS 0.000 ns`） |
| 工作负载样本与 SHA256 | `VLA_tcs2` Phase Q 导出的 LIBERO Goal task 0 真实推理样本（Block 6，`flow_step=0`，`manifest.json` SHA256 `75d71839…115f2d`，见 [`../evidence/phaseq_array_10x128_48844ae/inputs_manifest.json`](../evidence/phaseq_array_10x128_48844ae/inputs_manifest.json)） |

## 4. 评测协议

| 项目 | 值 |
| :--- | :--- |
| 计时边界 | 每个融合算子组从首次输入装载至末次 `drain_done`；注意力 `qk` / `pv` 按 `head 0` 实测周期 × 15 头折算 |
| 正确性校验 | 逐元素校验 `A @ B + bias == normal_i32`（包括 `W8` 低半字节 `-8` 偏移补偿），RTL 记分板逐拍 `BW_PASS` |
| 核心指标 | 单算子与整块周期、延迟 (ms)、等效 dense GOPS、阵列比值、VC709 布线 WNS/LUT/FF/DSP |

## 5. 实验变量与分组

| 组名 | 脚本参数 | 变量取值 | 固定项 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `linear_separate` vs `fused` | `--linear-layout` | 7 个独立投影 vs 4 个融合投影 | `8×256`, 16 GB/s | 验证共享 IA 拼接收益 |
| `pv_serial` vs `paired` | `--pv-layout compare` | 双趟串行 W4 vs 单趟并排 W4 | `8×256`, `N=64` | 验证 PV 配对加速 |
| `array_8x256` vs `10x128` | `run_phaseq_block.sh --compare` | `P=8,C=256` vs `P=10,C=128` | 融合线性 + paired PV | 评估行对齐收益与列减半代价 |
| `route_10x128_snapshot` | `--registered-window-snapshot` | `P=10, C=128` 板级实现 | 5.000 ns | 验证 `P=10` 物理时序可行性 |

## 6. 运行命令

```bash
S=experiments/2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/scripts
O=outputs/2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128

# 1. 映射与逻辑 MAC 记账单元测试（无需样本与 VCS）
python3 -m unittest "$S/test_phaseq_expert.py" -v

# 2. 线性层融合对比与 PV 配对对比
bash "$S/run_phaseq_linear.sh" --compare "$O/linear-ab" --sim vcs --gbps 16
python3 "$S/phaseq_expert.py" --pv-layout compare --out "$O/pv-ab" --sim vcs --gbps 16

# 3. 8x256 vs 10x128 完整 Block 对比
bash "$S/run_phaseq_block.sh" --compare "$O/array-ab" --sim vcs --gbps 16

# 4. 10x128 快照版 VC709 200 MHz 布局布线
bash v2/scripts/run_route.sh --registered-window-snapshot "$O/route-10x128" 10 128 768 5.0
```

## 7. 输出与证据目录映射

| 类别 | 路径 | 入库策略 | 状态 |
| :--- | :--- | :---: | :---: |
| 大体积运行产物 | `outputs/2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/` | 不入库 | `done` |
| 线性融合与 PV 配对证据 | [`../evidence/phaseq_linear_fused_d24f201/`](../evidence/phaseq_linear_fused_d24f201/) · [`../evidence/phaseq_pv_paired_17e4a80/`](../evidence/phaseq_pv_paired_17e4a80/) | 入库 | `done` |
| 8×256 整块与 PV 窗口功耗 | [`../evidence/phaseq_expert_084f1e7/`](../evidence/phaseq_expert_084f1e7/) · [`../evidence/pv_window_power_5d7b2f6/`](../evidence/pv_window_power_5d7b2f6/) | 入库 | `done` |
| 8×256 vs 10×128 整块对比报告 | [`../evidence/phaseq_array_10x128_48844ae/`](../evidence/phaseq_array_10x128_48844ae/README.md) | 入库 | `done` |
| 10×128 板级 200 MHz 收敛报告 | [`../evidence/registered_snapshot_10x128_48844ae/`](../evidence/registered_snapshot_10x128_48844ae/README.md) | 入库 | `done` |

## 8. 风险与引用限制

- `8×256 vs 10×128` 性能表基于行为级 DSP RTL 回放，注意力多头按 `head 0 × 15` 统计折算（尚未建模跨头共享 KV 驻留，该机制在下一实验 `10×256` 中引入）。
- `10×128` 虽使 PE 总数减少 `37.5%`，因此绝对周期长于 `8×256` 属算力规模缩减的必然结果，直接启发了后续 **同时保留 `P=10` 行对齐与 `C=256` 全列宽的 `10×256` 阵列**。
