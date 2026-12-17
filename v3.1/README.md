# V3.1 · VC709 J1 单通道 MIG + D3 DMA

[首轮验证记录](evidence/README.md) · [VCS 原始结果](evidence/run.log) · [Vivado IP 生成日志](evidence/gen.log)

## 接入方式

- [v31_system](rtl/v31_system.sv) 提供用户时钟域的描述符接口、D3 调度及 AXI 主口。复用仓库 v3/rtl 与四个 v2 基础模块，编译宏见 [build.tcl](impl/build.tcl)。
- [v31_read](rtl/v31_read.sv) 和 [v31_write](rtl/v31_write.sv) 各用 256×512 位 FIFO。读最多 4 个在途突发，写最多 2 个。AXI 固定 ID 0、64 B 全宽 INCR，最多 64 拍，自动在 4 KiB 处切分。写 FIFO 水位达到 192 拍时暂停新读请求，低于 128 拍恢复。已发出的请求继续执行，物理读写仲裁由 MIG 负责。
- [v31_vc709](impl/v31_vc709.sv) 使用 VC709 1.8 的 mig_j1.prj、AV40 高有效板级复位及 MIG 自带时钟和 DDR 约束。AXI 复位在 UI 域同步释放，校准通过后才开放用户访问。目标 200 MHz，理论读写合计峰值 12.8 GB/s。
- [v31_control](rtl/v31_control.sv) 用 VIO 实现调试用 DDR 逐行写入、读取及任务提交。主机访问与任务互斥。测试台直接连该模块，绕开真实 VIO、MIG 和物理 DDR。

## 任务与内存布局

空闲时 cmd_valid 与 cmd_ready 同拍为 1 即锁存一次任务。单个任务使用统一的 K 块长度和工作模式。每组载入一套权重，连续处理 reuse 个不同的 10 行 IA 块。下一组换一套权重，并从下一段 IA 继续。需要多组共享同一 IA 地址时可分别提交任务。暂不支持任意步长。

| VIO descriptor 位 | 端口 | 单位与范围 |
|---|---|---|
| 31:0 / 63:32 / 95:64 | cmd_w / cmd_a / cmd_y | DDR 字节基址，64 B 对齐，输出不得覆盖输入 |
| 105:96 | cmd_k | 每块 1–768 个 K 位置 |
| 110:106 | cmd_chunks | 1–31 个等长 K 块 |
| 115:111 | cmd_shift | PoT 右移量，沿用 V3 量化语义 |
| 123:116 / 131:124 | cmd_groups / cmd_reuse | 各 1–255 |
| 142:132 | cmd_len | QK 有效列数 1–1024 |
| 143 / 144 | cmd_qk / cmd_skip | 1 选 QK + Softmax，0 选 Linear；skip 打开 BG 跳过 |
| 159:145 | 保留 | 写零 |

低地址对应最低有效字节。设 N 为 groups × reuse。各区域内部连续排列。

1. W 按组、列块、K 块、K 行排序。每行 256 个有符号 INT4，偶数列在低半字节。每组行数为 k × chunks × 列块数，最多 4096 行。Linear 有 1 个列块，QK 有 4 个。
2. IA 共 N 块。每块按 K 块、K 位置、行排列，每位置 10 个 INT8。每个 K 块单独填零至 16 的倍数，拼成 160 B 窗口。仅在整个 IA 块末尾再填零至 64 B 对齐。每块最多 1024 窗。
3. 输出共 N 块，保留原生顺序。Linear 每块 2560 B，元素 (r,c) 的块内字节偏移为 64×(10×(c%4)+9−r)+floor(c/4)。QK 每块 10240 B，偏移为 64×(16×r+4×floor(c/256)+c%4)+floor((c%256)/4)，无效列写零。参考 [Python 数据生成](sim/run.py) 和 [独立比对](sim/tb_system.sv)。

W 和 IA 独立切换半区；最后一平面快照被接受后释放当前 IA，最后一个复用者释放 W。QK 作业内核的两个 Softmax Bank 交替读写，最后一次 drain_done 后按当前无阻塞的 INT8 和最大值流水额外等待 5 拍，并等上一轮 Softmax 空闲。若修改 V3 流水或允许混合任务，应重新校验这一条件。所有输出的 B 响应成功返回后才报 done。

直接接口的非法描述符报一拍 error。AXI 错误、读末拍不符或连续 2^24 拍无进展会锁定任务，须联合复位主从；失败任务的输出无效。板级控制器在任务错误后锁定，需板级复位并重新装载输入。

## VIO 操作

等待 probe_in0[3] 就绪、[1] 空闲且 [4] 未锁定。先提交 probe_out1 描述符及 probe_out2/3 低/高 256 位写数据，再设置 probe_out0[2:1] 操作并翻转 [0] 请求位。操作 0 提交任务，1 读单个 64 B 行，2 写单行，单行地址取描述符低 32 位。保持请求与数据稳定，直到 probe_in0[0] 与请求位相同，检查 [2] 错误位。回读数据来自 probe_in1/2 的低/高 256 位。VIO 仅用于调试与预装，主机传输不计入 DMA 性能。

## 复现

在仓库根目录执行。

```bash
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
python3 v3.1/sim/run.py /tmp/v31_sim
```

[AXI 模型](sim/axi_ddr_model.sv) 使用 1 MiB 测试地址空间、共享读写服务、换向停顿、每 1560 拍暂停 60 拍以及确定性伪随机反压。另有定向写阻塞和 W 先于 AW 的测试。周期仅用于 RTL 回归。完整 π0.5 回放、MIG 校准、板级带宽与功耗需要单独验证。

板级综合布线按仓库规则后台启动，每次在 v3.1/build/ 创建独立目录。脚本不生成 bitstream，不烧板。

```bash
setsid nohup bash v3.1/impl/run.sh > /tmp/v31_vc709.log 2>&1 < /dev/null & disown
```

下一轮读取启动日志中的目录和 stage.txt。检查 routed_status.rpt、routed_timing.rpt、clocks.rpt、drc.rpt、routed_hierarchy.rpt。vectorless_power.rpt 仅为默认活动率估算。即使脚本完成，也需检查约束覆盖、DRC 和时钟频率。

## 200 MHz 时序修复版

[旧 DCP 路径分析与修改后的 VCS 回归](evidence/timing01/README.md)。综合和仿真均用 impl/prepare_core.sh 在构建目录生成 core_rtl，通过 impl/local_controls.patch 将快照和行使能分组改为每 3 列一组，权重地址改为每 16 列一组。不要再重复编入原版 V3 同名模块。描述符准备增加两拍，读 FIFO 至拼包器增加一级寄存，每拍仍可接收一个 beat。板级用户复位通过本地寄存器分发。

布线脚本保留 first/ 中的首轮 DCP 和报告。若有负裕量则追加物理优化与重新布线，根目录保存最后结果。负裕量路径按 setup 和 hold 分别导出为 failing_max.tsv 和 failing_min.tsv，每类最多 50,000 条。未修改时钟和例外约束。
