# weight_init_buffer：端口与时序

源码：[`rtl/weight_init_buffer.v`](../../../rtl/weight_init_buffer.v#L22-L144)；类别：`module`；分析基线：`eff876e`。

组装 256bit 权重数据，并按 bank0→bank1→bank2→bank3 轮换就绪脉冲。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

clk=clk_200M；低有效异步复位。SRAM_init 在顶层接 Weight_SRAM_init。每组两片 128bit SRAM 合用一份 256bit 组包。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | clk_200M，上升沿采样 16bit 初始化数据。 |
| `rst_n` | input | 标量 → 1 bit | unsigned | 低有效复位；寄存器通常异步清零，具体例外见本页。 |
| `weight_SRAM_init_data` | input | ``[16-1:0]`` → 16 bit | unsigned | 权重初始化数据，16 次传输依次填充 [16*i+:16]，i=0..15。 |
| `SRAM_init` | input | 标量 → 1 bit | unsigned | 权重初始化阶段使能；顶层连接 Controller.Weight_SRAM_init。 |
| `sram_input_en` | input | 标量 → 1 bit | unsigned | 16 bit 组包写使能；每个有效上升沿写当前 16 bit 槽位。末槽必须同时有效，详见组包边界。 |
| `sram_init_finish` | input | 标量 → 1 bit | unsigned | 初始化完成；Controller 在 mode=1 时取输入完成，其余 mode 取输入完成 AND 权重完成。 |
| `weight_SRAM_wr_data` | output | ``[256-1:0]`` → 256 bit | unsigned | 256bit 组包；sram_input_en=0 的上升沿整条总线清零，跨域接收必须在此之前完成。 |
| `weight_bank0_valid` | output | 标量 → 1 bit | unsigned | 第 0 组两片权重 SRAM 的 256bit 组包就绪脉冲，来自 200M 域。 |
| `weight_bank1_valid` | output | 标量 → 1 bit | unsigned | 第 1 组两片权重 SRAM 的 256bit 组包就绪脉冲，来自 200M 域。 |
| `weight_bank2_valid` | output | 标量 → 1 bit | unsigned | 第 2 组两片权重 SRAM 的 256bit 组包就绪脉冲，来自 200M 域。 |
| `weight_bank3_valid` | output | 标量 → 1 bit | unsigned | 第 3 组两片权重 SRAM 的 256bit 组包就绪脉冲，来自 200M 域。 |

## 时序图与逐拍说明

### Weight pack：bank0 末槽及保持边界

沿前 counter=13、bank_sel=0；E2 完成第 16 个字，E3 撤销输入使能。

![Weight pack：bank0 末槽及保持边界](../waves/weight_init_buffer.svg)

[可编辑 WaveDrom 源文件](../waves/weight_init_buffer.json)

E2：word15 写入、bank0_valid=1，bank_sel 同时变为 1。E3：所有 valid 清零，且整个 weight_SRAM_wr_data 清零。1G 域必须在此清零之前完成采样；本模块没有总线保持到 ack 的反馈。

## 边界条件与代码差异

- counter=15 时的回卷和 valid 产生未检查 sram_input_en，具有与输入组包相同的末槽停顿限制。
- bank_sel 仅在复位时清零，在每次 counter=15 时递增；新一次 SRAM_init 不自动复位 bank_sel。
- 四次完整组包分别写四个 bank 组，同一地址共组成 1024bit 权重行；地址递增由 Weight_SRAM_controller 的 bank3 事件触发。

[返回模块索引](../README.md)
