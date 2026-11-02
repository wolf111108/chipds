# 架构、数值合同与边界

## 顶层结构

```text
Host Python 矩阵 / 参考模型 / 串口客户端
                  ⇅ 8N1 UART + CRC16 帧
VC709 board platform
  uart_rx / uart_tx → uart_packet → board_platform
                                    ├─ instruction_bram（4 KiB）
                                    ├─ NPU
                                    │   npu_core：取指、LOAD、调度、写回
                                    │   ├─ bsc_accel_v2（已有完整 GEMM RTL）
                                    │   └─ softmax_row → npu_divider
                                    └─ 存储所有权选择
                                              ⇅ 128 位事务接口
                                      mem128_axi512
                                              ⇅ AXI4 512 位
                                      MIG → J1 DDR3
```

便携仿真用 `mem_model` 直接替换最下面的存储服务，或者用 `axi512_model` 替换 MIG/DDR。UART、协议、取指、LOAD、GEMM、Softmax、结果写回都是真实 RTL。行为模型不能证明 PHY 校准、电气连接或布线时序。

## 模块责任

NPU 对外只暴露启动/状态、指令 BRAM 读接口和内存事务接口；UART 与 MIG 在板级外壳。指令 BRAM 由 Host 写，NPU 同步读取。程序运行时 Host 不可写指令、读写 DDR 或启动第二个程序，仍可查询状态。

首版只有一个活动程序、一个在途内存请求、一个串行运算单元任务。LOAD 与运算无重叠。请求接受后，必须消费对应响应才能推进地址；GEMM/Softmax 末结果写回获得响应后才能退休该指令。这个设计优先提供可调试的功能基线，不代表预期最终 DDR 带宽或吞吐。

`mem128_axi512` 的 AW/W 分别记账，不要求同时 ready。128 位请求转换为一笔 64 字节对齐的完整宽度 AXI beat，AxLEN=0、AxSIZE=6；写入位置由地址低6位选择16字节 lane，WSTRB 只允许该 lane 的目标字节变化。AXI B 响应决定写完成；读检查 RRESP/RLAST。不存在“地址握手就算写完”。

## GEMM 复用及数据布局

沿用原 profile：P=2/4/8，C=16..256 且为16倍数，K<=768。一条 GEMM 计算一个 M<=P、N<=C 的输出 tile，不提供跨 job 的 K 分块累计。大 M/N 的自动矩阵调度未在本版实现。

Host 接收普通有符号矩阵，按原协议打包：ACT_BG、ACT_SIGN、WEIGHT、QPARAM。激活传到 DDR 时已转成**原始二补码的 bitplane/sign 布局**，取反、最低组 +1 和符号恢复继续在原 BSC/DSP 中执行。Host 不预计算乘积，也不提前做稀疏补偿。

四个 LOAD 区域的字节布局仍由 `docs/spec_v2/02_PROTOCOLS.md` 定义。新增软件在各 g 的固定48段跨度中只上传/装载本次有效 K 对应的片段；每个会被读取的完整 tile、权重行和活动通道参数都由打包器初始化。指令 LOAD 的源地址指向 DDR，目的地址是片上区域内字节偏移。

GEMM DDR 输出是原 PoT 量化后的 **signed INT8 或符号扩展的 INT4，每元素一字节**，顺序 token-major。运算为 ACC32 完整归约、bias32、PoT 指数、最近偶数舍入、饱和。没有新增 raw ACC32 输出模式；测试参考值包含这些量化步骤。

## Softmax 数值合同

以原 softmax 仓库的 base-2 算法为基础重建 FPGA 后端，未实例化依赖 DesignWare 的旧 `Softmax.v`/`Div.v`。采用完整行缓存和独立 ready/valid 接口，修正全负数最大值初始化、差值宽度、分母位宽、背压与输出量化边界。

输入是 signed INT8，一次一整行，1<=N<=512。令 m=max(x)：

```text
e[i] = 2^(32-(m-x[i]))，当 0 <= m-x[i] <= 32
       0，              当 m-x[i] > 32
D = sum(e[i])
y[i] = round_to_nearest_ties_to_even(4095 * e[i] / D)
```

每项输出 uint12，存储为 little-endian uint16，高4位为0。N=1 输出4095；512个相同输入逐项为8，总和4096，逐项舍入不保证总和严格等于4095。差值超过32的项直接截为0。这个合同不等同于自然指数浮点 Softmax，也不保证与旧仓库不同舍入/溢出行为逐位兼容。

先接收整行并求最大值，再求分母，最后逐项归一化；输出开始前全部输入已读完，因此允许本指令源/目的区域重叠，但输出容量必须足够。不同指令按程序顺序执行。

portable 后端用48步 unsigned restoring divider。FPGA 优先选择 AMD High_Radix Divider Generator（DSP 后端），输入零扩展成50位正有符号数，配置8位fractional输出，提取整数商并计算 `remainder = numerator - quotient*denominator`，保持 RNE 合同。实际 AMD 模型的仿真仍需本地执行。接口 emulator 只测试适配逻辑，不能证明 AMD 配置和资源映射。

## 时钟、复位和限制

功能核心同一上升沿时钟、同步高有效复位；UART RX 经过两级同步。真板目标使用 MIG 的 ui_clk：提供的官方 J1 预设为 DDR3-1600、PHY4:1，目标 UI 时钟200 MHz。UART 的 CLK_HZ 由真板 top 明确设为200 MHz。该频率是工程目标，当前没有时序收敛报告。

复位取消未完成事务、清状态与指令有效位，不清所有数据 RAM。板级必须同时复位 NPU 和内存适配器，不能保留旧 B/R 响应。校准丢失后必须完整复位并重装输入；程序执行期间不支持动态撤销校准而继续运行。

首版限制：DDR 仅开放低1 MiB 测试窗口；指令最多64条；无多程序并发、自动重试、指令跳转、突发 DMA、硬件 watchdog、DDR ECC、自然指数 Softmax 或完整模型部署。传输采用 stop-and-wait 固定32字节帧，会明显限制 UART 装载吞吐。
