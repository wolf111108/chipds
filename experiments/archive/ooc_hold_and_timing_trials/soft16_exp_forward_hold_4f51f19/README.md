# `cfg_exp` 同拍转发缓冲与 weight_we 八组对照（`4f51f19`）

EN: Raw Vivado reports for the scale exponent forward-path buffer plus the new
    per-group weight-enable audit. Fifty-six identity LUT1s (8 blocks x 7 bits)
    isolate the same-cycle exponent forwarding into `exp_q`. All 896 cfg_exp
    endpoints now pass hold, and the scale RAM write address plus all three IA
    BRAM groups remain at zero. Global hold endpoints rise slightly 2281 ->
    2317 because the same exp_q multiplexer's control leg, driven by cfg_col[3],
    takes over: the 448 endpoints stay 448 but change source. WHS improves
    -0.489 -> -0.415. The weight_we audit shows hold tracking the shortest data
    path, group 2 at 0.546 ns and -0.414 ns. Files are unedited tool output.
CN: scale 指数同拍转发缓冲 + 新增 weight 写使能八组对照的原始报告。56 个恒等 LUT1
    （8 块 × 7 位）隔离同拍指数转发到 `exp_q`。`cfg_exp` 全部 896 个端点 hold 通过，
    scale RAM 写地址与 IA BRAM 三组保持为零。全局 hold 小幅上升 2,281 → 2,317，原因是
    同一个 `exp_q` 复用器的**控制腿**（由 `cfg_col[3]` 驱动）顶上来：448 个端点数量不变
    但源端口改变。WHS 改善 −0.489 → −0.415。`weight_we` 审计显示 hold 与最短数据路径
    相关，group 2 为 0.546 ns / −0.414 ns。文件为工具原始输出。

## 结论先行

| 项 | `504ddc7`（上一轮） | **`4f51f19`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`cfg_exp` hold 失败** | **448** | **0** | ✅ **验收目标达成** |
| `cfg_exp` 最差 hold | −0.415 | **+0.056** | ✅ |
| `cfg_exp` 最差 setup | +1.122 | **+1.305** | ✅ 改善 |
| scale RAM 写地址 / 写数据 hold 失败 | 0 / 0 | **0 / 0** | ✅ 保持 |
| IA BRAM 三组 hold 失败 | 0 | **0** | ✅ 保持 |
| **全核 WNS** | +0.064 | **+0.012** | ⚠️ **非负但退步 0.052** |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ 保持 |
| **hold 失败** | 2,281 | **2,317** | ❌ **+36** |
| **全局 WHS** | −0.489 | **−0.415** | ✅ **+0.074** |
| THS | −838.925 | −848.592 | −9.7 |
| LUT1 | 1,782 | **1,840** | +58（预算 +56） |
| Slice LUT | 59,959（13.84 %） | 60,127（13.88 %） | +168 |
| 布线 / 脉宽 | 108,014 全通 / 0 | 108,224 全通 / 0 | ✅ |

**验收三项全部满足**（448 个转发端点归零、scale 写支路继续通过、WNS 保持非负）。
但**全局 hold 总数反而 +36**，原因是同一个 `exp_q` 复用器的另一条腿接管了违例。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@4f51f19` |
| 改动文件 | `v2/rtl/v2_row_drain.sv`（+10 / −3）、新增 `v2/impl/audit_weight_we.tcl`（29 行） |
| 布线命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-4f51f19 8 256 768 5.000` |
| 审计命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-4f51f19/v2_gemm_core_routed.dcp build/soft16-core-4f51f19/audit` |
| weight 审计 | `vivado -mode batch -source v2/impl/audit_weight_we.tcl -tclargs build/soft16-core-504ddc7/v2_gemm_core_routed.dcp build/soft16-core-504ddc7/weight_we_audit` |
| 运行目录 | `build/soft16-core-4f51f19/`、`build/soft16-core-504ddc7/weight_we_audit/` |
| 检查点 SHA256 | `c9778f54e3c2308bde99ce9f94008e5feb0518dbb8828ffbe38217a50e203190` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-27 13:26–13:39（布线）、13:41–13:45（审计与端点导出） |
| 退出码 | 0（`route_stage.txt` = `routed_timing_failed`，由 hold 造成） |

## 改动：`exp_q` 同拍转发的独立缓冲（`v2/rtl/v2_row_drain.sv`）

```systemverilog
-    // Local copies feed only the scale RAM write ports. Forwarded config
-    // data retains its direct path to the first-row exponent register.
+    // Separate local copies isolate RAM write data from same-cycle forwarding.
+    wire [6:0] forward_exp [0:(LANES+7)/8-1];              // ← 新增
     wire [6:0] scale_write_exp [0:(LANES+7)/8-1];
     ...
 `ifdef V2_BARE_L64_WRITE_BUFFERS
         for (genvar b=0; b<7; b=b+1) begin : g_exp_bit
+            (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_forward_buffer (
+                .I0(cfg_exp[b]), .O(forward_exp[block_idx][b]));
             (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_exp_buffer (
                 .I0(cfg_exp[b]), .O(scale_write_exp[block_idx][b]));
         end
 `else
+        assign forward_exp[block_idx] = cfg_exp;
         assign scale_write_exp[block_idx] = cfg_exp;
 ...
             if (load_scale)
-                exp_q <= (write_lane && cfg_group == read_group) ? cfg_exp : scales[read_group];
+                exp_q <= (write_lane && cfg_group == read_group) ? forward_exp[lane/8] : scales[read_group];
```

| 检查项 | 结论 |
| --- | --- |
| 新增 LUT1 | 8 块 × 7 位 = **56**（实测 LUT1 1,782 → 1,840，+58） |
| 缓冲接入点 | 只接三元表达式的「同拍转发」分支，`scales[read_group]` 那支未动 |
| 碰撞语义 | 三元结构与优先级未改，仍在原时钟沿取值 |
| 上一轮的 `scale_write_exp` | 保持不变 |
| 未启用时 | `assign forward_exp[block_idx] = cfg_exp;` 纯别名 |

## 验收 ①：`cfg_exp` 全部清零（`input_fanout.tsv`，3,160 行）

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| **`cfg_exp`** | **896** | **0** | **+0.056** | **+1.305** |
| `weight_we` | 1,136 | **0** | +0.059 | +0.613 |
| `weight_data` | 1,024 | **1,024** | −0.415 | +3.728 |
| `weight_addr` | 96 | **96** | −0.415 | +3.728 |
| `weight_bank` | 8 | **8** | −0.415 | +3.728 |

对比上一轮：`cfg_exp` 896 端点的 hold 失败从 **448 → 0**，最差从 −0.415 → **+0.056**，
setup 同时还从 +1.122 改善到 **+1.305**。即 56 个 LUT1 既清了 hold、也没有伤 setup。

## 验收 ②：scale 写支路与 IA 组保持通过

全量 2,317 条端点中：

| 检查 | 计数 |
| --- | ---: |
| `scales_reg` 端点 | **0** |
| `scales_reg … WADR`（写地址） | **0** |
| `u_mm_tile_ram_act`（IA BRAM） | **0** |

即上一轮修好的 2,048 个 scale 写地址、448 个 scale 写数据、1,728 个 IA BRAM 端点
**在本轮重新布线后全部保持为零**。

## 验收 ③：全局 WNS 保持非负

`summary.csv`：WNS **+0.012**、TNS 0.000、setup 失败 **0**；`routed_setup_endpoints.tsv`
只有表头。三组分类：

| 组 | 最差 |
| --- | ---: |
| `routed_setup_internal` | **+0.012** |
| `routed_setup_input` | +0.196 |
| `routed_setup_output` | +0.395 |
| `ia_read_setup.rpt`（IA 读使能） | **+0.531**（上轮 +0.263，再改善 0.268） |

## 为什么全局 hold 反而 +36：MUX 双腿轮换

`exp_q` 的 D 端是三路选择：

```systemverilog
if (load_scale)
    exp_q <= (write_lane && cfg_group == read_group) ? forward_exp[lane/8] : scales[read_group];
```

其中 `load_scale`、`write_lane`、`cfg_group`/`read_group` **全部由 `cfg_col` 派生**。
缓冲了数据腿（`cfg_exp`）后，**控制腿 `cfg_col[3]` 立刻成为新的最差起点**：

| 组 | `504ddc7` | **`4f51f19`** | 最差起点 |
| --- | ---: | ---: | --- |
| weight 写流水 | 1,130 | **1,129** | `weight_data[105]` → `data_q_reg[105]/D`，−0.415 |
| `rst` 等控制 | 667 | **704** | `rst` → `u_pe_array/valid_q_reg[*]/R`，−0.414 |
| **`exp_q` 寄存器** | **448** | **448** | **`cfg_exp[5]` → `cfg_col[3]`** |
| `bank_q` / `k_last` / `plane_q` | 36 | **36** | `k_last[3]` −0.489 → `compute_bank[20]` −0.415 |
| **合计** | **2,281** | **2,317** | |

求和校验：1,129 + 704 + 448 + 36 = **2,317**。

按源端口：`weight_data` 1,024、`rst` 704、**`cfg_col` 448**、`weight_addr` 96、
`weight_bank` 8、其它 36。**`cfg_exp` 已完全归零**（全量端点中计数 = 0）。

要点：

- **448 这个数字没变**，但含义变了——从「`cfg_exp` 数据腿违例」变成「`cfg_col` 控制腿违例」，
  端点集合仍是同一批 `exp_q_reg[*]/D`。
- 全局限值 `k_last[3]` 的 −0.489 **消失了**，换成 −0.415，所以 **WHS 改善 0.074**。
- `rst` 组的 667 → 704（+37）是本轮新增的次要漂移，落点从 `out_row_reg[1]/D` 变为
  `u_pe_array/valid_q_reg[*]/R`。

## `weight_we` 八组对照（`weight_we_audit/weight_we.tsv`，8 行全量）

在**上一轮**（`504ddc7`）的 DCP 上诊断 `weight_we → *g_weight_group*.wr_en_q_reg/D`：

| 组 | site | bel | hold | setup | **min data delay** |
| --- | --- | --- | ---: | ---: | ---: |
| 1 | SLICE_X30Y6 | SLICEM.A5FF | **+1.456** | +0.837 | **2.013** |
| 4 | SLICE_X187Y133 | SLICEL.AFF | +1.344 | +1.088 | 1.899 |
| 6 | SLICE_X138Y2 | SLICEM.AFF | +0.691 | +2.095 | 1.243 |
| 3 | SLICE_X215Y25 | SLICEL.AFF | +0.519 | +2.280 | 1.074 |
| 7 | SLICE_X31Y135 | SLICEL.AFF | +0.344 | +2.522 | 0.900 |
| 5 | SLICE_X90Y140 | SLICEL.AFF | +0.308 | +2.585 | 0.864 |
| 0 | SLICE_X45Y40 | SLICEL.AFF | +0.184 | +2.830 | 0.740 |
| **2** | **SLICE_X206Y82** | SLICEM.AFF | **−0.414** | +3.759 | **0.546** |

**结论：hold 与最短数据路径严格负相关。** 按 `min data delay` 排序（2.013 → 0.546）与按
hold 排序（+1.456 → −0.414）几乎完全一致。group 2 的走线最短（0.546 ns < 固定开销 0.961 ns）
所以唯一失败；group 1 走线最长（2.013 ns）所以 hold 最好（+1.456）。

三点派生结论：

1. 违例**纯属物理距离**，与 `bel` 类型无关（SLICEL 与 SLICEM 混排，无分组规律）。
2. 要修 group 2，需要把数据路径拉到 ≥ 0.961 ns，即**补约 0.415 ns**——按单级 LUT1 贡献
   0.074 ns 推算需 **5–6 级**，与上一轮的估算一致。
3. `weight_we` 的 setup 裕量在 group 2 上只有 **+3.759**，但 group 1 已降到 **+0.837**——
   继续加延迟要盯住 setup 最紧的那一组。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 56 个 LUT1 没进网表 | LUT1 1,782 → **1,840**（+58），源码用 `DONT_TOUCH` |
| 缓冲改变了碰撞语义 | 三元表达式结构与优先级未改，只在同拍转发支路替换数据源 |
| `scale_write_exp` 被破坏 | 该缓冲未修改；`scales_reg` / `WADR` 端点在 2,317 条中计数为 **0** |
| IA 三组退化 | `u_mm_tile_ram_act` 端点计数 **0** |
| setup 被 56 个 LUT1 拖垮 | 仍为 0 失败；`cfg_exp` 自身 setup 从 +1.122 改善到 +1.305 |
| 全局 hold +36 说明本轮无效 | 逐端口核对：`cfg_exp` 896 → 0（清零），增加的 36 个来自 `rst` 组漂移 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |
| 布线变差 | 108,224 / 108,224 全通，0 错误 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | `cfg_exp` / 四类 `weight_*` 全扇出 hold+setup（3,160 行） |
| `after_hold_endpoints.tsv` | **全量** 2,317 条 hold 失败端点（slack / startpoint / endpoint） |
| `weight_we_audit/weight_we.tsv` | 8 个 `wr_en_q/D` 的 site / bel / hold / setup / min 数据延迟 |
| `weight_we_audit/group_{0..7}_{min,max}.rpt` | 8 组 × min/max 共 16 份完整路径（`full_clock_expanded` + `input_pins`） |
| `ia_read_setup.rpt` | IA BRAM 读使能 20 条最差 setup（最差 +0.531） |
| `ia_read_enable.tsv` | 从 routed `ENBWREN` 反查的实际连接网 |
| `routed_setup_endpoints.tsv` | **只有表头** —— 0 个 setup 失败端点 |
| `routed_setup_internal.rpt` / `routed_hold_input.rpt` | 分类时序 20 条最差 |
| `routed_timing.rpt` | `report_timing_summary` 全文 |
| `route_stage.txt` / `route_config.txt` / `route_status.rpt` | 最终阶段、参数与源码清单、布线状态 |
| `routed_util.rpt` / `opt_util.rpt` | 布线后与综合后资源（LUT1 = 1,840） |
| `README.md` | 本文件 |

未包含：检查点（约 61 MB）、`vivado.log`（被 `.gitignore` 忽略）。

## 相关目录

- `../soft16_weight_bus_hold_504ddc7/` — 上一轮（宽总线缓冲，`weight_we` 1,136 → 1）
- `../soft16_window_readdata_hold_b33f3bb/` — setup 首次收敛 + scale 写数据缓冲
- `../soft16_ia_addr_hold_152a38c/` — IA 地址/bank 缓冲
- `../soft16_cfg_timing_audit_37b37ed/` — `cfg_col` 的 setup/hold 配对审计
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 含义 |
| --- | --- |
| `cfg_exp` 896 → 0，setup 同时 +1.122 → +1.305 | 56 个 LUT1 **纯赚**：既清 hold 又不伤 setup |
| 448 个 `exp_q` 违例换成 `cfg_col[3]` | 同一 MUX 的另一条腿。要再进一步必须缓冲 `cfg_col` 派生的控制信号，或改用寄存器分离选择逻辑 |
| `cfg_col` 控制腿的 setup 余量 | 上一轮配对审计显示该组最差 setup 仅 **+0.709**，余量紧张，需先重测再动 |
| `k_last[3]` 的 −0.489 消失，WHS → −0.415 | 全局限值已降到 −0.415，是历史最好 |
| `rst` 667 → 704，落点变为 `u_pe_array/valid_q_reg[*]/R` | 新形态，数量第二，需先做 setup/hold 配对审计 |
| `weight_we` group 2 需 5–6 级 LUT1 | 八组对照证明了这一点；但 group 1 的 setup 仅 +0.837，加延迟需同步盯 setup |
| `weight_data`/`addr`/`bank` 1,128 个未清 | D 端保持需求高，单级缓冲只补 0.074；继续加不经济 |

建议顺序：`rst`（704 个，先审计）→ `cfg_col` 控制腿（448 个，需先重测 setup 余量）→
`weight_we` group 2（1 个，5–6 级）。`weight_data` 的 1,128 个建议暂缓。

注意：本版 RTL 已入库，**功能回归仍未做**。
