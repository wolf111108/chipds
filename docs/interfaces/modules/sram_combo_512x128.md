# sram_combo_512x128：端口与时序

源码：[`rtl/sram_combo_512x128.v`](../../../rtl/sram_combo_512x128.v#L1-L66)；类别：`module`；分析基线：`eff876e`。

512×128bit 单端口 SRAM 封装；正常模式固定 BIST=0、RTSEL=WTSEL=0。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

clk=clk_1G；宏在有效上升沿采样地址和控制，Q 在宏的 CLK→Q 延迟后稳定。rst_n 在该封装中未使用。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | 本模块时钟，上升沿采样；顶层实际时钟域见本页接口约定。 |
| `rst_n` | input | 标量 → 1 bit | unsigned | 端口已声明但模块内部未使用；不会清除 SRAM 内容或 Q。 |
| `wr_en` | input | 标量 → 1 bit | unsigned | 高有效写使能；与 rd_en 同时为 1 时选择写地址并执行写操作。 |
| `wr_addr` | input | ``[8:0]`` → 9 bit | unsigned | 写字地址，wr_en=1 时送 SRAM A。 |
| `wr_data` | input | ``[128-1:0]`` → 128 bit | unsigned | 同步写入的数据；在写时钟沿前满足宏的建立保持要求。 |
| `rd_en` | input | 标量 → 1 bit | unsigned | 高有效读请求；仅 wr_en=0 时选择读地址。 |
| `rd_addr` | input | ``[8:0]`` → 9 bit | unsigned | 读字地址，在 rd_en=1 且 wr_en=0 时送 SRAM A。 |
| `Q` | output | ``[128-1:0]`` → 128 bit | unsigned | SRAM 读数据，读沿后经过宏 CLK→Q 延迟有效；写入/禁用行为和封装门控见本页。 |

## 时序图与逐拍说明

### SRAM wrapper：写后读与禁用

正常模式；E0 写地址 A 的 D，E1 读 A；E2 禁用，E3 再读 A。不画工艺模型的模拟延迟。

![SRAM wrapper：写后读与禁用](../waves/sram_combo_512x128.svg)

[可编辑 WaveDrom 源文件](../waves/sram_combo_512x128.json)

wr_en 优先选择写地址，CEB=~(wr_en|rd_en)，WEB=~wr_en。E1 读沿后 Q 得到 D。512 深度封装直接传出宏 Q；E2 禁用后保留原读值。

## 边界条件与代码差异

- wr_en=rd_en=1 时执行写；没有并行读端口。
- Q 直接接 SRAM 宏输出，禁用时保持先前值；上电未写/未读的位置为未知值。
- 这里给出功能采样时序。tSU/tH/tCD 和最小脉宽由带指定工艺角的模型及目标库决定，未从名称推定工作频率。

[返回模块索引](../README.md)
