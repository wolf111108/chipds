# V4.1 无 VIO 版本验证

| 检查 | 结果 | 原始输出 |
|---|---|---|
| J1 MIG 生成 | 只生成 mig_j1，沿用 VC709 1.8 官方预设 | [gen.log](gen.log) |
| DMA 与计算 | 六组 Linear、QK 通过，87,040 字节输出和 481,280 个平面和匹配，覆盖无复位重启、加载中复位与故障注入 | [run.log](run.log)、[jobs.txt](jobs.txt) |
| Weight RAM | 4096 行，探测第 2047、2048 和 4095 行，读 8832 拍、写 40 拍 | [run.log](run.log) |
| 无 VIO 板级入口 | UART 下发 K16 任务，读 35 拍、写 40 拍，逐字节校验 2560 字节。校准门控和错误校验码拒绝均通过 | [board.log](board.log) |
| 六组对照 | 与 V3.1 的读写拍数和最大在途数相同。各组少 1 拍，旧控制器的完成应答已移除 | [comparison.csv](comparison.csv)、[V3.1 日志](../../../v3.1/evidence/run.log) |

2026-12-13，gpupro6000a，HEAD 7eb83e1，包含未跟踪的 RTL。以 [sources.sha256](sources.sha256) 和 [vectors.sha256](vectors.sha256) 为准。输入与旧 V4.1 回归哈希一致，种子 20261213。VCS P-2019.06-SP2-9、Vivado 2018.3 build 2405991。本次从源码开始，无输入 DCP。

系统仿真直接驱动 v41_system 的命令接口。周期差来自观测点变化，不能作为核心加速。板级仿真在生成的 MIG 端口上使用 AXI 行为模型，测试台预装存储。以上测试没有覆盖物理 DDR3 校准、布局布线时序或硬件功耗。UART 仅下发任务，不提供实板 DDR 装载或回读。未发现测试失败。[编译日志](compile.log) 和 [板级编译日志](board_compile.log) 记录了操作系统及内核版本警告。Vivado 用户 Tcl Store 不可写，已使用安装目录。

## 复现

工具环境见 [V4.1 说明](../../README.md#复现)。在仓库根目录执行，复跑请用新的空目录。

```bash
probe="$PWD/v4.1/impl/probe.tcl"
(cd v4.1/build/ip_novio.OS2ROrn4 && vivado -mode batch -source "$probe" > gen.log 2>&1)
python3 v4.1/sim/run.py "$PWD/v4.1/build/sim_novio.pVqkdFoV"
bash v4.1/sim/check_board.sh v4.1/build/ip_novio.OS2ROrn4/probe.srcs/sources_1/ip "$PWD/v4.1/build/board_novio.KWICJ2An"
```

compile.log、run.log、comparison.csv、jobs.txt、gen.log、board.log、board_compile.log 均从构建目录原样复制，逐字节 cmp 为 7 OK，0 BAD。
