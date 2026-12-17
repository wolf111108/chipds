# 论文结构与逐段大纲

## 全局叙事逻辑总览

```text
Abstract
   │
   ▼
Section I  Introduction [I-P1 ~ I-P3]：边缘 VLA 异构部署 + π0.5 四大负载特征 + 主要贡献
   │
   ▼
Section II Bit-Group Sparse Computing & DSP Packing [II-A-P1, II-B-P1 ~ II-B-P3]：
           解决“底层算力密度与功耗”瓶颈（2-bit 补偿 BG 跳零 + 无进位 2×3 DSP48E1 打包 + ACC16）
   │
   ▼
Section III Pipelined Dataflow for Skewed VLA Sparsity [III-A-P1 ~ III-A-P2, III-B-P1 ~ III-B-P2]：
           解决“高稀疏下流水线失衡与访存/写回停顿”瓶颈（L64 ACC16 快照 + 权值常驻复用 + 完整微架构）
   │
   ▼
Section IV Experimental Results [IV-A-P1 ~ IV-A-P2, IV-B-P1 ~ IV-B-P2, IV-C-P1]：
           核心资源实现 + 三阶段消融（D1/D2/D3）+ 17点可控扫描 & π0.5 Block 9 实测 + SOTA 横向对比
   │
   ▼
Section V  Conclusion [V-P1]：全篇成果与指标闭环总结
```

---

## Section I. Introduction（引言）

### `[I-P1]` 边缘 VLA 异构部署背景
- **具体内容**：
  - 介绍 VLA 模型将多模态场景理解与连续机器人控制统一，但边缘端受限于功耗且不能依赖云端延迟。
  - 以 $\pi_{0.5}$ 为例拆解两阶段计算特征：VLM 主干每次观测仅做一次 Prefill（$M=968$ prefix tokens），而 Action Expert 需在短动作块（$M=50$）上循环执行 10 步去噪（18 个 Block）。
  - 提出异构分工：边缘 GPU 保留低频 VLM Prefill，低功耗专用 FPGA 加速延迟敏感的 Action Expert GEMM。

### `[I-P2]` $\pi_{0.5}$ 闭环负载剖析与四大硬件特征
- 具体内容：基于 100 个闭环 LIBERO Goal 回合剖析，总结 4 条直接决定硬件架构的特征：
  1. 短序列长度（M=50）：算术强度低（$I \simeq 16M/b_w$），计算缩短后片外权值搬运代价凸显。
  2. 非对称量化鲁棒性：`KV4+A8W4`保持 98.0% 成功率（与 FP 96.0% 在 $\pm4$ pp 95% CI 内无显著差异），但 `KV4+A4W4` 暴跌 −63.0 pp 至 33.0%，证明必须支持 8-bit 激活。
  3. 高比例位级稀疏 vs. 低元素级稀疏：`KV4+A8W4` 下元素级零仅 22.52%，而比特级稀疏达 71.18%（3.16×），驱动采用 2-bit 位组（BG）跳零而非元素跳零。
  4. 极度倾斜的稀疏分布：BG 零值在位平面间、算子间剧烈波动，若排空和访存调度静态固定将导致严重流水线失衡。

### `[I-P3]` 本文核心贡献
- 具体内容：以三条要点概括全文贡献：
  1. BG 稀疏位算术 + 最优 $2\times3$ DSP 打包：符号补偿 2-bit BG 跳零 + 无进位 6 乘积 DSP48E1 打包 + 有界 ACC16，降功耗 32.8%（对比软逻辑）、省 DSP 33.6%（对比 $2\times2$）。
  2. 抗倾斜失衡的流水线数据流：揭示倾斜 BG 稀疏如何将瓶颈转移至串行排空与权值重读，通过 64 路 ACC16 快照和权值常驻调度同时化解。
---

## Section II. Bit-Group Sparse Computing and DSP Packing（位组稀疏计算与 DSP 打包）

> **章节主旨**：解决底层计算引擎设计问题——如何保留 8-bit 激活精度、高效利用 2-bit 位组稀疏，并用最省功耗/面积的方式把窄位宽乘法映射到 FPGA DSP48E1。

### Subsection II-A. Digit-Serial Compensated BG Skipping（位串行符号补偿 BG 跳零）

#### `[II-A-P1]` 符号补偿位组分解与共享跳零机制
- 具体内容：
  - 将有符号 8-bit 补码激活IA拆为符号位与4个2-bit切片BG，经符号补偿映射为无符号3-bit原码幅值，同时利用负数中的稀疏。
  - 在外积阵列上使用共享0检测单元，当连续10个token在同一维度的BG同时为0时前端同时取消Weight读取与阵列发射，零近似误差。

### Subsection II-B. Pareto-Optimal $2\times3$ DSP48E1 Packing and ACC16（帕累托最优 $2\times3$ 打包与 ACC16）

#### `[II-B-P1]` 无进位 $2\times3$ DSP48E1 打包原理
- 具体内容：
  - 3-bit 激活幅值与 4-bit 权值/KV 幅值构成共享行/列的窄位宽 $3\times4$-bit 无符号乘。
  - 利用 Virtex-7 $25\times18$ DSP48E1：端口 $A$ 打包 2 个 token 位组 $X=u_0+2^{18}u_1$，端口 $B$ 打包 3 个通道权值 $Y=v_0+2^6v_1+2^{12}v_2$（`Eq. 3`）。
  - 单个乘积最大 $4\times8=32<2^6$，6 个乘积精确落入 `[35:0]` 互不重叠的 6-bit 槽位，完全无跨槽进位/借位污染。

#### `[II-B-P2]` 七种打包方案的布线后 DSE 分析
- 具体内容：
  - 在 VC709 @ 200 MHz、统一 50% 共享零率翻转活动下，横向对比 7 种 W4 乘法阵列候选（`soft`、$2\times2$、$3\times2$、$2\times3$、$4\times2$、$6\times2$、$8\times2$）。
  - 揭示 U 型规律：从 `soft`（1.790 W）到无进位 $2\times2$、$3\times2$ 再到 **$2\times3$**，功耗与等效面积单调下降并在 $2\times3$ 取得全局最优（省功耗 32.8% vs. `soft`，省功耗 11.2% 且省 DSP 33.6% vs. $2\times2$）；继续加码到 $4\times2/6\times2/8\times2$ 会引入进位重叠与符号扩展修正逻辑，导致面积功耗反弹。
  - 扩展至 $10\times256$ 阵列仅需 $5\times85=425$ 颗 DSP（外加第 255 列 10 条逻辑尾通道），显著少于 $2\times2$ 的 640 颗。

#### `[II-B-P3]` 符号恢复与排出
- 具体内容：
  - 提取 6-bit 槽位乘积后通过异或恢复符号，实时累加到寄存器中。
  - 当完成所有维度的稀疏检测和计算发射累加后，阵列停机进入排空态并使用累加器寄存器构成纵向移位链逐行下移排出累加结果
  - 逐行排出的累加结果经过阵列下方的64个并行工作的反量化器和非线性计算单元后送出片外。

---

## Section III. Pipelined Dataflow for Skewed VLA Sparsity（面向倾斜 VLA 稀疏的流水线数据流）

### Subsection III-A. Pipeline Imbalance Under Non-Uniform BG Sparsity（非均匀 BG 稀疏下的流水线失衡）

#### `[III-A-P1]` $\pi_{0.5}$ Block 9 算子内与算子间稀疏倾斜实测
- 具体内容：统计采集的 $\pi_{0.5}$ Block 9 六大 GEMM 算子在 $P=10$ 下的共享 BG 跳过率，揭示两重倾斜：
  - 算子内倾斜（位平面间）：线性层（`QK`, `Gate/Up`, `QKV`, `O`）中低位平面 `BG0/BG1` 仅跳 0.8%–14.0%，`BG2` 跳 48.8%–70.9%，高位 `BG3` 高达 98.6%–99.6%。
  - 算子间倾斜：平均跳过率从 `QK` 的 37.8%、`Gate/Up`/`QKV`/`O` 的 41.1%–46.4%，一路飙升到 `Down` 的 65.5% 与 `PV` 的 98.5%（softmax 概率近零，四平面均达 96.4%–100.0%）。

#### `[III-A-P2]` 执行周期模型与高稀疏瓶颈转移机理
- 具体内容：
  - 建立周期模型 $T = T_c + T_d - T_{c\cap d} + T_{\ell,\rm exp} + T_{\rm ctrl}$（`Eq. 4`）。
  - 对比两类区间：低稀疏区（`BG0/BG1`）计算时间 $T_c$ 很长，固定排空 $T_d$ 可忽略；进入高稀疏区（`BG3`, `Down`, `PV`）后 $T_c$ 骤缩 $3\times$–$60\times$，原本不起眼的串行排空 $T_d$ 与片外权值/激活重读 $T_{\ell,\rm exp}$ 立刻主导总耗时，造成阵列大面积空转停顿（`Fig. 5a`）。

### Subsection III-B. L64 Snapshot Draining, Weight Reuse, and Core Architecture（L64 快照排空、权值复用与核心微架构）

#### `[III-B-P1]` 消除排空与访存停顿的两大正交数据流机制
- 具体内容：
  1. 64 路 ACC 快照解耦（L64 Snapshot）：在累加器旁增设ACC快照寄存器库；算完 $C_i$ 后单周期锁存进快照并立即启动 $C_{i+1}$，实现计算与排空完全重叠（$T_{c\cap d}\approx T_d$）。
  2. 权值/KV4 常驻复用 + 乒乓双缓冲：128-B 宽权值/KV4 瓦片常驻片上，跨所有 $R_M=M/P$ 个 token 瓦片复用（线性层 $M=50 \Rightarrow R_M=5\times$；8 头 MQA $M=400 \Rightarrow R_M=40\times$），使片外权值读取量下降 $R_M\times$，同时乒乓半缓冲预取下一瓦片。

#### `[III-B-P2]` 完整核心微架构（`u_dut`）与低功耗实现细化
- 具体内容：
  - 介绍完整模块：乒乓 IA 与常驻 W4/KV4 BRAM、16-$K$ 窗口补偿 BG 零检测与活跃 $K$ 索引生成器、$10\times256$ 打包 PE 阵列（425 DSP48E1 + 10 尾通道）、ACC快照库、64 路反量化排空通道。
  - 补充工程级低功耗优化：复用逐行零标志对空闲 DSP `CEM/CEP` 与后级寄存器门控。

---

## Section IV. Experimental Results（实验结果）

### Subsection IV-A. Core Implementation and Three-Stage Setup（核心实现与三阶段消融设置）

#### `[IV-A-P1]` 综合实现平台
- 具体内容：
  - 实现环境：Vivado 2018.3，Xilinx Virtex-7 VC709，200 MHz（5.000 ns），8 GB/s 片外输入带宽预算（40 B/cyc），时序收敛

#### `[IV-A-P2]` 三阶段消融阶梯与归一化 EDAP 评价指标
- 具体内容：
  - 在固定 `A8W4 / KV-INT4` 下定义三级递进设计：D1（Packed Dense）、D2（+ BG Skip）、D3（+ Weight Reuse &Snapshot）。
  - 定义有效吞吐 $2N_{\rm MAC}/T$ 以及负载归一化核心面积–能耗–延迟积：
    $$\frac{\text{EDAP}}{N_{\rm MAC}^2} = \frac{E_{\rm core}\cdot T\cdot A_{\rm Eq.LUT}}{N_{\rm MAC}^2} = \frac{4\,A_{\rm Eq.LUT}}{\text{GOPS}\times(\text{GOPS/W})}$$

### Subsection IV-B. Controlled 17-Point Sweep and Captured $\pi_{0.5}$ Evaluation（17 点可控扫描与真实 $\pi_{0.5}$ 评测）

#### `[IV-B-P1]` 17 点可控稀疏扫描实验
- **具体内容**：
  - 在 $[50,720]\times[720,2048]$ gate 投影上以 5% 步长扫描 10%–90% 共享 BG 稀疏（17 个工作点）。
  - 10%–50% 区间计算主导，D2 与 D3 接近；超过 65% 后 D2 在 423.7–427.1 GOPS（2.51×）撞上排空/重读硬天花板；D3 持续线性/超线性扩展至 90% 稀疏下的 1,336.7 GOPS（相对 D1 提速 7.86×、相对 D2 提速 3.13×）。
- **段落总结**：在受控变量下直观验证 D3 彻底打破了高稀疏区的访存与排空天花板。

#### `[IV-B-P2]` 真实采集 $\pi_{0.5}$ Block 9 全算子评测
- **源文件**：`sections/04_evaluation.tex` | **关联图表**：`Fig. 7(b)`（`fig7_evaluation.jpg`）
- **具体内容**：
  - 评测 $\pi_{0.5}$ Action Expert Block 9 全部六组 GEMM（1.074 GMAC，8 头 MQA，$10\times256$ @ 200 MHz）：$P=10$ 共享跳零将总发拍从 1,678,400 降至 811,490（51.65% MAC 加权跳过率，Amdahl 理论极限 2.068×）。
  - **D1**：228.05 GOPS（9.415 ms）、3.623 W、34.110 mJ、EDAP 28.05。
  - **D2**：395.25 GOPS（1.73×，仅达理论极限 83.8%）、24.169 mJ、EDAP 11.47；超高稀疏 `pv` 被卡在 2.58×（587.2 GOPS）。
  - **D3**：**474.75 GOPS**（4.523 ms，**2.08×** 相对 D1，达理论极限 **100.7%**，`pv` 解锁至 **9.61× / 2,187.2 GOPS**）；核心动态能耗下降 **39.4%** 至 20.657 mJ（4.567 W：PE 阵列 70.0%、权值 BRAM 23.8%、控制/排空/IA 6.2%），核心能效 **103.94 GOPS/W**；即使计入 +18.6% 快照面积开销，核心 EDP 仍提升 3.44×，归一化核心 EDAP 提升 **2.90×** 至 **9.68**（对比 KV-INT8 稠密提升 4.13×）。
- **段落总结**：在真实 VLA 负载上完整验证 D1 → D2 → D3 每一级设计的吞吐、能耗与 EDAP 净收益。

### Subsection IV-C. Comparison with Prior FPGA Accelerators（与现有 SOTA FPGA 加速器对比）

#### `[IV-C-P1]` 跨模型 SOTA 横向对比与评测边界说明
- **源文件**：`sections/04_evaluation.tex` | **关联图表**：`Table II`（`tab:compare`）
- **具体内容**：
  - 在 `Table II` 中对比 ViT（HEAT、SPATA、BSViT）、LLM（FlightLLM）和 CNN（Ou et al.）代表性 FPGA 加速器。
  - 突出本文优势：425 DSP / 88.9k LUT（119.5k Eq.LUT），支持可重构 `A8/4, W8/4`，算子级吞吐 360.3–2187.2 GOPS、整块平均 474.8 GOPS（超 256-GOPS 稠密峰值 1.85×），能效 103.94 GOPS/W，归一化 EDAP **9.68** 全面领先（优于 Ou et al. 1.60×、HEAT 1.70×、SPATA 4.14×、BSViT 24.8×、FlightLLM >32×）。
  - 诚实声明评测范围与后续工作：当前覆盖定时核心 GEMM（不含主机传输、softmax/layernorm 与 DRAM 功耗）；将 17 点扫描统一到 $10\times256$ RTL 及对齐全系统协议列为后续集成工作。
- **段落总结**：通过跨领域 SOTA 对比确立本文在面积–能效–吞吐综合指标上的领先地位，并严谨界定评测边界。

---

## Section V. Conclusion（结论）

### `[V-P1]` 全文总结
- **源文件**：`sections/05_conclusion.tex`
- **具体内容**：
  - 回顾面向边缘 VLA Action Expert 的 $10\times256$ DSP 打包位组稀疏 GEMM 加速器整体方案（符号补偿 2-bit BG 跳零 + 无进位 $2\times3$ DSP48E1 打包 + 有界 ACC16 + 快照解耦与权值常驻数据流）。
  - 复述最终核心指标闭环：VC709 @ 200 MHz 实现 474.8 GOPS（2.08×）、4.57 W 核心动态功耗、103.94 GOPS/W 核心能效、9.68 核心归一化 EDAP（提升 2.90×）。
- **段落总结**：首尾呼应，简明收束全文方法论与核心量化成果。

---

