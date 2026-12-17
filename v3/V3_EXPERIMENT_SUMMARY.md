# V3 全整数端到端 GEMM + 片上 Softmax 架构与 Fig. 7 实验总结

> 日期：2026-12-12 · 目标器件：`xc7vx690tffg1761-2` (VC709, 28 nm) · 目标频率：200 MHz (`5.0 ns`) · 阵列规模：`10×256` (`425 DSP48E1`, `L64` 排空)

---

## 1. V3 数据流与核心优化

相比 `v2`（仅输出未跨平面累加的 FP32 单平面结果、无片上 Softmax），`v3`（顶层 [v3_gemm_core.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_gemm_core.sv)）在保持前端 `mm_tile_frontend` 与 `10×256` PE 阵列不变的前提下，重构了整个输出后端，实现 **端到端全整数数据流 + 片上双缓冲 Softmax**：

1. **[v3_row_drain.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_row_drain.sv)**：彻底移除 `v2` 的 64 路 FP32 反量化器，仅做原始 16-bit 逐行下移排空（`11,167 → 809 LUT`，节省 **10,358 LUT**）。
2. **[v3_psum_accum_requant.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_psum_accum_requant.sv)**：
   - 跨 4 个 digit 平面（权值 `1/4/16/64`）无损移位累加至 **24-bit 有符号整数 Psum BRAM**（`7.5 KiB`，覆盖 $\pi_{0.5}$ 全算子上界 $|{\rm ACC}| \le 2^{22} < 2^{23}$）。
   - 最终平面采用 **2 级流水 + 4 级逐级裁宽的 9-bit 桶形选择器**（`16 → 12 → 10 → 9 bit`，`sh[3:0] = 0..15`）+ **9-bit `+1` 舍入** + **并行高位溢出掩码检测**，完成 64 路 PoT（Power-of-Two）右移再量化到 `INT8`（与 33-bit 朴素实现严格位等价，综合 LUT 从 `15,168 → 6,553 LUT`，下降 **56.8%**，Psum BRAM 省下 7 块 RAMB36）。
3. **[v3_int8_out_buf_softmax.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_int8_out_buf_softmax.sv)**：
   - **20 KiB Ping-Pong 双缓冲 INT8 输出缓存**（`320 × 512-bit`，8 块 SDP RAMB36），支持线性算子直接旁路输出，以及 `QK` 算子下 Softmax 与下一组 10 行 `QK` GEMM 并发重叠（隐藏 94.7% 的 Softmax 延迟）。
   - **16 路无乘法器/无除法器片上 Softmax**：基于 2 的幂次指数近似（$2^{15-\Delta}$）+ 256 项纯常量 `case` 倒数 ROM + **8-bit 3-bit 窄右移归一化**（`0 DSP`）；关键路径经 3 级平衡最大值树（`64→16→REG→2→REG→row_max_q`）、BRAM 读出寄存 `rd_word_pipe_q` 及 2 级指数加法树流水后，在综合阶段实现 200 MHz 0 违例（`WNS = +0.494 ns`，`1,887 LUT`）。

功能验证：[run_sim.py](file:///home/lfwang/lrn/chipds_new/v3/sim/run_sim.py) 在 VCS 下位精确通过（`V3_SIM_PASS`：`TEST 1: 40 beats, 0 errors`；`TEST 2: 640 beats, 0 errors, 0 mask_err`）。

### 1.1 关键算法与电路优化：33-bit 动态移位 → 9-bit 逐级裁宽桶形选择器

#### 优化前瓶颈（为何初版消耗 15,168 LUT）

PoT（Power-of-Two）对称舍入再量化的数学定义为：

$$q = \mathrm{clip}\!\left(\left\lfloor \frac{\mathrm{ACC} + 2^{\mathrm{sh}-1}}{2^{\mathrm{sh}}} \right\rfloor,\,-128,\,127\right)$$

按字面公式直接在 32-bit 累加器上实现时，64 路并行每路都需要：
1. **33-bit 动态热码与加法器**：先生成 `33'd1 << (sh - 1)`，再做 33-bit 加法；
2. **33-bit 全宽 5 级桶形右移器**：`sh[4:0]` 驱动 `33 × 5 = 165` 个 2:1 MUX；
3. **33-bit 饱和比较器**：判断移位结果是否 `> 127` 或 `< -128`。

64 路复制后，仅 `u_psum_accum_requant` 模块就占用了 **15,168 LUT**（且 32-bit Psum BRAM 占 28.5 块 BRAM36-eq）。

#### 四步严格位等价化简

1. **累加器与移位量按上界收窄（32-bit → 24-bit，`sh[4:0]` → `sh[3:0]`）**：
   $\pi_{0.5}$ Action Expert 全算子最大归约维 $K_{\max} = 4096$（`down_proj`），单通道最大绝对值 $|{\rm ACC}| \le 128 \times 8 \times 4096 = 2^{22} < 2^{23}$，因此 24-bit 有符号整数与 4-bit 移位量 `sh[3:0] ∈ [0, 15]` 严格无损（Psum BRAM 顺带从 28.5 降至 21.5 块）。
2. **「先移位、后加 1」消除 33-bit 动态加法器**：
   对任意整数 $\mathrm{ACC}$ 与 $\mathrm{sh} \ge 1$，把加 $2^{\mathrm{sh}-1}$ 后右移 $\mathrm{sh}$ 位等价拆成「右移后加舍入位」：
   $$\left\lfloor \frac{\mathrm{ACC} + 2^{\mathrm{sh}-1}}{2^{\mathrm{sh}}} \right\rfloor = \left\lfloor \frac{\mathrm{ACC}}{2^{\mathrm{sh}}} \right\rfloor + \mathrm{ACC}[\mathrm{sh}-1]$$
   实现时在 `acc_val` 最低位补 1 个 `0` 组成 25-bit 向量 `x = {acc_val, 1'b0}`，只需从 `x` 中切出连续 **9-bit 窗口** `s4[8:0] = x[sh+8 : sh]`：
   - 高 8 位 `win = s4[8:1]` 即为截断商；
   - 最低位 `rbit = s4[0]` 即为舍入位（当 `sh == 0` 时自动取到补入的 `0`，无需额外分支）；
   - 舍入退化为一次 **9-bit `+1` 加法**：`q9 = {win[7], win} + {8'b0, rbit}`。
3. **4 级逐级裁宽桶形选择器（165 MUX → 47 MUX，−71.5%）**：
   由于最终只需要 9-bit 窗口 `s4[8:0]`，每一级 2:1 选择后可**立即丢弃后续级别不再需要的高位**（见 [v3_psum_accum_requant.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_psum_accum_requant.sv#L110-L117)）：
   ```systemverilog
   x  = {acc_val, 1'b0};             // 25-bit
   s1 = sh[3] ? x[23:8]  : x[15:0];  // 16-bit (丢弃高位)
   s2 = sh[2] ? s1[15:4] : s1[11:0]; // 12-bit
   s3 = sh[1] ? s2[11:2] : s2[9:0];  // 10-bit
   s4 = sh[0] ? s3[9:1]  : s3[8:0];  //  9-bit -> win = s4[8:1], rbit = s4[0]
   ```
   单路 2:1 MUX 数量从 `33 × 5 = 165` 降至 `16 + 12 + 10 + 9 = 47`。
4. **并行高位溢出掩码检测（替代 33-bit 饱和比较器）**：
   补码数右移 `sh` 位后不溢出 `INT8 [-128, 127]`，当且仅当窗口之上的全部高位 `acc_val[22 : 7+sh]` 都等于符号位 `acc_val[23]`：
   - 64 路**共享**同一份提前在 Stage 1 生成的 16-bit 掩码 `ovf_mask = 16'hFFFF << sh`；
   - 每路只需与桶形选择器并行执行一次异或与按位或：`diff = acc_val[22:7] ^ {16{acc_val[23]}}`，`ovf = |(diff & ovf_mask)`；
   - 若 `ovf == 1` 直接按符号位钳位至 `-128 / +127`；否则仅检查唯一进位边界 `win == +127 && rbit == 1`（`!q9[8] && q9[7]`）钳位至 `+127`。

#### 优化收益

- `u_psum_accum_requant` 综合面积从 **15,168 LUT → 6,553 LUT（−8,615 LUT，−56.8%）**，Psum BRAM 从 **28.5 → 21.5 BRAM36-eq（−7 块）**，VCS 回归 100% 位精确等价。
- 同理，[v3_int8_out_buf_softmax.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_int8_out_buf_softmax.sv#L475-L492) 的 Pass 3 归一化也应用了相同的「先窄移位、后加 1」等价变换（因 `sh = msb_q + diff ≥ 15`，直接将 23-bit 动态加法+移位压成 `recip_q[21:14] >> (sh - 15)` 的 8-bit 3-bit 窄移位 + `+1` 舍入），进一步为 Softmax 省下 ~1,000 LUT。

---

## 2. 综合与布局布线后面积及 200 MHz 时序对比

> 器件：`xc7vx690tffg1761-2`，时钟约束：`5.000 ns`（200 MHz），布局布线脚本：[route_v3_ooc.tcl](file:///home/lfwang/lrn/chipds_new/v3/impl/route_v3_ooc.tcl)。

| 配置 | 阶段 | Total LUTs | FFs | BRAM36-eq | DSP48E1 | Eq.LUT (`LUT+72×DSP`) | 200 MHz WNS |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `v2 D1/D2`（基线） | 已布线 | 70,073 | — | 328.0 | 425 | 100,673 | 收敛 |
| `v2 D3`（基线） | 已布线 | 88,850 | 144,395 | 328.0 | 425 | 119,450 | 收敛 |
| `v3 D3` 优化前 | OOC 综合 | 99,291 | 135,061 | 364.0 | 425 | 129,891 | −95.845 ns |
| `v3 D3` 优化后 | OOC 综合 | 89,283 | 136,709 | 357.5 | 425 | 119,883 | **+0.494 ns**（0 违例） |
| **V3 `serial`（D1/D2）** | **OOC 已布线** | **68,036**（−2,037） | **88,053** | **357.5** | **425** | **98,636**（−2.0%） | **+0.009 ns**（0 setup 违例） |
| **V3 `snapshot_rzg`（D3）** | **OOC 已布线** | **86,823**（−2,027） | **137,291**（−7,104） | **357.5**（+29.5） | **425** | **117,423**（−1.7%） | −0.083 ns（20/342,980 端点） |

- **面积结论**：因为移除了 64 路 FP32 反量化器，V3 D3 布线后 **LUT 净减 2,027（−2.3%）、FF 净减 7,104（−4.9%）、Eq.LUT 净减 1.7%**；新增资源主要为 **+29.5 块 BRAM36-eq**（21.5 块 Psum BRAM + 8 块双缓冲 INT8 输出缓存）。
- **时序说明**：V3 `serial`（D1/D2）布线后 `WNS = +0.009 ns` 直接收敛；V3 `snapshot_rzg`（D3）布线后 `WNS = -0.083 ns`（20 个端点，等效 $F_{\max} \approx 196.7\text{ MHz}$）。

---

## 3. Fig. 7 实验结果

最终生成图表（独立保存，未覆盖现有论文 `v2` 图表）：
- [v3_fig7_evaluation.png](file:///home/lfwang/lrn/chipds_new/v3/figures/v3_fig7_evaluation.png)
- [v3_fig7_evaluation.pdf](file:///home/lfwang/lrn/chipds_new/v3/figures/v3_fig7_evaluation.pdf)
- [v3_fig7_evaluation.svg](file:///home/lfwang/lrn/chipds_new/v3/figures/v3_fig7_evaluation.svg)

### 3.1 Panel (a)：17 点受控 BG 稀疏度 × 3 档带宽扫描（153 组全量 VCS RTL 仿真）

工作负载：`[50, 720] × [720, 2048]` gate projection（`73.728M MACs`），原始表：[panel_a_multibw_pivot.csv](file:///home/lfwang/lrn/chipds_new/outputs/v3_fig7/panel_a_multibw_pivot.csv)。

| 外部带宽 | 稀疏度 | D1 Dense (GOPS) | D2 +BG Skip (GOPS) | **D3 +Reuse & Snap. (GOPS)** | D3 vs D1 |
| --- | ---: | ---: | ---: | ---: | ---: |
| **4 GB/s** | 10% / 50% / 90% | 146.13 / 146.13 / 146.13 | 146.33 / 147.17 / 148.01 | **266.62 / 457.00 / 570.11** | 1.82× / 3.13× / **3.90×** |
| **8 GB/s** | 10% / 50% / 90% | 233.46 / 233.46 / 233.46 | 256.88 / 291.90 / 295.21 | **272.74 / 475.30 / 1100.25** | 1.17× / 2.04× / **4.71×** |
| **16 GB/s** | 10% / 50% / 90% | 235.77 / 235.77 / 235.77 | 259.69 / 437.02 / 587.26 | **275.91 / 485.00 / 1835.17** | 1.17× / 2.06× / **7.78×** |

关键现象：`D3 @ 4 GB/s (570 GOPS) ≈ D2 @ 16 GB/s (587 GOPS)`，在 4× 更低外部带宽需求下达到同等吞吐。

### 3.2 Panel (b)：真实采集 $\pi_{0.5}$ Block 9 7 档带宽 Roofline（231 组全量 VCS RTL 仿真）

工作负载：真实采集 $\pi_{0.5}$ Action Expert Block 9（`KV-INT4`，11 个子算子，共 `1,073,561,600 MACs`，`qk` 开启片上双缓冲 Softmax），原始表：[panel_b_bw_pivot.csv](file:///home/lfwang/lrn/chipds_new/outputs/v3_fig7/panel_b_bw_pivot.csv)。

| 外部带宽 | D1 吞吐 (GOPS) / 延迟 | D2 吞吐 (GOPS) / 延迟 | **D3 吞吐 (GOPS) / 延迟** | D3 vs D1 | D3 vs D2 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| **2 GB/s** | 73.82 / 29.088 ms | 73.97 / 29.026 ms | **304.37 / 7.054 ms** | 4.12× | 4.11× |
| **4 GB/s** | 146.95 / 14.611 ms | 147.58 / 14.549 ms | **447.87 / 4.794 ms** | **3.05×** | **3.03×** |
| **8 GB/s** | 228.24 / 9.407 ms | 293.70 / 7.311 ms | **469.14 / 4.577 ms** | 2.06× | 1.60× |
| **12 GB/s** | 229.03 / 9.375 ms | 375.48 / 5.718 ms | **472.48 / 4.544 ms** | 2.06× | 1.26× |
| **16 GB/s** | 229.43 / 9.359 ms | 398.56 / 5.387 ms | **474.16 / 4.528 ms** | **2.07×** | 1.19× |
| **24 GB/s** | 229.82 / 9.343 ms | 408.61 / 5.255 ms | **475.86 / 4.512 ms** | 2.07× | 1.16× |
| **32 GB/s** | 229.93 / 9.338 ms | 410.70 / 5.228 ms | **476.31 / 4.508 ms** | 2.07× | 1.16× |

- **拐点左移 4×**：D3 凭借 `4.4×` 更高的算术强度（`163.8 vs 37.1 OPs/B`），在边缘 FPGA 典型带宽 **`4 GB/s`** 处即达到计算上限的 **94.0%**（`447.9 / 476.3 GOPS`），而 D2 需到 `16 GB/s` 才接近饱和。

### 3.3 门级 SAIF 核心功耗、能耗与归一化 EDAP（4 / 8 / 16 GB/s，双点差分同口径）

共执行 **159 组** 200 MHz 布线后门级 SAIF + Vivado `report_power` 作业（小算子全量仿真，大算子采用与 `v2` 完全一致的双点差分法 `exact_differential` 消除冷启动偏差，全部作业 `match_pct = 100.0%`），原始表：[v3_saif_block_summary.csv](file:///home/lfwang/lrn/chipds_new/outputs/v3_fig7/v3_saif_block_summary.csv)。

| 带宽 | 设计 | 吞吐 (GOPS) | 延迟 (ms) | 核心动态功耗 (W) | 核心动态能耗 (mJ) | 能效 (GOPS/W) | 归一化 EDAP ($\downarrow$) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| **4 GB/s** | D1 | 146.95 | 14.611 | 2.656 | 38.803 | 55.33 | 48.521 |
| **4 GB/s** | D2 | 147.58 | 14.549 | 2.094 | 30.469 (−21.5%) | 70.47 | 37.937 |
| **4 GB/s** | **D3** | **447.87** | **4.794** | **4.547** | **21.798 (−43.8%)** | **98.50** | **10.647（4.56×）** |
| **8 GB/s** | D1 | 228.24 | 9.407 | 3.809 | 35.829 | 59.93 | 28.846 |
| **8 GB/s** | D2 | 293.70 | 7.311 | 3.573 | 26.123 (−27.1%) | 82.19 | 16.344 |
| **8 GB/s** | **D3** | **469.14** | **4.577** | **4.743** | **21.706 (−39.4%)** | **98.92** | **10.122（2.85×）** |
| **16 GB/s** | D1 | 229.43 | 9.359 | 3.824 | 35.790 | 59.99 | 28.665 |
| **16 GB/s** | D2 | 398.56 | 5.387 | 4.637 | 24.980 (−30.2%) | 85.95 | 11.517 |
| **16 GB/s** | **D3** | **474.16** | **4.528** | **4.788** | **21.682 (−39.4%)** | **99.03** | **10.003（2.87×）** |

---

## 4. 严格同口径下 V3 D3 vs `v2 D3` 对比

| 指标（`D3`） | `v2 D3`（无片上整数累加/Softmax） | **`v3 D3`（端到端 ACC24 + PoT INT8 + 双缓冲 Softmax）** | 变化 |
| --- | ---: | ---: | ---: |
| **LUT / FF** | 88,850 / 144,395 | **86,823 / 137,291** | −2.3% / −4.9% |
| **Eq.LUT (`LUT+72×DSP`)** | 119.5k | **117.4k** | **−1.7%** |
| **BRAM36-eq** | 328.0 | **357.5** | **+29.5** |
| **16 GB/s 吞吐 / 延迟** | 474.75 GOPS / 4.523 ms | **474.16 GOPS / 4.528 ms** | −0.12% / +0.12% |
| **4–16 GB/s 核心动态能耗** | 20.66–20.73 mJ | **21.68–21.80 mJ**（恒定 ~21.7 mJ） | **+5.0%**（+~0.22 W） |
| **16 GB/s 归一化 EDAP** | 9.68 | **10.00** | **+3.3%** |
| **4 GB/s 归一化 EDAP** | 10.29 | **10.65** | **+3.5%** |

**核心结论**：V3 以 **+29.5 块 BRAM36-eq** 与 **+5.0% 核心动态能耗（+3.3%~+3.5% EDAP）** 的极低增量代价，补齐了完整的端到端整数 Psum 跨平面累加、PoT INT8 再量化与 16 路无乘法器双缓冲片上 Softmax，同时保持吞吐几乎无损（−0.12%）且 Eq.LUT 反而减少 1.7%。

---

## 5. 口径、限制与原始证据索引

- **限制标注**：
  1. 吞吐与延迟 100% 来自全量逐拍 VCS RTL 仿真；功耗为 200 MHz OOC 裸核门级 SAIF 动态功耗（不含片外 DDR 控制器与 IO 功耗）。
  2. V3 `snapshot_rzg`（D3）OOC 布线后 `WNS = -0.083 ns`（20/342,980 端点，$F_{\max} \approx 196.7\text{ MHz}$），所有吞吐与功耗按 200 MHz（5.0 ns）评估。
  3. 归一化 EDAP 公式采用 $\text{EDAP} = (\text{Delay} \times \text{Energy} \times \text{Eq.LUT}) / (\text{Workload GMAC})^2$（未计入 BRAM）。
- **关键文件与脚本**：
  - RTL 目录：`v3/rtl/`（[v3_gemm_core.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_gemm_core.sv)、[v3_row_drain.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_row_drain.sv)、[v3_psum_accum_requant.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_psum_accum_requant.sv)、[v3_int8_out_buf_softmax.sv](file:///home/lfwang/lrn/chipds_new/v3/rtl/v3_int8_out_buf_softmax.sv)）
  - 吞吐与 SAIF 脚本：[run_v3_fig7_rtl.py](file:///home/lfwang/lrn/chipds_new/v3/sim/run_v3_fig7_rtl.py)、[run_v3_saif_power.py](file:///home/lfwang/lrn/chipds_new/v3/sim/run_v3_saif_power.py)、[run_v3_saif_diff_patch.py](file:///home/lfwang/lrn/chipds_new/v3/sim/run_v3_saif_diff_patch.py)
  - 绘图脚本与成图：[plot_v3_fig7_roofline.py](file:///home/lfwang/lrn/chipds_new/v3/scripts/plot_v3_fig7_roofline.py) → [v3_fig7_evaluation.png](file:///home/lfwang/lrn/chipds_new/v3/figures/v3_fig7_evaluation.png)
  - 原始 CSV 与报告：[panel_a_multibw_pivot.csv](file:///home/lfwang/lrn/chipds_new/outputs/v3_fig7/panel_a_multibw_pivot.csv)、[panel_b_bw_pivot.csv](file:///home/lfwang/lrn/chipds_new/outputs/v3_fig7/panel_b_bw_pivot.csv)、[v3_saif_block_summary.csv](file:///home/lfwang/lrn/chipds_new/outputs/v3_fig7/v3_saif_block_summary.csv)、[v3_saif_groups_power.csv](file:///home/lfwang/lrn/chipds_new/outputs/v3_fig7/v3_saif_groups_power.csv)
