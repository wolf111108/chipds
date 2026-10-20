# rst_vip_if：端口与时序

源码：[`sim/ben/vip/rst_vip/rst_vip_if.sv`](../../../sim/ben/vip/rst_vip/rst_vip_if.sv#L19-L30)；类别：`interface`；分析基线：`eff876e`。

复位验证接口，内部成员 rst_o（高有效）与 rst_n_o（低有效），没有外部端口。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

initial 设置 rst_o=1、rst_n_o=0；后续复位动作由外部 rst_vip 驱动。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

该声明没有外部输入输出端口；内部驱动/监视接口见下方时序说明。

## 时序图与逐拍说明

### Reset VIP：初始化与释放示例

图示 VIP 驱动将两个成员互补释放；该互补关系并非接口中的 assign。

![Reset VIP：初始化与释放示例](../waves/rst_vip_if.svg)

[可编辑 WaveDrom 源文件](../waves/rst_vip_if.json)

接口只给出初值；释放时间与再次断言取决于验证配置。

## 边界条件与代码差异

两个 logic 成员没有自动互补连线；VIP 驱动负责同时维护正确极性。

[返回模块索引](../README.md)
