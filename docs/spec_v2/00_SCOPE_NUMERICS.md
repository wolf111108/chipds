# 范围、数值与参数合同

## 1. 一次job的定义

一个job计算：`acc[t,c]=sum(k=0..K-1) A[t,k]*W[k,c]`，然后执行[PoT量化](05_QUANTIZER.md)。`1<=M<=P`、`1<=N<=C`、`1<=K<=768`；`m_base/n_base`仅用于输出全局坐标，装载存储使用本job局部坐标。更大的矩阵由软件沿M/N拆成多个job，每个job包含完整K；v1不支持把K拆为多个job后让硬件自动保留部分和。

例：M=177、N=1024时，软件按8×256输出tile发出任务，边缘tile以实际m_count/n_count编码。K>768需要更大的明确硬件profile，或新增外部psum协议；不得分块后重复加bias/量化再相加。

一个job必须发出 `M*N` 个量化结果，即使所有activation为零。没有有效MAC时，acc保持0，输出仍为 `quantize(0,bias[c],e[c])`。输出顺序为`t=0..M-1`外循环、`c=0..N-1`内循环。

## 2. 编译期与运行期参数

| 参数 | v1.1值/范围 | 含义 |
| --- | --- | --- |
| P | 只支持2/4/8，默认8 | 并行token数；P=6不属于本版profile |
| C | 256；小规模profile取16 | 并行输出通道数，16的正整数倍，最大256 |
| T | 固定16 | 一个BSC段的K位置数 |
| K_MAX | 固定768 | 每job最大K |
| SEG_MAX | 48 | ceil(K_MAX/T)，也是bitplane存储固定stride |
| ACT_MAX_BITS | 12 | 最多6个2bit BG |
| ACC_W / BIAS_W | 固定32 / 32 | 完整整数和及偏置 |
| JOIN_DEPTH | 4 | 操作数响应预留槽数量 |
| LOAD_W | 128 | 装载口数据位宽 |
| ACT_RSP_DEPTH | 2 | activation读返回预留容量 |
| W_RSP_DEPTH | 4 | weight读返回预留容量 |
| USE_DSP48E1 | 0或1 | 自写模型/真实原语，已验证接口不变 |
| act_bits | 4/6/8/10/12 | job级，默认用8建立首个闭环 |
| weight_bits / out_bits | 各4或8 | job级；不在一个job内逐拍改变 |

本版核心要求上述范围内精确不溢出的acc。现有独立DSP模块定义的回绕行为用于越界测试，不是合法job的数值目标。将来扩大K或输入位宽，必须重算范围并升级profile。

## 3. BG数学含义与物理信号

`g=0`永远表示最低位BG。令`raw_g=(A >> (2*g)) & 3`，`s`为原activation符号：

```text
bg_g = raw_g XOR (s ? 3 : 0)    # 2bit，负数取反，尚未加一
D_g  = bg_g + (s AND g==0)     # unsigned3，范围0..4
c_g  = s ? -D_g : D_g          # 数学signed系数，范围-4..3
A    = sum_g c_g * 2^(2*g)
```

物理`mac`包携带 **2bit bg + 1bit原符号 + bg_index**；不把signed3的c直接接到已有DSP的2bit端口。`bsc_prepare_bank`取反一次；已有 `bg_dsp_pack_2x2` 执行最低组加一和乘积符号恢复；两边不能重复执行。

一个K位置的精确保留规则：

```text
keep[k] = k_mask[k] AND
          OR_t(token_mask[t] AND (D_g[t,k] != 0))
```

如果`skip_enable=0`，改为`keep=k_mask`；数值结果不变。负数在最低BG的`raw=11`对应`D=1`，必须保留。padding token在进入DSP前强制`bg=0,sign=0`；仅把bg清零会在负数最低组产生伪补偿。padding通道的weight强制0。所有mask都是有效=1。

## 4. 调度与位权

计算按BG从高到低、每BG按K段递增：

```text
G = act_bits / 2; S = ceil(K/16)
for g in G-1 ... 0:
    for seg in 0 ... S-1:
        for k_local in sorted(effective_addresses):
            acc += c_g[:,k_local] * W[16*seg+k_local,:] * 2^(2*g)
```

`tile_seq=(G-1-g)*S+seg`，从0递增；`bg_index=g`保留数学位权，二者不能混用。存储bitplane按数学g寻址，见[存储布局](02_PROTOCOLS.md)。最大tile数288，tile_seq用16bit留余量。EDN范围0..16，用5bit，地址0合法。

新权重端口统一8bit：W8解释signed8；W4只解释低4bit为signed4，高4bit不参与数值。使用完整weight，不再分高低nibble计算，不再需要旧 `MS_Dw` 或 `weight_shift`。

`in_shift=2*g`，最大10；乘积先符号扩展到32bit再移位。一个输出位置只有一个32bit累加器，在所有K和BG期间保留；不在每段或每BG边界清零。bias只在最后加一次。

## 5. 范围与资源口径

ACT12×W8、K=768的完整acc范围为 `[-201228288,201326592]`，signed29已足够；ACC32提供余量。ACT8×W8为 `[-12484608,12582912]`。对于合法activation分解，每个(k,t,c)的BG贡献同号，任意处理前缀也受全K极值界约束。前提是每个有效(k,g)只计算一次，且该k对应的weight始终一致。

一个2×2核心同时更新四个输出位置；DSP乘法实例数为 `P*C/4`，默认512，小profile(P=2,C=16)为8。INT4首版沿用相同packing密度。除DSP外还有独立累加器、校正、移位、buffer和控制逻辑；这些结构计数不是综合后资源/频率结论。

## 6. 复位、任务隔离与扩展

核心全部使用同步高有效rst，至少覆盖一个clk上升沿；rst优先于所有fire和局部使能。复位清valid、队列占用、bank所有权、状态和计数，中止当前job，不输出成功status。已被外部消费的前缀结果不能撤回，软件按job_id丢弃未成功任务的整块结果。

大容量操作数RAM不要求复位清内容；复位后软件重新装载所需图像。结果acc在START清零，参数在整个job内锁定。新job只有在前job的status被接受后才能开始，避免用相同job_id误认旧队列内容。v1没有局部abort；增加abort必须同时定义RAM响应、量化流水线和外部结果前缀的取消规则。

扩展点：SSS改变tile计划与广播profile；IAG通过独立策略层产生token/head mask并定义近似误差；多context为所有协议加入context/epoch和独立psum bank；DDR改变operand_store外壳；这些扩展均不得改变现有精确数值合同而不升级版本。
