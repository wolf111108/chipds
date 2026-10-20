# clk_vip_if：端口与时序

源码：[`sim/ben/vip/clk_vip/clk_vip_if.sv`](../../../sim/ben/vip/clk_vip/clk_vip_if.sv#L20-L31)；类别：`interface`；分析基线：`eff876e`。

时钟验证接口，包含内部 logic clk_o 和 ref_o；没有声明外部端口。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

initial 将 clk_o=1；实际翻转由外部 clk_vip 驱动。ref_o 在本接口内没有初始化或连续驱动。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

该声明没有外部输入输出端口；内部驱动/监视接口见下方时序说明。

## 时序图与逐拍说明

### Clock VIP：初值与外部驱动

图示外部驱动随后翻转 clk_o；T_high/T_low 由 VIP 配置决定。

![Clock VIP：初值与外部驱动](../waves/clk_vip_if.svg)

[可编辑 WaveDrom 源文件](../waves/clk_vip_if.json)

初始化只产生高电平，接口自身没有 always 振荡器；ref_o 没有驱动时为 X。

## 边界条件与代码差异

clk_o、ref_o 是 interface 内部成员，不在外部端口表中。virtual interface typedef 供 UVM 组件连接。

[返回模块索引](../README.md)
