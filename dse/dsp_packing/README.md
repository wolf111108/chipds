# VC709 DSP packing DSE

独立的乘法实验。目标器件为 VC709 的 Virtex-7 XC7VX690T，Vivado part 为 `xc7vx690tffg1761-2`。基于 chipds `docs/bsc-dsp-v2-spec` 的 `3442a96`。本目录可以单独复制运行。

当前生产核心位于 `rtl/dsp`，执行 2×2 packing、位权移位与四路累加。这里将对比边界统一在 **BG 幅值与权重输入 → 完整有符号乘积输出**。2×2 参考保留生产版偏置与借位修正的算术，使用本实验统一的寄存边界，资源报告应按本实验边界解释。

| 综合用例 | 乘积/拍 | 预期 DSP48E1 | 运算分工 |
|---|---:|---:|---|
| `soft_1x1` | 1 | 0 | 单逻辑 PE，资源参考 a |
| `soft_2x2` | 4 | 0 | 四路逻辑 PE，可共享输入寄存器 |
| `pack_2x2` | 4 | 1 | 10bit 无重叠槽，片外去偏置和借位修正 |
| `soft_3x2` | 6 | 0 | 六路逻辑 PE |
| `hybrid_3x2` | 6 | 1 | 同一个 2×2 packing 再加两个逻辑 PE |
| `overpack_a_fabric` | 6 | 1 | 布局 A，修正加法放在 fabric |
| `overpack_a_dsp_add` | 6 | 1 | 布局 A，DSP 实现 M+C，C 为符号补偿减残差 |
| `overpack_a_dsp_sub` | 6 | 1 | 布局 A，DSP 实现 M−C，C 为拼接残差，片外局部补借位 |
| `overpack_b_fabric` | 6 | 1 | 布局 B，修正加法放在 fabric |
| `overpack_b_dsp_add` | 6 | 1 | 布局 B，DSP 实现 M+C |

## Vivado

从仓库根目录运行。单独复制目录时，把命令中的脚本路径换成实际路径。

```sh
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs all 5.0 synth
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs hybrid_3x2 5.0 route
vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs overpack_a_dsp_sub 5.0 route
```

参数顺序为 `case|all period_ns synth|route [part]`。默认全跑、5ns、仅综合。用相同 part、周期和 I/O 延迟预算分别做 OOC 综合。每个用例检查 DSP48E1 实例数量，若不符则报错。产物位于 `out/<part>_<period>ns_<stage>/<case-or-all>/`。

- `summary.csv` 含产品数、DSP48E1、LUT、FF、CARRY4、SRL 和最差 setup/hold slack。LUT 与 FF 列为匹配 primitive 的实例数。正式的 Slice LUT/寄存器利用率见各自的利用率报告。
- 各用例目录有 utilization、timing、XDC、DCP。选择 `route` 时还包含布线结果和 DRC。
- 比较四路时用 `soft_2x2` 对 `pack_2x2`。比较六路时以 `hybrid_3x2` 为同 DSP 数对照。对 LUT、FF 分别计算 `overpack − hybrid`，同一时序约束下才有可比性。
- 纯逻辑四路用例的综合结果应优先于 `4 × soft_1x1`，因为并行实例可以共享寄存器和输入逻辑。报告同时保留单 PE 数据供参考。
- `synth` 的 slack 用于筛选，时序判定看 `route`。这些结果描述实验单元，完整阵列的共享、布线和 Fmax 另测。

GUI 使用时，将 `packing.sv` 加为 Design Source、选 `dsp_packing_dse` 为顶层。参数组合见 `run_dse.tcl` 的 `cases` 表。务必设 `HARD=1`，默认 `HARD=0` 用于行为仿真。使用同一份 XDC 或用批处理脚本生成。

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
    dse/dsp_packing/packing.sv dse/dsp_packing/tb_packing.sv
vvp /tmp/packing_dse.vvp
vivado -mode batch -source dse/dsp_packing/sim_unisim.tcl
```

测试台并行比较十个用例与独立标量乘法模型。覆盖三路 BG 的所有合法幅值组合、每列权重对另一列 `-128` 的组合、随机 signed INT8、符号翻转、气泡、暂停、流水中复位及 `+512`。

交付验证使用 Icarus Verilog 12.0。行为模型和项目固定版本的官方 UNISIM 功能模型分别通过 75,763 组有效事务，每组核对十个用例。UNISIM 源文件来自 XilinxUnisimLibrary 提交 `1c8e05f`，与 `tests/dsp/vendor_sources.json` 中的 SHA-256 一致。Vivado 综合与布线需要在安装 Vivado 的环境运行，当前没有实测 LUT、FF 或时序结果。
