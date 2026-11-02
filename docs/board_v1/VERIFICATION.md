# 本次重建的验证记录

基线：`2956a1683b52a9d189afbd53df4c6b78ff20393b`。本次RTL重建本地提交：`3457984`，该SHA是本地恢复检查点，不表示已经推送GitHub。

最终完整回归开始：`2026-11-02T10:25:06.889850+00:00`；结束：`2026-11-02T10:29:53.257812+00:00`。状态：**PASS**。所有已记录的RTL/模型/脚本SHA256与本次交付文件逐一比较一致。实际工具为Python 3.13.5、Icarus Verilog 12.0。没有采用此前丢失实现的任何测试结果。

## 执行范围

```sh
python sim_board/run.py --suite full --physical --check-checker
```

配置P2/C16、seed=1，两种行为存储路径。独立模型共25组算例，41次GEMM/Softmax运算；GEMM同时对拍稀疏开/关。包含K=768、ACT4/6/8/10/12、W4/W8、Q4/Q8、正负数与全零、PoT指数边界，以及Softmax长度1/2/12/16/17/255/256/511/512、全等/全负/极值/in-place。

原始通过标记：

```text
DIVIDER_PASS vectors=307 reset_cancel=1
DIVIDER_PASS vectors=307 reset_cancel=1
UART_PASS rx_bytes=256 tx_bytes=256 bad_stop=1 reset_cancel=1
MEMORY_PASS transactions=406 reset_cancel=1
AXI_ORDER_COVERAGE aw_first=71 w_first=69 reads=203 writes=202
BOARD_PASS physical=0 axi=0 script_steps=4046 frames=4531 polls=531 memory_requests=4860 responses=4860 cancelled=0
BOARD_PASS physical=0 axi=1 script_steps=4046 frames=4507 polls=507 memory_requests=4863 responses=4863 cancelled=0
AXI_ORDER_COVERAGE aw_first=702 w_first=631 reads=2910 writes=1953
BOARD_PASS physical=1 axi=1 script_steps=369 frames=369 polls=4 memory_requests=420 responses=420 cancelled=0
AXI_ORDER_COVERAGE aw_first=97 w_first=101 reads=137 writes=283
```

Python参考模型单元测试7项通过。AXI单元测试明确覆盖AW先于W、W先于AW，406笔事务及1笔在途复位取消。CRC错误无副作用、停止位错误、部分帧超时/复位、DDR未校准、BUSY拒绝、byte strobe、4KiB边界、内存错误响应、非法指令、未初始化指令和缺少HALT都有激励。

`board_native`是私有128位事务接口模型；`board_axi`经过实际AXI512适配RTL。`board_physical`是UART引脚波形级仿真（每bit8个仿真周期以加速运行），并非真实FPGA设备。UART单元测试另用独立发送/采样逻辑检查收发字节和错误停止位。

故意翻转首个PING期望值的负例返回非零，并出现 `BOARD_MISMATCH`；runner将这个**预期失败**单独标记通过。绝不把超时或任意非零返回当作检查器负例成功。

## 可审计证据

- [最终完整回归 results.json](evidence/final_full_p2_c16_seed1/results.json)：完整命令、工具版本、逐项退出码、时间、源码SHA256。
- [最终 smoke results.json](evidence/final_smoke_p2_c16_seed1/results.json)：较短复现入口的独立执行。
- [完整激励元数据](evidence/final_full_p2_c16_seed1/vectors/vectors.json)：每组维度、模式、期望结果。
- 同目录保存每项原始 `.log`、`traffic.txt`、`division.txt`，不打包运行生成的vvp可执行文件。

日志中的 `/mnt/data/...` 是本次执行环境的真实路径，用于取证；本地复现直接运行根目录入口，脚本会自动选择本机PATH和输出目录，无须改成这些路径。

## 未完成或未通过完整验收的部分

| 对象 | 状态 | 准确边界 |
|---|---|---|
| P2/C16完整便携RTL回归 | PASS | 上述本次真实执行 |
| P4/C80 smoke，seed7 | INTERRUPTED | 单元测试和展开通过；在整机AXI仿真阶段触及200秒外层执行时限，没有完整通过结果 |
| P8/C256整机回归 | NOT_RUN | 支持配置入口，当前不作功能/性能通过声明 |
| 板级UVM | DRY_RUN | 已生成环境与VCS/Questa入口；无商业模拟器编译/运行证据 |
| AMD Divider Generator | NOT_RUN | portable wrapper +接口emulator通过；真实AMD模型仍需执行专用Vivado脚本 |
| MIG/DDR3 PHY模型 | NOT_RUN | AXI行为模型通过不等同于MIG校准和PHY时序通过 |
| Vivado综合/布局布线 | NOT_RUN | 工程脚本已写，未生成可验收资源/Fmax/WNS报告 |
| 实际板卡/串口设备 | NOT_RUN | 已提供真实串口客户端和真板连接代码，未连接设备执行 |

这份记录证明列出配置和测试范围内的功能结果，不构成无缺陷证明，也不将仿真帧数换算成代码/功能覆盖率。继续本地UVM时优先扩充高P/C、随机种子、持续背压和错误/复位的交叉场景。
