# V4.1 · VC709 J1 MIG 与 D3 DMA（无 VIO）

V4.1 把 [V4 核心](../v4/rtl/v4_gemm_core.sv) 接入 [V3.1](../v3.1/README.md) 的 DDR3 访问链路，方便在相同描述符、访存调度和输入下比较两个核心。[无 VIO 初版](evidence/no_vio/README.md) 提供[系统仿真](evidence/no_vio/run.log)、[对照表](evidence/no_vio/comparison.csv)和[板级接线测试](evidence/no_vio/board.log)。[首轮归档](evidence/README.md) 保留旧 VIO 版本的数据。

## 带 MIG 的片上动态功耗

[π0.5 Block 9 功耗仿真方法与复现步骤](docs/PI05_POWER_SIM_PLAN.md)记录了 FAST MIG/PHY 功能门级仿真、DDR 引脚补标和写回尾段计量。200 MHz 下 11 组独立回放共 840 个 tile，[布线后动态功耗估计](build/pi05_block_fast.Td3mohHC/block_summary.json)为 5.579 W、25.454 mJ，含 FPGA 侧 I/O，排除器件静态功耗和外部 DDR3 颗粒。下文的 AXI 行为模型回归另用于验证控制逻辑。

## 200 MHz 时序修复

[首轮诊断和修复后的回归](evidence/timing01/README.md) 区分原始布线结果和新 RTL 的功能仿真。描述符检查增加两拍，采用 V3.1 已更新的读 DMA。系统测试、板级测试和综合均通过 [prepare_rtl.sh](impl/prepare_rtl.sh) 将 [局部控制改动](impl/local_controls.patch) 应用到各自工作目录中的 V4 副本。直接使用原 files.f 不包含这部分改动。可比对 prepared_rtl/prepared.sha256 确认源码一致。

## 硬件结构

- [v41_vc709](impl/v41_vc709.sv) 使用 Vivado 2018.3、VC709 1.8 的 J1 预设和 MIG 7 Series 4.2。AV40 高有效复位，MIG 提供 DDR 引脚、差分时钟约束和 UI 时钟。AXI 复位同步释放，校准完成后才接受用户请求。单通道 AXI4 为 512 位，按目标 200 MHz 计算，理论读写合计峰值 12.8 GB/s，实际带宽还受刷新、换向和反压影响。
- [v41_control](rtl/v41_control.sv) 复用 [uart_rx](../rtl_board/uart_rx.v)，只传递任务描述符和状态。移除 VIO、Debug Hub 和 512 位手动读写通路，DMA 直接连接 MIG。
- [v41_system](rtl/v41_system.sv) 调度权重驻留、IA 双缓冲、BG Skip、计算与排空重叠、跨 K 块累加和 QK Softmax。每组只装一次权重，连续处理 reuse 个 IA 块。QK 的四个列块共用 IA。最后一次 drain_done 后等待 5 拍并确认上次 Softmax 已空闲，然后启动下一次 Softmax。最后一笔写响应成功且 Softmax 完成后才报 done。
- [读 DMA](../v3.1/rtl/v31_read.sv)、[写 DMA](../v3.1/rtl/v31_write.sv)、[FIFO](../v3.1/rtl/v31_fifo.sv) 直接共用 V3.1 源码。每方向 256×512 位 FIFO，读最多 4 个、写最多 2 个在途突发，固定 ID 0。每拍 64 B，INCR 最长 64 拍，在 4 KiB 边界拆分。写队列达到 192 拍时暂停发起新读，低于 128 拍时恢复。发生 AXI 错误或看门狗超时后需联合复位。
- [核心清单](../v4/rtl/files.f) 与 [系统清单](rtl/files.f) 供 VCS 和 Vivado 共用。核心启用 V2_ACC_SNAPSHOT 和 V2_ROW_ZERO_GATE，采用 ACC12、Snapshot12、外部 ACC24、分页 Weight RAM 和首次累加关闭 Psum BRAM 读使能。保留 V4 共用的 V3 Softmax 模块，未实例化 V3 GEMM 核心。

## 无 VIO 任务入口

1. 默认 UI 目标时钟 200 MHz，串口 AU33 为 1 Mbaud、8N1。校准完成且 LED0 亮时可发送一个任务。LED1 显示任务忙，LED2 保持完成状态至下一帧开始，LED3 表示错误，出错后复位。
2. 主机先发送 0xA5，再按低字节在前发送 20 字节描述符，最后发送 20 字节逐字节异或值。沿用 [V3.1 位域与内存布局](../v3.1/README.md#任务与内存布局)，保留位 [159:145] 写零。每帧 22 字节，在 1 Mbaud 下用时 220 µs。上一任务完成前不要发送下一帧。
3. UART 只负责下发任务。仿真由测试台预装 DDR 模型和检查写回。实板运行需要另行准备 DDR 输入数据及输出读取路径，本次不提供 VIO 的单行预装和回读功能。

## 对比条件与限制

K 每块 1–768，每组权重行数 k × chunks × 列块数不超过 4096。Linear 使用 1 个列块，QK 使用 4 个。V4 沿用整平面排空，未添加提前排空或超范围重试。每个 K 块最终排出的有符号平面和须在 −2048 至 2047 之间。合法描述符本身无法保证数值范围。对新输入应先检查各平面和，必要时缩短 K 块并同步调整两版任务。回归会独立解码 DDR 原始数据，用 int32 重算各平面和，超范围时直接报错。

六组对比采用同一个 AXI 行为模型和确定性反压。本版测试台直接驱动 v41_system，计至 done。旧版还计入控制器的 1 拍应答。两版均不含预装和串口时间。此处未模拟 DDR3 PHY，不能据此推断实板带宽或功耗，也不能把早先 16 GB/s 理想回放数据直接代入单通道 J1。板级综合从源代码重新开始，不复用 V4 裸核的 DCP、局部布线修复或时序结论。

## 复现

从仓库根目录运行六组 V3.1 对照和 V4 专项测试。Python 需要 NumPy。

```bash
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
mkdir -p v4.1/build
python3 v4.1/sim/run.py "$(mktemp -d "$PWD/v4.1/build/sim.XXXXXXXX")"
```

生成 J1 MIG 后，将生成的端口声明接到 AXI 行为模型，在板级顶层发送 UART 任务并校验 DMA 写回。模型只供仿真使用。

```bash
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh
probe="$PWD/v4.1/impl/probe.tcl"
ip=$(mktemp -d "$PWD/v4.1/build/ip.XXXXXXXX")
(cd "$ip" && vivado -mode batch -source "$probe" > gen.log 2>&1)
bash v4.1/sim/check_board.sh "$ip/probe.srcs/sources_1/ip" "$(mktemp -d "$PWD/v4.1/build/board.XXXXXXXX")"
```

板级实现采用与 V3.1 相同的 Explore 布局和布线、AggressiveExplore 物理优化，首次布线结果存入 first/。若 setup 或 hold 仍违例，自动进行一轮布线后物理优化与重布线。每次启动创建独立目录，不生成 bitstream，不烧板。

```bash
log=$(mktemp /tmp/v41_route.XXXXXXXX.log)
echo "$log"
setsid nohup bash v4.1/impl/run.sh > "$log" 2>&1 < /dev/null & disown
```

下一轮从日志首行取得目录。stage.txt 记录阶段，exit.txt 记录退出状态。检查 summary.csv、routed_status.rpt、routed_timing.rpt、clocks.rpt、drc.rpt 与 routed_hierarchy.rpt。另需核对未约束路径及关键警告。vectorless_power.rpt 仅按默认活动率估算。
