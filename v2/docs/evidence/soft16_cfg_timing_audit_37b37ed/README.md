# soft16/L64 的 `cfg` 路径 setup/hold 配对审计（`37b37ed`）

EN: Read-only min/max STA pairing the same configuration receive pin in the bare
    routed core and in the registered top-level integration. `pairs.tsv` shows
    the bare `cfg_col[0]` short branch keeps +3.730 ns of setup slack, so a
    series delay of 0.761 ns is affordable on that branch alone. The shared
    `g_lane[23].exp_q_reg[6]` last stage has only 0.709 ns of setup and is
    already -0.380 ns on hold, which is why inserting a hold buffer there turns
    setup negative. In the registered integration the equivalent endpoint holds
    +0.186 ns and keeps +3.008 ns of setup. Files are unedited tool output.
CN: 只读 min/max STA，在裸核与寄存顶层集成中配对同一个配置接收引脚。`pairs.tsv` 显示
    裸核 `cfg_col[0]` 短支路仍有 +3.730 ns setup 裕量，因此 0.761 ns 的串联延迟在该支路
    上可以承受。共用的末级 `g_lane[23].exp_q_reg[6]` 只有 0.709 ns setup 且 hold 已为
    −0.380 ns，这正是那里插入保持缓冲会把 setup 推负的原因。寄存集成中同一等效端点
    hold 为 +0.186 ns、setup 仍余 +3.008 ns。文件为工具原始输出。

## 结论先行

| 问题 | 答案 |
| --- | --- |
| 裸核 `cfg_col[0]` → RAM 写地址的 hold 缺口 | **−0.761 ns**（`min`），与 `a4d9244`、`aa195d0` 两轮结果逐位相同 |
| **同一条路径自身的 setup 裕量** | **+3.730 ns**，是缺口 0.761 的 **4.9 倍** |
| 只延迟这根支路的可行性 | 若串入 0.761 ns，setup 仍剩 **+2.969 ns** → 算术上成立 |
| 公共末级 `g_lane[23].exp_q_reg[6]/D` 的余量 | setup **+0.709 ns**、hold 已 **−0.380 ns** → **不能再插任何逻辑** |
| 寄存集成中同一等效端点 | hold **+0.186 ns**、setup **+3.008 ns** → 已闭合 |

**核心判据**：`max`（3.730）明显大于缺口（0.761），所以「只延迟 `cfg_col` 短支路」值得评估；
但只对 `cfg_col[0]` / `cfg_col[1]` 这两根 1,024 扇出的地址线成立，**不能推广**到 `exp_q` 末段。

## `pairs.tsv` 原文

```
case	type	slack_ns	startpoint	endpoint
bare_cfg_col	min	-0.761	cfg_col[0]	g_row_drain.u_row_drain/g_lane[0].scales_reg_0_3_0_5/RAMA/WADR0
bare_cfg_col	max	3.730	cfg_col[0]	g_row_drain.u_row_drain/g_lane[0].scales_reg_0_3_0_5/RAMA/WADR0
bare_exp_all	min	-0.380	cfg_col[4]	g_row_drain.u_row_drain/g_lane[23].exp_q_reg[6]/D
bare_exp_all	max	0.709	cfg_we	g_row_drain.u_row_drain/g_lane[23].exp_q_reg[6]/D
bare_exp_we	min	1.450	cfg_we	g_row_drain.u_row_drain/g_lane[23].exp_q_reg[6]/D
bare_exp_we	max	0.709	cfg_we	g_row_drain.u_row_drain/g_lane[23].exp_q_reg[6]/D
registered_equivalent_ram	min	0.186	launch_q_reg[cfg_col][0]/C	u_dut/g_row_drain.u_row_drain/g_lane[24].scales_reg_0_3_6_6/RAMA/WADR0
registered_equivalent_ram	max	3.008	launch_q_reg[cfg_col][0]/C	u_dut/g_row_drain.u_row_drain/g_lane[24].scales_reg_0_3_6_6/RAMA/WADR0
```

## 运行条件

| 项 | 裸核输入 | 寄存顶层输入 |
| --- | --- | --- |
| 检查点 | `build/soft16-core-l64-hEHgTdX5/v2_gemm_core_routed.dcp` | `build/soft16-l64-route/v2_resident_registered_routed.dcp` |
| 检查点 SHA256 | `69566c6a23eb76233e77806d412d35b261467df633c8bdd5cfe33a5b0fc91f07` | `6fd0915af23a1b0c971dc50fa9c5e87dd498dcf95ec6fc1925e928e89ec17f38` |
| 来源 | 源码 `aa195d0`，`route_standalone_core.sh` | 源码 `a4d9244`，报告见 `../soft16_l64_a4d9244/` |
| 顶层 | `v2_gemm_core` | `v2_resident_registered` |
| 参数 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64` | 同 |
| 全局时序 | WNS +0.005 / WHS **−0.761** / 7,719 失败 | WNS **+0.146** / WHS 0.000 / **0 失败** |
| 布线 | 107,592 / 107,592，0 错误 | 113,385 / 113,385，0 错误 |

| 项 | 值 |
| --- | --- |
| 脚本 | `v2/impl/audit_cfg_timing.tcl`（`37b37ed`） |
| 命令 | `vivado -mode batch -source v2/impl/audit_cfg_timing.tcl -tclargs <bare.dcp> <registered.dcp> build/cfg-timing-audit` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-27 01:54–01:55（两次 `open_checkpoint` 约 30 s / 18 s） |
| 约束 | **未改动**：时钟 5.000 ns、不确定性 0.200、输入 `-max 1.000 / -min 0.000` |
| 布局布线 | **未重跑**，纯只读 STA |
| 退出码 | 0 |

## ① `bare_cfg_col`：`min` 复现缺口，`max` 给出缺失的 setup 裕量

同一个起点 `cfg_col[0]`、同一个终点 `g_lane[0].scales_reg_0_3_0_5/RAMA/WADR0`：

| 类型 | slack | 数据通路 | 逻辑级 | 输入延迟 | skew | 不确定性 |
| --- | ---: | --- | ---: | ---: | ---: | ---: |
| `min`（hold, Slow） | **−0.761** | 0.510（route 100 %） | 0 | 0.000 | 0.537 | 0.235 |
| `max`（setup, Slow） | **+3.730** | **0.537**（route 100 %） | **0** | 1.000 | 0.510 | 0.235 |

hold 侧固定开销：`RAMD32 WADR0 保持 0.499 + 不确定度 0.235 + DCD−SCD 0.537 = 1.271 ns`，
对比 arrival 0.510 → `0.510 − 1.271 = −0.761`。

setup 侧：`required 5.267 − arrival 1.537 = +3.730`（arrival = 输入延迟 1.000 + route 0.537）。

**纯走线、0 逻辑级**，两端都是同一根 1,024 扇出 net，没有可供优化的逻辑结构。若要靠串联
延迟补 0.761 ns，setup 仍有 **2.969 ns** 余量——这是本轮最关键的正面结论。

支撑「这支路不影响 `exp_q`」：`cfg_col[0]` 在 `baseline_hold.tsv` 中恰有 **1,024** 条违例，
终点全部是 `scales_reg…WADR0` / `ADR0`，无一条落在 `exp_q` 或 PE。

## ② `bare_exp_all` / `bare_exp_we`：公共末段两侧都已见底

| 类型 | slack | 起点 | 到达方式 |
| --- | ---: | --- | --- |
| `min` | **−0.380** | **`cfg_col[4]`** | `fo=455` 的 `cfg_col[4]` net（0.510）→ 1 个 LUT6 |
| `max` | **+0.709** | `cfg_we` | LUT6 → LUT4（`fo=56`，**2.025 ns**）→ LUT6 |

两条路径的**末级是同一个 LUT6**：

```
SLICE_X31Y162  g_row_drain.u_row_drain/g_lane[23].exp_q[6]_i_1/O
               cfg_col[4] 从 .I4 进，cfg_we 从 .I1 进
               → net (fo=1) p_0_out1_out__44[6] → exp_q_reg[6]/D
```

所以在这一级插入**任何**逻辑都会同时消耗两侧预算：

- setup 只剩 **0.709 ns**
- hold 已经 **−0.380 ns**（来自 `cfg_col[4]` 侧）

对照 `../soft16_core_holdfix_4cf082f/`：`ExploreWithAggressiveHoldFix` 插的 LUT1
`p_0_out1_out__44[6]_buf` 贡献 **0.569 ns**（0.051 + 0.518），已超出 0.709 → setup 掉到
−0.645。本轮数据把那次失败的机制量化了：**该末段的物理余量不足以容纳任何保持缓冲。**

`bare_exp_we`（只看 `cfg_we` 起点）：hold **+1.450**，setup **+0.709**。即 `cfg_we` 侧的
hold 本来没问题，真正的 hold 违例来自 `cfg_col[4]`，而瓶颈是 setup 0.709。

## ③ `registered_equivalent_ram`：接真实发射寄存器后两侧都有余量

| 类型 | slack | 数据通路 | 逻辑级 | 起终点 |
| --- | ---: | --- | ---: | --- |
| `min`（hold, **Fast**） | **+0.186** | 0.844（`FDRE C→Q 0.107` + route 0.737） | 0 | `launch_q_reg[cfg_col][0]/C` → `g_lane[24].scales_reg_0_3_6_6/RAMA/WADR0` |
| `max`（setup, Slow） | **+3.008** | 1.561（logic 0.236 + route 1.325） | 0 | 同上 |

**端点等价、非同一引脚**（脚本已标注 `registered_equivalent_ram`）：寄存实现中 lane 0 的
`scales_reg_0_3_0_5/RAMA/WADR0` 精确名无法解析，按设计回落到 `u_dut/*scales_reg*` 基元的
最差路径，实际落在 **`g_lane[24].scales_reg_0_3_6_6`**。因此不能把它当作 lane 0 的原引脚读数。

### 恢复 +0.947 ns 的分解

按 launch 时钟为基准折算成相对量：

| 项 | 裸核 | 寄存 | Δ | 对 hold 的影响 |
| --- | ---: | ---: | ---: | --- |
| 时钟偏斜（DCD−SCD∓CPR） | 0.537 | 0.197 | **−0.340** | ✅ 有利 |
| 时钟不确定度 | 0.235 | 0.200 | −0.035 | ✅ 有利 |
| RAMD32 `WADR0` 保持时间 | 0.499 | 0.261 | −0.238 | ✅ 有利（见下方说明） |
| required 小计 | **1.271** | **0.658** | **−0.613** | ✅ |
| 数据通路（arrival） | 0.510 | 0.844 | **+0.334** | ✅ 有利（越长越易满足 hold） |
| **slack** | **−0.761** | **+0.186** | **+0.947** | = 0.613 + 0.334 |

**主因是时钟通路对齐（0.340 ns）**，其次是数据通路变长（0.334，hold 视角下是收益，不是劣化）。
这与 `../soft16_core_holdfix_4cf082f/` 的诊断一致：裸核 `−0.761` 的主因是 OOC 里输入端口
`SCD = 0` 的建模偏差，真实发射寄存器会带来同量级的上游时钟延迟。

### 两处不可直接比较的地方（务必同时引用）

1. **corner 不同**：裸核 hold 报的是 *Min at **Slow** Process Corner*，寄存报的是
   *Min at **Fast** Process Corner*。因此上表「RAMD32 保持时间 0.499 → 0.261」**不宜**当作
   物理收益，它至少部分来自 corner 差异与不同实例/引脚。
2. **端点不同**：lane 24 的 `scales_reg_0_3_6_6` 替代 lane 0 的 `scales_reg_0_3_0_5`。

即便剔除这两项，剩余的主因（时钟偏斜 0.340）仍足以说明结论方向；而寄存顶层整体
WHS **0.000 / 0 失败端点**，说明该集成体系 hold 本身已闭合。

### 一句话概括

寄存顶层整体 WNS **+0.146** 由 `launch_q_reg[rst]/C` → `u_PE…/valid_e5_reg/R` 决定
（见 `../soft16_l64_a4d9244/route_routed_setup_input.rpt`），**`cfg_col` 在真实集成里不是关键路径**。

## 覆盖范围（不要外推）

本次只审计了 3 + 1 组，裸核侧仅 `cfg_col` 有 `max` 数据。以下 hold 分组**未审计**：

| 分组 | 起点 | baseline 违例数（`../soft16_core_holdfix_4cf082f/`） |
| --- | --- | ---: |
| scales RAM 数据/使能 | `cfg_exp[0..6]` | 448 |
| IA BRAM 目标 | `act_data[0..63]`、`act_addr[4..13]`、`act_bank[0]` | 1,728 |
| weight 写流水 | `weight_we`、`weight_data[*]` | 2,264 |
| `rst` | `rst` | 750 |
| 单比特控制口 | `k_last`、`digit_plane`、`compute`、`compute_bank`、`skip_enable` | 33 |

因此「串联延迟可行」这一结论**只对已实测的 `cfg_col[0]` 成立**。

## 文件

| 文件 | 内容 |
| --- | --- |
| `pairs.tsv` | 4 组 × (min, max) 的 slack / 起终点汇总 |
| `bare_cfg_col_{min,max}.rpt` | ① 两组完整路径（`-path_type full_clock_expanded`） |
| `bare_exp_all_{min,max}.rpt` | ② 全起点的最差 hold / setup |
| `bare_exp_we_{min,max}.rpt` | ② 仅 `cfg_we` 起点的配对 |
| `registered_equivalent_ram_{min,max}.rpt` | ③ 寄存顶层同一等效端点的配对 |
| `registered_summary.csv` / `registered_config.txt` | 输入寄存 DCP 的原始汇总与配置，确认是 `ROW_DRAIN_LANES=64`、WNS +0.146 的那份 |
| `README.md` | 本文件 |

未包含：两个 DCP（58 / 62 MB，从不提交）、`vivado.log`（被 `.gitignore` 忽略）。
寄存顶层的完整布线报告不在本目录，见 `../soft16_l64_a4d9244/`（`route_routed_*.rpt`）。

## 相关目录

- `../soft16_l64_a4d9244/` — 寄存顶层（WNS +0.146，0 失败）与带宽扫描的完整报告
- `../soft16_core_holdfix_4cf082f/` — 裸核 `ExploreWithAggressiveHoldFix` 尝试及其全量端点归类
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 的历史结果，`min` 与本次逐位相同
- `../soft16_stream_5303e3a/` — 32 路 OOC（WHS 同为 −0.761）

## 对下一步的含义

| 若目标 | 可行动作 | 依据 |
| --- | --- | --- |
| 让裸核 OOC 网表闭合 | 只在 `cfg_col[0]` / `cfg_col[1]` 两支路串延迟（0.761 ns，余 2.969） | ① |
| 同上，但想碰 `exp_q` 末段 | **不可行**：setup 0.709 vs hold −0.380，两侧见底 | ② + `holdfix` 目录 |
| 上一级寄存器直连的集成系统 | 已验收：WHS 0.000 / 0 失败，`cfg_col` 不是关键路径 | ③ |
| 重定 OOC 输入预算 | 需把上游到核边界的到达时间单独折算；本目录的寄存报告给的是**完整路径 slack**，不能直接当预算 | 运行条件 |

另需注意：本目录**未重跑布局布线**，所有数字都来自已提交的两个 DCP。任何 RTL 或约束改动后
需重新实现验证。
