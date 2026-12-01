# 300 MHz 裸核布线：WNS −4.640 ns，40.7 % 端点失败，补救轮两侧均恶化（`d0cf23d`）

> 记录时间：2026-12-02 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`d0cf23d`** `exp/v2-minimal-sparse-gemm-300mhz`（**RTL 与 200 MHz 对照逐字节相同**，仅改脚本与说明）
> 脚本：`bash v2/scripts/route_standalone_core.sh --window-snapshot --300mhz --postroute-opt`
> 工具：Vivado v2018.3 build 2405991
> 对照：[`gate_snapshot_200m_3f25e4e`](../gate_snapshot_200m_3f25e4e/README.md)（同 RTL，5.000 ns）

---

## 结论先行

**300 MHz（3.333 ns）在 VC709 上不可实现。WNS −4.640 ns，最差数据通路 7.681 ns 已是目标周期的 2.30 倍；
269,589 个时序端点中有 109,620 个（40.66 %）setup 失败。布线完整、无错误、脉宽全过，
`--postroute-opt` 让 setup 与 hold 同时恶化。**

| 指标 | **首次布线（baseline）** | **补救后（postopt）** | 变化 |
| --- | ---: | ---: | ---: |
| `stage.txt` | `routed_timing_failed` | `routed_timing_failed` | — |
| WNS | **−4.640** | **−5.305** | 恶化 0.665 |
| TNS | −132,203.266 | −132,441.250 | 恶化 238 |
| setup 失败端点 / 总端点 | **109,620 / 269,589（40.66 %）** | 109,617 / 269,589 | 基本不变 |
| WHS | **−1.409** | **−1.409** | 不变 |
| THS | −5.724 | **−74.124** | **恶化 13.0×** |
| hold 失败端点 | 17 | **91** | **恶化 5.4×** |
| WPWS / 脉宽失败 | 0.898 / 0 | 0.898 / 0 | ✓ |
| 可布 / 已布通 / 路由错误 | **148,160 / 148,160 / 0** | 148,171 / 148,171 / 0 | 0 错误 |
| DRC error | 0 | 0 | ✓ |
| Slice LUT | 96,396（22.25 %） | 96,402（22.25 %） | +6 |
| Slice FF | 111,407（12.86 %） | 111,407（12.86 %） | 0 |
| Block RAM Tile | 320（21.77 %） | 320（21.77 %） | 0 |
| DSP48E1 | 340（9.44 %） | 340（9.44 %） | 0 |

**与 200 MHz 同 RTL 对照（5.000 ns，`gate_snapshot_200m_3f25e4e/snapshot`）**

| 指标 | 5.000 ns | **3.333 ns** | 差值 |
| --- | ---: | ---: | ---: |
| WNS | −2.514 | **−4.640** | **−2.126** |
| TNS | −3,374.877 | **−132,203.266** | 39.2× |
| setup 失败端点 | 10,085 | **109,620** | 10.87× |
| WHS | −1.410 | −1.409 | +0.001 |
| hold 失败端点 | 2 | 17 | +15 |
| 可布网络 | 147,700 | 148,160 | +460 |
| Slice LUT | 80,247（18.53 %） | 96,396（22.25 %） | **+16,149（+20.1 %）** |
| Slice FF | 110,980（12.81 %） | 111,407（12.86 %） | +427 |

**引用限制**：这是裸核 OOC 结果，不含板级时钟树与 IO 寄存器；**不能据此推断板级顶层的 300 MHz 表现**。
`rc=1` 是脚本的约定（时序未收敛即非零），不是脚本失败。

---

## 一、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `d0cf23d`（`source_revision.txt`，无未提交的 `v2/rtl`、`v2/impl`、`v2/scripts` 改动） |
| 与 200 MHz 对照的差异 | 仅 `v2/scripts/route_standalone_core.sh` 新增 `--300mhz`（`period_ns=3.333`）、`v2/impl/repair_core_hold.tcl` 复核检查点周期、`v2/impl/README.md` 说明 |
| 顶层 | `v2_gemm_core` |
| generics | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2 IA_WINDOW_WRITE=1` |
| 宏定义 | `V2_SOFT16_PLANE V2_ACC_SNAPSHOT V2_BARE_L64_WRITE_BUFFERS` |
| 时钟 | **3.333 ns（300 MHz）**，`set_clock_uncertainty 0.200`（沿用 200 MHz 对照） |
| OOC 端口延迟 | max 1.000 ns / min 0.000 ns（`core_ooc.xdc`，随证据归档） |
| 实现脚本 | `v2/impl/route.tcl`、`setup_endpoints.tcl`、`report_snapshot_paths.tcl` |
| 补救轮 | `v2/impl/repair_core_hold.tcl`，directive `ExploreWithHoldFix`，8 线程 |
| 线程（首次） | 4 |
| 主机 / 墙钟 | `gpupro6000c`，22:07:35 → 00:30:34（**2 h 23 min**，含补救轮） |
| 退出码 | **1**（= 时序未收敛，属常态） |

### 周期约束的双重核实

```
core_ooc.xdc:4:  create_clock -name core_clk -period 3.333 [get_ports clk]
core_ooc.xdc:5:  set_clock_uncertainty 0.200 [get_clocks core_clk]
core_ooc.xdc:7:  set_input_delay  -clock core_clk -max 1.000 $data_inputs
core_ooc.xdc:8:  set_input_delay  -clock core_clk -min 0.000 $data_inputs
core_ooc.xdc:9:  set_output_delay -clock core_clk -max 1.000 [all_outputs]
core_ooc.xdc:10: set_output_delay -clock core_clk -min 0.000 [all_outputs]
```

`config.txt` 同时记录 `period_ns=3.333`、`window_profile=snapshot`；
`postroute/config.txt` 记录 `period_ns=3.333`、`directive=ExploreWithHoldFix`，与首次布线一致。

---

## 二、阶段演进：setup 在 `route_design` 阶段塌陷

| 阶段 | WNS | TNS | setup 失败 | WHS | THS | hold 失败 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_design` | −0.854 | −67.757 | 277 | −0.330 | −3,064.900 | 61,031 |
| `place_design` | −2.448 | −55,714.020 | 67,441 | −1.944 | −21,647.717 | 80,087 |
| `phys_opt_design` | −2.361 | −59,372.957 | 70,248 | −1.944 | −23,389.188 | 81,295 |
| **`route_design`** | **−4.640** | **−132,203.266** | **109,620** | **−1.409** | **−5.724** | **17** |

**两件事同时发生**：

1. **setup 在布线阶段从 −2.361 掉到 −4.640**（TNS 从 −59k 涨到 −132k）。逻辑级数没变，
   是布线器为了修 hold 而牺牲 setup 的走线（见第三节的时钟 DCD 数据）。
2. **hold 在布线阶段从 81,295 条修到 17 条**（THS −23,389 → −5.724）。这个"成果"的代价就是第 1 点。

这与 200 MHz 的 `3f25e4e` 观察完全同构：`route_design` 耗时 **1 h 21 min 08 s**（200 MHz 那次是 1 h 13 min 52 s），
即布线器确实在做"用绕线换 hold"。

---

## 三、关键路径：同一根 fo=64 共享地址网络，setup 与 hold 同时失败

### 首次布线最差（`routed_setup_internal.rpt`，−4.640 ns）

```
Source:      partial_pending_reg/C
Destination: u_mm_tile_frontend/g_lane[13].g_present.u_mm_tile_ram_act/memory_reg_1/ADDRBWRADDR[13]
Data Path Delay: 7.681 ns  (logic 0.730 ns = 9.50 %  |  route 6.951 ns = 90.50 %)
Logic Levels: 5
DCD 1.993 ns  (5.326 − 3.333)   SCD 1.567 ns
```

数据通路 **7.681 ns = 目标周期的 2.30 倍**，其中 **90.50 % 是走线**。

### 补救后最差（`postroute/postopt_setup.rpt`，−5.305 ns）

```
Source:      FSM_sequential_core_cs_reg[0]/C
Destination: u_mm_tile_frontend/g_lane[13].g_present.u_mm_tile_ram_act/memory_reg_0/ADDRBWRADDR[8]
Data Path Delay: 8.224 ns  (logic 0.761 ns = 9.25 %  |  route 7.463 ns = 90.75 %)
DCD 1.869 ns   SCD 1.567 ns
```

起点从 `partial_pending_reg` 换成 FSM 状态寄存器，但**终点仍是同一族 `g_lane[13]/…/ADDRBWRADDR`**，
走线占比仍是 90.7 %。

### 输入侧同样失败

`routed_setup_input.rpt`：−3.679 ns，`rst → g_lane[13]/…/memory_reg_1/ADDRBWRADDR[13]`，
7.272 ns 中走线 6.765 ns（93.0 %）。**同一个终点**。

### hold 侧终点是同一个网络

补救后 91 条 hold 失败按起点分组：

| 起点 | 条数 |
| --- | ---: |
| `compute_bank[9]` | **64** |
| `compute_bank[5]` | 11 |
| `compute_bank[6]` | 4 |
| `compute_bank[3]` | 4 |
| `compute_bank[8]` | 3 |
| `rst` | 2 |
| `compute_bank[4]` | 2 |
| `compute_bank[22]` | 1 |

其中 64 条 `compute_bank[9]` 全部指向 `u_mm_tile_ram_act/memory_reg_*/ADDRBWRADDR[13]`。
最差 hold 是 `rst → drain_done_reg/D`（−1.409，走线 0.510 ns 占 93.4 %）。

**结论**：`ADDRBWRADDR` 这根跨 16 lane × 4 bank 的共享地址网络在 3.333 ns 下 **setup 与 hold 双向违约**，
是单一物理瓶颈，不是逻辑级数问题（5 级逻辑只占 9.5 %）。

---

## 四、快照寄存器银行在 3.333 ns 下开始违例（新发现）

`matched_drain_registers = 32768`（与代码推算一致），但四向路径报告不再全为零：

| 报告 | 首次布线 | 补救后 | 200 MHz（`9ca27d5`） |
| --- | ---: | ---: | ---: |
| `snapshot_setup_to_bank.rpt` | **20** | **20** | 0 |
| `snapshot_setup_from_bank.rpt` | **20** | **20** | 0 |
| `snapshot_hold_to_bank.rpt` | **10** | **1** | 0 |
| `snapshot_hold_from_bank.rpt` | 0 | 0 | 0 |

此前 `9ca27d5` / `3f25e4e` 得出的「快照银行本身不在关键路径上、0 违例」**只在 5.000 ns 下成立**，
不能外推到 300 MHz。补救轮把 `hold_to_bank` 从 10 条压到 1 条（唯一改善项），但 setup 侧 20+20 未动。

---

## 五、补救轮（`ExploreWithHoldFix`）净效果为负

| 指标 | baseline | postopt | 判定 |
| --- | ---: | ---: | --- |
| WNS | −4.640 | **−5.305** | ✗ 恶化 0.665 |
| TNS | −132,203.266 | −132,441.250 | ✗ 恶化 238 |
| THS | −5.724 | **−74.124** | ✗ 恶化 13.0× |
| hold 失败 | 17 | **91** | ✗ 恶化 5.4× |
| `snapshot_hold_to_bank` | 10 | 1 | ✓ 唯一改善 |
| LUT / FF / BRAM / DSP | 96,396 / 111,407 / 320 / 340 | 96,402 / 111,407 / 320 / 340 | — |

WHS 数值本身没变（−1.409 → −1.409），但**失败条数从 17 涨到 91**，说明补救把原本勉强通过的路径推到了违约，
同时又新增了 `compute_bank[9] → ADDRBWRADDR` 的 64 条。这与 AGENTS.md §7.7 记录的
「`--postroute-opt` 对输入 hold 无效、会抬高 setup」在 300 MHz 下再次得到印证。

---

## 六、自洽校验

| 检查 | 结果 |
| --- | --- |
| `period_ns` 三处一致 | `config.txt`、`core_ooc.xdc`、`postroute/config.txt` 均为 3.333 ✓ |
| 布通完整性 | 148,160 / 148,160 与 148,171 / 148,171，**0 路由错误** ✓ |
| DRC error | 0（warning：CFGBVS-1 ×1、DPIP-1 ×680、RTSTAT-10 ×1；advisory：AVAL-4 ×340）✓ |
| 脉宽 | WPWS 0.898 / 0 失败 ✓ |
| `summary.csv` 与 `timing_overview.txt` | 两组数字逐位相同 ✓ |
| `postroute/summary.csv` 的 baseline 行 | 与 `summary.csv` 逐位相同 ✓ |
| 最差路径归因 | setup/hold 终点均为 `ADDRBWRADDR`，走线占比 >90 % ✓ |
| 快照银行计数 | `matched_drain_registers=32768`，四向报告违例数按 `Slack (VIOLATED)` 逐条计数 ✓ |
| 阶段 WNS 单调性 | −0.854 → −2.448 → −2.361 → −4.640，`phys_opt` 略好于 `place`（正常）✓ |
| 端点数守恒 | 各阶段总端点 268,743 → 269,577 → 269,589（布线后新增 12 个 sync cell）✓ |
| 与 200 MHz 的资源差 | LUT +16,149 与 `physopt_util`→`routed_util` 的增量一致 ✓ |

---

## 七、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| 脚本没有真正用 3.333 ns | `config.txt`、`core_ooc.xdc`、`postroute/config.txt` 三处均为 `3.333`；Vivado 报告的 `Requirement: 3.333ns` |
| RTL 新增逻辑导致 setup 变差 | 提交只改 3 个脚本/说明文件，`v2/rtl` 与 200 MHz 对照逐字节相同 |
| 布线不完整或拥塞导致 | 148,160/148,160 全通、0 路由错误、DRC 0 error、脉宽 0 失败 |
| 是逻辑级数太深 | 最差路径 7.681 ns 中逻辑仅 0.730 ns（9.5 %），5 级 |
| 周期压缩是唯一原因 | 部分成立：1.667 ns 的周期损失解释了 −2.126 ns 恶化中的大部分，但布线阶段的 hold 修复额外贡献了 −2.279 ns（−2.361 → −4.640） |
| hold 与周期无关 | 成立：WHS −1.410 → −1.409 几乎不变；失败的**条数**变化来自布线器余量策略 |
| 快照银行可以忽略 | **不成立**：setup 20+20、hold 10 违例，此前 5 ns 的「0 违例」不能外推 |
| 补救轮能改善 setup | 不成立：−4.640 → −5.305 |
| 补救轮能改善 hold | 不成立：17 → 91 条（THS −74.124） |
| 可以宣称 300 MHz 可用 | 不能，见「引用限制」 |

---

## 八、与其它实验的关系

| 实验 | 周期 | 变的东西 | 关键结论 |
| --- | ---: | --- | --- |
| [`soft16_l64_a4d9244`](../soft16_l64_a4d9244/README.md) | 5.000 | 窄口板级寄存顶层 | 通过：WNS +0.146 / WHS 0.000 |
| [`gate_snapshot_200m_9ca27d5`](../gate_snapshot_200m_9ca27d5/README.md) | 5.000 | 宽 IA + 快照裸核（修前） | setup −0.041/4，hold −0.436/65 |
| [`gate_snapshot_200m_3f25e4e`](../gate_snapshot_200m_3f25e4e/README.md) | 5.000 | 同上 + hold 修复提交 | setup −2.514/10,085，hold −1.410/2 |
| `registered_window_200m_a6c094b` | 5.000 | 板级寄存顶层 | snapshot +0.005（脆弱通过） |
| **本轮 `d0cf23d`** | **3.333** | **周期收紧到 300 MHz，RTL 未变** | **WNS −4.640 / 109,620 失败；补救后 −5.305 / hold 91** |

**不能把 200 MHz 的任何「通过」结论外推到 300 MHz**：同一 RTL 在同一器件上，
把周期从 5.000 改到 3.333 就让 40.66 % 的端点失败，并让快照银行从 0 违例变成 40 条违例。

---

## 九、文件清单

### 顶层（33 文件）

| 文件 | 内容 |
| --- | --- |
| `config.txt`、`core_ooc.xdc`、`source_revision.txt`、`stage.txt` | 运行条件（generics / 宏 / 3.333 ns 约束 / commit / 阶段） |
| `summary.csv` | 首次布线的 WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `timing_overview.txt` | 脚本汇总的首次 + 补救结果与六份分类报告首行 |
| `snapshot_bank.txt` | `matched_drain_registers=32768` |
| `route_status.rpt` | 布通计数（148,160 / 148,160，0 错误） |
| `routed_timing.rpt`、`routed_util.rpt`、`routed_hierarchy.rpt`、`routed_fanout.rpt` | 时序汇总、资源、层次、扇出 |
| `routed_{setup,hold}_{internal,input,output}.rpt` | 分类报告（setup 三个方向全违例；hold 仅 input 违例） |
| `routed_drc.rpt` | DRC 明细（0 error） |
| `opt_*`、`placed_*`、`physopt_*` | 各阶段时序与资源（用于第二节的阶段演进表） |
| `snapshot_{setup,hold}_{to,from}_bank.rpt` | 快照银行四向路径（setup 20+20，hold 10+0） |
| `routed_setup_endpoints.head.tsv` | **完整端点表的前 20 行**（完整表 109,621 行 / 14,032,488 B，见下） |
| `postroute_vivado.log` | 补救轮日志 |

### `postroute/`（16 文件）

`summary.csv`（baseline / postopt 两行）、`config.txt`（`period_ns=3.333`、`ExploreWithHoldFix`）、
`{baseline,postopt}_hold.tsv`、`{baseline,postopt}_{route,timing}.rpt`、`postopt_setup.rpt`、
`postopt_util.rpt`、`postopt_hold.rpt`，以及 `snapshot_{setup,hold}_{to,from}_bank.rpt` 与 `snapshot_bank.txt` 的补救后版本。

### 未归档

| 文件 | 大小 | 原因 |
| --- | ---: | --- |
| `routed_setup_endpoints.tsv` | **14,032,488 B / 109,621 行** | 仅保留前 20 行（`routed_setup_endpoints.head.tsv`）；完整表由复现命令重建 |
| `v2_gemm_core_routed.dcp` | 74,003,679 B | DCP 从不入库 |
| `v2_gemm_core_physopt.dcp` | 57,368,534 B | 同上 |
| `vivado.log` | 1,434,788 B | 被 `.gitignore` 忽略；关键内容已在 `postroute_vivado.log` 与各 `.rpt` |
| `timing_evidence.tar.gz` | 1,104,563 B | 内容与上述归档文件重复 |

---

## 十、复现命令

```bash
cd /home/lfwang/lrn/chipds
git fetch origin
git switch exp/v2-minimal-sparse-gemm-300mhz        # d0cf23d
source /usr/share/Modules/init/bash
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh   # vivado v2018.3

bash v2/scripts/route_standalone_core.sh --window-snapshot --300mhz --postroute-opt
# 省略输出目录时会在 build/ 下新建 window-snapshot-l64-3.333ns-XXXXXXXX
# 产物：stage.txt / summary.csv / routed_*.rpt / postroute/ / timing_evidence.tar.gz
echo $?   # 1 = 时序未收敛（常态，不是脚本失败）
```

单 ACC 对照把 `--window-snapshot` 换成 `--window-serial`。
`--300mhz` 与 `--postroute-opt` 可独立使用：前者只改周期（综合、布局、布线、补救轮全程传递并复核），
后者只在 `stage.txt == routed_timing_failed` 时触发一轮 `ExploreWithHoldFix`。
