# 来源、版本与证据口径

本文件对应正文中的 S（外部文献）、E（项目证据）、P（预测与设定）代号。本版暂不生成参考文献表，保留可追踪代号供后续替换为 LaTeX 引用。访问日期：2026-11-29。

## 1. 冻结版本

主仓库证据快照：[chipds@a0301a517b99ab7554dd82f0411bb9b2f0946da0](https://github.com/wolf111108/chipds/commit/a0301a517b99ab7554dd82f0411bb9b2f0946da0)。该提交收录的实验各有自己的 RTL 源版本。快照提交、实验源提交、本文提交分别记录。

软件配置交叉核对：[SmolVLA_qtrsc@e6a45135bb0a34dda31c6527461cad52a33e5f2b](https://github.com/wolf111108/SmolVLA_qtrsc/commit/e6a45135bb0a34dda31c6527461cad52a33e5f2b)。

[原始文件清单](data/raw/manifest.json)保存仓内路径、冻结提交和 SHA-256；[数值复算脚本](scripts/reproduce_numbers.py)重新计算正文指标、检查数学恒等式并生成[派生数字](data/derived_numbers.json)。重算脚本没有执行新的 RTL、GPU 或板上实验。

## 2. source 论文与外部资料

以下七篇 PDF 由用户提供，全文已阅读；逐篇结构比较见[文献结构分析](notes/literature_structure_review.md)。此包保存来源信息与原创图形，原论文 PDF 沿用用户的 source 文件。

| 代号 | 论文与 DOI | 可复核位置 | 本稿使用范围 |
|---|---|---|---|
| S1 | Ou 等，A 119.64 GOPs/W FPGA-Based ResNet50 Mixed-Precision Accelerator Using the Dynamic DSP Packing，2024，[DOI](https://doi.org/10.1109/TCSII.2024.3377356) | PDF p.3–4，III-A/III-B、Fig.4–10；印刷页2556–2557 | 低位宽算术→打包正确性→阵列映射的顺序；本稿重新证明六槽布局 |
| S2 | Lin 等，An FPGA Accelerator With Efficient Weight Compression by Combining Bit-Level Sparsity and Mixed-Precision Quantization，2025，[DOI](https://doi.org/10.1109/TCSII.2025.3569589) | PDF p.2–4，III-A/III-B、Table I/II、Fig.3–6 | 表示法、共享分组与索引成本的折中；其对象为权重压缩 |
| S3 | Zhao 等，An FPGA-Based Transformer Accelerator Using Output Block Stationary Dataflow for Object Recognition Applications，2023，[DOI](https://doi.org/10.1109/TCSII.2022.3196055) | PDF p.3，II-B、Fig.4；印刷页283 | 在硬件前由 BRAM 访问和 DSP 利用率解释块大小 |
| S4 | Cao 等，An FPGA-Based Transformer Accelerator With Parallel Unstructured Sparsity Handling for Question-Answering Applications，2024，[DOI](https://doi.org/10.1109/TCSII.2024.3462560) | PDF p.2–3，II-B、Fig.4；印刷页4689–4690 | 共享粒度、可跳稀疏和访存复用的取舍 |
| S5 | Wang 等，BETA: A Bit-Grained Transformer Attention Accelerator With Efficient Early Termination，2025，[DOI](https://doi.org/10.1109/TCSII.2025.3596228) | PDF p.4–5，V、Fig.8–10 | 控制成本与收益共同评估；阈值质量扫描属于结果验证 |
| S6 | HEAT: Efficient Vision Transformer Accelerator With Hybrid-Precision Quantization，2025，[DOI](https://doi.org/10.1109/TCSII.2025.3547340) | PDF p.3–5，IV、Fig.3–9、Table II/III | 系统图与 PE 展开、逐块时间和技术消融；其 NPU 指非线性处理单元 |
| S7 | Moon 等，PredLM: A Sparse Large Language Model Decoding Accelerator With Hardware-Efficient Zero-Activation Prediction，2026，[DOI](https://doi.org/10.1109/TCSII.2026.3690531) | PDF p.3–4，II-C/Table I、III/Fig.3、IV/Fig.5–6 | DSE 配置提前；bank/互连/PE 图形层级；带宽、延迟、能量闭环 |
| S8 | Zhao 等，DiTPA: A DiT-based Action Planner Accelerator Exploiting Action–Denoising–Multimodality Redundancy for Embodied Artificial Intelligence，ISCA 2026，[DOI](https://doi.org/10.1109/ISCA66397.2026.00188) | [作者仓库](https://github.com/fengbintu/ISCA2026-DiTPA)、[HKUST 官方记录](https://researchportal.hkust.edu.hk/en/publications/ditpa-a-dit-based-action-planner-accelerator-exploiting-actionden/) | 动作规划动机与分阶段评测；本轮附件缺完整 DiTPA PDF，GPU/NPU 分工明确作为本稿设定 |
| S9 | IEEE CASS，TCAS-II Author Information / Manuscript Submission Guide | [官方要求](https://ieee-cas.org/tcas-ii/information-authors)、[投稿指南](https://ieee-cas.org/publication/TCAS-II/tcas-ii-manuscript-submission-guide) | IEEE 双栏；正文至多4.5页，末半页留给参考文献，总计5页 |

本稿全部插图均依据本项目数据与 RTL 重新绘制；架构图借鉴 PredLM 的信息层级。

## 3. 项目证据

下列 chipds 路径均相对于上述冻结提交。表内“RTL”表示存档的行为仿真，“布局布线”表示实现工具报告。

| 代号 | 原始来源 | 证据类型 / 关键字段 | 支持范围 |
|---|---|---|---|
| E0 | [上游 Phase P 配置](https://github.com/wolf111108/SmolVLA_qtrsc/blob/e6a45135bb0a34dda31c6527461cad52a33e5f2b/experiments/2026-11-24_phaseP_expert-gate-inputs/README.md) | A8W4O8、1% outlier、十步、正常整数分支 | 完整模型另含浮点保护路径、偏置和再量化。上游末尾 pending 属旧状态，硬件数值依据后续 E2 |
| E1 | [接口](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/docs/INTERFACE.md)，[前端](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/rtl/mm_tile_frontend.sv)，[PE 簇](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/rtl/v2_pe_cluster.sv)，[累加器](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/rtl/v2_pe_acc.sv) | 源码与数学推导 | 补偿数位、共享判零、2×3打包、ACC16、核外重建合同 |
| E2 | [原生统计](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/docs/evidence/phasep_full_817e6f6/issue_prediction.csv)，[历史回放汇总](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/docs/evidence/phasep_row32_d6957a0/full/summary.json)，同目录 rtl_plane_cycles.csv | 统计+VCS；issued_groups、compute_cycles、end_to_end_cycles、status | 原生27.0238%、历史1.340983×、1,024,000有效输出核对；源码d6957a0，ACC32/L32 |
| E3 | [当前 L64 扫描](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/docs/evidence/soft16_l64_a4d9244/metrics_sweep.csv)，同目录 workload.json、README.md | RTL；BG50，seed42，560tile | 16GB/s下1.850585×；四类周期分解；316.6055稠密等效GOPS |
| E4 | [L32 扫描](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/docs/evidence/soft16_stream_5303e3a/metrics_sweep.csv) | RTL；与E3同BG50输入 | L32/L64排出取舍和带宽依赖，各用自身Dense归一化 |
| E4a | [L32夹具](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/docs/evidence/vivado_p8_c256_k768_5ns_soft16_817a8c7/routed_util.rpt)，[L64夹具](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/docs/evidence/soft16_l64_a4d9244/route_routed_util.rpt) | 寄存器夹具布线；54,349/59,860 LUT、75,462/83,193 FF | L64工程代价；与当前裸核E5分开 |
| E5 | [裸核资源](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/docs/evidence/soft16_sync_clear_priority_66a39ff/routed_util.rpt)，同目录 summary.csv | Vivado 2018.3布线后EDA，源码66a39ff，5ns | 65,636 LUT、77,875 FF、21,957 Slice、320 RAMB36、340 DSP；WNS+0.104ns、WHS+0.049ns |
| E6 | [两tile功耗](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/v2/docs/evidence/soft16_power_bare_2tile_d843a93/power.csv)，同目录 component_power.csv、README.md | 冻结裸核、BG50、16GB/s；门级功能活动SAIF驱动的布线后估计 | 动态功率3.331→3.738W，动态能量122.864→84.759μJ；两tile采样 |
| E7 | [BG PE DSE](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/docs/experiments/BG_PE_DSE.md)，[packing研究](https://github.com/wolf111108/chipds/blob/a0301a517b99ab7554dd82f0411bb9b2f0946da0/dse/dsp_packing/README.md) | 候选结构计数；需匹配精度/边界/尾部 | 2×2的512 DSP与2×3的340 DSP+8尾乘积；净LUT/Slice收益等待同合同DSE |

## 4. 预测与设定

### P1：当前核原生输入的解析预测

输入来自 E2 逐平面 CSV 与 E3 当前稠密周期。

1. 旧原生2,240条稠密命令均为720次发射、729拍，固定开销9拍。
2. 等效空窗开销由 1,207,440 − 1,176,960 − 2,240×9 = 10,320 拍反推。原始字段未直接保存窗口数。
3. 当前稠密开销为 (1,635,200 − 1,612,800) / 2,240 = 10 拍/命令。
4. 原生计算预测为 1,176,960 + 10,320 + 2,240×10 = 1,209,680 拍。
5. 加排出87,360、首块未隐藏装载1,224、控制1，总计1,298,265拍、6.491325ms；相对Dense的1,723,785拍为1.3277605倍。

假设：原生trace与tile顺序保持；有效空窗开销保持；当前非空命令开销可用Dense校准；16GB/s下后续装载充分重叠；输出持续就绪；核外归并、bias、离群值、写回另计。旧原生每命令至少15次发射，预测未引入全空命令早退的外推。

### P2：规划频率的设定算例

基线为同一异构部署采用Dense GEMM核。VLM=30ms、传输=10ms、Expert目标GEMM=80ms、其余=20ms是用于建立完整逻辑的占位设定。假定所有映射投影取得P1同一倍率，增量归并暂设为零，则Expert80.25ms、规划120.25ms、8.3159Hz；基线140ms、7.1429Hz。

全部绝对时间缺少设备实测依据。这些值用于说明测量边界和Amdahl式换算，应随X5实验替换；完整Expert各层加速需逐层加权，GPU迁移收益另设真实GPU基线。异步流水部署需按阶段最大值和队列时序建模。

## 5. 数据状态约定

| 标签 | 意义 | 实例 |
|---|---|---|
| 输入统计 | 对保存轨迹计数 | 四平面27.02% |
| RTL | 存档行为仿真 | 历史原生1.341×、当前BG50的1.851× |
| 布局布线 | 存档实现工具结果 | 200MHz约束、资源 |
| 活动驱动估计 | SAIF+Vivado估计 | 两tile动态能量下降31.0% |
| 结构计数 | 数学/实例映射 | 340对512个乘法DSP |
| 解析预测 | 已知计数加明确假设 | 当前原生1.328× |
| 设定算例 | 人为给定绝对时间说明关系 | 7.14→8.32Hz |
| 待测 | 尚无支撑结论的数据 | 同合同packing净Slice、完整策略成功率、板级功耗 |
