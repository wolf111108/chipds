# C 参考模型：数据流、数值表示与验证边界

本文依据 `main` 分支的 [`alg/src/C_rm.c`](../alg/src/C_rm.c) 编写。它是数字稀疏感知矩阵乘法的**软件算法参考模型**，同时包含供 UVM 调用的观测接口；不是逐时钟、逐握手的 RTL 仿真器。对应硬件结构见 [RTL 架构分析](RTL_ARCHITECTURE_CN.md)。

## 1. 它计算什么

以输入 `X[8][768]`、权重 `W[768][256]` 为例，目标是
`Y[p][b] = Σ(k=0..767) X[p][k] W[k][b]`，`p=0..7`，`b=0..255`。
源码首先做直接整数矩阵乘法得到 `token_out_ref`，再用数字分解、稀疏位置跳过和部分和重建得到 `token_out`，最后逐个比较 8×256 个结果。这里没有在结果上加偏置：`768_bias.txt` 虽被读入 `bias[256]`，后续主计算没有引用它。也不要把读入的 `8_256_out_quant.txt` 路径理解为默认的比较目标：`MATRIX_MULTIPLICATION_REF=1` 时走直接矩阵乘法分支。

模型中的 `struct token` 统一使用 `element[8][768]`，因此输出只使用前 256 列；`ITSB_input` 存储 8×16 个输入数字和符号；`EDA` 保存 16 个零计数、位置判定、有效地址与有效数字个数。参考 [结构定义与主函数](../alg/src/C_rm.c#L42-L105)。

## 2. 计算顺序与数值分解

源码主循环顺序是权重数字 `D_w=2,1,0` → 输出列 `b=0..255` → 输入数字位 `significance=5..0` → 48 个输入段 → 每段 8 路 token 和有效地址。这是便于软件逐项核算的遍历顺序，**不等于硬件的时钟调度**。

每个输入段含 16 个位置：`k=16*segment_idx+i`，`segment_idx=0..47`。输入按基数 4 分成六个 2 位数字，高位是带符号的数字，低五位为普通两位数字。代码对负数特别处理 C 语言向零截断的除法和负余数，以取得所需的补码数字。例如 `-1` 的高位数字为 `-1`，低位数字为 `3`；重建时结合符号位补偿。权重按基数 16 分成三个 4 位数字，高位可以为负；`weight_shift=16^D_w`。详见 [`digit_divider`](../alg/src/C_rm.c#L951-L1073) 和 [`weight_divider`](../alg/src/C_rm.c#L902-L948)。

对有效位置，软件计算一个局部数字积 `partial_sum`，再乘 `4^significance` 放入当前权重数字的部分和；每个权重数字算完，再乘 `16^D_w` 合入 `token_out`。因此可把实现理解为

```text
X[p,k] × W[k,b]
  = Σ_Dw Σ_q (带符号修正的输入数字积[p,k,q,Dw]) × 4^q × 16^Dw
Y[p,b] = Σ_k 上述乘积
```

对负输入，源码先按最高位与其他位分别变换 `broadcast_digit`，在最低输入位又走 `-(broadcast_digit*weight_value+weight_value)` 的补偿分支；直接把各位当无符号数相乘会错。软件的完整依据是 [主循环及负数修正](../alg/src/C_rm.c#L221-L502)。

## 3. 为什么能跳过计算

[`Effective_Digit_Decoder`](../alg/src/C_rm.c#L585-L754) 首先对同一段的 16 个位置逐个检查 8 路 token。若某个位置的当前数字在**所有 8 路**均对应零贡献，`D_reg[j]=1`；只要任一路非零，`D_reg[j]=0`。这是一种跨并行输入的共享跳过判定，而非按单个 token 分别跳过。

零判定有三种编码情况：正数的数字 0；负数最高数字的 `-1`；负数其余数字的 `3`。后两种与符号修正结合才表示零贡献。算法通过前缀零计数 `ZC` 与四层地址路由，把要计算的位置压缩到 `Effective_address` 前段，`Effective_digit_num=16-零位置数`。例如一段只有 5 个位置对至少一个 token 有贡献，该段该输入位只对这些地址迭代；每个被选中的位置仍向 8 路与相应输出列送数据。

**特殊情况：** `last_significance==1`（`q=0`）时，源码直接给出地址 0..15、个数 16，不做上述压缩。这与最低位的负数补偿相关，不能把“每一位都压缩”写成模型保证。

## 4. 文件布局、构建和 UVM 接口

| 文件/入口 | 实际作用 |
| --- | --- |
| `8_input_tokens.txt` | 8 行输入，每行 768 个元素 |
| `256_weight_columns.txt` | 按 256 个输出列读取，每列 768 个元素，落到 `weight[k][b]` |
| `768_bias.txt` | 读取 256 个值；当前主计算未使用 |
| `8_256_out_quant.txt` | 条件编译切换后作为另一条期望输出路径；默认不使用 |
| `main()` / `rm_main()` | 独立运行 / 定义 `UVM_RM_MODEL` 时供验证平台调用 |
| `rm_get_itsb_exp` / `rm_get_pe_out_exp` | 导出压缩前的 ITSB 数字与部分 PE 期望值 |

在仓库根目录执行 `cd alg/run && gcc ../src/C_rm.c -lm -o test && ./test`。路径是相对于 `alg/run` 写死的。日志量较大，且当前源码在堆栈上定义大型数组；实际环境可能需要调整栈限制。模型没有健全的 `fopen/fscanf` 错误处理，读错路径时不能把输出当有效验证结果。`alg/run/Makefile` 也提供简易构建入口。

条件编译 `UVM_RM_MODEL` 维护 `uiITSBAry` 和 `iPEOutAry`。`uiITSBAry` 将每路 16 个 2 位数字打包到 32 位；`iPEOutAry[p][b][q]` 只在 `D_w==2` 路径记录部分和，**不是最终输出矩阵**。源码还含若干编译开关控制单点乘积、权重数字、部分和与 PE 宽度的打印检查；默认 `CHECK_POSITION_VERIFY`、`DW_PARTIAL_CHECK`、`PE_OUT_WIDTH_CHECK` 开启，部分开关组合引用旧式索引，需逐项核对后再启用。

## 5. 从 C 逻辑映射到 RTL

| C 步骤 | RTL 对应 | 关键差异 |
| --- | --- | --- |
| `digit_divider` | 输入数据预处理/加载至 input SRAM、`ITSB` | RTL 读取已装载的 2 位数字及符号；没有在顶层在线运行 C 的整数除法 |
| `Effective_Digit_Decoder` 的全路零判定 | `digit_sparsity_detector` | 判定跨 8 路共享 |
| 前缀零计数、四层压缩 | `Address_Router`、`EDN_generator` | RTL 寄存地址 FIFO，逐拍弹出 |
| 取当前有效数字与权重 | 双路 `ITSB`、`ED_mux`、`Weight_SRAM_controller` | 硬件将压缩与计算交叠 |
| 数字积及累加 | `Digit_ACC`、`DAA` | C 显式乘 `4^q` 和 `16^Dw`；RTL PE 内部累加且通过配置/外围流程安排多轮权重 |
| 输出比较 | UVM monitor/scoreboard、`quantizer` | `quantizer` 当前是 1024 个 14 位结果的串行输出寄存器 |

C 的 `token_out` 是完整整数矩阵积；RTL 的 `Digit_ACC.acc_out` 为 14 位有符号寄存器，存在截断/溢出边界。要证明二者等价，还需固定输入位宽与范围、权重加载顺序、每轮配置、溢出规则、输出映射和握手时序。源码里的逐项 `pass` 仅说明该软件路径在其测试数据上的比较，不自动证明 RTL 逐周期正确。
