# 最小稀疏矩阵核修改方案

基线为 `docs/bsc-dsp-v2-spec@f7decff8963431b0d685a08acdbd86df23491957`。一次矩阵乘在核内保留一个 P×C 的 ACC32 输出块。外围决定分块顺序、何时装载和何时排出。

| 步骤 | 取用的旧设计 | v2 落点 |
| --- | --- | --- |
| 1. 缩短控制路径 | 原 `rtl/Accelerator_top.v` 的 SRAM 写入口与计算使能 | 单时钟，分别写 A/W，一个 compute 脉冲启动一块 K；first 控制累加清零；drain 单独触发输出。移出取指、LOAD 微程序、地址映射、Softmax、参数扫描和错误状态。 |
| 2. 重叠装载 | 原 ITSB 的双缓冲思路 | A/W 按 bank 与 K 地址写入，可在计算 bank 0 时写 bank 1，反向同理；读口同步。 |
| 3. 保留共享稀疏语义 | 现有 BSC 的负数最低组补偿与跨 token OR、W4 的 2×3 packing | 输入 A8 为补码；片上做归一化、保留位掩码和发射。dense/skip 共用同一组 SRAM、PE 和数据，适合对照。 |
| 4. 缩短 ACC 读出路径 | 旧 W4 DSP48E1 乘积与局部累加 | 将 ACC 留在 PE 附近，分级寄存读回，按行排出；一套共享 PoT 反量化电路转换到 FP32。 |
| 5. 将性能分成两次测量 | 旧 NPU 的分阶段测量 | 先用 RTL 测每个 K tile 的实际计算与全块排出周期，再把实测周期和负载字节交给独立带宽模型，单列 SRAM 写口上限。 |

实现顺序为接口与数值合同、SRAM/发射、PE/ACC、排出、端到端及 UVM、VC709 OOC。首次验证使用小阵列；相同入口可放大至 P8/C256。时序目标是 5 ns；收敛结论取自对应配置完全布通后的 setup/hold 报告。

## 时序决策依据

| 旧实验（P8/C256） | 本核采用的处理 |
| --- | --- |
| 原始 fabric ACC 配置在布局后 WNS −4.591 ns，最差读出路径的数据延迟 9.395 ns，其中 8.196 ns 用于连线 | 保留既有 grouped reader 的分级寄存思路，按行、列组读取局部 ACC。 |
| 按组读出及 QPARAM 流水版完整布通，routed WNS −2.442 ns。后续按组清零版仍有 5,938 条网络布线错误 | 只复位必要控制有效位，寄存清零命令，每个 PE 簇局部分发；每路累加落入 DSP48E1，避免原 fabric ACC32 的长进位链。 |
| 旧 NPU 加载与稀疏执行的周期口径相差很大 | 核对同一输入的实际 PE 发射与全部 ACC，分别报告 compute、drain 和从首次装载到完成的计数。 |

原始证据见 [ACC 与读出](../../docs/experiments/evidence/w4_acc_timing/README.md)、[已布通的分组版本](../../docs/experiments/evidence/npu_grouped_qparam_5ns/README.md)、[清零修改后的拥塞](../../docs/experiments/evidence/npu_grouped_clear_5ns/README.md)及[旧 NPU 单块计数](../../docs/experiments/NPU_W4.md)。新设计的 P8/C256 有 2,048 个累加 DSP 和 340 个打包乘法 DSP；这是结构计数。目标板上的 DSP 列分布、SRAM 映射、分组选择扇出仍需查看新配置的实际报告。
