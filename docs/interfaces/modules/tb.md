# tb：端口与时序

源码：[`sim/ben/top/tb.sv`](../../../sim/ben/top/tb.sv#L21-L143)；类别：`module`；分析基线：`eff876e`。

无外部端口的 UVM 仿真顶层，例化 Accelerator_top、两个时钟 VIP、两个复位 VIP、驱动接口和内部监视接口。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

两个 VIP 分别驱动 clk_1G/clk_200M；tb 自身只做连接，时钟周期和复位长度由 VIP 配置/驱动决定。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

该声明没有外部输入输出端口；内部驱动/监视接口见下方时序说明。

## 时序图与逐拍说明

### Config CDC：单个配置 bit 的接收

ena 已同步为 1；config_valid 在 E0 前变高，config_value=B 在 E0 至 E2 保持。图中的 pulse 是同步寄存器更新后的组合值。

![Config CDC：单个配置 bit 的接收](../waves/tb.svg)

[可编辑 WaveDrom 源文件](../waves/tb.json)

E0：第一级采样请求。E1：sync[1]=1，因此 config_ack=1、pulse=1。E2：General_config 才按沿前 pulse 移入 B，同时 pulse 归零。每次请求应经历拉高/确认/拉低/确认的完整过程。初始第一个脉冲还使 IDLE→CONFIG；随后 35 个脉冲填完 36bit。

## 边界条件与代码差异

- 图示 tb 内连接的 DUT 配置事务，信号不是 tb 的外部端口。
- dut_if 使用 clk_200M；dut_mon_if 使用 clk_1G。内部探针覆盖 token0 ITSB、前缀计数、EDN、四层路由和控制器地址。
- WAVES/VCS/IRUN 条件编译控制波形输出；UVM 驱动、scoreboard 与 C 参考模型为验证组件，不属于可综合端口模块。

[返回模块索引](../README.md)
