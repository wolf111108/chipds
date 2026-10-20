# test：端口与时序

源码：[`sim/ben/top/test.sv`](../../../sim/ben/top/test.sv#L21-L30)；类别：`program`；分析基线：`eff876e`。

无端口 SystemVerilog program：在 initial 块调用 run_test()，由 UVM 选择并运行测试。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

本声明没有时钟/reset；initial 在仿真启动时执行。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

该声明没有外部输入输出端口；内部驱动/监视接口见下方时序说明。

## 时序图与逐拍说明

### UVM entry：启动事件顺序

横轴表示事件阶段，非等长时钟周期。

![UVM entry：启动事件顺序](../waves/test.svg)

[可编辑 WaveDrom 源文件](../waves/test.json)

program 的 initial 调用 run_test；随后测试的阶段/objection 决定运行和结束。该源码没有固定结束拍数。

## 边界条件与代码差异

tc_base/tc_00_000、agent、driver、monitor、scoreboard、sequence 等是 UVM class，不定义硬件 input/output 端口；接口信号见 vip_dut_if / vip_dut_mon_if。

[返回模块索引](../README.md)
