# V5 片上驻留数据通路

[V5 系统](rtl/v5_system.sv) 复用 V4.1 的单通道 J1 MIG、UART 帧、AXI DMA、局部控制分发和计算流水。编译时通过 [prepare_rtl.sh](impl/prepare_rtl.sh) 在构建目录应用 [增量 RTL](rtl/resident.patch)，再加入本目录的模块。保留 V2_ACC_SNAPSHOT 和 V2_ROW_ZERO_GATE。仿真另开 BG_PE_BEHAVIORAL。

## 执行边界

每条命令独立执行一个算子。仿真用 LOCAL_IA=1 将 IA 直接送入片上 SRAM，统计时扣除独占的填充周期。VC709 顶层仍用 LOCAL_IA=0 从 DDR 装入测试输入。两种模式均关闭 AXI 写请求。只有 Softmax 实现非线性，其余输出经再量化和重排写回 SRAM。独立测试不自动串接前后算子的激活。

Attention 的有效长度由上游保证，固定 50 个 Action，Prefix 最多 974，计算长度填充到 1024。QK + Softmax 和 PV 各覆盖 8 个 Head，K/V 共享。每次处理 10 行，独立 Softmax 和 PV 在滚动补数前等待当前块写完。线性层循环为 N 块 → K 块 → M 块 → digit 平面。Local ACC12 溢出时按模 4096 回绕，Global ACC24 无法恢复丢失的高位。

## QK + Softmax

模式 0 每个 10 行块计算四个 256 列块。再量化结果直接进入 Softmax 双缓冲，写入时同步归约行最大值。末列排空并等待最大值流水完成后启动 Softmax，下一块 QK 可同时写另一个银行。上一个 Probability 块未完成重排时，下一次 Softmax 启动等待，防止覆盖共享重排缓冲。最后一个窗口提交后任务才结束。

Block 逐算子统计将模式 0 计一次，只写 Probability，不写原始 Score。模式 1 仅供独立验证，不重复计入 Block。PV 单独注入输入，当前测试不串接 PV。compute_cycles 取 GEMM 和 Softmax 活跃周期的并集。

## P0 计算和排空重叠

最终平面排空握手时锁存输出窗口地址，之后可发起下一块计算。pending 保留重排缓冲，直到最后一次 SRAM 写回完成。下一次需要交付最终输出时检查 pending。命令结束前等待所有写回。Psum 首次累加禁读和权重 RAM 分页使能保持不变。

## P1 重排与权重预取

[重排模块](rtl/v5_reorder.sv) 每拍从选中条带收集 64 B，10 拍收集后用单写口连续写 4 个 160 B 窗口。每 16 个窗口的重排占用从 176 拍降到 56 拍。收集寄存器从 1280 位增至 5120 位。这是 RTL 周期和逻辑位宽，实际面积、功耗和 200 MHz 时序待验证。

线性算子处理最后一个权重块时，可向另一个 128 KiB 权重银行预取后继的首块。直接接口 cmd_y 为 64 B 对齐的后继权重字节地址加 1，零表示关闭。只在 DMA 完成后置有效位，当前命令承担尚未隐藏的预取延迟。紧邻的下一条命令地址匹配且未复位时跳过首块 DMA。未命中时正常加载。软件需确保预取数据在消费前保持不变。预取不传递激活。

## 固定窗口

Activation SRAM 有 2048 个 160 B 窗口，共 320 KiB。下表按独立命令复用地址，滚动输出只保留当前 10 行。

| 算子 | 输入起点 | 输出起点 |
|---|---|---|
| Q、K、V | 0 | 1024 |
| QK + Softmax | 0 | 640，滚动 |
| Softmax | 独立分数 RAM | 640，滚动 |
| PV | 640，滚动 | 1024 |
| O | 1024 | 0 |
| Gate、Up | 0 | 320 |
| Down | 320 | 1728 |

## UART 描述符

沿用 A5、20 字节小端描述符和 XOR 校验。

| 位 | 定义 |
|---|---|
| 31:0 / 63:32 / 95:64 | W、A、可选后继 W 的 64 B 对齐字节地址 |
| 129 与 98:96 拼接 | 0 QK + Softmax，1 独立 Softmax，2 Q，3 K，4 O，5 Gate，6 Down，7 V，8 Up，9 PV |
| 101:99 | M 块数量 1 到 5 |
| 112:102 | 总有效长度 |
| 113 | BG Skip |
| 118:114 / 123:119 / 128:124 | QK、PV、线性输出的右移量 |
| 130 | 后继 W 预取使能 |
| 159:131 | 发送零 |

## 回归

仓库根目录加载 VCS 后运行。长任务后台提交，下一轮查日志。

```bash
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
work=$(mktemp -d /tmp/v5.XXXXXX)
echo "$work"
setsid nohup /usr/bin/python3 v5/sim/run.py "$work" --full > "$work/driver.log" 2>&1 < /dev/null & disown
```

默认生成九个任务和独立 Softmax 的单 M 块向量。--full 使用五个 M 块并增加长度 50 和 1018 的融合与独立 Softmax。--prepare 只生成向量和源码。仓库[测试台](sim/tb_v5.sv) 的 AR 反压比较仍有位宽误报，P0/P1 回归仅在 /tmp 副本比较完整地址与长度。预取验证需保留相邻任务间的权重银行和标签，分别统计发起方和命中方的实际读量。行为仿真不验证 DDR PHY。
