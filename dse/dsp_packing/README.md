# VC709 DSP packing DSE

新增的 **A2×W8/W4/W2、2048 路阵列和完整 PE 比较** 位于 [BG PE DSE 说明](../../docs/experiments/BG_PE_DSE.md)，入口为 `bash dse/bg_pe/run.sh compare 5.0 route`，完整 PE 使用 `compare_full`。本目录保留原 signed INT8 权重实验；两套数值域和资源边界不同，结果不可直接混为同一组基线。

独立的乘法实验。目标器件为 VC709 的 Virtex-7 XC7VX690T，Vivado part 为 `xc7vx690tffg1761-2`。本目录可以单独复制运行。

每个方案都是一个固定顶层，一个 `.sv` 文件只定义一个模块。顶层名与文件名相同，打开对应文件即可读到该方案的完整输入寄存、乘法、修正和输出逻辑。选择方案由综合脚本选择顶层完成。位宽、行列数、packing 布局和运算方式直接写在各模块里。

当前生产核心位于 `rtl/dsp`，执行 2×2 packing、位权移位与四路累加。这里将对比边界统一在 **BG 幅值与权重输入 → 完整有符号乘积输出**。2×2 参考保留生产版偏置与借位修正的算术，使用本实验统一的寄存边界，资源报告应按本实验边界解释。

| 顶层模块与源文件 | 乘积/拍 | 预期 DSP48E1 | 运算分工 |
|---|---:|---:|---|
| [soft_1x1](soft_1x1.sv) | 1 | 0 | 单逻辑 PE，资源参考 a |
| [soft_2x2](soft_2x2.sv) | 4 | 0 | 明确展开四路逻辑 PE，共享输入寄存器 |
| [pack_2x2](pack_2x2.sv) | 4 | 1 | 10bit 无重叠槽，外部去偏置和借位修正 |
| [soft_3x2](soft_3x2.sv) | 6 | 0 | 明确展开六路逻辑 PE |
| [hybrid_3x2](hybrid_3x2.sv) | 6 | 1 | 前两行做 2×2 packing，第三行用两个逻辑 PE |
| [overpack_a_fabric](overpack_a_fabric.sv) | 6 | 1 | 布局 A，修正加法放在 fabric |
| [overpack_a_dsp_add](overpack_a_dsp_add.sv) | 6 | 1 | 布局 A，DSP 实现 M+C，C 为符号补偿减残差 |
| [overpack_a_dsp_sub](overpack_a_dsp_sub.sv) | 6 | 1 | 布局 A，DSP 实现 M−R，R 为拼接残差，外部局部补借位 |
| [overpack_b_fabric](overpack_b_fabric.sv) | 6 | 1 | 布局 B，修正加法放在 fabric |
| [overpack_b_dsp_add](overpack_b_dsp_add.sv) | 6 | 1 | 布局 B，DSP 实现 M+C |

## 4×2、6×2、8×2 扩展比较

本目录的 `ROWS×COLS` 固定指 **BG 幅值数 × INT8 权重数**。本次“两个 2×3”的对照按六个 BG 共享两路权重的目标，使用两个已有 `3x2` 模块；字面意义的“两路 BG × 三路权重”有不同的输入共享关系，不能直接替换为这个对照。

新增 15 个固定顶层，每个文件只定义一个模块，无模式或行列参数：

| 目标规模 | 单 DSP overpacking | 完整 soft PE | 多 DSP 对照 |
|---|---|---|---|
| 4×2，8 乘积/拍 | `overpack_4x2_dsp_add` / `overpack_4x2_fabric` | `soft_4x2` | `multi_pack_4x2`：2 个 `pack_2x2`，2 DSP |
| 6×2，12 乘积/拍 | `overpack_6x2_dsp_add` / `overpack_6x2_fabric` | `soft_6x2` | `dual_3x2_add/sub`：2 个已有 overpack A，2 DSP；`dual_3x2_hybrid`：2 个 hybrid，2 DSP；`multi_pack_6x2`：3 个 `pack_2x2`，3 DSP |
| 8×2，16 乘积/拍 | `overpack_8x2_dsp_add` / `overpack_8x2_fabric` | `soft_8x2` | `multi_pack_8x2`：4 个 `pack_2x2`，4 DSP |

所有方案使用相同的四级流水线、合法数值范围、复位/暂停语义和 row-major 输出格式。多 DSP 对照是真实并行实例，共享两路输入权重；资源由整个顶层综合得到，不能用单模块统计直接乘倍数替代。

| 规模 | A 中各 BG 的起始位 | B 中权重起始位 | 各乘积重算低位总数 / 最大单项宽度 |
|---|---|---|---|
| 4×2 | 0, 4, 17, 21 | 0, 10 | 39 / 7 |
| 6×2 | 0, 3, 6, 14, 18, 21 | 0, 10 | 79 / 9 |
| 8×2 | 0, 3, 6, 9, 12, 15, 18, 21 | 0, 10 | 119 / 9 |

这些是可恢复、输入字段不重叠的候选布局，尚未证明资源最优。保留字段的区间以及各残差位宽在对应 RTL 中逐项列明。所有布局均采用 `B=(w0+128)+(w1<<10)`，A 的 bit24 保持为 0。密集布局的 R 必须用算术加法树求和；9 位残差必须先把 signed w1 符号扩展为 9 位。`dsp_add` 把 `M+(S-R)` 的最后加法放在 DSP ALU，`fabric` 把这一步放在外部逻辑。其余流水边界一致。

从仓库根目录运行本次全部比较：

```sh
# 功能仿真；out/sim_* 中保存编译日志和 PASS/FAIL。
bash dse/dsp_packing/run_sim.sh behavioral tb_expanded

# Vivado 自带官方原语模型的功能仿真。
vivado -mode batch -source dse/dsp_packing/sim_unisim.tcl -tclargs tb_expanded

# 综合扩展组：原 15 个方案加两个 dual_4x2，共 17 个。
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs expanded 5.0 synth

# 综合、布局、物理优化、布线；自动检查每个顶层的 DSP 数量。
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs expanded 5.0 route

python3 dse/dsp_packing/compare_results.py \
  dse/dsp_packing/out/xc7vx690tffg1761-2_5.0ns_route/expanded/summary.csv
```

`all` 现在运行全部 27 个方案；旧的单方案命令保持可用。CSV 在原有列之后追加 `slice_sites`，统计布线后实际占用的唯一 Slice site；综合阶段为 `NA`。同一个 Slice 内的 LUT、FF、CARRY4 不重复计数，DSP 仍单独统计。详细资源报告仍是核对依据。

`tb_expanded` 使用独立的标量乘法参考，每周期核对全部 15 个顶层的 valid 与完整输出，包含无效周期和暂停保持。覆盖全部 65,536 种权重对、全部 390,625 种合法八路 BG 向量（权重交错取边界值，并非二者的笛卡尔积）、20,000 个固定种子随机周期、`+512`、暂停期间复位以及流水中复位。初始复位保持超过 UNISIM 的 100ns 全局复位。

2026-11-05 验证：新增 15 个方案的行为模型与固定版本官方 UNISIM 模型各通过 **467,940 组有效事务**，并检查全部周期的 valid 与数据。原 10 个方案的行为回归通过 75,763 组事务。15 个新增顶层的原语展开 DSP 数均符合上表。结构展开不等同于 Vivado 综合，当前没有新增方案的 LUT/FF/Slice 实测结果。

没有实际 Vivado 结果时，不用仿真或 DSP 实例数推算 LUT、FF、Slice。当前沿用原 OOC 的 I/O 与时钟约束，之前发现的边界 hold 问题仍需在真实顶层或完善的时钟模型下复查；CSV 同时保留 setup/hold，存在负值不能宣称时序已收敛。

## 补齐 4/6/8/12/16 乘积表

新增 [dual_4x2_add.sv](dual_4x2_add.sv) 和 [dual_4x2_fabric.sv](dual_4x2_fabric.sv)，分别并行实例化两个对应的 4×2 单元，使用 2 DSP、每拍输出 16 个完整乘积。两路权重共享，八路 BG 和符号独立，不额外增加流水级。这一格的 Slice 必须测量整个组合顶层，不能用单个 4×2 的 Slice 乘二。

已有 `soft_2x2`、`pack_2x2`、`soft_3x2` 可提供前两行缺失的资源数据。`table` 组共 24 个顶层，包含五种同吞吐 soft 基线和所有表内已实现的纯 packing 候选；不包含单 PE 或混合 soft+DSP 的 hybrid 方案。沿用表头 2×N 的表示，对应 RTL 中 N×2（N 个 BG、两个权重）。

在服务器仓库根目录、已安装 Icarus Verilog 并加载 Vivado 环境后，一条命令完成表格测试和测量：

```sh
source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh"
bash dse/dsp_packing/run_table.sh 5.0
```

该入口依次运行表格脚本测试、原 10 个用例、原扩展 15 个用例和新增两个组合模块的行为仿真，再调用 Vivado 综合与布局布线，生成：

```text
dse/dsp_packing/out/xc7vx690tffg1761-2_5.0ns_route/table/summary.csv
dse/dsp_packing/out/xc7vx690tffg1761-2_5.0ns_route/table/comparison_table.md
```

也可以分开执行：

```sh
bash dse/dsp_packing/run_sim.sh behavioral tb_dual_4x2
vivado -mode batch -source dse/dsp_packing/sim_unisim.tcl -tclargs tb_dual_4x2
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs table 5.0 route
python3 dse/dsp_packing/compare_results.py \
  dse/dsp_packing/out/xc7vx690tffg1761-2_5.0ns_route/table/summary.csv \
  --format matrix --require-complete
```

表格每格选择输入数据中 Slice 最少的候选，并附上实际模块名、DSP 数、setup/hold 的明细。Reduce=(soft Slice−packing Slice)/soft Slice，负数原样保留，百分比按四舍五入保留一位。未通过 setup 的候选标记 †；hold 违例另行提示。资源最小候选的选择不代表时序已经通过。

`--require-complete` 要求 24 个候选的实际 Slice 都齐全，避免把缺少候选的结果误当完整比较。省略该参数可输出部分结果，缺测格标为“待测”。无法用整组 packing 匹配的吞吐标为“—”，混合配置不放入纯 packing 列。

已有 CSV 可重复传入以合并互不冲突的结果。旧 CSV 没有 `slice_sites` 时，脚本从同目录 `<case>/utilization_route.rpt` 的精确 `Slice` 行读取；不把 `Slice LUTs` 当成 Slice，也不估算组合资源。不同 part/周期或同一模块的冲突结果会报错。原 `compare_results.py summary.csv` 分组输出保持可用。

如果前一轮的原始组和 expanded 组结果已经齐全，可只实现新增两个顶层，再合并已有 CSV，节省重复运行时间（文件路径按实际保留位置调整）：

```sh
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs dual_4x2_add 5.0 route
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs dual_4x2_fabric 5.0 route
python3 dse/dsp_packing/compare_results.py \
  dse/dsp_packing/out/xc7vx690tffg1761-2_5.0ns_route/all/summary.csv \
  dse/dsp_packing/out/xc7vx690tffg1761-2_5.0ns_route/expanded/summary.csv \
  dse/dsp_packing/out/xc7vx690tffg1761-2_5.0ns_route/dual_4x2_add/summary.csv \
  dse/dsp_packing/out/xc7vx690tffg1761-2_5.0ns_route/dual_4x2_fabric/summary.csv \
  --format matrix --require-complete
```

复用时保留同一 part/周期且算术实现未变的结果；每个模块只选一轮测量，避免向脚本传入互相冲突的重复行。如果旧组只剩截图，无法自动恢复缺失的 Slice，需重新测量对应基线。

`tb_dual_4x2` 对新增两种组合分别使用独立标量参考，覆盖全部 65,536 种权重对、全部 5^8 种合法 BG 向量、随机符号/背压/气泡、暂停时复位及 +512。检查每个周期的完整 176 位结果与 valid，包括无效和暂停周期。

本次新增两种组合的行为与固定版本官方 UNISIM 仿真均通过，每种模型各核对每个顶层 467,940 组有效事务、476,200 个周期。表格脚本 6 项回归通过，24 个 table 顶层与表格候选映射一致；Tcl 控制流使用桩验证，不计作 Vivado 综合。记录见 [packing_table_validation.json](../../tests/dsp/packing_table_validation.json)。新增组合的资源值仍待服务器实际实现。

`dsp/` 下的三个固定后端各自只完成一种运算。

| 源文件 | 固定功能 |
|---|---|
| [dse_dsp_multiply.sv](dsp/dse_dsp_multiply.sv) | signed 25×18，E2 乘法寄存，E3 输出寄存 |
| [dse_dsp_multiply_add.sv](dsp/dse_dsp_multiply_add.sv) | E2 同时寄存乘积和 C，E3 计算乘积加 C |
| [dse_dsp_multiply_subtract.sv](dsp/dse_dsp_multiply_subtract.sv) | E2 同时寄存乘积和 C，E3 计算乘积减 C |

各后端直接实例化 DSP48E1，原语属性和控制端口均为固定常量。`DSE_BEHAVIORAL` 编译宏供轻量功能仿真选用等价行为模型。Vivado 综合和 UNISIM 仿真使用默认的硬原语分支。

## Vivado

从仓库根目录运行。单独复制目录时，把命令中的脚本路径换成实际路径。

```sh
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs all 5.0 synth
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs hybrid_3x2 5.0 route
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs overpack_a_dsp_sub 5.0 route
```

参数顺序为 `case|all|expanded|table period_ns synth|route [part]`。默认全跑、5ns、仅综合。用相同 part、周期和 I/O 延迟预算分别做 OOC 综合。每个用例检查 DSP48E1 实例数量，若不符则报错。产物位于 `out/<part>_<period>ns_<stage>/<selection>/`。

- `summary.csv` 含产品数、DSP48E1、LUT、FF、CARRY4、SRL 和最差 setup/hold slack。LUT 与 FF 列为匹配 primitive 的实例数。正式的 Slice LUT/寄存器利用率见各自的利用率报告。
- 各用例目录有 utilization、timing、XDC、DCP。选择 `route` 时还包含布线结果和 DRC。
- 比较四路时用 `soft_2x2` 对 `pack_2x2`。比较六路时以 `hybrid_3x2` 为同 DSP 数对照。对 LUT、FF 分别计算 `overpack − hybrid`，同一时序约束下才有可比性。
- 纯逻辑四路用例的综合结果应优先于 `4 × soft_1x1`，因为并行实例可以共享寄存器和输入逻辑。报告同时保留单 PE 数据供参考。
- `synth` 的 slack 用于筛选，时序判定看 `route`。这些结果描述实验单元，完整阵列的共享、布线和 Fmax 另测。

GUI 使用时，将目标方案的 `.sv` 和 `dsp/` 下三个 `.sv` 加为 Design Source，直接选方案名为顶层，例如 `overpack_a_dsp_sub`。使用同一份 XDC 或用批处理脚本生成。测试台 `tb_packing.sv` 加为 Simulation Source。

此次拆分替换了原来的 `packing.sv` 和参数化顶层 `dsp_packing_dse`。批处理命令、端口名和每路乘积的位序保持一致。重构后的 LUT、FF、Slice 和时序数据应重新综合实现后测量，已有报告属于旧版实现。

## 布线后功耗估算

`run_table.sh` 在生成资源表后调用 Vivado `report_power`。已有 `summary.csv` 和对应的 `<case>/route.dcp` 时，可直接补跑功耗，无需重新实现或运行功能仿真。目录参数也接受单用例、`expanded` 或 `all` 的布线结果。

```sh
out=dse/dsp_packing/out/xc7vx690tffg1761-2_5.0ns_route/table
vivado -mode batch -source dse/dsp_packing/run_power.tcl -tclargs "$out"
```

`<case>/power_route.rpt` 保存完整报告及各类资源的功耗分解。`power_summary.csv` 汇总每个候选的动态、静态和总片上功耗（W），并保留原始 setup/hold slack。`dynamic_pj_per_product` 按 `动态功耗(W) × 周期(ns) × 1000 / 每拍乘积数` 折算，假设每拍都接收一组有效输入；存在时序违例的行不能代表该频率下的可实现能效。

默认使用布线后 vectorless 估算，时钟来自 DCP，`rst=0`、`ce=1`、`in_valid=1`，其余输入使用默认 12.5% 翻转率和 0.5 静态概率。该设定用于统一活动假设下的 PE 初筛。OOC 结果只覆盖当前实验边界，能量精度受 Vivado 文本报告精度限制。BSC 工作负载的功耗比较需要用同一 BG/权重轨迹生成的 SAIF；板级实测需要测量供电轨。

## 数值和流水线合同

- 每行输入 `d` 为补偿后的 3bit BG 幅值，合法范围 0～4，`token_sign` 独立指示最终取反。每列 `w` 为 signed INT8，低位为第 0 列。输出按 `(row * COLS + col) * 11` 的低位优先次序，每项 signed 11bit。
- packing 的内部 10bit 槽容纳 (d(w_0+128)\in[0,1020]) 或 (dw_1\in[-512,508])。恢复 token 符号后，((-4)(-128)=512)，因此外部乘积为 11bit。
- 统一流水线为 E1 输入寄存、E2 M/修正项寄存、E3 P、E4 输出寄存。E1 采样，E4 沿后可读，连续 `ce=1` 时每拍一组。同步复位优先于 `ce`，`ce=0` 保持数据与 valid。`in_valid=0` 插入气泡。
- 实验从补偿后的 BG 开始，止于乘积。完整 accelerator 的 BG 补偿前端、位权移位、ACC32、BRAM 和调度位于该比较边界之外。

## 两个精确重叠布局

令 `u0 = w0 + 128`，全部移位量均为常量。

| 布局 | signed 25bit A | signed 18bit B | 按起始位排序的输出槽 | 各槽重算低位宽 |
|---|---|---|---|---|
| A | `d0 + (d1<<5) + (d2<<21)` | `u0 + (w1<<10)` | 0, 5, 10, 15, 21, 31 | 0, 5, 5, 5, 4, 0 |
| B | `u0 + (w1<<17)` | `d0 + (d1<<4) + (d2<<14)` | 0, 4, 14, 17, 21, 31 | 0, 6, 0, 7, 6, 0 |

每个低位残差只计算 `(d * w) mod 2^K`，用选择、固定移位和有限位宽加法。设 R 为左移后的残差之和，S 为所有负乘积的符号补偿位之和。fabric 与 DSP add 方案都得到 `Pclean = A*B + (S−R)`，再切各高位并拼回残差。布局 B 的两段残差在 bit 21～23 相交，RTL 在组装 R 时使用加法。布局 A 的残差位置互不相交，可直接拼接。

DSP subtract 方案仅对布局 A 使用 `P=A*B−R`，让原语完成宽字减法。片外用三个局部增量修复有符号字段的借位，避免生成宽字 `S−R`。该例使用 OPMODE `0110101`、ALUMODE `0001` 与 CARRYIN `1`。DSP 内 MREG 和 CREG 都为 1，因此乘积与修正量在后级 ALU 对齐。

对照 [FlightVGM 图 6、7](https://nicsefc.ee.tsinghua.edu.cn/%2Fnics_file%2Fpdf%2F2e901c38-ecfa-48a9-ab60-84b3d4182048.pdf) 的减残差思路。原语控制与数据通路见 [AMD UG479](https://docs.amd.com/v/u/en-US/ug479_7Series_DSP48E1)。

## 功能仿真

```sh
iverilog -g2012 -s tb_packing -o /tmp/packing_dse.vvp \
    -DDSE_BEHAVIORAL dse/dsp_packing/dsp/*.sv dse/dsp_packing/*.sv
vvp /tmp/packing_dse.vvp
vivado -mode batch -source dse/dsp_packing/sim_unisim.tcl
```

测试台明确实例化十个固定模块，并与独立标量乘法模型比较。覆盖三路 BG 的所有合法幅值组合、每列权重对另一列 `-128` 的组合、随机 signed INT8、符号翻转、气泡、暂停、流水中复位及 `+512`。

拆分版使用 Icarus Verilog 12.0 验证。行为模型和项目固定版本的官方 UNISIM 功能模型分别通过 75,763 组有效事务，每组核对十个用例。UNISIM 源文件来自 XilinxUnisimLibrary 提交 `1c8e05f`，与 `tests/dsp/vendor_sources.json` 中的 SHA-256 一致。重构过程还将新版十个模块与旧版 `34b0117` 逐拍比较，检查 valid 和全部乘积输出，包含复位、暂停及无效周期。此轮交付环境未运行 Vivado 综合与布线。
