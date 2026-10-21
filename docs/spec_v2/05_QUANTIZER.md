# PoT scale 量化器规范 v1.0

**状态：待实现规范。** 本文定义 `pot_quantizer` 的精确数值行为和逐拍接口，供 Verilog 实现与独立参考模型使用。已完成本文所述整数算法检查；尚未编写或验证新的量化器 RTL。

阅读入口：[规范索引](README.md) · [公共协议](02_PROTOCOLS.md) · [模块划分](03_MODULES.md) · [状态与时序](04_STATES_TIMING.md) · [验证与代码复用](06_VERIFICATION_REUSE.md)。本文中的“必须”是 v1.0 的实现与验收要求。

## 1. 功能与模块边界

`pot_quantizer` 接收一个完整输出元素的累加值和对应通道参数，执行一次 bias 加法、一次二次幂缩放、round-to-nearest ties-to-even（RNE）舍入以及输出饱和。输入和输出都是可背压的逐元素流。

结果存储、结果序列化、通道参数表读取和任务调度属于外围模块。量化器不访问 SRAM，不生成 token/channel 地址，不生成任务完成状态，也不修改元数据。外围必须先把正确通道的参数与累加值配对，再提交输入。

v1.0 使用 zero point=0，不包含一般定点乘数、非零零点补偿、ReLU、随机舍入或浮点运算。输出格式由 job 级 `out_bits∈{4,8}` 决定，外围转换为每个输入 beat 的 `in_out_int4`。同一任务内不得切换输出格式。

## 2. 精确数学定义

对 token `t`、输出通道 `c`：

\[
x_{t,c}=\operatorname{signed33}(acc_{t,c})+\operatorname{signed33}(bias_q[c])
\]

\[
z_{t,c}=\operatorname{RNE}\left(x_{t,c}\,2^{scale\_exp[c]}\right)
\]

\[
q_{t,c}=\min\left(2^{Q-1}-1,\max\left(-2^{Q-1},z_{t,c}\right)\right),\quad Q\in\{4,8\}
\]

**必须先舍入，后饱和。** `out_saturated=1` 当且仅当舍入后的 `z` 小于输出下界或大于输出上界。舍入得到边界值不视为饱和。

| `in_out_int4` | Q | 精确输出范围 | `out_q` 物理格式 |
| ---: | ---: | --- | --- |
| 0 | 8 | −128…127 | signed8 |
| 1 | 4 | −8…7 | signed4 结果符号扩展为 signed8 |

例如 INT4 的 −8 输出为 `8'hF8`，+7 输出为 `8'h07`。这里的 zero-point=0 配合完整二补码端点；不得擅自改成 narrow-range 的 −127…127 或 −7…7。

## 3. scale、bias 的量纲与生命周期

离线量化约定：

\[
A_{real}\approx S_a A_q,\qquad W_{real,c}\approx S_{w,c}W_{q,c},\qquad Y_{real}\approx S_yY_q.
\]

软件应提供：

\[
bias_q[c]=\operatorname{RNE}\left(\frac{bias_{real}[c]}{S_a S_{w,c}}\right),\qquad
2^{scale\_exp[c]}\approx\frac{S_aS_{w,c}}{S_y}.
\]

硬件严格执行提供的整数 `bias_q` 和 `scale_exp`。当实际比例不是二次幂时，PoT 近似造成的精度变化由软件模型评估；硬件正确性比较必须使用相同的离线参数，不能在 golden 中重新使用原浮点比例。

v1.0 要求同一 GEMM job 的 activation scale `S_a` 为共同值，weight scale 可逐输出通道。逐 token 动态 activation scale 会使有效 exponent 依赖 token 和 channel，不属于仅 per-channel 参数的 v1.0 合同。

必须遵守以下边界：

- `acc` 已包含该输出元素全部 K、全部 activation BG 的贡献。bias 只在这里加一次，不能在每个 K tile 或每个 BG 结束后重复加。
- 禁用 bias 时，外围提交准确整数 0。离线 bias 若不能用 signed32 表示，必须在任务接受前拒绝该配置，不能截位加载。
- job 接受时锁定参数表及其所属上下文。参数表须保持不可修改，直到该 job 的 **status 被消费者接受**，再释放供后续写入。
- 每个输入被接受后，模块保存自己的 exponent、格式和元数据；后续计算不得依赖实时配置总线。
- 最后一个量化输出被接收后，外围才有资格生成成功 status；量化器本身不输出或消费 status。

## 4. 位宽、范围与非法配置

| 值 | 类型/位宽 | 合法范围或要求 |
| --- | --- | --- |
| `in_acc` | signed32 | −2³¹…2³¹−1 |
| `in_bias` | signed32 | −2³¹…2³¹−1 |
| `in_scale_exp` | signed7 | **−31…31** |
| `x=acc+bias` | signed33 | −2³²…2³²−2 |
| `z` | signed64 | 精确移位/舍入值，未饱和 |
| `out_q` | signed8 | 见输出格式表 |

signed7 中 −64…−32 和 32…63 是非法 exponent。配置校验模块必须在cmd fire后的CHECK阶段拒绝执行并返回错误status；不得自动夹到 −31 或 31。`pot_quantizer` 可用仿真 assertion 检查有效输入上的 exponent 合法性，无需添加第二套错误端口。

必须先把 `x` 符号扩展到 signed64 再左移。允许范围内：

\[
(-2^{32})\,2^{31}=-2^{63},\qquad (2^{32}-2)\,2^{31}=2^{63}-2^{32}.
\]

所以 signed64 可以准确容纳所有允许的中间结果。先在 32/33bit 上移位再扩展、或在饱和判断前截位，都违反此合同。SV/Verilog 的比较和加法操作数必须显式采用有符号类型，避免 unsigned 表达式传播。

## 5. RNE 的可实现规则

当 `e>=0`：

```text
z = sign_extend_64(x) <<< e
```

该分支没有小数，无需舍入。

当 `e<0`，令 `n=-e`，合法 `n=1…31`：

```text
q_floor = sign_extend_64(x) >>> n
guard   = x[n-1]
sticky  = OR(x[n-2:0])       // n=1 时为 0，不创建负索引切片
increment = guard AND (sticky OR q_floor[0])
z = q_floor + signed64(increment ? 1 : 0)
```

算术右移得到向负无穷取整的商，补码低 `n` 位对应非负余数。因此同一条 guard/sticky 规则适用于正数和负数，无需对最小负数取绝对值。

例如，−3/2=−1.5，floor 商 −2 为偶数，保持 −2；−5/2=−2.5，floor 商 −3 为奇数，加一得到 −2。简单“先加半个单位再右移”无法完整实现 ties-to-even。

第一版可采用固定 64bit 工作位宽的移位器和比较器。后续若使用提前饱和判断缩减位宽，必须与本规范整数函数对拍；优化不改变数学语义。

## 6. flat Verilog 端口定义

模块名固定为 `pot_quantizer`；不要求 SystemVerilog interface 或 struct。

| 端口 | 方向 | 类型/位宽 | 采样和含义 |
| --- | --- | --- | --- |
| `clk` | input | 1 | 上升沿时钟 |
| `rst` | input | 1 | 同步高有效复位，优先于所有握手 |
| `in_valid` | input | 1 | 输入元素及全部旁带有效 |
| `in_ready` | output | 1 | 本沿允许接收一个元素 |
| `in_acc` | input | signed `[31:0]` | 完整累加结果 |
| `in_bias` | input | signed `[31:0]` | 对应输出通道的整数 bias |
| `in_scale_exp` | input | signed `[6:0]` | 对应输出通道的 PoT exponent |
| `in_out_int4` | input | 1 | 1为INT4，0为INT8；来自锁定的job配置 |
| `in_meta` | input | `[81:0]` | 本元素的完整身份和边界标记 |
| `out_valid` | output | 1 | 输出元素及元数据有效 |
| `out_ready` | input | 1 | 下游在本沿接收输出 |
| `out_q` | output | signed `[7:0]` | 饱和后的量化结果 |
| `out_saturated` | output | 1 | 本元素舍入后发生饱和 |
| `out_meta` | output | `[81:0]` | 与该元素输入完全相同的元数据 |

`in_meta` / `out_meta` 位布局固定如下：

| 位段 | 字段 | 含义 |
| --- | --- | --- |
| `[15:0]` | `job_id` | 任务标识 |
| `[47:16]` | `m_index` | 输出 token/行索引 |
| `[79:48]` | `n_index` | 输出通道/列索引 |
| `[80]` | `first` | 当前job第一个输出元素 |
| `[81]` | `last` | 当前job最后一个输出元素 |

量化器对全部82bit进行透明、保序转发，不根据实时配置重建 `first/last`。单元素任务可以同时置 `first=1,last=1`。合法索引范围和输出顺序由公共协议及外围 serializer 保证。

## 7. 三段弹性流水线

| 阶段 | 保存的数据 | 运算 |
| --- | --- | --- |
| S0 | signed33 `x`、signed7 exponent、格式、82bit meta | 精确加bias |
| S1 | signed64 `z`、格式、82bit meta | PoT shift与RNE |
| S2 | signed8 `q`、sat、82bit meta | 饱和与INT4符号扩展 |

每段有一个 valid 位和一个数据槽。使用以下递推实现就绪条件：

```text
r2 = !v2 || out_ready
r1 = !v1 || r2
r0 = !v0 || r1
in_ready  = !rst && r0
out_valid = !rst && v2
```

在每个非复位上升沿：S2 若 `r2=1`，令 `v2<=v1`，当 `v1=1` 时处理旧S1数据；S1 若 `r1=1`，令 `v1<=v0`，当 `v0=1` 时处理旧S0数据；S0 若 `r0=1`，令 `v0<=in_valid`，当 `in_valid=1` 时处理当前输入。所有寄存器使用非阻塞赋值。

自身 ready=0 时，必须保持该段 data、meta、valid 的全部内容。没有新输入时仍须让已有数据向下游推进。量化器没有 `ce` 端口；背压由各段 ready/valid 自主管理。

无背压时，E1 接收输入并写入S0，E2写入S1，E3沿后写入S2并令 `out_valid=1`，最早E4可被外部接收。稳定吞吐为每拍一个元素；背压会增加墙钟延迟。

下面给出三槽占满时的准确示例。阶段内容是相应上升沿后的值，fire 根据上升沿前的 valid/ready 判断：

| 上升沿 | 提供的输入 | `out_ready` | input fire | output fire | S0 | S1 | S2 |
| --- | --- | ---: | --- | --- | --- | --- | --- |
| E1 | A | 1 | A | 无 | A | 空 | 空 |
| E2 | B | 1 | B | 无 | B | A | 空 |
| E3 | C | 0 | C | 无 | C | B | A |
| E4 | D | 0 | 无 | 无 | C | B | A |
| E5 | D，保持不变 | 1 | D | A | D | C | B |
| E6 | 无 | 1 | 无 | B | 空 | D | C |
| E7 | 无 | 1 | 无 | C | 空 | 空 | D |
| E8 | 无 | 1 | 无 | D | 空 | 空 | 空 |

E4受到背压时，A的输出、D的输入以及两边全部旁带都必须保持；E5可以同时消费A和接收D。

## 8. 复位、任务结束与断言

`rst=1` 的上升沿清除全部valid，丢弃在途元素；数据寄存器可清零，也可保持，因为无valid时不解释payload。上面的端口门控使复位期间无输入/输出fire。**复位中止当前job，不自动产生成功完成或错误status。** 系统控制模块按公共协议重新初始化上下文。v1.0没有独立abort接口。

`out_valid && out_meta[81]` 仅表示最后一个结果已经可用。只有 `out_valid && out_ready && out_meta[81]` 才表示最后结果已被接受；外围还需按任务状态协议生成并交付status。参数表直到status被消费才释放。

验收必须包含以下性质：

1. `in_valid && !in_ready` 时，上游保持valid与全部输入payload。
2. `out_valid && !out_ready` 时，本模块保持valid、q、sat和meta。
3. 排除复位，输入fire与输出fire一一对应且顺序一致，无丢失、重复或跨任务参数错配。
4. 每个输出meta与其对应输入的82bit完全相等。
5. 有效输入的 exponent 合法；同一job输出模式固定。
6. 输出INT4时高4bit必须等于低4bit符号位的复制。
7. 下游长期背压、连续输入、单拍气泡、交替气泡、最后元素背压和各级占用时复位均须覆盖。

## 9. 独立整数 golden

```python
def pot_quantize(acc: int, bias: int, e: int, qbits: int = 8):
    assert -(1 << 31) <= acc < (1 << 31)
    assert -(1 << 31) <= bias < (1 << 31)
    assert -31 <= e <= 31 and qbits in (4, 8)
    x = acc + bias
    if e >= 0:
        z = x << e
    else:
        denominator = 1 << (-e)
        q, remainder = divmod(x, denominator)
        increment = (2 * remainder > denominator or
                     (2 * remainder == denominator and (q & 1)))
        z = q + int(increment)
    lo, hi = -(1 << (qbits - 1)), (1 << (qbits - 1)) - 1
    return z, max(lo, min(hi, z)), int(z < lo or z > hi)
```

此golden用floor除法和余数表达舍入，与RTL的guard/sticky实现相独立。C参考模型采用int64时，须在加bias前扩宽，并明确处理C除法向0截断与Python floor除法的差异。C对负有符号数左移存在未定义行为，不应直接照抄RTL `<<<`；可在已证明的范围内使用int64乘法。

边界数据见 [quantizer_vectors.json](quantizer_vectors.json)。`expected_z` 使用十进制字符串保存，避免JSON消费者的浮点数类型丢失64bit整数精度；其余数值都是安全范围内的JSON整数。

## 10. 边界向量与当前检查记录

| acc | bias | e | Q | 舍入后z | q | sat |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 0 | −1 | 8 | 0 | 0 | 0 |
| 3 | 0 | −1 | 8 | 2 | 2 | 0 |
| 5 | 0 | −1 | 8 | 2 | 2 | 0 |
| −1 | 0 | −1 | 8 | 0 | 0 | 0 |
| −3 | 0 | −1 | 8 | −2 | −2 | 0 |
| −5 | 0 | −1 | 8 | −2 | −2 | 0 |
| 255 | 0 | −1 | 8 | 128 | 127 | 1 |
| −255 | 0 | −1 | 8 | −128 | −128 | 0 |
| −257 | 0 | −1 | 8 | −128 | −128 | 0 |
| −259 | 0 | −1 | 8 | −130 | −128 | 1 |
| 5 | −2 | −1 | 8 | 2 | 2 | 0 |
| 15 | 0 | −1 | 4 | 8 | 7 | 1 |
| −17 | 0 | −1 | 4 | −8 | −8 | 0 |
| −19 | 0 | −1 | 4 | −10 | −8 | 1 |
| −2147483648 | −2147483648 | 31 | 8 | −9223372036854775808 | −128 | 1 |
| 2147483647 | 2147483647 | −31 | 8 | 2 | 2 | 0 |
| −2147483648 | −2147483648 | −31 | 8 | −2 | −2 | 0 |

已执行检查：用Python `Fraction` 精确有理数加ties-to-even `round`作为另一oracle，对 `x=-1024…1023`、`e=-10…10`、输出4/8bit共 **86,016** 种组合检查golden和guard/sticky数学式一致；上表极值单独通过。**这些是数值算法检查，不是新量化器RTL的功能或时序验证。** 后续还须补足 e全域、任意acc/bias组合和第8节握手性质的RTL回归。

## 11. 累加位宽与合法BG瞬态范围

新架构规划 `ACT_BITS∈{4,6,8,10,12}`、`W_BITS∈{4,8}`、`K_MAX=768`、`ACC_WIDTH=32`。不含bias的精确最坏边界如下：

| ACT_BITS | W_BITS | 最小acc | 最大acc | 足够容纳的最小signed位宽 |
| ---: | ---: | ---: | ---: | ---: |
| 4 | 4 | −43008 | 49152 | 17 |
| 4 | 8 | −780288 | 786432 | 21 |
| 6 | 4 | −190464 | 196608 | 19 |
| 6 | 8 | −3121152 | 3145728 | 23 |
| 8 | 4 | −780288 | 786432 | 21 |
| 8 | 8 | −12484608 | 12582912 | 25 |
| 10 | 4 | −3139584 | 3145728 | 23 |
| 10 | 8 | −50233344 | 50331648 | 27 |
| 12 | 4 | −12576768 | 12582912 | 25 |
| 12 | 8 | −201228288 | 201326592 | 29 |

各项由有符号activation、weight端点的乘积最小/最大值乘以768得到。所有允许配置的完整累加结果都适合signed32；bias另用signed33加法器处理。

对于合法sign-aware BG编码，负activation各组先取反，最低组加一，再恢复负号。每组大小非负；同一个activation乘固定weight时，各BG贡献具有相同符号，其绝对值之和等于完整乘积绝对值。故任意BG顺序、任意部分进度也受上表保守全正/全负极端界限约束。

该结论要求每个 `(job,token,k,bg_index)` 至多累计一次、BG来自同一个合法ACT_BITS值、同一个k的weight一致、`bg_index<ACT_BITS/2`。重发、元数据错位或重复累加违反输入协议，不能依靠ACC32容忍。现有DSP核心完整矩阵乘法回归覆盖ACT8；其他activation位宽的系统支持属于本规范规划，仍需实现与验证。

## 12. 旧代码复用边界

参考源文件：[旧 quantizer.v](../../rtl/quantizer.v)。

| 旧设计内容 | v2处理 |
| --- | --- |
| 一次锁存DAA整行结果后通知上游 | 保留“结果接收后解除上游占用”的职责，采用公共握手和结果存储 |
| 按固定顺序串行输出 | 保留可解释的顺序，改为带索引读出和ready/valid |
| 整个巨大寄存器逐拍移位 | 不作为新数值量化器实现；由result store/reader承担 |
| `Quantization_out_Counter` 固定10bit，终点1023 | 重写；原配置8×256有2048个结果，不能照搬停止条件 |
| 数值量化 | 原代码没有bias、PoT shift、RNE、饱和；全部按本文实现 |
| 跨计算时钟与200MHz输出时钟 | 由板级wrapper显式实现CDC；数值核心使用统一单时钟协议 |

旧文件可保留为legacy结构对照，不能作为新量化数值golden。推荐职责拆分为结果存储/读出、通道参数存储，以及本文的 `pot_quantizer`；正式模块命名和连接以[模块划分](03_MODULES.md)为准。
