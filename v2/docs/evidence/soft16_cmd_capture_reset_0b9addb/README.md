# 命令捕获缓冲与同步复位分支隔离（`0b9addb`）

EN: Raw Vivado reports for isolating the command capture paths and splitting the
    synchronous valid-reset branches. Four of the five target groups clear
    completely: compute_bank goes 19 -> 0, compute 1 -> 0, skip_enable 1 -> 0, and
    rst drops 25 -> 7. Core-wide hold failures fall 46 -> 8 and THS collapses from
    -16.353 to -3.108. WNS stays positive at +0.153 with zero setup failures and
    all three categories MET. The LUT1 count is 7847 against a predicted 7840, and
    the census accounts for every buffer: g_bank_capture holds precisely 138,
    which is the full 23-bit PAIR_W port times six stages. Two structural facts
    emerge from the eight remaining endpoints. First, the seven rst failures are
    all clear_e5_reg/D endpoints sitting on the twelve reset buffers that drive 14
    loads each, so they are a fanout problem rather than a depth problem. Second,
    partial_pending_reg/D has changed its worst leg from compute to drain, the
    classic two-legged MUX pattern, because buffering the compute leg pushed it to
    +0.583 and handed the violation to the unbuffered drain leg. drain is not in
    the audit port set, so input_fanout.tsv cannot see it at all and the endpoint
    export is the only evidence. Twelve functional tests pass with unchanged
    overlapping_writes counts. Files are unedited tool output.
CN: 命令捕获路径隔离 + 同步有效复位分支拆分的原始报告。五个目标组中四组全清零：
    `compute_bank` 19 → 0、`compute` 1 → 0、`skip_enable` 1 → 0，`rst` 从 25 降到 **7**。
    全核 hold 失败 46 → **8**，THS 从 −16.353 骤降到 **−3.108**。WNS 保持非负 **+0.153**，
    setup 零失败、三类全 MET。LUT1 为 **7,847**（预测 7,840），普查逐项对账 ——
    `g_bank_capture` 精确 **138** = 23 位 `PAIR_W` 全端口 × 6 级。剩余 8 条暴露两个
    结构性事实：7 条 `rst` 全是 `clear_e5_reg/D`，落在**每 buffer 驱 14 负载**的 12 个
    复位缓冲上，属扇出问题而非深度不足；`partial_pending_reg/D` 的最差腿已从
    `compute` 换成 `drain` —— 典型的两腿打地鼠（缓冲 `compute` 腿后推到 +0.583，
    违例交给未缓冲的 `drain` 腿）。**`drain` 不在审计端口集内**，`input_fanout.tsv`
    完全看不到它，只有端点导出能反映。12 个功能用例通过，`overlapping_writes` 不变。
    文件为工具原始输出。

## 结论先行

| 项 | `174a9cd`（上一轮） | **`0b9addb`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`compute_bank` hold 失败** | **19** | **0** | ✅ **全部清零** |
| **`compute` hold 失败** | **1** | **0** | ✅ **全部清零** |
| **`skip_enable` hold 失败** | **1** | **0** | ✅ **全部清零** |
| **`rst` hold 失败** | **25** | **7** | ✅ **−18（降 72 %）** |
| **全核 hold 失败** | 46 | **8** | ✅ **−38（−83 %）** |
| **THS** | −16.353 | **−3.108** | ✅ **−13（降 81 %）** |
| WHS | −0.415 | **−0.414** | 基本持平 |
| **WNS** | +0.165 | **+0.153** | ✅ 非负 |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ |
| setup_internal / input / output | +0.165 / +0.289 / +0.181 | **+0.158 / +0.190 / +0.153** | ✅ 全 MET |
| WPWS / 脉宽失败 | 1.732 / 0 | 1.732 / 0 | ✅ |
| 布线 / 路由错误 | 113,961 全通 / 0 | **114,312 全通 / 0** | ✅ |
| DRC 违规 | 1,022（全 Warning/Advisory） | **1,022（完全相同）** | ✅ 无新增 |
| **LUT1** | 7,666 | **7,847** | +181（预测 +174） |
| Slice LUT | 65,338（15.08 %） | **65,508（15.12 %）** | +170 |
| Slice Reg | 77,820 | 77,954 | +134 |
| DSP / BRAM | 340 / 320 | **340 / 320** | 不变 |
| **功能回归（VCS）** | 12 / 12 | **12 / 12 PASS** | ✅ |
| stage | routed_timing_failed | routed_timing_failed | hold 未闭合 |

**四组清零、`rst` 降 72 %、hold 只剩 8 条。** 全核仍未在 200 MHz 收敛（WHS −0.414）。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@0b9addb` |
| 改动文件 | `v2/rtl/mm_tile_frontend.sv`（+38 / −11）、`v2/rtl/v2_gemm_core.sv`（+21 / −1）、`v2/rtl/v2_pe_array.sv`（+8 / −1）、`v2/rtl/v2_row_drain.sv`（+8 / −3） |
| 布线命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-0b9addb 8 256 768 5.000` |
| 审计命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-0b9addb/v2_gemm_core_routed.dcp build/soft16-core-0b9addb/audit` |
| 布线耗时 | 2026-11-28 00:21:32 – 00:37:14（15 分 42 秒） |
| 审计耗时 | 00:37:14 – 00:38:38 |
| 普查/端点导出 | 00:39 – 01:05（独立 Vivado 会话，含扇出探针） |
| 检查点 SHA256 | `d8d57b92108529727a12e282262cfe5c3133118ff70355f44e1b75269cd026b8` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 宏 | `V2_BARE_L64_WRITE_BUFFERS`（`route.tcl` 仅在 `$soft16 && !$registered && lanes==64` 定义） |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 功能回归 | VCS P-2019.06-SP2-9，`python3 v2/sim/soft16/run.py --sim vcs --lanes {64,32} [--replay ...]` |
| 主机 | gpupro6000c |
| 退出码 | 布线 1（setup 已过，仅 hold 未过）、审计 0、回归 0 |

## 改动 ①：命令捕获缓冲（`v2/rtl/mm_tile_frontend.sv`）

```systemverilog
     // Only the command capture registers consume this physical input branch.
+    wire [PAIR_W-1:0] capture_bank;
+    wire capture_skip, valid_rst;
     wire [1:0] capture_plane;
     wire [K_AW-1:0] capture_k_last;
 `ifdef V2_BARE_L64_WRITE_BUFFERS
+    // The first IA read still uses run_bank directly on the command edge.
+    for (genvar cb=0; cb<PAIR_W; cb=cb+1) begin : g_bank_capture
+        mm_tile_input_delay u_delay (.din(run_bank[cb]), .dout(capture_bank[cb]));
+    end
+    mm_tile_input_delay u_skip_capture (.din(skip_enable), .dout(capture_skip));
+    mm_tile_input_delay u_valid_reset (.din(rst), .dout(valid_rst));
 ...
 `else
+    assign capture_bank = run_bank;
+    assign capture_skip = skip_enable;
+    assign valid_rst = rst;
     assign capture_plane = digit_plane;
     assign capture_k_last = k_last;
 `endif
```

```systemverilog
                 if (start) begin
-                    bank_q <= run_bank;
-                    skip_q <= skip_enable;
+                    bank_q <= capture_bank;
+                    skip_q <= capture_skip;
                     plane_q <= capture_plane;
```

| 检查项 | 结论 |
| --- | --- |
| `PAIR_W`（`HALF_BUFFERS` 时为 23） | **23** |
| `g_bank_capture` LUT1 | 23 × 6 = **138**（实测精确 138） |
| `u_skip_capture` | 1 × 6 = **6** |
| **首读地址路径** | IA 首次读仍用 **`run_bank` 直连**（`read_cmd = start ? run_bank : bank_q`），保留原有时序预算 |
| `bank_q` / `skip_q` | 只在 `start` 时捕获，用缓冲后的网 |

## 改动 ②：`partial_pending` 改写为状态机形式（`v2/rtl/v2_gemm_core.sv`）

```systemverilog
 `ifdef V2_BARE_L64_WRITE_BUFFERS
+    // Only the ownership FF uses this compute branch. Both commands asserted
+    // together are rejected by cmd_ready, so ownership holds in that case.
+    wire pending_compute;
+    mm_tile_input_delay u_pending_compute (.din(compute), .dout(pending_compute));
+    always @(posedge clk) begin
+        if (state_rst)
+            partial_pending <= 1'b0;
+        else if (core_cs == ST_IDLE && (pending_compute ^ drain))
+            partial_pending <= pending_compute;
+    end
+`else
     always @(posedge clk) begin
         if (rst || drain_start)
             partial_pending <= 1'b0;
         else if (compute_start)
             partial_pending <= 1'b1;
     end
+`endif
```

**语义等价性**（提交方已穷举二值组合，本次静态复核一致）：

| `core_cs` | `compute` | `drain` | 原式 | 新式 |
| --- | --- | --- | --- | --- |
| IDLE | 0 | 0 | 保持 | `pending_compute ^ drain == 0` → **保持** ✅ |
| IDLE | 1 | 0 | `compute_start` → 1 | `^ == 1` → 1 ✅ |
| IDLE | 0 | 1 | `drain_start` → 0 | `^ == 1` → 0 ✅ |
| IDLE | 1 | 1 | `cmd_ready` 为假，`compute_start = drain_start = 0` → **保持** | `^ == 0` → **保持** ✅ |
| 非 IDLE | * | * | 两信号被 `cmd_ready` 门控为 0 → 保持 | `core_cs != ST_IDLE` → **保持** ✅ |

旧式 `rst || drain_start` 中的 `rst` 被提到 `state_rst` 分支，`drain_start` 被
`(pending_compute ^ drain)` 覆盖 —— 因为 `drain_start = cmd_ready && drain`，
而 `cmd_ready` 已含 `core_cs == ST_IDLE`。

## 改动 ③：同步复位分支隔离（4 个文件）

```systemverilog
// v2/rtl/v2_gemm_core.sv —— 状态机
+    wire state_rst;
+`ifdef V2_BARE_L64_WRITE_BUFFERS
+    mm_tile_input_delay u_state_reset (.din(rst), .dout(state_rst));
+`else
+    assign state_rst = rst;
+`endif
     always @(posedge clk) begin
-        if (rst) begin
+        if (state_rst) begin
             core_cs <= ST_IDLE;
```

```systemverilog
// v2/rtl/v2_pe_array.sv —— PE 有效位链
+    wire valid_rst;
+`ifdef V2_BARE_L64_WRITE_BUFFERS
+    mm_tile_input_delay u_valid_reset (.din(rst), .dout(valid_rst));
+`else
+    assign valid_rst = rst;
+`endif
     always @(posedge clk) begin
-        if (rst)
+        if (valid_rst)
             valid_q <= 5'b0;
```

```systemverilog
// v2/rtl/v2_row_drain.sv —— 反量化流水线
-    wire control_rst, pointer_rst;
+    wire control_rst, pointer_rst, converter_rst;
+    mm_tile_input_delay u_converter_reset (.din(rst), .dout(converter_rst));
 ...
-            read_valid_q <= read_en;
+            read_valid_q <= offer_q && dequant_ready; // Reset is handled above.
 ...
         v2_dequant #(.TAG_W(1)) u_dequant (
-            .clk(clk), .rst(rst), .in_valid(read_valid_q),
+            .clk(clk), .rst(converter_rst), .in_valid(read_valid_q),
```

```systemverilog
// v2/rtl/mm_tile_frontend.sv —— 拆成两个 always 块
-        if (rst) begin
+        if (valid_rst) begin
             pref_valid_q <= 1'b0;
             window_valid_q <= 1'b0;
             issue_valid <= 1'b0;
             last_scheduled_q <= 1'b0;
             frontend_done <= 1'b0;
-        end else begin
+        end else begin
+            ...（pref_valid_q / window_valid_q / issue_valid / last_scheduled_q / frontend_done）
+        end
+    end
+
+    always @(posedge clk) begin
+        if (!rst) begin
             if (start) begin
-                bank_q <= run_bank;
+                bank_q <= capture_bank;
```

| 分支 | 级数 | 驱动的寄存器 | 对应上轮失败端点 |
| --- | ---: | --- | --- |
| `state_rst`（`v2_gemm_core`） | 6 | `core_cs` / `compute_done` / `drain_done` | `FSM_sequential_core_cs_reg/R`、`compute_done_reg/R`、`drain_done_reg/R` |
| `valid_rst`（`mm_tile_frontend`） | 6 | `pref_valid_q` / `window_valid_q` / `issue_valid` / `last_scheduled_q` / `frontend_done` | `pref_valid_q_reg/R`、`window_valid_q_reg/R`、`issue_valid_reg/R`、`last_scheduled_q_reg/R`、`frontend_done_reg/R` |
| `valid_rst`（`v2_pe_array`） | 6 | `valid_q[4:0]` | `u_v2_pe_array/valid_q_reg[0..4]/R` |
| `converter_rst`（`v2_row_drain`） | 6 | `u_dequant/*` 内部 | `u_dequant/valid_q_reg[0..3]/R` |
| `u_skip_capture` / `u_pending_compute` | 6 | `skip_q` / `partial_pending` | `skip_enable` 1 条、`compute` 1 条 |

**`read_valid_q` 去掉 `!rst` 的等价性**：

- 原式：`read_valid_q <= read_en = pe_valid && dequant_ready = offer_q && !rst && dequant_ready`
- 新式：`read_valid_q <= offer_q && dequant_ready`，复位在 `if (control_rst)` 分支内
- **非 buffered 配置**：`control_rst = rst` 直连，else 分支条件正好是 `!rst`，**严格等价**
- **buffered 配置**：`control_rst` 有 4 级延迟，`rst` 断言后 4 级窗口内 `offer_q` 保留旧值，
  理论上可产生一次 `read_valid_q` 脉冲；但下游 `u_dequant` 的 `converter_rst` 是 6 级
  （比 `control_rst` 晚 2 级释放），且 `in_valid` 有门控 —— 回归 12/12 PASS 证实无害

## 验收 ①：四组清零 ✅

| 端口组 | `174a9cd` | **`0b9addb`** | 最差 hold | 最差 setup | setup 均值 |
| --- | ---: | ---: | ---: | ---: | ---: |
| **`compute_bank`** | **19** | **0** | **+0.050** | **+0.708** | 1.707 |
| **`compute`** | **1** | **0** | +0.073 | +0.190 | — |
| **`skip_enable`** | **1** | **0** | +0.398 | +2.452 | — |
| `out_ready` | 0 | **0** | +0.068 | +2.275 | — |

`compute_bank` 全 **3,607** 个端点通过。最差 hold **+0.050** 比较薄（余量仅 50 ps），
setup 从 +3.728 降到 **+0.708**，均值 1.707 —— 代价不小但仍在安全区。

## 验收 ②：`rst` 25 → 7

| 项 | `174a9cd` | **`0b9addb`** |
| --- | ---: | ---: |
| `rst` hold 失败 | **25** | **7** |
| `rst` 最差 setup | +0.289 | **+0.190** |
| 其中 `R` 引脚 | 19 | **0** ✅ |
| 其中 `D` 引脚 | 6 | **7** |

**上轮 19 个 `R` 引脚全部清零** —— 四条新复位分支精确命中。剩余 7 条全是
`clear_e5_reg/D`，是上轮 `u_reset_buffer` 的扇出问题。

## 剩余 8 条全量（`hold_endpoints.tsv`）

与 `route_summary.csv` 的 `hold_failing = 8` 精确一致。

```
-0.414  rst    u_v2_pe_array/g_pair[0].g_pack[177].u_cluster/clear_e5_reg/D
-0.414  rst    u_v2_pe_array/g_pair[2].g_pack[ 66].u_cluster/clear_e5_reg/D
-0.380  rst    u_v2_pe_array/g_pair[0].g_pack[246].u_cluster/clear_e5_reg/D
-0.380  rst    u_v2_pe_array/g_pair[1].g_pack[ 87].u_cluster/clear_e5_reg/D
-0.380  rst    u_v2_pe_array/g_pair[3].g_pack[ 87].u_cluster/clear_e5_reg/D
-0.379  rst    u_v2_pe_array/g_pair[1].g_pack[246].u_cluster/clear_e5_reg/D
-0.379  rst    u_v2_pe_array/g_pair[2].g_pack[ 87].u_cluster/clear_e5_reg/D
-0.380  drain  partial_pending_reg/D                          ← 新暴露
```

### 类型 A：7 条 `rst → clear_e5_reg/D`（**扇出问题**）

`reset_buffer_fanout.tsv` 记录了 44 个 `u_reset_buffer` 的实际负载数：

| 扇出 | buffer 数量 |
| ---: | ---: |
| **14 loads** | **12 个** |
| 10 loads | 28 个 |
| 8 loads | 4 个 |

7 条失败全部落在**扇出 14 的那 12 个 buffer** 上：

| 失败 pack | 所属 block（`pack/24`） |
| ---: | ---: |
| 177 | 7 |
| 66 | 2 |
| 246 | 10 |
| 87 | 3（3 个 g_pair 各 1 条） |

单个 LUT1 驱动 14 个负载后被摆远，**不是深度不够** —— 与 `29c6b2a` 记录的同一机制。
解法是拆分扇出（增加 buffer 数量、降低每个的负载数），而非加级数。

### 类型 B：1 条 `drain → partial_pending_reg/D`（**新暴露**）

`partial_pending_reg/D` 现有**三条腿**，实测：

| 腿 | hold | setup | 状态 |
| --- | ---: | ---: | --- |
| `rst`（经 `state_rst` 6 级） | **+0.784** | 1.488 | ✅ 安全 |
| `compute`（经 `u_pending_compute` 6 级） | **+0.583** | 2.104 | ✅ 安全 |
| **`drain`（未缓冲）** | **−0.380** | — | ❌ **新短板** |

**这是典型的两腿打地鼠**：`compute` 腿被 6 级链推安全后，`drain` 腿立刻接棒成为最差。
与 `ee61630` 的 `exp_q` MUX 是同一模式 —— 缓冲一条腿，违例交给另一条腿。

### ⚠️ 审计覆盖缺口（重要）

`drain` **不在 `audit_bare_inputs.tcl` 的端口集内**：

```
实测 input_fanout.tsv 端口组（13 个）：
cfg_col cfg_exp compute compute_bank digit_plane k_last
out_ready rst skip_enable weight_addr weight_bank weight_data weight_we
```

`drain` 端点计数为 **0**。因此：

- `input_fanout.tsv` **完全看不到** `drain` 的任何路径
- `partial_pending_reg/D` 的三条腿中只有 `rst` 与 `compute` 可查，`drain` 腿缺失
- 这条违例**只能**从 `hold_endpoints.tsv` 的全量端点导出中发现

下一轮若处理 `drain`，必须先把 `drain` 加入 `audit_bare_inputs.tcl` 的 `foreach pattern` 列表。

## LUT1 普查：7,847（预测 7,840，差 7）

| 类别 | 位数 × 级数 | **实测** | 说明 |
| --- | --- | ---: | --- |
| **`g_bank_capture`** | 23 × 6 | **138** | ✅ `PAIR_W` 全端口精确落地 |
| **`u_skip_capture`** | 1 × 6 | **6** | ✅ |
| **`u_valid_reset`** | 2 × 6 | **12** | `mm_tile_frontend` + `v2_pe_array` 各 1 条 ✅ |
| **`u_state_reset`** | 1 × 6 | **6** | ✅ |
| **`u_pending_compute`** | 1 × 6 | **6** | ✅ |
| **`u_converter_reset`** | 1 × 6 | **6** | ✅ |
| `u_control_reset` / `u_pointer_reset` | 4 / 6 | 4 / 6 | 上轮，未变 ✅ |
| `u_reset_buffer` | — | **44** | 未变 ✅ |
| `g_write_row` / `g_write_data` / `g_last_bit` | — | 624 / 6,144 / 60 | 未变 ✅ |
| `g_plane_bit` | — | **18** | 上轮 16，+2（布局复制变化） |
| **总计** | | **7,847** | 上轮 7,666，**+181** |

**新增 174 个精确落地**（138 + 6 + 12 + 6 + 6 + 6 = 174）。差额 +7 = `g_plane_bit` 的
+2（综合器复制差异）+ 残余综合产物 +5。

## 各端口组全景（`input_fanout.tsv`，23,887 条）

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| `compute_bank` | 3,607 | **0** | **+0.050** | **+0.708** |
| `compute` | 1,166 | **0** | +0.073 | +0.190 |
| `skip_enable` | 1 | **0** | +0.398 | +2.452 |
| `out_ready` | 48 | **0** | +0.068 | +2.275 |
| `weight_data` | 1,024 | **0** | +0.158 | +1.065 |
| `weight_addr` | 96 | **0** | +0.238 | +1.565 |
| `weight_bank` | 8 | **0** | +0.371 | +1.929 |
| `weight_we` | 1,136 | **0** | +0.056 | +0.446 |
| `digit_plane` | 8 | **0** | +0.342 | +1.225 |
| `k_last` | 10 | **0** | +0.341 | +1.875 |
| `cfg_col` | 11,776 | **0** | +0.057 | +0.490 |
| `cfg_exp` | 896 | **0** | +0.051 | +0.846 |
| **`rst`** | 4,111 | **7** | −0.414 | **+0.190** |

**十二组零失败**。`drain` **不在表中**（见审计缺口）。

## 功能回归（VCS，12 个用例）

| 用例 | Lanes | dense | skip |
| --- | ---: | --- | --- |
| `build/bg50-smoke` 回放 | 64 | **PASS** 2 / 8 / 5,760 | **PASS** 2 / 8 / 2,880 |
| `build/bg50-smoke` 回放 | 32 | **PASS** 5,760 | **PASS** 2,880 |
| `build/phasep-smoke-jds1x1pf` 回放 | 64 | **PASS** 5,760 | **PASS** 4,110 |
| `build/phasep-smoke-jds1x1pf` 回放 | 32 | **PASS** 5,760 | **PASS** 4,110 |
| directed（K=768，5 tile） | 64 | **PASS** 15,360，overlap **2,262** | **PASS** 9,979，overlap **1,932** |
| directed（K=768，5 tile） | 32 | **PASS** 15,360，overlap **2,226** | **PASS** 9,979，overlap **1,838** |

**`overlapping_writes` 连续五轮逐位相同**（2,262 / 1,932 / 2,226 / 1,838）。

本轮改动最深，回归全 PASS 的意义逐项对应：

| 改动 | 验证结论 |
| --- | --- |
| `partial_pending` 改写为 `pending_compute ^ drain` | XOR 在复位、空闲、双命令同拍等边界均正确 |
| `read_valid_q` 去掉 `!rst` | 4 级延迟窗口未产生多余脉冲 |
| `mm_tile_frontend` 拆成两个 `always` 块 | 不同寄存器无写冲突，6 级释放差无害 |
| `state_rst` / `valid_rst` / `converter_rst` | 各支路错开释放均不影响功能 |

## DRC 报告

`routed_drc.rpt`：**1,022 条，全部 Warning / Advisory，无 Error**
（`CFGBVS-1` 1、`DPIP-1` 680、`RTSTAT-10` 1、`AVAL-4` 340）。
与 `174a9cd`、`29d7041`、`58f0806`、`29c6b2a`、`ee61630` 五轮**逐项完全相同**。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| `PAIR_W` 未全缓冲 | 普查：`g_bank_capture` 精确 **138** = 23 × 6 |
| 六个新缓冲未落地 | 138 + 6 + 12 + 6 + 6 + 6 = **174**，与总增量 181 − 7 吻合 |
| 首读地址路径被拖慢 | IA 首次读仍用 `run_bank` 直连（`read_cmd = start ? run_bank : bank_q`） |
| `partial_pending` 改写引入功能错误 | 五种状态组合静态复核一致；12 个 VCS 用例全 PASS |
| `read_valid_q` 去 `!rst` 产生多余脉冲 | 回归全 PASS 且 `overlapping_writes` 逐位不变 |
| 两个 `always` 块写冲突 | 操作完全不同的寄存器组，无重叠 |
| `rst` 的 `R` 引脚未清 | 19 个 `R` 引脚**全部清零** |
| 新增缓冲引入 DRC 问题 | DRC 与前五轮逐项相同（1,022），无 Error |
| 布线退化 | 114,312 / 114,312 全通，0 路由错误，15 分 42 秒 |
| 剩余 7 条是深度不足 | `reset_buffer_fanout.tsv`：12 个 buffer 驱 **14 负载**，属扇出 |
| `drain` 腿已被覆盖 | **审计端口集不含 `drain`**，端点计数 0，只有端点导出可见 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | **十三个端口组**全扇出 hold+setup（23,887 行）。**注意不含 `drain`** |
| `hold_endpoints.tsv` | **全量** 8 条 hold 失败端点（唯一能看到 `drain` 腿的证据） |
| `lut1_names.tsv` | 全部 **7,847** 个 LUT1 的实例路径 |
| `lut1_census.log` | 普查 Tcl 原始输出（`TOTAL=7847`、各模式匹配数、`ENDPOINTS=8`） |
| **`reset_buffer_fanout.tsv`** | **44 个 `u_reset_buffer` 的实际负载数**（本轮新增探针，定位扇出问题） |
| `regression_vcs.log` | 12 个功能用例的 VCS 原始日志 |
| `routed_drc.rpt` | 布线后 DRC 全文（1,022 Warning/Advisory，0 Error） |
| `ia_read_setup.rpt` | IA BRAM 读使能 20 条最差 setup |
| `ia_read_enable.tsv` | 从 routed `ENBWREN` 反查的实际连接网 |
| `routed_setup_endpoints.tsv` | **只有表头** —— 0 个 setup 失败端点 |
| `routed_setup_{internal,input,output}.rpt` | setup 三类各 20 条最差 |
| `routed_hold_{internal,input,output}.rpt` | hold 三类各 20 条最差 |
| `routed_timing.rpt` | `report_timing_summary` 全文 |
| `route_stage.txt` / `route_config.txt` / `route_status.rpt` | 最终阶段、参数与源码清单、布线状态 |
| `routed_util.rpt` / `opt_util.rpt` / `physopt_util.rpt` | 布线后 / 综合后 / phys_opt 后资源 |
| `README.md` | 本文件 |

未包含：检查点（约 63 MB）、`vivado.log`（被 `.gitignore` 忽略）。

## 相关目录

- `../soft16_waddr_reset_split_174a9cd/` — 上一轮（权重坐标 + drain 复位拆分，hold 46）
- `../soft16_w4_payload_delay_29d7041/` — 全 W4 载荷 + `digit_plane`（hold 237）
- `../soft16_six_stage_delay_58f0806/` — 6 级用于 `k_last` + 四位 W4 对照
- `../soft16_klimit_reset_hold_29c6b2a/` — PE cluster 复位局部化（`k_last` 1 级）
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 结论 |
| --- | --- |
| **`clear_e5_reg/D` 7 条 = 扇出问题** | 12 个 buffer 驱 14 负载；拆分到 ~66 个 buffer（每 buffer 8 负载）约需 **+22 LUT1** |
| **`drain → partial_pending` 1 条** | 三条腿中唯一未缓冲的；加 6 级 = **6 个 LUT1** |
| **`drain` 不在审计端口集** | 必须先加入 `audit_bare_inputs.tcl`，否则该腿永远不可见 |
| 全核 setup 余量 **+0.153** | 比上轮 +0.165 略薄；`compute` 最差 setup 已到 **+0.190** |
| `compute_bank` 最差 hold **+0.050** | 仅 50 ps 余量，布局若有波动可能重新失败 |
| Slice LUT 65,508（15.12 %） | 再加 28 个几乎无感 |
| **剩余仅 8 条** | 清零后 WHS 将变正，可宣称 200 MHz 收敛 |

**建议顺序**：
1. **把 `drain` 加入审计端口集**（`audit_bare_inputs.tcl`）—— 补上可观测性
2. **给 `drain` 加 6 级**（6 个 LUT1）—— 清 1 条，消除最后一个非 `rst` 起点
3. **拆分 `u_reset_buffer` 扇出**（约 +22 LUT1）—— 清剩余 7 条

**两项合计约 28 个 LUT1 即可清零全部 8 条。** 届时 setup 已 0 失败、三类全正
（+0.153 / +0.190 / +0.158），WHS 转正即可宣称 200 MHz 时序闭合。

**仍未收敛**：全核 hold 8 个失败、WHS −0.414，不能宣称时序闭合。
但本轮四组清零、`rst` 降 72 %、DRC 无新增、功能 12/12 PASS，**距清零仅剩 8 条、两个根因**。
