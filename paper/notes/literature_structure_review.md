# TCAS-II 中文参考稿：source 论文结构核对与叙述建议

核对日期：2026-11-29。本文只读用户提供的 7 篇 PDF，并核对 IEEE CASS 与 DiTPA 作者官方资料。页码采用“PDF 第 x 页（印刷页 y）”。本文件用于供主稿重组、来源标记与逻辑图构建。

## 一、应采用的叙述骨架

**建议保留用户提出的三段因果链，并组织为五节：I 引言与系统目标；II 位组稀疏机会与设计约束；III 稀疏 GEMM 微架构；IV 实现、折中与评估；V 结论。** 引言回答为何值得加速 Expert；II 回答哪些冗余可精确消去、数据流为何这样组织；III 回答电路如何兑现这一机会；IV 检验实现成本和系统边界。每节的输出应成为下一节的输入。

trade-off 应按功能分配：

| 折中类型 | 建议位置 | 所服务的问题 |
|---|---|---|
| BG 位宽、共享判零粒度 P、bit-plane 数、密集位串行上限 | II | 解释硬件机会与数据流选择的必要性 |
| DSP 输入位宽约束、packing 几何、符号补偿、累加范围 | III 各对应模块 | 解释具体电路选择及正确性 |
| P/packing/ACC 位宽/输出排出并行度的实测扫描与消融 | IV | 检查所选设计在同口径约束下的收益 |
| DDR 带宽、重叠策略与完整 Expert/控制周期预测 | IV 末尾 | 将核级收益连接回引言中的系统目标 |

**关键参数选择可在 II/III 给出一幅紧凑图与主要结论；完整扫描留在 IV 和补充材料。** 这样读者进入架构章节时已知道目标点，结果章节仍承担独立验证功能。

## 二、逐篇来源核对

### S1：Dynamic DSP Packing（Ou 等，2024）

- 文件：`01-A_119.64_GOPs_W_FPGA-Based_ResNet50_Mixed-Precision_Accelerator_Using_the_Dynamic_DSP_Packing.pdf`。
- DOI：10.1109/TCSII.2024.3377356；印刷页 2554–2558。
- 结构：I Introduction → II Proposed Mixed-Precision Algorithm PSAQ → III Proposed Hardware Accelerator → IV Implement Detail → V Experimental Results → VI Conclusion。
- PDF p.2（2555），Fig.1/2/3：先给 PSAQ 机制与层精度敏感性，再用精度—归一化运算量比较证明算法选择有效。PDF p.3（2556），III-A/III-B、Fig.4/5：随后给 packing 的单位运算能量动机、符号与解包误差，并展示预校准电路。PDF p.4（2557），Fig.6/7/8/9/10：把外积乘法映射到 CNN 运算，再讲数据流、PE、路由与带宽。p.5（2558），Fig.11/Table I：总架构与整体比较。
- 对本稿最有用的启示：packing 的论证顺序应是“待实现的低位宽算术 → 多输出正确性/补偿 → 单元代价 → 阵列映射及搬运”。图5一类的算术展开图，比只画一个 DSP 方框更能支持电路贡献。
- 对比边界：该文处理不同层的 mixed-precision CNN、DDP/FPC，资源收益需连同补偿、解包与累加计算；本项目的 BG×W4、2×3 幅值打包应按实际范围独立证明。该文的吞吐、能效与动态可变 packing 能力不能直接归属于本项目。

### S2：BSMP 位级稀疏与混合精度权重压缩（Lin 等，2025）

- 文件：`02-An_FPGA_Accelerator_With_Efficient_Weight_Compression_by_Combining_Bit-Level_Sparsity_and_Mixed-Precision_Quantization.pdf`。
- DOI：10.1109/TCSII.2025.3569589；印刷页 1601–1605。
- 结构：I Introduction → II Background and Motivation → III Overall Architecture（A. Column-Based Bit-Level Sparsity in Mixed-Precision Networks；B. Column-Based MAC Supporting Bit-Level Sparsity Calculations and Mixed-Precision Computations）→ IV Experimental Results → V Conclusion。
- PDF p.2（1602），Table I、III-A：比较符号幅值与补码表示下的零位分布。PDF p.3（1603），Fig.3/4、Table II：先解释按列共享位级稀疏、展示不同层压缩位宽，再扫描 group size。PDF p.4（1604），Fig.5/6、III-B：给压缩存储布局和 MAC，随后说明 group size=8 在索引、压缩率与吞吐间的选择。Table III 比较纯 INT8、INT8+BLS、mixed-bit、mixed-bit+BLS；Table IV 为跨工作比较。
- 对本稿最有用的启示：**零位统计必须先转换成硬件可跳过的共享位组统计，再讨论周期节省。** group-size trade-off 可以放在机制/架构章节；四格组合消融非常适合把量化、稀疏和 packing 的贡献分开。
- 对比边界：该文稀疏对象为权重、采用符号幅值表示与离线压缩；本项目为激活共享 BG 判零，RTL 补码补偿规则、动态索引生成和 BRAM 读法均需独立说明。该文关于 value sparsity 与 quantization 的概括性断言不适合直接搬入本稿；量化可产生数值零，二者关系由具体方案决定。

### S3：OBS Transformer FPGA 加速器（Zhao 等，2023）

- 文件：`03-An_FPGA-Based_Transformer_Accelerator_Using_Output_Block_Stationary_Dataflow_for_Object_Recognition_Applications.pdf`。
- DOI：10.1109/TCSII.2022.3196055；印刷页 281–285。
- 结构：I Introduction → II Transformer Algorithm and Dataflow（A TNT Model and Design Considerations；B Output Block Stationary）→ III Hardware Implementation for OBS Dataflow → IV Experiments and Results → V Conclusion。
- PDF p.2（282），II-A/II-B：先以 TNT 的矩阵形状和权重复用特征说明数据流目标。PDF p.3（283），Fig.3/4：给两层广播机制，并在进入硬件章节前讨论块尺寸 b 的 BRAM 访问次数与 DSP 利用率；本文选择 b=8。随后 III 将 b=8 落为 2048 DSP、4 个 BMU。PDF p.4（284），Fig.5 为 DPE/总架构、Fig.6 为 WS/OBS 功耗分解，Table I 为硬件资源。
- 对本稿最有用的启示：这是“trade-off 提前放在第二部分”的直接范例。设计参数应由工作负载与搬运代价支撑，硬件章节负责实现选定点。本文同样可先解释共享粒度 P 对跳过机会和广播复用的相反作用。
- 对比边界：该文是完整 TNT 系统，操作精度、矩阵形状和非线性单元完整度与本项目核级评测有区别。功耗分布值得借鉴，具体吞吐与 GOPS/W 需独立边界后才可横比。

### S4：PUSH 非结构化稀疏处理（Cao 等，2024）

- 文件：`04-An_FPGA-Based_Transformer_Accelerator_With_Parallel_Unstructured_Sparsity_Handling_for_Question-Answering_Applications.pdf`。
- DOI：10.1109/TCSII.2024.3462560；印刷页 4688–4692。
- 结构：I Introduction → II The cosFormer Model and Proposed Techniques（A model；B PUSH；C D2S Conversion and Weight Pruning）→ III Hardware Implementation → IV Experiments and Results → V Conclusion。
- PDF p.2（4689），II-B、Eq.(2)：先论证 p1/p2 对 BRAM 访问与可利用结构稀疏率的影响；p.3（4690），Fig.4 清楚呈现该折中，并选择 p1=4、p2=64；Fig.5/6 说明全局/局部 PUSH 与 D2S。PDF p.4（4691），Fig.7 核对质量代价，Fig.8 给总架构和 PE，Table I/II 给资源与 SDMM 表现。PDF p.5（4692），Fig.9 按 attention/FFN 层展示吞吐收益。
- 对本稿最有用的启示：稀疏并行度与广播复用之间存在真实冲突；**共享零判据的概率必须与保留下来的 PE 空转共同讨论**。P 下降通常提高可跳过率，同时改变并行度、访存组织与单位输出成本。用固定阵列规模/固定频率的成对比较验证结论。
- 对比边界：PUSH 包含显式重排、D2S 和剪枝；本项目若只作共享 BG 零跳过，应保持机制范围。该文 78.8% 等稀疏率依赖其模型/任务/剪枝设置。

### S5：BETA（Wang 等，2025）

- 文件：`05-BETA_A_Bit-Grained_Transformer_Attention_Accelerator_With_Efficient_Early_Termination.pdf`。
- DOI：10.1109/TCSII.2025.3596228；印刷页 1433–1437。
- 结构：I Introduction → II Transformer and Attention Dynamic Sparsity → III Algorithm Optimizations of BETA → IV Hardware Architecture of BETA → V Experimental Results → VI Conclusion。
- PDF p.2（1434），Fig.2/3：先量化预测与筛选开销，并观察低位宽得分的区分能力。PDF p.3（1435），Fig.4/5：给 BMF/MTS/BOOE 算法与执行机制，Fig.6 给总架构。PDF p.4（1436），Fig.7 为 PE/MTS；Fig.8 为归一化复杂度和 PPL；Fig.9(a) 对阈值 α 做质量—复杂度扫描，V-B 给硬件实现。PDF p.5（1437），Fig.9(b) 的文字按 BMF→BOOE 解释能效变化，Fig.10/Table I 给布局和比较。
- 对本稿最有用的启示：收益证据需要纳入稀疏控制本身的成本。阈值等只需用于结果验证的参数扫描可后置到实验章节；数据流成立所依赖的约束要先解释。密集基线与稀疏基线应在共同硬件框架下构造。
- 对比边界：BETA 采用动态注意力近似筛选，存在质量—复杂度折中；本项目精确零跳过对应数值等价性验证，量化质量损失则单独评估。BETA 数值来自 28nm 后布局分析，不能混写为 FPGA 板级实测。

### S6：HEAT（2025）

- 文件：`06-HEAT_Efficient_Vision_Transformer_Accelerator_With_Hybrid-Precision_Quantization.pdf`。
- DOI：10.1109/TCSII.2025.3547340；印刷页 758–762。
- 结构：I Introduction → II Transformer Structure → III Proposed Quantization Method → IV Accelerator Design（A Overall Architecture；B Hybrid-Precision Matrix Multiplication Core；C 数据流；D Hardware-Aware Quantization Algorithm Optimization）→ V Experimental Results → VI Conclusion。
- PDF p.2（759），Fig.2：用具体数值例子展示量化误差与存储编码，接着进入 IV。PDF p.3（760），Fig.3/4：总架构、混合精度 MM Core 和两级 FIFO；PDF p.4（761），Fig.5/6：MSA/FFN 数据流，Fig.7/IV-D：在解释硬件后处理异常值集中所致的负载不均衡。PDF p.5（762），Table II/III 与 Fig.8/9：精度、资源、分块吞吐和运行时，以及各技术带来的速度/外存访问收益。
- 对本稿最有用的启示：允许“硬件限制反馈算法或表示法”的局部回环，但段落需指出因果。模块数据流和逐块运行时间能解释最终均值；总 GOPS 无法独自说明短矩阵效率。主图可借用整机框图+PE展开的密度。
- 对比边界：HEAT 的 NPU 指 Nonlinear Processing Unit，与本稿 neural processing unit 缩写容易混淆，应在来源讨论中写“非线性单元”。该文 hybrid precision/异常值处理并非本项目既有能力。

### S7：PredLM（Moon 等，2026）

- 文件：`07-PredLM_A_Sparse_Large_Language_Model_Decoding_Accelerator_With_Hardware-Efficient_Zero-Activation_Prediction.pdf`。
- DOI：10.1109/TCSII.2026.3690531；印刷页 653–657。
- 结构：I Introduction → II Algorithmic Concepts（A KV cache；B FFN prediction；C Algorithm Configuration）→ III Architecture（A Overall Architecture；B Homogeneous PE）→ IV Results → V Conclusion。
- PDF p.2（654），Fig.2：给两项算法概念。PDF p.3（655），II-C/Table I：在硬件前说明算法配置经过 DSE，在质量容差内平衡 KV 存储与 MAC 数；Fig.3 为整机架构，并展开 PE/后处理/特殊函数。PDF p.4（656），Fig.4 给稀疏/密集两模式 PE；Fig.5 给布局及功耗/面积分布；Fig.6(a–d) 顺序为质量变化、roofline、延迟、能量。PDF p.5（657），Table II 为跨工作比较。
- 对本稿最有用的启示：架构图采用“存储 bank+总线+重复计算单元+局部展开”的组合；最后用 roofline 将有效计算减少与外部带宽约束联系。由预测出的有效 GOPS 可超过密集吞吐基线，但物理算术能力的口径仍要独立列出。
- 对比边界：该文 IV 明确使用 28nm post-layout simulations；质量数据受 4:8 稀疏及预测同时影响。零预测和本项目精确已知零跳过具备不同正确性依据。

## 三、DiTPA 官方资料核对及对本文的启发

已核实的一手来源：

1. 作者仓库：https://github.com/fengbintu/ISCA2026-DiTPA 。README 将软件评估与硬件模拟分开；典型软件环境为 A40；快速评估使用既有示例软件结果。
2. HKUST 官方记录：https://researchportal.hkust.edu.hk/en/publications/ditpa-a-dit-based-action-planner-accelerator-exploiting-actionden/ 。摘要把每个动作所需 10–50 次去噪与低动作频率关联；方法涵盖动作、去噪、多模态三类冗余。DOI 为 10.1109/ISCA66397.2026.00188。
3. 官方代码 `scripts/ditpa_software_evaluation.py`：`task_latency` 从整体计时扣除 VLM 和 other 部分；单条 `Action planner latency` 日志只扣 VLM。各统计路径的边界不同，复用时需要明确选择。
4. 官方代码 `scripts/ditpa_hardware_evaluation.py`：`performance_speedup_sim` 用加速器时钟、预测动作周期与两个 PE slices 计算动作频率；与 GPU 对比另使用 `scale = 4.05815972`。该归一化系数应留在原工作比较语境中。

完整 DiTPA PDF 未列入本轮 source 附件，已检索的一手资料足以支持“动作规划成本与控制更新需求”的动机和分阶段评测方法。GPU-VLM/专用 Expert 的分工作为本稿所选部署设定陈述即可；避免给出未经原文核实的“DiTPA 已证明本项目部署最优”陈述。

## 四、保证全文上下对应的关键修订

### 1. 统一开头与结尾的指标

引言先定义 `T_VLM`、`T_transfer`、`T_Expert`、`T_other`，并区分：

- FPGA 时钟频率 `f_clk`；
- 新观测触发的策略/重规划更新频率 `f_plan`；
- 动作块中动作的执行频率 `f_servo` 或 `f_action`。

对串行单次规划：`T_plan = T_VLM + T_transfer + T_Expert + T_other`；核级加速比为 `S_core` 时，完整 Expert 的预测需要 `T_Expert,new = T_GEMM/S_core + T_nonGEMM + T_sched`，并包含各层加权。流水部署另用 max 型阶段模型和缓存条件。一次推理生成 H 个动作时，`H/T_plan` 是动作生成供给率，与新观测闭环更新率分别报告。

### 2. 技术贡献形成一条链

推荐中心论点：**面向 Expert 短矩阵与重复迭代，利用精确共享位组零跳过减少发射，再用与该位组数据流匹配的低位宽 DSP 打包及分级累加降低实现代价，使跳过收益在给定带宽与输出排出约束下转化为延迟和能量收益。**

稀疏跳过与 packing 的关系应通过共享数据流、数值范围与复用方式解释。创新力度落在任务映射、精确算术适配、阵列级成本和可复核验证上。单独介绍 bit sparsity 和 DSP packing 已不足以构成独立新颖性主张。

### 3. 三类对比承担不同任务

- 同一个 packed core 的 dense/sparse 开关对比，回答跳过净收益。
- 同吞吐的 fabric / 不同 packing 几何比较，回答资源与时序代价。
- 旧 ACC32/排出32 与新 ACC16/排出64 的比较，回答累加与排出设计影响；分步消融识别每项改动。

各表同时标明输入来源、精度、阵列规模、频率、时序是否闭合、边界和数据类型。保持同输入比较；原生激活、受控 BG50 与理论参数扫描各自标记。

### 4. 用复核计划管理理论预测

用户允许填理论预测。每项预测均给假设、方程、输入来源与待执行实验 ID。尤其 GPU/Expert 延迟、全任务成功率、板级功耗与控制频率，已有数据缺口时应使用“假设场景/解析预测”标记。预测图采用虚线或空心符号，并在图注写明。源论文数值只支持相关工作语境。

## 五、图表预算建议

TCAS-II 当前官方页面要求正文 4.5 页、参考文献 0.5 页、总计 5 页；最后一栏仅供参考文献。来源：https://ieee-cas.org/tcas-ii/information-authors ，访问于2026-11-29。本轮中文参考稿可预留最后半页并把详细推导/全扫描/逐段逻辑放到伴随文档。

推荐主稿：图1 系统边界+阶段延迟/预测；图2 BG 表示、共享判零与关键 P 折中；图3 总架构+packing/累加局部展开；图4 带宽—核延迟与能量分布。表I 参数和数值范围；表II 同口径资源/时序/密集稀疏结果。完整 DSE、逐层数据和补充实验列表放可编辑配套文件。保留矢量 SVG 与 LaTeX 可直接加载的 PDF；图中文字、色彩、符号统一。
