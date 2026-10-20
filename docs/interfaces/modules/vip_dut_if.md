# vip_dut_if：端口与时序

源码：[`sim/ben/vip/dut_vip/vip_dut_if.sv`](../../../sim/ben/vip/dut_vip/vip_dut_if.sv#L22-L92)；类别：`interface`；分析基线：`eff876e`。

UVM 驱动/采样接口，将内部 b* 驱动变量通过连续赋值送到 DUT 外部控制和初始化端口。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

clk 接 clk_200M；mck @(posedge clk)，default input #1step output #0。输入在沿前一步采样，驱动在当前 clocking event 输出区域更新。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | 测试平台 clk_200M；mck 在上升沿执行，input #1step、output #0。 |
| `ena_o` | output | 标量 → 1 bit | unsigned | 验证接口连线：总启动电平；Controller 经过两级同步，低电平使状态机返回 IDLE。 |
| `config_valid_o` | output | 标量 → 1 bit | unsigned | 验证接口连线：串行配置请求电平；经三级移位的第 1/2 位形成上升沿脉冲，每个脉冲接收 1 bit。 |
| `config_value_o` | output | 标量 → 1 bit | unsigned | 验证接口连线：串行配置数据；在 config_valid_shake_pulse 被时钟采样时移入 General_config[0]，36 bit 按高位先发。 |
| `sram_input_en_o` | output | 标量 → 1 bit | unsigned | 验证接口连线：16 bit 组包写使能；每个有效上升沿写当前 16 bit 槽位。末槽必须同时有效，详见组包边界。 |
| `input_SRAM_init_data_o` | output | ``[15:0]`` → 16 bit | unsigned | 验证接口连线：输入初始化数据，16 次传输依次填充 [16*i+:16]，i=0..15。 |
| `weight_SRAM_init_data_o` | output | ``[15:0]`` → 16 bit | unsigned | 验证接口连线：权重初始化数据，16 次传输依次填充 [16*i+:16]，i=0..15。 |
| `config_ack` | input | 标量 → 1 bit | unsigned | config_valid_sync[1] 的电平回显；它确认单次配置请求的同步状态。 |
| `quantization_out_i` | input | 标量 → 1 bit | unsigned | 验证接口连线：quantizer 串行读出状态标志；与 Q_out 的首尾有效关系见本页边界时序，不能直接视为已对齐的数据 valid。 |
| `Q_out_i` | input | ``[OUT_W-1:0]`` → 14 bit | unsigned | 验证接口连线：14 bit 串行结果字；保持原累加位模式，当前模块没有缩放、舍入或饱和。 |

## 时序图与逐拍说明

### DUT interface：clocking block 采样

图示 mck 一个输出更新及下一个沿前输入采样。

![DUT interface：clocking block 采样](../waves/vip_dut_if.svg)

[可编辑 WaveDrom 源文件](../waves/vip_dut_if.json)

在同一上升沿，monitor/driver 读取的是 #1step 的旧输入样本；output #0 更新 bConfigValid 后通过 assign 驱动 config_valid_o。DUT 的 1G 域接收见 Controller 配置 CDC 图。

## 边界条件与代码差异

- 内部 bEnable/bConfigValid/bConfigValue/bSramInputEn 和两路 16bit 初始化数据初值均为 0。
- PNUM=8、BNUM=128、OUT_W=14 为接口参数；只有 OUT_W 直接决定 Q_out_i 端口位宽，不能用 BNUM 推断硬件 PE 总数。

[返回模块索引](../README.md)
