# 窗口判据改造与 scale 写数据缓冲（`b33f3bb`）

EN: Raw Vivado reports for one setup fix and one hold fix. The window completion
    test now evaluates four quads in parallel instead of popping the lowest set
    bit through a 16-bit carry chain, and 56 identity LUT1s buffer the 7-bit
    scale RAM write data per eight lanes in the bare L64 core. Setup closes for
    the first time: WNS +0.041 ns with zero failing endpoints and the IA BRAM
    read-enable path moves from -0.133 to +0.263 ns with logic delay halved.
    Hold endpoints drop 3895 -> 3419; the scale RAM write-data half of the
    cfg_exp group clears while the exp_q forward path is deliberately left on
    its original net. Files are unedited tool output.
CN: 一处 setup 修复加一处 hold 修复的原始报告。窗口用完判据改为四组并行求值，不再经
    16 位减法进位链弹掉最低置位；裸核 L64 中每 8 路用 56 个恒等 LUT1 缓冲 7 位 scale RAM
    写数据。setup **首次完全收敛**：WNS +0.041、0 个失败端点，IA BRAM 读使能路径从
    −0.133 改善到 +0.263、逻辑延迟减半。hold 失败 3,895 → 3,419；`cfg_exp` 组中 scale RAM
    写数据那一半清零，转发到 `exp_q` 的通路按设计保留原网。文件为工具原始输出。

## 结论先行

| 项 | `152a38c`（上一轮） | **`b33f3bb`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **全局 WNS** | −0.133 | **+0.041** | ✅ **+0.174，转正** |
| **TNS** | −0.145 | **0.000** | ✅ |
| **setup 失败端点** | **2** | **0** | ✅ **setup 完全收敛** |
| **IA 读使能路径** `remaining_q → ENBWREN` | **−0.133** | **+0.263** | ✅ +0.396 |
| 该路径逻辑延迟 | 0.925 ns | **0.438 ns** | ✅ **−53 %** |
| **hold 失败端点** | 3,895 | **3,419** | ✅ −476 |
| THS | −1,385.113 | **−1,166.270** | ✅ +218.8 |
| 全局 WHS | −0.494 | **−0.489** | +0.005 |
| 布线的 `cfg_exp → scale RAM 写数据` | 448 失败 | **0 失败** | ✅ 已清零 |
| `cfg_exp → exp_q` 转发 | 448 失败 | **448 失败** | 按设计保留（对照） |
| weight 写流水 | 2,264 | **2,265** | 未处理 |
| 布线 / 脉宽 | 107,992 全通 / 0 | 107,987 全通 / 0 | ✅ |
| **LUT1** | 592 | **646** | +54（预算 +56） |

**setup 侧首次完全收敛**（WNS +0.041、0 个失败端点），这是目前最好的一版。hold 从
7,719 一路降到 **3,419（−56 %）**，但仍未清零，故全核**尚未**在 200 MHz 收敛。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@b33f3bb` |
| 改动文件 | `v2/rtl/mm_tile_frontend.sv`、`v2/rtl/v2_row_drain.sv`、新增 `v2/impl/audit_bare_inputs.tcl`（+66 / −6） |
| 命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-b33f3bb 8 256 768 5.000` |
| 诊断命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-b33f3bb/v2_gemm_core_routed.dcp build/soft16-core-b33f3bb/audit` |
| 运行目录 | `build/soft16-core-b33f3bb/`，诊断产物在 `audit/` |
| 检查点 SHA256 | `82bdfb2a1debd599fd2e521db881d69a3bb9faa746bb62b5d2477f52aa9e8779` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-27 11:56–12:12（布线）、12:31–12:33（诊断） |
| 退出码 | 0（`stage.txt` = `routed_timing_failed`，由 hold 造成） |

## 改动 ①：窗口用完判据（setup 修复）

`v2/rtl/mm_tile_frontend.sv`：

```systemverilog
-wire [15:0] after_issue = remaining_q & (remaining_q - 16'd1);
-wire        can_replace = !window_valid_q || !(|after_issue);
+function automatic multiple_set4(input [3:0] bits);
+    multiple_set4 = (&bits[3:2]) || (&bits[1:0]) ||
+                    ((|bits[3:2]) && (|bits[1:0]));
+endfunction
+wire [3:0] active_quads = {|remaining_q[15:12], |remaining_q[11:8],
+                           |remaining_q[7:4],   |remaining_q[3:0]};
+wire [3:0] multiple_in_quad;
+for (genvar q=0; q<4; q=q+1) begin : g_window_count
+    assign multiple_in_quad[q] = multiple_set4(remaining_q[4*q +: 4]);
+end
+wire        can_replace = !window_valid_q ||
+                          !(multiple_set4(active_quads) || (|multiple_in_quad));
```

语义：`can_replace` 要求「发一次后窗口为空」，即 `remaining_q` 的置位数 ≤ 1。新写法把它分解成
「至少两个 quad 非空」∨「某个 quad 内有 ≥ 2 位置位」，恰好覆盖 `popcount ≥ 2` 的全部情况，
与 `after_issue == 0` 等价。提交方已用软件穷举 **65,536 种窗口掩码**验证新旧判据完全一致。

同时把原第 117 行重复的 `active_quads` 声明移到前面、只保留一处。

## 改动 ②：scale RAM 写数据缓冲（hold 修复）

`v2/rtl/v2_row_drain.sv`：

```systemverilog
+wire [6:0] scale_write_exp [0:(LANES+7)/8-1];
 for (genvar block_idx=0; block_idx<(LANES+7)/8; block_idx=block_idx+1) begin : g_write_addr_block
 `ifdef V2_BARE_L64_WRITE_BUFFERS
+    for (genvar b=0; b<7; b=b+1) begin : g_exp_bit
+        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_exp_buffer (
+            .I0(cfg_exp[b]), .O(scale_write_exp[block_idx][b]));
+    end
 `else
+    assign scale_write_exp[block_idx] = cfg_exp;
 `endif
 end
 ...
     if (write_lane)
-        scales[scale_write_address[lane/8]] <= cfg_exp;
+        scales[scale_write_address[lane/8]] <= scale_write_exp[lane/8];
```

8 组 × 7 位 = **56 个 LUT1**。关键设计点：**同拍转发到 `exp_q` 的路径未动**
（`exp_q <= cfg_exp` 仍在原处），因此本次改动对 `exp_q` 那 448 个端点**没有任何影响**——
这正是本轮刻意保留的对照组。

## 改动 ③：`audit_bare_inputs.tcl`（新增诊断脚本，42 行）

| 产物 | 内容 |
| --- | --- |
| `input_fanout.tsv` | `cfg_exp*`、`weight_we`、`weight_addr*`、`weight_bank*`、`weight_data*` 全扇出的 hold/setup（`-max_paths 16384`，含截断保护） |
| `ia_read_enable.tsv` | 从 routed IA BRAM `ENBWREN` 用 `get_nets -segments -of_objects` 反查实际连接网，应对 phys_opt 复制/改名 |
| `ia_read_setup.rpt` | 读使能路径 20 条最差 setup |

## ① setup 修复效果（`ia_read_setup.rpt`）

最差一条：

```
Slack (MET) : 0.263ns
Source:       u_mm_tile_frontend/remaining_q_reg[2]/C
Destination:  u_mm_tile_frontend/g_lane[10].g_present.u_mm_tile_ram_act/memory_reg_3/ENBWREN
Data Path Delay: 4.147 ns  (logic 0.438 ns 10.6 %，route 3.709 ns 89.4 %)
Logic Levels:    5  (LUT6=1, LUT4=2, LUT3=1, LUT2=1)
```

| 项 | `152a38c` | **本次** | 变化 |
| --- | ---: | ---: | --- |
| slack | −0.133 | **+0.263** | **+0.396** |
| 数据通路 | 4.542 | **4.147** | −0.395 |
| **逻辑延迟** | **0.925** | **0.438** | **−0.487（−53 %）** |
| 逻辑级数 | 6（CARRY4=2） | **5**（无 CARRY4） | 进位链消失 |
| 最长 `FO=16` 局部网 | 1.719 ns（`read_a`） | **1.389 ns**（`memory_reg_3_1`） | −0.330 |

**改造完全按预期生效**：16 位减法的 CARRY4 进位链从路径中彻底消失（`Logic Levels` 里已无
CARRY4），逻辑延迟减半。上一轮那条 1.719 ns 的 `read_a` 网也随之消失。剩余 89.4 % 的延迟
都在走线上，属拥塞问题而非逻辑深度。

三组分类报告全部为正：

| 组 | 最差 |
| --- | ---: |
| `routed_setup_internal` | **+0.041** |
| `routed_setup_input` | +0.170 |
| `routed_setup_output` | +0.248 |

`routed_setup_endpoints.tsv` **只有表头**，0 个失败端点。

## ② hold 修复效果（`input_fanout.tsv`，3,160 行）

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| `weight_we` | 1,136 | **1,136** | −0.489 | +3.537 |
| `weight_data` | 1,024 | **1,024** | −0.489 | +3.707 |
| **`cfg_exp`** | **896** | **448** | −0.415 | **+0.858** |
| `weight_addr` | 96 | **96** | −0.489 | +3.707 |
| `weight_bank` | 8 | **8** | −0.456 | +3.728 |

**`cfg_exp` 的关键分解**：896 个端点里只有 **448 个失败**，且最差 hold 的终点是

```
g_row_drain.u_row_drain/g_lane[30].exp_q_reg[6]/D     ← exp_q 寄存器，不是 scale RAM
```

即：

- ✅ 56 个 `scale_write_exp` 缓冲**成功**：`cfg_exp → scales[*.RAM 数据脚` 那 448 个已清零
- ❌ 剩下的 448 个是**同拍转发到 `exp_q`** 的路径——正是本次**刻意保留原网**的那条

所以全局 WHS 只从 −0.494 改善到 −0.489：失败的 448 个仍卡在 `exp_q`。这与设计意图一致，
且对照组成立（`exp_q` 组数量保持 448 不变）。

`cfg_exp` 的**最差 setup 为 +0.858 ns**（为正），说明若下一轮也给 `exp_q` 转发加缓冲，
setup 侧余量（0.858）足以覆盖缺口（0.415）。

## 全量 hold 归类（`after_hold_endpoints.tsv`，3,419 条）

`get_timing_paths -slack_lesser_than 0 -max_paths 65536 -nworst 1` 导出，与
`summary.csv` 的 `hold_failing = 3419` 精确一致。

| 终点类别 | `152a38c` | **`b33f3bb`** | Δ | 最差（本次） |
| --- | ---: | ---: | ---: | ---: |
| **weight 写流水** | 2,264 | **2,265** | +1 | **−0.489**（`weight_data[114]` → `g_weight_group[0].data_q_reg[114]/D`） |
| **`exp_q` 寄存器** | 448 | **448** | **0** ✅ 对照成立 | −0.415（`cfg_exp[0]` → `exp_q_reg[0]/D`） |
| `rst`（`out_row_reg` / 控制） | 735 ⓐ | **670** | −65 | **−0.382**（`rst` → `g_row_drain…/out_row_reg[1]/D`） |
| `bank_q` / `k_last` / `plane_q` 等 | ⓐ | **36** | — | −0.415（`compute_bank[12]` → `bank_q_reg[12]/D`） |
| **scales RAM 写数据** | 448 | **0** | ✅ **−448 清零** | — |
| scales RAM 写地址 | 0 | **0** | ✅ 保持 | — |
| IA BRAM（数据/地址/bank） | 0 | **0** | ✅ 保持 | — |
| **合计** | **3,895** | **3,419** | **−476** | |

ⓐ 上一轮的 `735` 是「`rst` + `bank_q` + `k_last` + `plane_q` + `skip_q`」合计、未细分；本轮
拆开统计为 `rst` 670 + 其余 36 = **706**，故该两行合计 Δ = **−29**。

求和校验：2,265 + 448 + 670 + 36 = **3,419**。

按源端口前 5 位：`weight_we` 1,136、`weight_data` 1,024、`rst` 670、`cfg_exp` 448、
`weight_addr` 96。

- **weight 写流水 2,265 是最大且完全未处理的一组**，其 setup 裕量在 **+3.5 以上**（是缺口
  0.489 的 7 倍），完全具备套用同一 LUT1 缓冲技巧的条件。
- **`exp_q` 448 个** setup 裕量 +0.858，同样有余量。
- `rst` 670 个的最差终点是 `g_row_drain…/out_row_reg[1]/D`（−0.382），是本轮新出现的
  形态，尚无 setup/hold 配对数据。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 窗口判据改错导致功能偏差 | 新判据与 `after_issue == 0` 逻辑等价；提交方穷举 65,536 种掩码验证一致 |
| setup 改善来自布局侥幸 | 逻辑延迟本身从 0.925 → 0.438（−53 %），且 `Logic Levels` 中 CARRY4 消失——是结构变化，非布局 |
| `cfg_exp` 仍有 448 失败说明缓冲没起作用 | 896 个端点中 896−448 部分（scale RAM 写数据）已清零；剩下 448 个终点是 `exp_q_reg`，走的是**未缓冲**的转发路径 |
| `exp_q` 组变小是缓冲的副作用 | 448 → 448 数量不变，最差 −0.415 → −0.415 不变，对照成立 |
| 56 个缓冲没进网表 | LUT1 592 → **646**（+54，综合后与布线后一致） |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |
| 布线变差 | 107,987 / 107,987 全通，0 错误 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `routed_setup_endpoints.tsv` | **只有表头** —— 0 个 setup 失败端点 |
| `routed_setup_internal.rpt` | 核内 setup 20 条最差（最差 +0.041，已 MET） |
| `routed_hold_input.rpt` | hold 输入 20 条最差（最差 −0.489，全部落在 weight 流水） |
| `routed_timing.rpt` | `report_timing_summary` 全文 |
| `ia_read_setup.rpt` | **IA BRAM 读使能路径** 20 条最差 setup（最差 +0.263） |
| `ia_read_enable.tsv` | 从 routed `ENBWREN` 反查的实际连接网（`get_nets -segments`） |
| `input_fanout.tsv` | `cfg_exp` / weight 各输入到每个端点的 hold、setup 裕量（3,160 行） |
| `after_hold_endpoints.tsv` | **全量** 3,419 条 hold 失败端点（slack / startpoint / endpoint） |
| `route_stage.txt` / `route_config.txt` / `route_status.rpt` | 最终阶段、参数与源码清单、布线状态 |
| `routed_util.rpt` / `opt_util.rpt` | 布线后与综合后资源（LUT1 = 646） |
| `README.md` | 本文件 |

未包含：检查点（约 58 MB）、`vivado.log`（被 `.gitignore` 忽略）。

## 相关目录

- `../soft16_ia_addr_hold_152a38c/` — 上一轮（IA 地址/bank 缓冲，setup 退化到 −0.133）
- `../soft16_ia_data_hold_46ad772/` — IA 写数据缓冲的临时副本实验
- `../soft16_scale_addr_hold_6ab991b/` — scale 写地址的临时副本实验
- `../soft16_cfg_timing_audit_37b37ed/` — `cfg_col` 的 setup/hold 配对审计
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 含义 |
| --- | --- |
| setup 0 失败、WNS +0.041 | **setup 侧已收敛**，后续可把全部注意力放在 hold |
| IA 读使能 +0.263，逻辑仅 0.438 ns | 窗口判据改造彻底解决了上一轮那条 −0.133；剩余 89.4 % 延迟在走线，属拥塞 |
| weight 流水 2,265（−0.489），setup **+3.5 以上** | **最直接的下一目标**：LUT1 缓冲技巧余量充足 |
| `cfg_exp → exp_q` 448（−0.415），setup **+0.858** | 次选；余量 0.858 > 缺口 0.415 |
| `rst` 670（−0.382，`out_row_reg[1]/D`） | 新形态，需先做 setup/hold 配对审计再决定 |
| LUT1 646，Slice LUT 58,808（13.58 %） | 资源仍宽裕，继续加缓冲不会触及容量上限 |

注意：本版 RTL 已入库，但**功能回归仍未做**。转正到可交付状态前需补
`v2/sim/soft16/run.py --sim vcs --soft16-plane <replay> <out>`，确认窗口判据改造
（影响预取时序）与 316 个 LUT1 都不影响功能。窗口判据属于**时序逻辑控制**，尤其需要验证。
