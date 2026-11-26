# soft16 64 路裸核的 hold 修复尝试（`4cf082f`）

EN: Raw Vivado reports for a post-route hold-repair attempt on the standalone
    soft16/L64 checkpoint. `phys_opt_design -directive
    ExploreWithAggressiveHoldFix` under the unchanged original OOC budget fixes
    388 of 7,719 hold endpoints, leaves WHS at -0.761 ns, and pushes setup from
    +0.005 ns to -0.645 ns with 132 failing endpoints. No new checkpoint was
    written. Files are unedited tool output.
CN: 对裸核 soft16/L64 已布线检查点做一次 hold 修复尝试的原始报告。在**未改动**原 OOC
    端口预算的前提下，`phys_opt_design -directive ExploreWithAggressiveHoldFix`
    修掉 7,719 个 hold 失败端点中的 388 个，WHS 仍为 −0.761 ns，同时把 setup 从
    +0.005 ns 推到 −0.645 ns（132 个失败端点）。未写出新检查点。文件为工具原始输出。

## 结论先行

| 项 | baseline（原始 routed DCP） | postopt（`ExploreWithAggressiveHoldFix`） | 判定 |
| --- | ---: | ---: | --- |
| WNS | +0.005 | **−0.645** | **恶化 0.650** |
| TNS / setup 失败端点 | 0.000 / **0** | −27.854 / **132** | 由通过转为失败 |
| **WHS** | **−0.761** | **−0.761** | **0.000，最差路径未动** |
| THS / hold 失败端点 | −3,894.186 / **7,719** | −3,742.585 / **7,334** | 仅减 385（5.0 %） |
| 脉冲宽度 | +1.732 / 0 | +1.732 / 0 | 无变化 |
| 布线 | 107,592 / 107,592，0 错误 | 108,374 / 108,374，0 错误 | 多 782 个 net，仍全通 |
| 新检查点 | — | **未写出** | 脚本按设计 `error` 退出（exit 1） |

**该修复方向在数学上不成立**：`cfg_col[0]` → `scales_reg` 写地址这条最差路径即使把
**全部走线延迟降为 0**，slack 仍是 **−1.271 ns**（详见下文算术）。Vivado 自己的优化统计也
承认 `LUT1 and ZHOLD Insertion` 的 **`WHS Gain = 0.000 ns`**。

## 运行条件

| 项 | 值 |
| --- | --- |
| 输入检查点 | `build/soft16-core-l64-hEHgTdX5/v2_gemm_core_routed.dcp`（58 MB） |
| 检查点 SHA256 | `69566c6a23eb76233e77806d412d35b261467df633c8bdd5cfe33a5b0fc91f07` |
| 检查点来源 | 源码 `aa195d0`，`bash v2/scripts/route_standalone_core.sh` |
| 修复脚本 | `v2/impl/repair_core_hold.tcl`（源码 `4cf082f`），依赖 `v2/impl/setup_endpoints.tcl` |
| 命令 | `vivado -mode batch -source v2/impl/repair_core_hold.tcl -tclargs build/soft16-core-l64-hEHgTdX5/v2_gemm_core_routed.dcp build/soft16-core-l64-holdfix` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 器件 | `xc7vx690tffg1761-2` |
| 时钟 | `core_clk` 5.000 ns，`set_clock_uncertainty 0.200`（约束原样沿用，未改一行） |
| 端口预算 | 输入 `-max 1.000 / -min 0.000`，输出 `-max 1.000 / -min 0.000`（原样） |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-27 00:15–00:43（`phys_opt_design` 自身 27 分 45 秒） |
| 输出目录 | `build/soft16-core-l64-holdfix/` |

`baseline` 行与 `../soft16_l64_ooc_a4d9244/` 的 routed 结果**逐位相同**
（+0.005 / −0.761 / 7,719 / 107,592），因此本次 baseline 是可直接对照的复现。

## 优化器自己的统计（`vivado.log` 原文）

```
|  Optimization               |  WHS Gain (ns)  |  THS Gain (ns)  |  Added LUTs  |  Added FFs  |  Optimized Nets  |  Elapsed   |
|  LUT1 and ZHOLD Insertion   |          0.000  |        151.601  |         391  |          0  |             391  |  00:27:45  |
|  Total                      |          0.000  |        151.601  |         391  |          0  |             391  |  00:27:45  |
```

即：插入 391 个 LUT1（ZHOLD 保持缓冲），**WHS 收益 0.000**，只改善了 THS 总和。

## 为什么 WHS 不动：端口预算决定的算术

`postopt_hold.rpt` 最差路径 `cfg_col[0]` → `g_row_drain.u_row_drain/g_lane[0].scales_reg_0_3_0_5/RAMA/WADR0`：

```
Requirement            0.000 ns   (input delay 0.000，同沿检查)
Data Path Delay        0.510 ns   (logic 0.000 ns 0 %，route 0.510 ns 100 %)
Logic Levels           0
Clock Path Skew        0.537 ns   (DCD 0.537 − SCD 0.000 + CPR 0.000)
Clock Uncertainty      0.235 ns   (UU 0.200 + TSJ 0.071)
RAMD32 hold time       0.499 ns   (Hold_ramd32_CLK_WADR0)
required = −1.271 ns , arrival = 0.510 ns , slack = −0.761 ns
```

三项固定开销 **0.537 + 0.235 + 0.499 = 1.271 ns** 全部与走线无关：

| 来源 | 数值 | 能否在裸核内消除 |
| --- | ---: | --- |
| RAMD32 `WADR0` 固有保持时间 | 0.499 ns | 否，器件物理 |
| 时钟不确定度（`UU 0.200` + `TSJ 0.071`） | 0.235 ns | 否，需改约束 |
| DCD − SCD | 0.537 ns | 否，**OOC 建模产物** |

第三项是主因：输入端口 `SCD = 0`（裸端口没有上游时钟延迟），而目标 FF 的 `clk` 网络有
0.537 ns 插入延迟。真实上游 launch 触发器同样带约 0.54 ns 时钟延迟，这一项本不该计入。
Vivado 同时报出 `WARNING: [Timing 38-242] The property HD.CLK_SRC of clock port "clk" is
not set. In out-of-context mode, this prevents timing estimation for clock delay/skew`，
正是这处 OOC 估计偏差。

结论：在 `set_input_delay -min 0.000` 下，这 2,048 个 `scales_reg` 写地址违例**不可修**。
工具也识别到了这一点，把这批 net 从 ZHOLD 优化中排除（`WHS Gain 0.000`）。

## 按终点归类（`baseline_hold.tsv` vs `postopt_hold.tsv`，全量 7,719 / 7,334 条）

| 终点类别 | 主要起点 | baseline | postopt | Δ |
| --- | --- | ---: | ---: | ---: |
| **scales RAM 写地址**（`RAMD32 WADR0/ADR0`） | `cfg_col[0]`、`cfg_col[1]` | **2,048** | **2,048** | **0** |
| **scales RAM 数据/使能**（`RAMD32` I 端口） | `cfg_exp[0..6]` | **448** | **448** | **0** |
| **IA BRAM 目标**（`RAMB36` DIADI/ADDR） | `act_data[0..63]`、`act_addr[4..13]`、`act_bank[0]` | **1,728** | **1,728** | **0** |
| **weight 写流水** | `weight_we` 1,136、`weight_data[*]` 1,128 | **2,264** | **2,264** | **0** |
| `exp_q` 寄存器 | `cfg_col[3]` 112、`cfg_col[4]` 336 | 448 | 60 | **−388** |
| PE 累加器（`signed_e*` → `term_e*`） | 内部 | **0** | **5** | **+5（新增）** |
| `rst` | `rst` | 750 | 748 | −2 |
| 单比特控制口 | `k_last`、`digit_plane`、`compute`、`compute_bank`、`skip_enable` | 33 | 33 | 0 |
| **合计** | | **7,719** | **7,334** | **−385** |

- 减少的 388 个端点全部来自 `cfg_col[3]`（112 → 18）与 `cfg_col[4]`（336 → 42）驱动的
  `exp_q` 寄存器，即 391 个 LUT1 全部落在这一条 `cfg_* → exp_q` 组合锥上。
- 新增的 5 个 PE 内部违例为 −0.008 ~ −0.013 ns，是 ZHOLD 改动带来的副作用。
- **四大类（scales 写地址 2,048、scales 数据 448、IA BRAM 1,728、weight 流水 2,264，合计
  6,488 个即 84 %）一个都没动。**

## setup 为什么转负：修复自己造成的

`postopt_setup.rpt` 20 条最差违例**全部落在 `g_row_drain.u_row_drain/g_lane[*].exp_q_reg[*]/D`**，
与 hold 修复的目标是同一批端点（12 条起点为 `cfg_we`，8 条为 `read_group_reg[1]_rep__6/__8`）。
最差 −0.645 ns：

```
Source:            cfg_we   (input port clocked by core_clk)
Destination:       g_row_drain.u_row_drain/g_lane[23].exp_q_reg[6]/D   (FDRE)
Data Path Delay:   4.809 ns  (logic 0.180 ns 3.7 %，route 4.629 ns 96.3 %)
Logic Levels:      4  (LUT6=2, LUT4=1, LUT1=1)
Input Delay:       1.000 ns
路径末段:  LUT6 → LUT4 (net fo=56, 2.025 ns) → LUT6 → LUT1 p_0_out1_out__44[6]_buf
           (0.051 ns) → net (fo=1) 0.518 ns → exp_q_reg[6]/D
```

末段的那个 **LUT1 `_buf` 就是 phys_opt 插入的 ZHOLD 缓冲**，贡献 0.569 ns。也就是说，
391 个 LUT1 把目标端点从 hold 失败推到 hold 通过的同时，靠牺牲**同一端点**的 setup 来换，
而路径上还有一条 2.025 ns 的 56 扇出 net。这是一次典型的零和交换，且交换比极差：
用 −0.650 ns 的 setup 换 388 / 7,719 的 hold。

## 资源

| 资源 | baseline（来源 `aa195d0` 的 `routed_util.rpt`） | postopt（`postopt_util.rpt`） | Δ |
| --- | ---: | ---: | ---: |
| Slice LUT | 58,667（13.54 %） | 59,048（13.63 %） | **+381** |
| Slice Register | 77,818（8.98 %） | 77,818（8.98 %） | 0 |
| Block RAM Tile | 320（21.77 %） | 320（21.77 %） | 0 |
| DSP48E1 | 340（9.44 %） | 340（9.44 %） | 0 |

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 约束被改动、预算放宽 | `postopt` 路径报告仍是 `Input Delay 0.000`（hold）/ `1.000`（setup），`UU 0.200` 未变，`core_clk` 仍 5.000 ns |
| 布线质量问题 | 两个阶段 0 路由错误、网络全通；最差 hold 路径 route 只占 0.510 ns 且逻辑 0 级 |
| hold 缺口与排空路数有关 | WHS −0.761 与 32 路 OOC 逐位相同（`../soft16_stream_5303e3a/`） |
| 核内 setup 结构不干净 | `baseline` 核内 setup +0.005、`routed_setup_endpoints.tsv` 只有表头 |
| `open_checkpoint` 改名导致断言失败 | 脚本用 `get_property TOP`，实测返回 `v2_gemm_core`，两步测量都正常完成 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | `baseline` / `postopt` 两行全局结果（本次核心证据） |
| `baseline_timing.rpt` / `postopt_timing.rpt` | 两阶段的 `report_timing_summary` 全文 |
| `baseline_route.rpt` / `postopt_route.rpt` | 两阶段的 `report_route_status` 全文 |
| `baseline_hold.tsv` / `postopt_hold.tsv` | **全量** hold 失败端点（slack / startpoint / endpoint），7,719 / 7,334 行 |
| `postopt_hold.rpt` | 50 条最差 hold 路径（`-max_paths 50`） |
| `postopt_setup.rpt` | 20 条最差 setup 路径（`-max_paths 20`，受报告上限约束） |
| `postopt_util.rpt` | 修复后资源 |
| `route_summary.csv` / `route_stage.txt` / `route_config.txt` / `route_status.rpt` | 输入检查点那次布线（`aa195d0`）的原始结果，供 baseline 对照 |
| `README.md` | 本文件 |

未包含：输入/输出 DCP（58 MB，从不提交）、`vivado.log`（被 `.gitignore` 忽略）。

## 相关目录

- `../soft16_l64_ooc_a4d9244/` — 同配置的历史 OOC 结果，本次 baseline 与其逐位相同
- `../soft16_l64_a4d9244/` — 同源码的板级 5 ns 实现（WNS +0.146，0 失败端点）
- `../soft16_stream_5303e3a/` — 32 路 OOC 结果（WHS 同为 −0.761）

## 对下一步的含义

按上述算术，继续在裸核内部插延迟无法闭合这条 hold。可选的三个方向（均需另行确认上游合同）：

1. **接口预算**：给输入端口一个真实的时钟插入预算，等价写法是 `set_input_delay -min`
   取约 `+0.54`（对应 DCD 差），或用虚拟时钟 + 带 latency 的上游时钟。不改 RTL 即可
   消掉 −0.761 中的 0.537 ns，剩余 0.224 ns 仍需评估。
2. **板级夹具**：`v2/impl/v2_resident_registered.sv` 给每个端口位加了 launch 触发器，
   在那种结构下 `SCD` 不为 0，这条违例本就不存在——应先确认裸核 OOC 的这个 hold 缺口
   是否必须消掉，还是仅为 OOC 建模产物。
3. **容器/布局**：`cfg_col`、`cfg_exp`、`act_addr` 这些 1,024 / 64 扇出 net 与目标 RAM 做
   区域聚类，缩短 0.510 ns 走线——按算术最多拿回 0.510 ns，仍差 0.761 ns。

不建议重复 `ExploreWithAggressiveHoldFix`：同样的 391 个 net 已证明拿不到 WHS，且会继续
牺牲 setup。
