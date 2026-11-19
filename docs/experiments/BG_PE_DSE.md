# A2 × W8/W4/W2 PE：精确 packing 与 2048 路阵列比较

本次交付是可综合、可独立验证的新 PE 和 DSE。复用旧实验的 DSP48E1 配置、功耗报告解析及四级乘积流水线；新增代码在 `rtl/bg_pe/`，实验入口在 `dse/bg_pe/`。目标器件仍为 `xc7vx690tffg1761-2`。

**W8 同规模补测已接入。当前仓库未包含本轮三位宽统一批次的 Vivado 实测报告。** W4/W2 已有外部运行截图，新的横向表从实际 CSV/DCP 汇总，缺测保持 NA。DSP 数来自明确实例计划。

## 1. 数值和比较口径

### 1.1 A2 BG 不等于只有两位的 DSP 输入

沿用当前 BSC 的表示。负 activation 的 BG 在前端已取反，最低组还需加一：

`d = {0, bg} + (token_sign & is_lsb)`，因此 `d=0..4`，占 3 位。

`bg_pe_tile` 从这个已补偿的 `d` 开始。`*_mix` / `*_full` 顶层接收原有的 **已取反、未加一** 的 2 位 BG，并完成补偿；不能让上游再次补偿。

### 1.2 W4 BG 和 signed INT4 的区别

统一使用补码 bit-slice 分解：低组无符号，最高组有符号。

\[
w_{8}=\operatorname{uint4}(w[3:0])+16\operatorname{int4}(w[7:4]).
\]

W2 分解同理：低组为 unsigned2，最高组为 signed2。对完整 W4 使用两个 W2 BG；对完整 W8 使用四个。`bg_pe_weight_split` 的 `weight_int4` 在这两种模式之间选择。

内部只对**有符号最高 BG** 取绝对值，保存其负号，最后与 activation 符号异或恢复。低组保持完整无符号范围。这里没有把低 nibble 当 signed4，也没有把最高组的符号复制到所有低组。

| 配置 | activation 幅值 | weight BG 最大幅值 | 乘积幅值槽 | 最终 signed 输出 |
|---|---:|---:|---:|---:|
| A2×W4 BG | 0..4 | 15 | 6 bit，0..60 | 7 bit |
| A2×W2 BG | 0..4 | 3 | 4 bit，0..12 | 5 bit |

这套通用 W4 BG 硬件必须覆盖低组的 0..15。此前仅针对 signed INT4、绝对值≤8 推导的 5 位槽不能直接用于 W8 拆分后的低组。

稀疏率也按这个分解口径统计。如果软件报告的是整个 weight 先取绝对值再拆分的原码 BG 稀疏率，需要转换为本实现的 BG 轨迹后再比较；两者对负权重的零 BG 分布不同。

### 1.3 2048 的精确定义

本实验固定的是 **2048 个 BG 部分乘积/周期**。`R` 表示同拍 activation BG 数，`C` 表示 weight BG 数，`R*C=2048`。它和完整 A8×W8 MAC 的数量不同。

| R | C | 每拍 BG 部分乘积 |
|---:|---:|---:|
| 2 | 1024 | 2048 |
| 4 | 512 | 2048 |
| 8 | 256 | 2048 |
| 16 | 128 | 2048 |

例如 R=8 时，2A×2W 使用 `(8/2)*(256/2)=512` 个 packing 单元。用户此前说的“2×N”表头是 **2W×NA**；本文件统一写 **RA×CW**，避免把旧表的“总乘积/拍”与 R 混淆。

小单元继续比较 `R=2,3,4,6,8; C=2`，即旧表的 4/6/8/12/16 乘积/拍。R=6、12 不能与整数 C 构成恰好 2048 的矩形，所以不把不满 2048 或超出 2048 的阵列混进固定规模比较。

在不跳过任何 BG 的情况下：

| 物理 weight BG 位宽 | 完整权重模式 | 同拍每个 activation BG 对应的完整 weight 乘积 | 完整 A8×weight 的稠密等效 MAC/拍 |
|---|---|---:|---:|
| W4 BG | W4 | 2048 | 512 |
| W4 BG | W8 | 1024 | 256 |
| W2 BG | W4 | 1024 | 256 |
| W2 BG | W8 | 512 | 128 |

最后一列还除以 A8 的四个 activation BG，不含调度、访存、空泡或零跳过。它用于统一工作量，不能直接当成端到端实测吞吐。

**W2 相对 W4 的收益需要按完整模型工作量再次归一化。** 对相同完整权重，W2 的组数是 W4 的两倍。若理想调度能完全压紧零 BG，且两者均提供 2048 个可用 BG 槽，令实际可跳过比例为 z2/z4，则权重侧发射工作量之比为 `2*(1-z2)/(1-z4)`。W2 减少发射量需要 `z2>(1+z4)/2`。这是理想条件下的阈值；真实共享掩码、packing 填充、权重读取和调度开销必须再测。本轮零门控没有实现这个压紧过程。

## 2. 单 DSP packing 布局

DSP48E1 使用 signed25×signed18 乘法及 48 位 `M+C`。A 的 bit24 保持 0；B 可以用满 18 位，通过内部加法器修复它被硬乘法器解释为负数的情况：

\[
U=\begin{cases} A\ll18,&B[17]=1\\0,&B[17]=0\end{cases},\quad
A B_{\rm signed}+U=A B_{\rm unsigned}.
\]

该修正的接线、门控、寄存器和 DSP C 通路均在测量边界内。没有把 P 的 48 位总线误认为 48 位独立乘法有效位。

下表为本次实现的 15 个候选。偏移均为**整字段的最低位**。W 表示已归一化 weight BG 幅值。

| WB | RA×CW | A 字段及起点 | B 字段及起点 | 低位重算总位数 / 单项最大 | B 符号修正 |
|---:|---|---|---|---:|---|
| 4 | 2×2 | W: 0,6 | d: 0,12 | 0 / 0 | 无 |
| 4 | 3×2 | W: 0,18 | d: 0,6,12 | 0 / 0 | 无 |
| 4 | 2×3 | d: 0,18 | W: 0,6,12 | 0 / 0 | 无 |
| 4 | 4×2 | W: 0,20 | d: 0,5,10,15 | 7 / 1 | 有 |
| 4 | 6×2 | W: 0,20 | d: 0,3,6,9,12,15 | 31 / 3 | 有 |
| 4 | 8×2 | d: 0,3,6,9,12,15,18,21 | W: 0,14 | 55 / 5 | 有 |
| 2 | 2×2 | W: 0,4 | d: 0,8 | 0 / 0 | 无 |
| 2 | 3×2 | W: 0,12 | d: 0,4,8 | 0 / 0 | 无 |
| 2 | 2×3 | d: 0,12 | W: 0,4,8 | 0 / 0 | 无 |
| 2 | 4×2 | W: 0,16 | d: 0,4,8,12 | 0 / 0 | 无 |
| 2 | 2×4 | d: 0,16 | W: 0,4,8,12 | 0 / 0 | 无 |
| 2 | 2×5 | d: 0,20 | W: 0,4,8,12,16 | 0 / 0 | 有 |
| 2 | 6×2 | W: 0,19 | d: 0,3,6,9,12,15 | 10 / 1 | 有 |
| 2 | 6×2b | d: 0,4,8,12,17,21 | W: 0,16 | 8 / 3 | 有 |
| 2 | 8×2 | d: 0,3,6,9,12,15,18,21 | W: 0,16 | 23 / 3 | 有 |

重点比较：

- **W4 3×2 / 2×3**：6 个完全无重叠乘积，片外没有低位重算。
- **W4 4×2**：8 个乘积相邻重叠 1 位，七个重算位均为最低位 AND；不应沿用旧 W8 overpacking 的资源结论。
- **W2 4×2 / 2×4**：8 个无重叠乘积。
- **W2 2×5**：10 个无重叠乘积，但使用 B 的符号修正，尾列成本需要真实计入。
- **W2 6×2 两种布局**：10 个单 bit 残差与 8 个总残差位的对照。总重算位数更少不保证 LUT 更少。

这些是明确实现的候选集合，**不宣称覆盖所有非规则布局或证明全局最优**。`--all-compositions` 穷举的是该集合在固定两列条带内的行整数分拆；不会冒充整个 DSP 数据通路的穷举搜索。

### 2.1 精确 overlap 恢复

令幅值槽宽为 G，所有乘积起点升序为 `s[i]`，要求起点互不相同。

`L[0]=0; L[i]=max(0, s[i-1]+G-s[i])`。

对每项只保留低 `L[i]` 位残差 `r[i]`，构造：

\[
R_{\rm low}=\sum_i(r_i\ll s_i),\quad C=U-R_{\rm low},\quad Q=A B_s+C.
\]

Q 中切出剩余高位，再与延迟对齐的低位残差拼接。各残差对齐项使用**算术求和**，不通用地使用 OR。最后扩展一位，恢复 activation 和 weight 符号。`BG=4` 不使用例外旁路，全部精确支持。

## 3. 真实阵列与边界

生成器为每个候选输出独立顶层文件，实例化实际 tile、共享输入总线并连接所有输出。缺少整块的尾部采用明确的 soft 区块，不重复计算，不填充伪 2048 吞吐。

默认生成 **202 个乘积阵列，含 88 个完整规模阵列；每个完整规模阵列另生成三种包装，共 466 个顶层**。小单元比较全部支持的行分拆；大阵列默认采用代表性均匀/混合分拆和转置布局，控制物理实现成本。`--all-compositions` 扩展大阵列的分拆集合。W8 使用已有固定行数的单元，分拆项为 2/3/4/6/8。

| 后缀 / boundary | 测量内容 | 输出时刻 |
|---|---|---|
| 无 / products | 已补偿 d + raw BG → 输入寄存、符号归一化、DSP/soft 乘法、修正、完整有符号部分乘积 | E4 |
| `_mac` / accumulate | products + 每行 activation 位权 + 每个物理输出 lane 的 ACC32 | E5 |
| `_mix` / mixed | 已取反 2bit BG 的补偿 + W4/W8 动态拆分 + products；返回 E4 精度标记 | E4 |
| `_full` / full | `_mix` 输入域 + activation 位权 + ACC32，完整 PE 计算边界 | E5 |

**四种边界均不包含 weight BG 的移位合并**。也不含 DDR、BRAM、稀疏压缩调度、量化、softmax 等外围。`full` 是本轮完整 PE 的比较入口，`products` 用于定位 packing 自身的成本；不能把两种边界的结果放在同一基线下。

R=8、C=256 的实例计划如下，尚非综合后的 DSP 使用率结论：

| 方案（A×W） | W4 BG DSP | W2 BG DSP | soft 尾部乘积 |
|---|---:|---:|---:|
| 全 soft | 0 | 0 | 2048 |
| 2×2，行分拆 2+2+2+2 | 512 | 512 | 0 |
| 3×2，行分拆 3+3+2 | 384 | 384 | 0 |
| 4×2，行分拆 4+4 | 256 | 256 | 0 |
| 6×2，行分拆 6+2 | 256 | 256 | 0 |
| 8×2 | 128 | 128 | 0 |
| 2×3，尾 1 列 soft | 340 | 340 | 8 |
| 2×4 | 未纳入 | 256 | 0 |
| 2×5，尾 1 列 soft | 未纳入 | 204 | 8 |

例如 W2 2×5：`4*floor(256/5)=204 DSP`，另有 `8*(256%5)=8` 个 soft 乘积。不是 `ceil(2048/10)` 个相同 DSP 块。

### 3.1 流水、暂停与复位

- E1 归一化并寄存共享输入；E2 同时寄存 DSP M 与 C；E3 执行 DSP ALU；E4 寄存有符号乘积。
- `ce=0` 保持整个乘积流水的数据、valid、符号、模式和残差。同步高有效 `rst` 优先于 ce，清除全部未退休事务。
- `in_valid=0` 插入气泡；正常排空时 ce 保持 1。
- ACC32 在 E5 对 E4 的有效产品执行 `acc += sign_extend(product) << act_shift`，`commit_valid` 是单拍事件，暂停时为 0。shift 随输入延迟四级。
- ACC32 是回绕算术；当前合法工作负载应遵守现有 ACT/K 范围。shift 在本实验取 0..10。job 清零可接入 rst/flush。
- `_mix` 逐拍切换模式已进入验证；累加 job 的 W4/W8 模式和输出映射必须保持固定，切换 job 先清零。

### 3.2 零 BG 与功耗

后缀 `_g` 增加零输入活动门控。DSP tile 当全部 activation 或全部 weight 幅值为零时，分别控制 M/C 级、P 级的 clock-enable；元数据继续流动，E4 正确输出零。soft 基线使用**逐标量乘积门控**，避免给 DSP 更细门控粒度而人为削弱 soft 对照。

这个门控减少数据通路切换，输入/符号/valid 寄存器仍工作。它没有实现 weight BG 压缩或跨 tile 的重新调度，因此不会增加每拍 2048 的物理计算槽，也不据此宣称 weight 稀疏吞吐加速。跳过零 BG 需要下一阶段的联合有效掩码、压紧和索引调度。

## 4. 运行

在仓库根目录操作。默认脚本运行 `compare`，测量 R=8、C=256 的 W8/W4/W2 未门控乘积阵列，共 30 个顶层。

```bash
source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh"
python3 dse/bg_pe/generate.py
python3 -m unittest discover -s tests/bg_pe -v

# Icarus；大规模全套，也可先用 --select ci / tiles。
python3 dse/bg_pe/verify.py --select all --jobs 4

# R=8,C=256 的同规模三段乘积阵列：资源、布线、vectorless 功耗、表格。
bash dse/bg_pe/run.sh compare 5.0 route

# 完整 PE：先比较各精度 soft 与代表性 packing，再扩展其余候选。
bash dse/bg_pe/run.sh compare_full_core 5.0 route
bash dse/bg_pe/run.sh compare_full 5.0 route
```

`run.sh` 新增 `compare`、`compare_full`、`compare_full_core`、`w8`、`w8_full`，详见下一节。原选择器：`micro`、`array`、`a8`、`mac`、`mixed`、`full`、`all` 或精确顶层名。`array` 指所有 R 的 products 边界；`a8` 是 `compare` 的超集，另含 W4/W2 门控版本。`full` 批量运行所有完整 PE。时钟周期和器件均可指定。每个候选独立保留失败原因；一个候选资源溢出或实现失败不会删除已完成结果，脚本最后返回失败状态。

生成扩展组合后，直接调用 Tcl；`run.sh` 会重新生成默认集合：

```bash
python3 dse/bg_pe/generate.py --all-compositions --gate-all
vivado -mode batch -source dse/bg_pe/run_dse.tcl \
  -tclargs dse/bg_pe/out/generated array 5.0 synth xc7vx690tffg1761-2
```

先 synth 筛掉不合适的候选，再对入选的完整顶层 route。综合资源不能替代布线后的 Slice site 数量，也不能直接判定可达频率。

### 4.1 功耗和表格

复用已有 routed DCP 补跑功耗：

```bash
out=dse/bg_pe/out/xc7vx690tffg1761-2_5.0ns_route/a8
vivado -mode batch -source dse/dsp_packing/run_power.tcl -tclargs "$out"
python3 dse/bg_pe/report.py "$out/manifest.json" \
  --summary "$out/summary.csv" --power "$out/power_summary.csv" \
  --scope array --boundary products --out "$out/tables"
```

输出 `comparison.csv` / `comparison.md` 包括 LUT、FF、唯一 Slice site、DSP、CARRY4、SRL、动态/静态/总片上功耗、每 BG 乘积动态能量及 setup/hold。相同 WB/R/C/boundary/gate 的 soft 为基线，正的 reducing 表示节省；负值保留。缺测为 NA，不能把理论 DSP 数补进 measured 字段。

可以向 `--summary` / `--power` 传入多个匹配文件，合并单独跑的候选。脚本拒绝不同源码版本、器件、时钟、活动模型或相互冲突的重复记录。`--require-complete` 要求选择范围内资源和功耗齐全。

Vectorless 初筛使用旧流程的共同假设：rst=0，ce/valid=1，默认数据翻转率 12.5%。能量计算为：

\[
E_{\rm BG}(\mathrm{pJ})=P_{\rm dyn}(\mathrm W)\,T_{\rm clk}(\mathrm{ns})\,1000/(R C).
\]

分母是发出的 BG 乘积槽数，含零值。未通过目标周期时序的行仍需显示 FAIL，不能据其能量值宣称该频率下可实现。

### 4.2 合法稀疏激励 / SAIF

合成激励用于 `products` / `accumulate` 两种 BG 输入边界；`mixed/full` 的默认 vectorless 结果可独立取得，但本次不把 BG 合成轨迹直接冒充完整权重流。

```bash
# 参数：已有 run 目录，顶层，A零率%，W零率%，完整权重模式，采样周期数。
vivado -mode batch -source dse/bg_pe/run_activity.tcl \
  -tclargs "$out" bg4_a8c256_soft 50 50 w4 4096
vivado -mode batch -source dse/bg_pe/run_activity.tcl \
  -tclargs "$out" bg4_a8c256_p4_4 50 50 w4 4096
```

匹配候选使用相同 seed、输入序列、复位及测量窗口；数值保证 d=0..4、最高 weight BG 有符号。复位/启动不计入 SAIF。推荐另跑 A0/W0、A50/W50、A0/W75 三个**合成**工况，并按模式分开保存。

每个 activity 目录包含 `activity.json`、`activity.saif`、`saif_annotation.rpt`、`power_saif.rpt`、`power_summary.csv`。它们可以传给表格脚本，不能与 vectorless 或不同稀疏率的结果合成一张同比表。需要检查 SAIF 匹配/未匹配网络和报告 confidence；RTL SAIF 不包含实际布线毛刺，也不能替代板上测量或 SmolVLA 实际轨迹。

## 4.3 W8/W4/W2 同规模补测

W8 顶层复用 `dse/dsp_packing/` 已验证的 signed INT8 内核。每个生成顶层连接真实的 2048 个输出，Vivado 对整个阵列综合、布局布线并统计资源。原来的 8A×2W 结果不进入横向表，不做线性资源外推。

三种位宽统一使用 `d=0..4`、独立 activation 符号、E4 乘积输出，以及 E5 ACC32 退休。W8 的 `w_signed` 必须全 1，`_mix/_full` 在 W4 模式下将每个输入字节的低四位符号扩展为 INT8，W8 模式使用完整字节。W4/W2 延续低 BG 无符号、最高 BG 有符号的分解。

`compare` 包含 W8 13 个、W4 7 个、W2 10 个方案，均为 R=8、C=256、gate=0。`compare_full` 使用相同 30 个方案，加上 BG 补偿、W4/W8 模式拆分、activation 位权和 ACC32。按本实验约定继续排除 weight BG 移位合并。

| W8 策略 | 复用模块 | DSP | soft 乘积 |
|---|---|---:|---:|
| soft | 128 个 soft_8x2 | 0 | 2048 |
| p2_2_2_2 | pack_2x2 | 512 | 0 |
| p3_3_2 | overpack_a_dsp_add + pack_2x2 | 384 | 0 |
| p3_3_2_sub | overpack_a_dsp_sub + pack_2x2 | 384 | 0 |
| p3_3_2_b_add | overpack_b_dsp_add + pack_2x2 | 384 | 0 |
| p3_3_2_fabric | overpack_a_fabric + pack_2x2 | 384 | 0 |
| p3_3_2_b_fabric | overpack_b_fabric + pack_2x2 | 384 | 0 |
| p4_4 / p4_4_fabric | 两种 overpack_4x2 | 256 | 0 |
| p6_2 / p6_2_fabric | 两种 overpack_6x2 + pack_2x2 | 256 | 0 |
| p8 / p8_fabric | 两种 overpack_8x2 | 128 | 0 |

W8 沿用旧内核的寄存和修正实现。W4/W2 使用新的幅值归一化内核。对照检验的是这三种已实现架构，不能将全部差异仅归因于位宽。W8 此次没有零门控版本，`--gate-all` 仅扩展 W4/W2，三位宽横向表使用共同的 gate=0 边界。

服务器运行入口如下。每个候选独立记录失败，成功结果保留。`compare` 和 `compare_full` 输出目录各自独立。

```bash
git pull --ff-only origin docs/bsc-dsp-v2-spec
source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh"
python3 dse/bg_pe/generate.py
python3 -m unittest discover -s tests/bg_pe -v
python3 dse/bg_pe/verify.py --select compare --jobs 4
bash dse/bg_pe/run.sh compare 5.0 route
bash dse/bg_pe/run.sh compare_full 5.0 route
```

只补 W8 可运行 `bash dse/bg_pe/run.sh w8 5.0 route` 和 `bash dse/bg_pe/run.sh w8_full 5.0 route`。`a8` 仍包含三个精度及已有 W4/W2 门控版本，`array` 还覆盖 2×1024、4×512、16×128。更改周期可重复频率实验，跨周期结果各自保存。

### 4.4 续跑、版本核验与阶段耗时

单次布线候选约需 30～50 分钟，一个选择集动辄十小时以上。`run_dse.tcl` 为此提供三项能力，均默认启用：

| 能力 | 行为 |
|---|---|
| 已完成跳过 | 读入既有 `summary.csv`，`route` 阶段要求 synth+route 两行且 `<case>/route.dcp` 存在才跳过，跳过用例的旧行原样写回，不重复追加。中断后直接重跑同一命令即可续跑。 |
| 版本兼容核验 | 读取 `<out>/manifest.json` 与 `out/generated/manifest.json` 的 `source_sha256` 块并逐字比较；不一致时在写入任何结果前报错退出，避免把不同 RTL/生成器版本的行混进同一 CSV。处理方式是换一个选择集名或把旧目录移走。 |
| 阶段耗时统计 | `timing.csv` 逐用例记录 `synth_design`、`measure_synth`、`opt_design`、`place_design`、`phys_opt_design`、`route_design`、`measure_route`、`report_drc` 的实际墙钟秒数与状态；`timing_summary.txt` 给出各步骤合计/均值、完成数、本次实测数与剩余候选的预计小时数。 |

日志同时在 stdout 打 `SKIP`、`DONE`、`FAILED` 和 `Selection ...: N case(s), M resumed, K to run`，便于在 `nohup` 日志中跟踪进度。

调度顺序建议：先 `compare`（乘积边界的 W8/W4/W2 横向表），再 `compare_full_core`（完整 PE 的各精度 soft + 代表性 packing），最后才扩展 `compare_full` 的其余候选。四种阵列形状（2×1024、4×512、8×256、16×128）的扫描不属于当前优先项。

2026-11-13 前的 `full` 批次基于提交 `9d98138`，只含 WB=2/4。它已停止，17 个已完成用例的 `route.dcp`、报告和 `summary.csv` 保留在原目录，用于阵列形状分析；其 manifest、日志与当时源码快照归档在 `dse/bg_pe/out/archive/full_9d98138/`。该批次的哈希与当前版本不同，`report.py` 与 `run_dse.tcl` 都会拒绝与新一轮结果合并。

每个运行目录的 `selected_cases.txt` 记录本轮候选。`tables/comparison.md/.csv` 保留各位宽相对 soft 的降幅，`tables/horizontal.md/.csv` 汇总三位宽的 LUT、FF、Slice、DSP、功耗、时序和计算工作量。选择器的候选集合约束完整性检查，避免把本轮未选择的顶层算作缺测。

```bash
out=dse/bg_pe/out/xc7vx690tffg1761-2_5.0ns_route/compare
python3 dse/bg_pe/report.py "$out/manifest.json" \
  --summary "$out/summary.csv" --power "$out/power_summary.csv" \
  --cases-file "$out/selected_cases.txt" --require-complete --out "$out/tables"
```

`--require-complete` 检查资源及功耗是否齐全。Timing FAIL 与完整性独立，负 setup/hold 会在表内保留。原 W4/W2 旧 manifest 与本轮版本不同，直接合并会被拒绝；统一 `compare` 批次提供相同来源的对照。新版本同一 manifest 下的多个运行目录可通过多组 `--summary/--power` 合并。

| 硬件 weight 位宽 | A8×W4 稠密等效 MAC/拍 | A8×W8 稠密等效 MAC/拍 |
|---:|---:|---:|
| 8 | 512 | 512 |
| 4 | 512 | 256 |
| 2 | 256 | 128 |

能量折算使用 `E_BG * 4 * max(1, weight_bits/WB)`。该数值只覆盖所选测量边界。默认 vectorless 使用通用活动假设，完整 W4/W8 模式的真实能量需要匹配工作负载轨迹。SAIF 合成 BG 入口已支持 W8 的 W4/W8 两种数值范围，跨位宽 BG 零率相同仍不代表完整权重轨迹相同。

## 5. 验证与已有系统集成

数学参考在 Python 中独立执行精确乘法与拆分，覆盖 396,800 个幅值组合；其中 W4 4A×2W 穷举 160,000 个，W2 2A×5W 穷举 25,600 个。较大布局使用固定种子随机检查，并明确记录是否 exhaustive。

RTL scoreboard 按逐标量 `d*weight` 计算期望，不复用 DUT 的 packing/residual 算法。它检查所有输出位、valid、signed/unsigned 模式、BG=4、气泡、ce 暂停、暂停期间复位、流水中复位、累计结果和 W4/W8 拆分。功能仿真证据和实际配置数见 `tests/bg_pe/*verification.json`。

官方原语使用已有 `tests/dsp/vendor_sources.json` 固定的 XilinxUnisimLibrary 版本及 SHA-256：

```bash
export UNISIM_DIR=/path/to/pinned_unisim
python3 dse/bg_pe/verify.py --model unisim --select ci --jobs 3
```

`tests/bg_pe/test_tcl.py` 使用明确的 mock 验证 Tcl 控制流、失败保留和报告接入，**不属于 Vivado 综合或功耗结果**。Verilator 对 2048 路大总线的 WIDTHCONCAT 阈值告警需按真实宽度限定豁免；其他位宽告警不应忽略。

新 PE 尚未替换 `rtl_v2/compute/dsp_mac_array.v`。旧系统的 M09 payload、固定输出通道数、退休时刻和权重 buffer 仍按原 spec 工作。接入新 PE 时必须同时调整 BG 列到逻辑通道的映射、权重分组调度、E5 retire、psum 管理及最终 weight BG 合并；本轮最后一项按要求排除。不能只换 multiplier 就宣称完整 VLA accelerator 已切换。

### 5.1 W8 同规模补测验证

本轮新增 W8 行为仿真 88 个配置通过，共 68,656 周期。官方 UNISIM 对三位宽全部 30 个同规模方案的四种边界验证，共 **120 个配置、21,360 周期，全通过**。每个大阵列有 2048 个标量参考比较通道。W8 小单元验证包含随机输入和流水中复位，大阵列验证包含 signed INT8、W4 符号扩展、模式切换、暂停及 ACC32。

13 项 BG PE 单元/Tcl mock 检查及 6 项旧资源表回归通过。W8 2×2 packing 的完整阵列通过 Verilator lint，沿用针对 65,536-bit ACC32 reset 的 WIDTHCONCAT 阈值豁免。已有 322 个 W4/W2 生成顶层与上版逐字节相同。

证据位于 `tests/bg_pe/w8_comparison_validation.json`、`w8_comparison_unisim_verification.json` 和 `w8_behavioral_verification.json`。行为仿真后进行过生成器可读性整理及 splitter 缩进整理，记录中保留原始源码哈希，并验证整理前后 466 个生成顶层字节相同、splitter 仅缩进变化。官方原语回归绑定最终源码哈希。

上述检查覆盖功能与工具控制流。当前环境没有 Vivado，本轮 2048 路 W8 的 LUT/FF/Slice、时序和功耗仍待服务器运行。未声称全部 466 个生成顶层均已仿真。

## 6. 规范与来源

每个手写源文件一个模块，显式位宽和符号，单时钟同步复位，无组合 latch，设计侧检查由 `SYNTHESIS` 隔离。所有正式综合使用真实 DSP48E1 原语；`BG_PE_BEHAVIORAL` 仅用于轻量仿真。生成顶层的超长名称保留完整配置以便匹配报告；生成代码和多条具名实例连接同一行采用统一格式，不改变端口或数值含义。

- [AMD UG479：DSP48E1 数据通路、M/C/P 寄存和符号约束](https://docs.amd.com/api/khub/documents/gu4oRPFEh_Pm2uaAlfY6Kg/content)
- [Vivado 2018.3 UG835：综合、时序和功耗 Tcl 命令](https://docs.amd.com/api/khub/documents/wNJReNjblikQ29AHV1THwg/content)
- [UG900：SAIF 生成](https://docs.amd.com/r/2020.2-English/ug900-vivado-logic-simulation/Generating-SAIF-Dumping)
- [固定版本官方 DSP48E1 仿真模型](https://github.com/Xilinx/XilinxUnisimLibrary/blob/1c8e05fd1e9a79ceb8b996a0996674122eed086f/verilog/src/unisims/DSP48E1.v)
