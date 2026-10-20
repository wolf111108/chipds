# input_init_buffer：端口与时序

源码：[`rtl/input_init_buffer.v`](../../../rtl/input_init_buffer.v#L22-L105)；类别：`module`；分析基线：`eff876e`。

把 16 次 16bit 输入传输组装为一行 256bit 输入 SRAM 写数据。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

clk=clk_200M；rst_n 低有效异步清计数器、valid 和数据。通常保持 SRAM_init=1、sram_init_finish=0，连续给出 16 拍 sram_input_en。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | clk_200M，上升沿采样 16bit 初始化数据。 |
| `rst_n` | input | 标量 → 1 bit | unsigned | 低有效复位；寄存器通常异步清零，具体例外见本页。 |
| `input_SRAM_init_data` | input | ``[16-1:0]`` → 16 bit | unsigned | 输入初始化数据，16 次传输依次填充 [16*i+:16]，i=0..15。 |
| `sram_input_en` | input | 标量 → 1 bit | unsigned | 16 bit 组包写使能；每个有效上升沿写当前 16 bit 槽位。末槽必须同时有效，详见组包边界。 |
| `SRAM_init` | input | 标量 → 1 bit | unsigned | 输入初始化阶段使能；weight_init_buffer 的同名端口在顶层连接 Weight_SRAM_init。 |
| `sram_init_finish` | input | 标量 → 1 bit | unsigned | 初始化完成；Controller 在 mode=1 时取输入完成，其余 mode 取输入完成 AND 权重完成。 |
| `sram_input_valid` | output | 标量 → 1 bit | unsigned | 输入组包计数沿前为 15 时寄存置 1；未额外检查该拍 sram_input_en。 |
| `input_SRAM_wr_data` | output | ``[256-1:0]`` → 256 bit | unsigned | 256bit 输入组包；供写控制器在同步 valid 上升沿采样。 |

## 时序图与逐拍说明

### Input pack：最后四个槽位

此前槽位 0..11 已写入；图开始时沿前计数器为 12。

![Input pack：最后四个槽位](../waves/input_init_buffer_1.svg)

[可编辑 WaveDrom 源文件](../waves/input_init_buffer_1.json)

E3 沿前计数器为 15：写入最高 16bit 槽、计数回 0、valid 置 1。E4 无新输入时组包数据保持，valid 清零。

### Input last-slot stall：末槽停顿边界

槽位 0..14 已写入；E0 沿前 counter=15，但 sram_input_en=0。

![Input last-slot stall：末槽停顿边界](../waves/input_init_buffer_2.svg)

[可编辑 WaveDrom 源文件](../waves/input_init_buffer_2.json)

E0 仍然把 counter 清 0、valid 置 1，slot15 保持旧值；E1 再输入 D15 将写到 slot0。因此接口要求第 16 个采样沿仍有效；这项限制来自当前 RTL。

## 边界条件与代码差异

数据写入仅由 sram_input_en 门控，未再检查 SRAM_init。初始化结束/禁用时应撤销 sram_input_en。除末槽特殊回卷外，中间槽位可在 sram_input_en=0 时暂停。

[返回模块索引](../README.md)
