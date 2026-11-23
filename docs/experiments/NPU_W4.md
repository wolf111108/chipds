# VC709 NPU 固定 INT4 权重实验

板级入口 `npu_core` 使用 signed INT4。每个 K 行按 128 bit 对齐，第 c 个通道位于该行的 bit 4c，每字容纳 32 个通道。P8/C256 的权重 BRAM 是八个并行 128 位 bank，每个请求取回 1024 位。BRAM 响应队列、join 槽、MAC payload 和 PE 输入均按每通道 4 位布线。128 位 LOAD 和外存接口保留原宽度。旧板级权重镜像需要重新打包，板卡 PING 能力版本为 2。直接实例化独立 v2 core 的默认配置仍可运行原回归。

DSE 使用 ungated 2×3 tile。P8/C256 每对 token 有 85 个 DSP tile 和 1 列 fabric 尾部，整个乘积阵列有 340 个 packed DSP tile。这是实例数，整核布线后资源由 Vivado 报告统计。负数的最低 BG 在 PE 入口加 1，符号恢复后的乘积按 BG 位移进入 ACC32。MAC 接受至退休跨 4 个上升沿间隔。

## 实际运行结果

输入是 signed A8 的 8×64 激活和 signed W4 的 64×256 权重，seed 为 20261119。以 (BG 位置, K) 为单位统计 8 个 token 补偿后的有效系数。共 256 组，精确 128 组全零。对照实验仅切换命令的 skip_enable。每个模式校验发出的 (g,k) 集合、权重响应数、MAC 接受和退休数、全部 2048 个 ACC32、全部 2048 个写回字节。功能验证使用 Icarus 12；开启跳过的 Verilator SAIF 仿真也通过同一组断言，全部阶段计数与 Icarus 相同。

| RUN 到 HALT 的互斥阶段，单位为拍 | 开启跳过 | 关闭跳过 |
|---|---:|---:|
| 操作数装载 | 2704 | 2704 |
| LOAD 之外，GEMM 命令之前的取指、译码和控制 | 80 | 80 |
| GEMM 命令握手至首次 ACT 请求之前，含逐通道 QPARAM 检查 | 259 | 259 |
| 首次 ACT 请求至最后 MAC 退休，含两端 | 171 | 299 |
| 最后 MAC 退休之后至 GEMM STATUS 握手，含排空、量化和写回 | 2310 | 2310 |
| STATUS 握手之后至 HALT 完成 | 10 | 10 |
| **总计** | **5534** | **5662** |

装载中的 ACT_BG、ACT_SIGN、WEIGHT、QPARAM 各占 128、16、2048、512 拍。测试台提供 128 位外存接口，请求后的下一拍可接收响应；本结果未计入 MIG、DDR3 PHY 或 UART 传输。目标时钟为 5 ns。按该周期折算时间为 27.670 µs 和 28.310 µs，时序收敛待布线确认。

| 首笔握手或事件，包含流水重叠 | 开启跳过的第几拍（RUN=0） |
|---|---:|
| GEMM 命令 | 2784 |
| ACT 请求 / 响应 | 3043 / 3045 |
| BSC descriptor 交接 | 3048 |
| 权重请求 / 响应 | 3049 / 3051 |
| MAC 接受 / 退休 | 3052 / 3056 |
| 量化输入 / 输出 | 3216 / 3219 |
| 最后一个输出 / GEMM STATUS | 5520 / 5523 |

P4/C48/K17 与 P8/C32/K17 分别验证 K 尾段、半字行填充及双列余数。板级 P2/C16 全量回归覆盖 native、AXI、UART 引脚 RTL、错误恢复和负向 checker。独立旧 core 的 P2/C16 回归完成 53 个 job，复位取消 3 个，比较 782 个输出。

## K=768 单 tile 稀疏加速实验

本次在 RTL 版本 `ce1b7b7` 上使用 fabric ACC32。Icarus Verilog 12.0 和 Verilator 5.032 分别运行 `8×768 @ 768×256` 的开、关两组，逐项得到相同的状态周期、握手次数和首末拍。K=64 对照也在同一版本用 Icarus 重跑。沿用上述 A8/W4、Q8 和 seed 20261119。生成器在 3072 个 `(BG, K)` 组中精确设置 1536 个可跳过组。同一 K 的两次仿真共用相同的操作数、量化参数和期望值，GEMM 指令仅切换 `skip_enable`。

| RUN 至 HALT 的互斥阶段（拍） | 开启跳过 | 关闭跳过 |
|---|---:|---:|
| 操作数装载（LOAD） | 26816 | 26816 |
| GEMM 命令前，LOAD 以外的取指、译码和控制 | 80 | 80 |
| GEMM 命令握手至首次 ACT 请求之前 | 259 | 259 |
| 首次 ACT 请求至最后 MAC 退休（含两端） | 1931 | 3467 |
| 最后 MAC 退休之后至 GEMM STATUS 握手 | 2310 | 2310 |
| STATUS 握手之后至 HALT 完成 | 10 | 10 |
| **合计** | **31406** | **32942** |

开启跳过后，片上权重请求、响应、MAC 接受和退休各由 3072 次降至 1536 次。测试台核对了实际发射的 `(BG, K)` 集合，两种模式各自全部 2048 个 ACC32 和 2048 个写回字节均通过独立整数参考模型校验。两次外存 LOAD 均为 26816 拍，其中 ACT_BG、ACT_SIGN、WEIGHT、QPARAM 分别为 1536、192、24576、512 拍。权重镜像为 96 KiB，两次均完整装载。

| 测量范围（起止事件均计入） | K=64 关闭 / 开启（拍） | K=768 关闭 / 开启（拍） | K=64 加速比 | K=768 加速比 |
|---|---:|---:|---:|---:|
| 首次 ACT 请求至最后 MAC 退休 | 299 / 171 | 3467 / 1931 | 1.749× | 1.795× |
| GEMM 命令握手至 STATUS 握手 | 2868 / 2740 | 6036 / 4500 | 1.047× | 1.341× |
| RUN 至 HALT | 5662 / 5534 | 32942 / 31406 | 1.023× | 1.049× |

在这个合成 tile 上，跳过 1536 组使执行窗口和整段程序均节省 1536 拍。按关闭跳过模式为基准，完整程序周期减少 4.66%。开启跳过后，操作数装载占总周期 85.38%，其中权重装载单项占总周期 78.25%。这一结果衡量单 tile、阻塞式 LOAD 和 128 位行为外存下的收益。SmolVLA 真实激活的整组跳过率与 VC709 真板 DDR3 延迟需要各自测量。

从仓库根目录运行以下两条命令可复现实验。每次使用空的输出目录。

```bash
python3 sim_board/w4/profile.py build/w4_k768_skip --p 8 --c 256 --k 768 --seed 20261119
python3 sim_board/w4/profile.py build/w4_k768_dense --p 8 --c 256 --k 768 --seed 20261119 --dense
```

四次仿真的状态周期、握手事件计数、首末拍、PASS 记录和向量 SHA256 见[原始计数记录](evidence/w4_k768_profile.txt)。

## 复现

从仓库根目录运行，各次使用独立输出目录。Python 3.10+。Verilator SAIF 后端需要支持 `--trace-saif` 的版本及支持 C++20 的编译器。

```bash
python3 sim_board/w4/profile.py build/w4_skip
python3 sim_board/w4/profile.py build/w4_dense --dense
python3 sim_board/w4/profile.py build/w4_saif --sim verilator
python3 sim_board/run.py --suite full --physical --check-checker
```

在已加载 Vivado 的主机运行下列命令，可用同一 DUT、向量和时窗重新采集 XSim 原语仿真 SAIF，综合、布局布线并按层级报告功耗。报告边界为 npu_core，包含 GEMM 和空闲 Softmax。器件为 xc7vx690tffg1761-2。BRAM 使用推断后端、除法使用迭代 RTL。

```bash
python3 sim_board/w4/profile.py build/w4_vivado --sim xsim --power
```

已有本次 Verilator SAIF 时，可从仓库根目录直接回标并生成报告：

```bash
vivado -mode batch -source sim_board/w4/power.tcl \
  -tclargs /absolute/path/activity.saif 8 256 TOP/tb_npu_w4/dut
```

本次实际 SAIF 时窗为 RUN 至 HALT 共 27,670,000 ps，文件 109,606,456 字节，SHA256 为 `4eaf6986a81ad62dd20b7bc386e5249eff07c8b6896f865b12e370cc1a180a5f`。Verilator 使用 DSE 的行为级 DSP 模型。VC709 布线、SAIF 回标覆盖率、WNS/TNS 与模块功耗尚待 Vivado 执行。输出文件为 `routed/power_hierarchical.rpt`、`activity_sources.rpt`、`unmatched.rpt`、`route_status.rpt` 和 `timing.rpt`。功耗表按父子层级呈现，父节点包含子节点贡献。

## DSP48E1 累加器对照

通过编译宏 `V2_W4_DSP_ACC=1` 或实验脚本的 `--dsp-acc` 开启。默认值为 0，对照组使用 fabric ACC32。每条 lane 使用一颗额外的 DSP48E1，以 C 接收符号扩展、移位后的加数，用内部 P 寄存器反馈累加。P 的低 32 位为该 lane 的结果。同步清零优先于使能，E5 的有效沿更新 P。P8/C256 对应 2048 个累加 DSP，乘积阵列另用 340 个 DSP。动态移位、阵列输出选择及布线仍需单独观察。

P8/C256/K64 已使用 Icarus 12 完成两组整核功能对照。乘积 DSP 使用行为模型，DSP 累加器使用 Xilinx UNISIM 的 DSP48E1。两组均跳过 128/256 个 BG，逐项校验 2048 个 ACC32 和全部写回，RUN 至 HALT 均为 5534 拍。各事件的次数、首末拍和各状态周期逐项一致。该结果仅覆盖逻辑功能和周期，物理布线及功耗需在 Vivado 上检验。

以下两个命令在已加载 Vivado 的主机上分别运行，使用相同的 5 ns 时钟、50% BG 稀疏向量和实现约束。默认目标为 NPU 核 OOC，整板实现需要在对应 fileset 也设置编译宏。先比较两组的 `utilization_opt.rpt`、`congestion_placed.rpt`、`route_status.rpt` 和 `timing.rpt`，再比较 SAIF 匹配覆盖与动态功耗。DSP 组选项同时应用于仿真与综合，输出目录为 `routed_dspacc/`。

```bash
python3 sim_board/w4/profile.py build/w4_acc_fabric --sim xsim --power
python3 sim_board/w4/profile.py build/w4_acc_dsp --sim xsim --dsp-acc --power
```

单独验证拥塞时，可从仓库根目录直接运行实现，报告写入当前目录的 `routed_dspacc/`。最后一个参数改为 0 可生成对照组 `routed/`。该模式跳过活动采集和功耗报告。

```bash
vivado -mode batch -source sim_board/w4/power.tcl -tclargs - 8 256 - 1
```

2026-11-20 在 xc7vx690tffg1761-2 上完成的两组 OOC 综合对照，报告存于
[evidence/w4_acc_timing](evidence/w4_acc_timing/README.md)。`opt_design` 后 fabric
组为 130191 LUT、115754 FF、16739 CARRY4、340 DSP；DSP 累加组为 93310 LUT、
50218 FF、355 CARRY4、2388 DSP。减少量分别正好是 `2048*32`、`2048*32/4` 和
`P*C`，说明累加寄存器和进位链完整搬入 DSP。两组 setup WNS 均为 -1.062 ns，
关键路径逐位相同，均为 `u_softmax_row` 的迭代除法器 48 位比较加减法，可见累加器
不在该路径上。

fabric 组在 5 ns 下完成布局与物理优化，`route_design` 因拥塞失败：全部 193404
条可布网络未布线，热点位于 `g_w4.u_dsp_mac_array`，窗口内 LUT 占 90–96%，
四向拥塞率 109–136%，而全芯片 LUT 仅占 30%、DSP 仅占 9.4%。布局后 setup WNS
为 -4.591 ns，关键路径转为 `result_reader` 对 65536 bit `sum_tile` 的变量索引
MUX 树，与累加器后端无关。DSP 累加组尚未布局布线，可布通性与实际 WNS 仍待实测。

独立累加器回归使用 UNISIM 原语模型，覆盖连续发射、空泡、停顿、停顿中清零、负数和模 2^32 回绕。运行方法如下。

```bash
src="$XILINX_VIVADO/data/verilog/src"
iverilog -g2012 -s glbl -s tb_acc_dsp -o /tmp/tb_acc_dsp.vvp \
  "$src/glbl.v" "$src/unisims/DSP48E1.v" \
  rtl/bg_pe/bg_pe_accumulate.sv sim_board/w4/tb_acc_dsp.sv
vvp /tmp/tb_acc_dsp.vvp
```
