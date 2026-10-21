# VC709 DSP48E1 乘法模型与 2×2 BG packing

本目录提供配置受限、逐周期的 DSP48E1 乘法模型，以及可切换到真实原语的同接口实现。目标是先验证算术、packing、解包、使能、复位与流水线对齐，再在 Vivado 中验证映射和时序。本核心与旧 RTL 并列；尚未接管旧 DAA/Controller 的整条数据通路。

## 1. 模块分层

| 文件 | 职责 |
| --- | --- |
| `rtl/dsp/dsp48e1_mul_model.sv` | signed 25×18 乘法、43bit 中间结果、48bit 符号扩展输出、固定寄存器与 CE/reset 行为 |
| `rtl/dsp/dsp48e1_mul.sv` | 统一接口与 valid 流水线；`USE_DSP48E1=0` 选模型，1 例化 DSP48E1 |
| `rtl/dsp/bg_dsp_pack_2x2.sv` | 两个 token BG × 两个输出通道权重，打包/解包、负数借位修正和 activation 符号恢复 |
| `rtl/dsp/bg_dsp_mac_2x2.sv` | 四个独立累加器、显式 BG 位权、清零与末项完成事件 |

一组 2×2 输入必须来自相同 K 索引和相同 activation BG significance；两个权重分别对应两个输出通道，并在两个 token 间共享。这是外积，不是任意四对互不相关的乘法。

底层接口如下；各项位宽均为bit，所有模块的 `clk/rst/ce` 均为输入1bit，约定见第2节。

| 模块 | 其他输入 | 输出 | 参数 |
| --- | --- | --- | --- |
| `dsp48e1_mul_model` | `a`: signed25；`b`: signed18 | `p`: signed48 | 无 |
| `dsp48e1_mul` | 同上；`in_valid`: 1 | 同上；`out_valid`: 1 | `USE_DSP48E1=0` |
| `bg_dsp_pack_2x2` | `in_valid`: 1；`bg0/bg1`: 各unsigned2；`sign0/sign1/last_bg/weight_int4`: 各1；`weight0/weight1`: 各signed8 | `out_valid`: 1；`product00/product01/product10/product11`: 各signed11 | `USE_DSP48E1=0` |
| `bg_dsp_mac_2x2` | 完整端口表见第5节 | 完整端口表见第5节 | `USE_DSP48E1=0`；`ACC_WIDTH=32` |

`tb_dsp_packing` 为无外部端口的仿真顶层，参数 `USE_DSP48E1=0`；内部产生时钟与全部激励，并通过 `$fatal`/`$finish` 报告失败或完成。

## 2. 建模边界与真实原语配置

VC709 使用 XC7VX690T，DSP48E1 的物理 A 端口为30bit，乘法只使用 A[24:0]；B为18bit。乘法是二补码有符号25×18，结果43bit，再符号扩展到48bit P。

固定参数：`AREG=BREG=MREG=PREG=1`，`ACASCREG=BCASCREG=1`，输入DIRECT，`USE_MULT=MULTIPLY`、`USE_DPORT=FALSE`、`USE_SIMD=ONE48`；控制寄存器关闭，`INMODE=00000`、`OPMODE=0000101`、`ALUMODE=0000`，所有加法/级联输入为0。

模型只承诺上述纯乘法配置；不实现完整 DSP48E1 的预加器、MAC反馈、SIMD加法、动态OPMODE、pattern detect、级联及其他寄存器配置。不要将该模型重命名为通用 `DSP48E1` 来替代整个 UNISIM 库。

`rst` 是同步高有效复位，优先于 `ce`。`ce` 同时控制 A/B、M、P 和 valid/元数据寄存器；为0时全流水线保持。仿真须至少施加一次有效复位上升沿。`in_valid=0` 形成气泡，数据寄存器仍可随CE更新。

| 启用的上升沿 | A/B 寄存器 | M 寄存器 | P 寄存器 | MAC 累加 |
| --- | --- | --- | --- | --- |
| E1 | 接收样本0 | 更早数据 | 更早数据 | 更早有效项 |
| E2 | 接收样本1 | 样本0乘积 | 更早数据 | 更早有效项 |
| E3 | 接收样本2 | 样本1乘积 | 样本0乘积，out_valid有效 | 更早有效项 |
| E4 | 后续样本 | 后续乘积 | 样本1乘积 | 样本0累加完成 |

DSP包装器有三个寄存阶段：在E1接收，E3沿后输出。加入累加器后E4沿后提交。CE暂停增加墙钟周期数，不改变有效推进次数。`out_valid` 在CE=0时保持；接收端只在CE=1的边沿消费，不能因valid保持而重复累加。

## 3. BG 输入与 INT4/INT8

`bg0/bg1` 使用旧 ED_mux 的输出语义：负 activation 的原始2bit BG已经取反，尚未执行最低组加一。`sign0/sign1` 是原activation符号，`last_bg`表示最低significance BG。修正后大小：

```text
d0 = bg0 + (sign0 AND last_bg)
d1 = bg1 + (sign1 AND last_bg)
```

大小范围0…4。原数符号在乘法解包后恢复，因此不能只按普通BG的0…3测试。

权重端口固定8bit：`weight_int4=0` 使用完整signed INT8；为1时只将低4bit按signed INT4解释，高4bit忽略。同一packing布局支持两种模式，首版INT4也每DSP输出四个局部乘积，没有额外提高INT4 packing倍数。

## 4. 为什么一颗25×18乘法器能算四项

令 `w0,w1` 为符号扩展后的INT8权重，使用10bit间隔，并只偏置低槽权重：

```text
u0 = w0 + 128                  // 0…255
A  = d0 + d1 * 2^20            // fits positive signed25
B  = u0 + w1 * 2^10            // fits signed18
P  = A * B
   = d0*u0 + d0*w1*2^10 + d1*u0*2^20 + d1*w1*2^30
```

关键范围：`d*u0` 为0…1020，10bit unsigned足够；`d*w1` 为-512…508，10bit signed足够；A最多4+4×2^20，B为-131072…130303，均在原语输入范围内。P采用完整48bit有符号值，不能先随意截成40bit。

直接切四段会遇到负槽借位。代码的解包步骤是：

```text
biased00 = P[9:0]                  // unsigned
raw01    = signed(P[19:10])
upper    = (P arithmetic_shift_right 20) + (raw01 < 0 ? 1 : 0)
biased10 = upper[9:0]               // unsigned
raw11    = signed(upper[19:10])
raw00    = biased00 - d0*128
raw10    = biased10 - d1*128
```

先修复整个upper，再提取高两槽；这样负槽借位穿过一个全零槽的情况也能恢复。最后按token符号对对应一行取负，得到：

```text
product00 = signed_coefficient0 * w0
product01 = signed_coefficient0 * w1
product10 = signed_coefficient1 * w0
product11 = signed_coefficient1 * w1
```

四个输出均为signed11bit：修正后的负系数-4乘权重-128会产生+512，超出signed10bit最大值511。这里的11bit是在解包和符号恢复后使用，不能拿4×11直接倒推输入packing布局。

P只执行本拍乘法，不在DSP内部跨拍累加packed结果；四路累加分别进行，避免槽间进位相互污染。

## 5. 累加接口

以下为 `bg_dsp_mac_2x2` 的完整端口约定；输入在上升沿采样，正常接收条件为 `!rst && !clear && ce && in_valid`。

| 端口 | 方向 / 位宽 | 含义 |
| --- | --- | --- |
| `clk` | 输入 / 1 | 上升沿时钟 |
| `rst`、`clear` | 各输入 / 1 | 同步复位或中止清零，优先于CE |
| `ce` | 输入 / 1 | 数据、valid与元数据流水线共同推进 |
| `in_valid` | 输入 / 1 | 当前输入是一项有效计算 |
| `bg0`、`bg1` | 各输入 / 2 unsigned | 两个token取反后、最低组加一前的BG |
| `sign0`、`sign1` | 各输入 / 1 | 两个原activation的符号 |
| `last_bg` | 输入 / 1 | 当前为最低位BG，控制负数加一 |
| `weight_int4` | 输入 / 1 | 1为signed INT4，0为signed INT8 |
| `weight0`、`weight1` | 各输入 / 8 signed | 两个输出通道的完整权重 |
| `in_shift` | 输入 / 5 unsigned | 当前BG的数学左移位数，通常为2×组索引 |
| `in_last` | 输入 / 1 | 当前为该累加任务最后一项 |
| `acc00`、`acc01`、`acc10`、`acc11` | 各输出 / ACC_WIDTH signed | 行为token、列为输出通道的四个累加值 |
| `commit_valid` | 输出 / 1 | 本沿后累加值已更新，事件脉冲 |
| `done` | 输出 / 1 | 本沿已累加末项，四路最终结果可读取 |

`bg_dsp_mac_2x2` 的 `in_shift` 为数学左移位数，典型取 `2*BG_index`。乘积先扩展到ACC_WIDTH，再移位累加。`ACC_WIDTH=32` 是默认值；溢出定义为二补码截位回绕，不进行饱和。

`in_last` 表示该累加任务的最后一项，与最低BG标志 `last_bg` 分开。最后一项真正累加后产生一拍 `done`；每次累加产生一拍 `commit_valid`。两者是事件脉冲，CE=0时不重复触发。

`clear` 在上升沿清空累加值并冲掉在途乘法/元数据，即中止待完成工作；即使CE=0也生效。正常任务边界应等待done并保存结果后再clear。首版没有输出背压或结果快照队列，系统接入时由外围完成这些职责。

## 6. 本地验证

安装Icarus Verilog与Python3后，从仓库根目录运行：

```sh
bash tests/dsp/run.sh
```

验证包含：

- 纯数学穷举1,638,400组：d0/d1全0…4、w0/w1全INT8域。
- RTL纯25×18乘法的正负极值、零、-1及随机输入。
- RTL全部32,768组INT4 BG/符号/最低组/权重组合。
- RTL五组BG边界模式下，每组穷举65,536对INT8权重。
- 随机气泡、CE暂停、带在途数据的reset/clear、逐拍切换INT4/INT8。
- 累加回绕、左移前符号扩展、末项done时序。
- 32组2×16乘16×2的完整整数矩阵乘法：BG重构、共享零跳过、随机暂停，最终值直接对拍dense GEMM。

可选官方模型验证：准备原版 `DSP48E1.v` 与 `glbl.v` 于同一目录，设置：

```sh
UNISIM_DIR=/absolute/path/to/unisim_subset bash tests/dsp/run.sh
```

该命令追加运行真实原语后端；同一testbench使用独立标量乘法oracle检查数值及逐周期行为。外部官方源码的固定提交、URL和SHA-256记录在 `tests/dsp/vendor_sources.json`，没有将第三方模型拷入RTL。

实际执行结果（2026-10-21，Icarus Verilog 12.0）：

```text
PASS packing mathematics: 1638400 combinations (D0,D1=0..4; W0,W1=all INT8)
PASS backend=0 cycles=375398 packed_checks=372288 commits=369248 dense_jobs=32
PASS backend=1 cycles=375398 packed_checks=372288 commits=369248 dense_jobs=32
```

后端0为自写模型，后端1为固定提交 `1c8e05fd1e9a79ceb8b996a0996674122eed086f` 的官方DSP48E1功能模型。两个后端分别通过同一独立oracle的逐拍检查；这不构成所有输入序列上的形式等价证明。Icarus编译官方模型时提示选择min/typ/max表达式的typ值；本次只报告功能与周期对齐结果。

## 7. Vivado阶段

无需连接VC709板卡即可执行原语功能仿真、综合和实现：

```sh
vivado -mode batch -source scripts/vivado/sim_dsp_packing.tcl
vivado -mode batch -source scripts/vivado/implement_dsp_packing.tcl -tclargs 5.0
```

前者以本机Vivado自带的UNISIM分别运行模型和原语后端。后者对单个2×2 MAC做XC7VX690T的OOC综合与布局布线，检查恰有一个DSP48E1，并输出资源、时序、DRC及checkpoint。默认5ns与0.5ns边界延迟只是独立核心测试约束；应替换为最终系统约束。脚本不生成板级bitstream。

当前阶段的功能仿真不提供Fmax、布线延迟、功耗或完整系统时序保证。Vivado脚本需要在安装Vivado的环境实际执行后才能报告对应结果。

## 8. 接入现有 DAA 的边界

每个新组替换相同K上的2个token×2个输出通道的四个局部乘加位置，不能逐个把scalar Digit_ACC实例替换成该2×2模块。旧2048个局部乘加位置在相同并行组织下对应512个组，这是结构计数，实际DSP用量以综合报告为准。

接入需要重排token/权重连线，传递完整INT4/INT8权重，按新流水线对齐valid/shift/last，并在全部在途乘积退休后输出结果。旧 `compute_en` 与 `quantizer_hand_shake` 的时序不能直接照搬。当前旧 `Digit_ACC`、`DAA` 和顶层没有被改写，因此旧系统仍可作为对照。

## 9. 官方依据

- [AMD VC709](https://www.amd.com/en/products/adaptive-socs-and-fpgas/evaluation-boards/dk-v7-vc709-g.html)
- [UG479：7 Series DSP48E1](https://docs.amd.com/v/u/en-US/ug479_7Series_DSP48E1)
- [UG953：DSP48E1 primitive](https://docs.amd.com/r/en-US/ug953-vivado-7series-libraries/DSP48E1)
- [Xilinx公开UNISIM模型](https://github.com/Xilinx/XilinxUnisimLibrary/blob/master/verilog/src/unisims/DSP48E1.v)
