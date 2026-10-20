# TS1N28HPCUHDHVTB1024X128M4SB：端口与时序

源码：[`rtl/ts1n28hpcuhdhvtb1024x128m4sb_170b_ff0p99v0c.v`](../../../rtl/ts1n28hpcuhdhvtb1024x128m4sb_170b_ff0p99v0c.v#L72-L14939)；类别：`module`；分析基线：`eff876e`。

1024×128bit 工艺 SRAM 仿真模型；含正常/BIST 地址数据选择、时序检查和可选初始化/故障处理。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

CLK 上升沿读写；CEB/WEB 低有效；没有复位端口。图中 Q 指宏 CLK→Q 延迟后稳定值。参数和编译宏会改变仿真延迟/初始化行为。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `BIST` | input | 标量 → 1 bit | unsigned | 0 为正常端口 A/D/CEB/WEB；1 选择 AM/DM/CEBM/WEBM 测试端口。 |
| `CLK` | input | 标量 → 1 bit | unsigned | SRAM 宏采样时钟，正常模式在有效上升沿进行读/写。 |
| `CEB` | input | 标量 → 1 bit | unsigned | 正常模式低有效片选；1 禁用存储访问。 |
| `WEB` | input | 标量 → 1 bit | unsigned | 正常模式低有效写使能；CEB=0 时，0 写、1 读。 |
| `A` | input | ``[9:0]`` → 10 bit | unsigned | 正常模式字地址，随有效 CLK 上升沿采样。 |
| `D` | input | ``[127:0]`` → 128 bit | unsigned | 正常模式写数据；在 CEB=0、WEB=0 的有效上升沿写入。 |
| `CEBM` | input | 标量 → 1 bit | unsigned | BIST 模式低有效片选。 |
| `WEBM` | input | 标量 → 1 bit | unsigned | BIST 模式低有效写使能。 |
| `AM` | input | ``[9:0]`` → 10 bit | unsigned | BIST 模式字地址。 |
| `DM` | input | ``[127:0]`` → 128 bit | unsigned | BIST 模式写数据。 |
| `Q` | output | ``[127:0]`` → 128 bit | unsigned | SRAM 读数据，读沿后经过宏 CLK→Q 延迟有效；写入/禁用行为和封装门控见本页。 |
| `RTSEL` | input | ``[1:0]`` → 2 bit | unsigned | 宏读时序调节端口；三个封装都固定接 2'b00，其他设置按工艺宏说明。 |
| `WTSEL` | input | ``[1:0]`` → 2 bit | unsigned | 宏写时序调节端口；三个封装都固定接 2'b00，其他设置按工艺宏说明。 |

## 时序图与逐拍说明

### SRAM macro：正常模式写读

BIST=0；E0 写 A=D，E1 读 A，E2 CEB=1 禁用，E3 再读 A。初始 Q 未定义。

![SRAM macro：正常模式写读](../waves/TS1N28HPCUHDHVTB1024X128M4SB.svg)

[可编辑 WaveDrom 源文件](../waves/TS1N28HPCUHDHVTB1024X128M4SB.json)

CEB=0、WEB=0 写存储阵列；CEB=0、WEB=1 读出；CEB=1 不访问。Q 在写/禁用周期保持旧值；未初始化读、非法地址或 timing violation 可产生 X。

## 边界条件与代码差异

- BIST=1 时切换到 AM、DM、CEBM、WEBM；CLK 和 Q 仍共用。封装固定 BIST=0。
- RTSEL/WTSEL 是工艺宏调节接口；本仓库只使用 00。
- specify 区包含 tCD/tHOLD、setup/hold、周期/脉宽检查；本页末尾记录当前 ff/0.99V/0°C 文件的参数，不推广到其他工艺角。
- 无 rst_n 端口；外部系统复位不会擦除 memory。三个模型的端口结构相同，深度/宽度不同。

[返回模块索引](../README.md)

## 当前工艺模型的时序参数

来自当前文件的 `specify`，单位 ns（`timescale 1ns/1ps`）。适用 ff/0.99V/0°C 文件、未定义 `UNIT_DELAY` 和 `TSMC_CM_READ_X_SQUASHING` 的分支。定义后者时 tHOLD=tCD；实际仿真还取决于工具是否启用 specify/SDF。这些数值属于该宏模型，不能作为全芯片频率结论。

| 参数 | 含义 | 当前值 / ns |
| --- | --- | --- |
| `tCYC` | 最小时钟周期 | 0.4784 |
| `tCKH` | 最小高电平宽度 | 0.0680 |
| `tCKL` | 最小低电平宽度 | 0.0964 |
| `tCS` | CEB 建立 | 0.0857 |
| `tCH` | CEB 保持 | 0.0682 |
| `tWS` | WEB 建立 | 0.0705 |
| `tWH` | WEB 保持 | 0.0666 |
| `tAS` | 地址建立 | 0.0718 |
| `tAH` | 地址保持 | 0.0674 |
| `tDS` | 写数据建立 | 0.0100 |
| `tDH` | 写数据保持 | 0.1524 |
| `tCD` | 读 CLK→Q | 0.4365 |
| `tHOLD` | 读旧值保持窗口 | 0.3374 |
