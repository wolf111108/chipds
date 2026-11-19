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
