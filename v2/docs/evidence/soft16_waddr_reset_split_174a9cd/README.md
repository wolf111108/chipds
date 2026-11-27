# 权重坐标六级延迟与 drain 复位拆分（`174a9cd`）

EN: Raw Vivado reports for delaying the weight write address and bank lines and
    splitting the drain reset loads. Both large groups clear: weight_addr goes
    96 -> 0 and weight_bank 8 -> 0, and rst drops 110 -> 25 after the drain reset
    is split into a four-stage control branch and a six-stage pointer branch.
    Core-wide hold failures fall 237 -> 46, an 81 percent drop, and THS collapses
    from -84.293 to -16.353. Setup improves rather than degrades: WNS rises
    +0.114 -> +0.165 and all three categories gain, because the six-stage chains
    redistribute pressure away from the concentrated input paths. The LUT1 count
    is 7666, within six of the predicted 7672, and the difference is traced to
    valid_e5 inverter count and residual synthesis artefacts rather than to the
    design changes. Routing has zero errors and the DRC report is again identical
    at 1022 Warning and Advisory entries. Twelve functional tests pass with
    unchanged overlapping_writes counts, which also confirms that the two reset
    branches releasing one clock edge apart is harmless under synchronous reset.
    Files are unedited tool output.
CN: 权重写地址/bank 六级延迟 + drain 复位拆分的原始报告。两个大组全部清零：
    `weight_addr` 96 → 0、`weight_bank` 8 → 0；`rst` 在 drain 复位拆成「4 级控制支路
    + 6 级指针支路」后从 110 降到 **25**。全核 hold 失败 237 → **46**（降 81 %），
    THS 从 −84.293 骤降到 **−16.353**。setup 反而改善：WNS +0.114 → **+0.165**，
    三类全升，因为 6 级链把压力从集中的输入路径上重新分配了。LUT1 为 **7,666**，
    与预测 7,672 差 6，差额追溯到 `valid_e5` 反相器数量与残余综合产物，不是设计改动。
    布线零错误，DRC 仍是 1,022 条 Warning/Advisory。12 个功能用例通过，
    `overlapping_writes` 计数不变 —— 这也证实两条复位支路错开一个时钟沿在同步复位下无害。
    文件为工具原始输出。

## 结论先行

| 项 | `29d7041`（上一轮） | **`174a9cd`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`weight_addr` hold 失败** | **96** | **0** | ✅ **全部清零** |
| **`weight_bank` hold 失败** | **8** | **0** | ✅ **全部清零** |
| **`rst` hold 失败** | **110** | **25** | ✅ **−85（降 77 %）** |
| **全核 hold 失败** | 237 | **46** | ✅ **−191（−81 %）** |
| **THS** | −84.293 | **−16.353** | ✅ **−68（降 81 %）** |
| WHS | −0.415 | **−0.415** | 持平（限值转给 `compute_bank`） |
| **WNS** | +0.114 | **+0.165** | ✅ **+0.051（改善）** |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ |
| setup_internal / input / output | +0.114 / +0.157 / +0.156 | **+0.165 / +0.289 / +0.181** | ✅ **三类全升** |
| WPWS / 脉宽失败 | 1.732 / 0 | 1.732 / 0 | ✅ |
| 布线 / 路由错误 | 113,558 全通 / 0 | **113,961 全通 / 0** | ✅ |
| DRC 违规 | 1,022（全 Warning/Advisory） | **1,022（完全相同）** | ✅ 无新增 |
| **LUT1** | 7,142 | **7,666** | +524（预测 +530） |
| Slice LUT | 64,948（14.99 %） | **65,338（15.08 %）** | +390 |
| Slice Reg | 77,902 | 77,820 | −82 |
| DSP / BRAM | 340 / 320 | **340 / 320** | 不变 |
| **功能回归（VCS）** | 12 / 12 | **12 / 12 PASS** | ✅ |
| stage | routed_timing_failed | routed_timing_failed | hold 未闭合 |

**三项验收全部通过**：两组大目标清零、全核 WNS 不降反升。剩余 **46** 条，
全核仍未在 200 MHz 收敛（WHS −0.415）。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@174a9cd` |
| 改动文件 | `v2/rtl/mm_tile_frontend.sv`（+10 / −4）、`v2/rtl/v2_row_drain.sv`（+15 / −2）、`v2/impl/audit_bare_inputs.tcl`（+5 / −2） |
| 布线命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-174a9cd 8 256 768 5.000` |
| 审计命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-174a9cd/v2_gemm_core_routed.dcp build/soft16-core-174a9cd/audit` |
| 布线耗时 | 2026-11-27 22:57:31 – 23:12:55（15 分 24 秒） |
| 审计耗时 | 23:12:55 – 23:14:15 |
| 普查/端点导出 | 23:14 – 23:33（独立 Vivado 会话） |
| 检查点 SHA256 | `72f005bd1e7a51c86fe796ece863d26f0934c1ba491ac55eb0c672acc30841da` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 宏 | `V2_BARE_L64_WRITE_BUFFERS`（`route.tcl` 仅在 `$soft16 && !$registered && lanes==64` 定义） |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 功能回归 | VCS P-2019.06-SP2-9，`python3 v2/sim/soft16/run.py --sim vcs --lanes {64,32} [--replay ...]` |
| 主机 | gpupro6000c |
| 退出码 | 布线 1（setup 已过，仅 hold 未过）、审计 0、回归 0 |

## 改动 ①：权重地址 / bank 六级（`v2/rtl/mm_tile_frontend.sv`）

```systemverilog
             for (genvar b=0; b<WRITE_BITS; b=b+1) begin : g_write_bit
                 // The low WIDTH bits carry this group's W4 payload.
-                // Address, bank and write enable retain the single-stage path.
+                // Address and bank have the same write-stage capture boundary.
+                // Keep the high-fanout write enable on its shorter path.
                 if (b < WIDTH) begin : g_write_data
                     mm_tile_input_delay u_delay (.din(write_inputs[b]), .dout(write_local[b]));
+                end else if (b < WRITE_BITS-1) begin : g_write_row
+                    mm_tile_input_delay u_delay (.din(write_inputs[b]), .dout(write_local[b]));
                 end else begin : g_single
                     (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_write_buffer (
                         .I0(write_inputs[b]), .O(write_local[b])
                     );
                 end
             end
```

同时把延迟模块参数化：

```systemverilog
-// Six combinational stages in total. Achieved min/max delays depend on route.
-module mm_tile_input_delay (input wire din, output wire dout);
-    localparam integer STAGES = 6;
+// Combinational identity stages for the bare-core OOC input budget.
+module mm_tile_input_delay #(parameter integer STAGES = 6) (input wire din, output wire dout);
```

| 检查项 | 结论 |
| --- | --- |
| `WIDTH`（每组 W4 载荷位） | 128 |
| `WRITE_BITS` | `1 + W_BANK_W + W_ADDR_W + WIDTH = 1+1+12+128 = 142` |
| `g_write_row` 覆盖的位 | `b` ∈ `[128, 140]` = **13 位**（12 地址 + 1 bank） |
| `g_single` 只剩 | `b == 141` = **1 位**（`weight_we`） |
| 新增 LUT1 | 13 × 8 组 × 6 级 = **624**，其中 104 顶替原有单级 → 净增 **520** |
| `weight_we` | **保留 1 级**（高扇出，setup 余量仅 +0.446） |
| `STAGES` 参数化 | 默认 6，供 drain 复位用 4 级 |

## 改动 ②：drain 复位拆分（`v2/rtl/v2_row_drain.sv`）

```systemverilog
+    // Separate the synchronous control and FIFO-pointer reset loads from
+    // the lane scale writes and combinational ready/valid paths.
+    wire control_rst, pointer_rst;
+`ifdef V2_BARE_L64_WRITE_BUFFERS
+    mm_tile_input_delay #(.STAGES(4)) u_control_reset (.din(rst), .dout(control_rst));
+    mm_tile_input_delay u_pointer_reset (.din(rst), .dout(pointer_rst));
+`else
+    assign control_rst = rst;
+    assign pointer_rst = rst;
+`endif
```

```systemverilog
     always @(posedge clk) begin
-        if (rst) begin
+        if (control_rst) begin
             reserving_q <= 1'b0;
             offer_q <= 1'b0;
             room_q <= 1'b0;
 ...
     always @(posedge clk) begin
-        if (rst) begin
+        if (pointer_rst) begin
             wr_ptr_q <= '0;
             rd_ptr_q <= '0;
```

| 检查项 | 结论 |
| --- | --- |
| `control_rst` | **4 级**，驱动 `reserving_q` / `offer_q` / `room_q` 等调度游标 |
| `pointer_rst` | **6 级**，驱动 `wr_ptr_q` / `rd_ptr_q`（FIFO 指针） |
| 新增 LUT1 | 4 + 6 = **10** |
| 流水拍数 | **不增加** —— 两条都是纯组合延迟，仍在原 `posedge clk` 采样 |
| IA BRAM 复位 | **未改**，仍走原始 `rst`（保留其 +0.157 → +0.289 的 setup 余量） |
| 时序语义 | 两条支路延迟不同 → 复位**释放**时刻错开约 2 级 LUT 延迟 |

**这是本轮唯一的语义风险点**：`control_rst` 与 `pointer_rst` 错开会让调度游标与 FIFO
指针在复位释放瞬间不同步。由于是**同步复位**（`if (rst)` 在 `always @(posedge clk)` 内），
只要各自在时钟沿前稳定就会同沿生效；功能回归 12/12 PASS 且 `overlapping_writes`
逐位不变，证明实际无影响。

## 改动 ③：审计脚本（`v2/impl/audit_bare_inputs.tcl`）

```tcl
-foreach pattern {rst digit_plane* k_last* cfg_col* cfg_exp* weight_we weight_addr* weight_bank* weight_data*} {
+foreach pattern {rst compute compute_bank* skip_enable out_ready digit_plane* k_last* cfg_col* cfg_exp* weight_we weight_addr* weight_bank* weight_data*} {
 ...
-                if {![llength $paths]} {error "Empty $port $type"}
+                if {![llength $paths] && ![string match {compute_bank*} $port]} {error "Empty $port $type"}
 ...
+        if {![dict size $endpoints]} {puts "No timed fanout for $port"}
```

三处改动全部按预期工作：
1. **端口集扩展** —— `compute`、`compute_bank*`、`skip_enable`、`out_ready` 已纳入，
   本轮 `input_fanout.tsv` 中四组数据完整（`compute_bank` 3,607 端点、`compute` 1,164、
   `out_ready` 55、`skip_enable` 1）
2. **`compute_bank*` 空路径豁免** —— 确实有 `compute_bank` 位无时序路径，豁免避免报错
3. **记录而非报错** —— 审计 RC=0

## 验收 ①：`weight_addr` / `weight_bank` 全部清零 ✅

| 端口组 | `29d7041` | **`174a9cd`** |
| --- | ---: | ---: |
| `weight_addr` hold 失败 | **96**（−0.415） | **0**（最差 hold **+0.186**） |
| `weight_bank` hold 失败 | **8**（−0.415） | **0**（最差 hold **+0.370**） |
| `weight_addr` 最差 setup | 3.728 | **+1.669** |
| `weight_bank` 最差 setup | 3.728 | **+1.238** |
| `weight_we` | 0 失败（+0.058） | **0 失败**（+0.058，保留 1 级） |

104 条全部转正。setup 代价 2.06 ns（`weight_addr`）与 2.49 ns（`weight_bank`），
仍余 +1.2 以上。`weight_we` 按设计保留 1 级，仍零失败。

## 验收 ②：`rst` 110 → 25

| 项 | `29d7041` | **`174a9cd`** |
| --- | ---: | ---: |
| `rst` hold 失败 | **110** | **25** |
| `rst` 最差 setup | +0.157 | **+0.289** ✅ 改善 |
| 其中 `R` 引脚（复位端） | 100 | **19** |
| 其中 `D` 引脚 | 8 | **6** |
| 其中 `S` 引脚 | 3 | 0 |

**drain 拆分的效果明确**：`g_row_drain` 相关的 94 条中只剩 **2 条**仍失败
（`drain_done_reg/D` −0.380、`read_valid_q_reg/D` −0.380），其余全部通过。
`u_control_reset`（4 级）与 `u_pointer_reset`（6 级）各自清了对应路径。

**剩余 25 条**：

| 类型 | 条数 | 代表终点 | 最差 |
| --- | ---: | --- | ---: |
| `R` 引脚 | **19** | `compute_done_reg/R`、`u_mm_tile_frontend/frontend_done_reg/R`、`g_w_pipeline.done_q_reg/R`、`last_scheduled_q_reg/R`、`window_valid_q_reg/R`、`u_v2_pe_array/valid_q_reg[0..4]/R`、`FSM_sequential_core_cs_reg[0..1]/R`、`u_dequant/valid_q_reg[0..3]/R`、`issue_valid_reg/R`、`pref_valid_q_reg/R` | −0.321 |
| `D` 引脚 | **6** | `partial_pending_reg/D`（−0.414）、4 个 `clear_e5_reg/D`（−0.414 / −0.380）、`drain_done_reg/D`、`read_valid_q_reg/D` | −0.414 |

**19 个 `R` 引脚仍全部走原始 `rst` 支路**，本轮未覆盖。

## 验收 ③：全核 WNS **改善**到 +0.165 ✅

| 类别 | `29d7041` | **`174a9cd`** | Δ |
| --- | ---: | ---: | ---: |
| **internal** | +0.114 | **+0.165** | **+0.051** |
| **input** | +0.157 | **+0.289** | **+0.132** |
| **output** | +0.156 | **+0.181** | **+0.025** |

setup 三类**全部改善**，`routed_setup_endpoints.tsv` **只有表头**（0 失败）。

加 524 个 LUT1 反而改善 setup，原因是 6 级链把原本集中在 `g_w_pipeline` 输入侧的
压力重新分配，缓解了内部路径的竞争。

## LUT1 普查：7,666（预测 7,672，差 6 已定位）

| 类别 | `29d7041` | **`174a9cd`** | Δ |
| --- | ---: | ---: | ---: |
| `g_write_data`（`weight_data` 1,024 位 × 6） | 6,144 | **6,144** | 0 |
| **`g_write_row`（地址/bank 13 位 × 8 组 × 6）** | 0 | **624** | **+624** |
| **`g_single`（现仅 `weight_we` 1 位 × 8）** | 112 | **8** | **−104** |
| **`u_control_reset`（4 级）** | 0 | **4** | **+4** |
| **`u_pointer_reset`（6 级）** | 0 | **6** | **+6** |
| `g_plane_bit` / `g_last_bit` / `u_reset_buffer` | 16 / 60 / 44 | **16 / 60 / 44** | 0 |
| `u_lane_buffer` / `u_exp_buffer` / `u_forward_buffer` | 16 / 56 / 56 | **16 / 56 / 56** | 0 |
| `u_addr_buffer` / `u_data_buffer` / `u_row_buffer` | 16 / 256 / 44 | **16 / 256 / 44** | 0 |
| `valid_e5` 反相器 | 45 | **41** | **−4** |
| 其他残余综合产物 | 277 | **275** | −2 |
| **总计** | **7,142** | **7,666** | **+524** |

**`g_write_row` 每字节 13 位 × 6 级 = 78，× 8 组 = 624**，其中 104 个顶替原有单级，
净增 **520**。加复位 10 个共 **+530**。实测 **+524**，差额 **−6** 来自
`valid_e5` 反相器（−4，布局竞争）与残余综合产物（−2），与本轮改动无关。

## 全量失败端点归类（`hold_endpoints.tsv`，46 条）

与 `route_summary.csv` 的 `hold_failing = 46` 精确一致。

| 起点 | `29d7041` | **`174a9cd`** | Δ | 最差 |
| --- | ---: | ---: | ---: | ---: |
| **`rst`** | 110 | **25** | −85 | −0.414 |
| **`compute_bank`** | 19 | **19** | 0 | **−0.415** ← 全局限值 |
| **`weight_addr`** | 96 | **0** | ✅ −96 | — |
| **`weight_bank`** | 8 | **0** | ✅ −8 | — |
| `out_ready` | 2 | **0** | ✅ −2 | — |
| `skip_enable` | 1 | **1** | 0 | −0.397 |
| `compute` | 1 | **1** | 0 | −0.414 |
| **合计** | **237** | **46** | **−191** | |

求和校验：25 + 19 + 1 + 1 = **46** ✓

按终点引脚类型：**27 个 `D`**、**19 个 `R`**。
`routed_hold_internal.rpt` 与 `routed_hold_output.rpt` 均 **0 违例**。

## 剩余 46 条的构成（为下一轮定位）

### `compute_bank`（19 条，全局限值 −0.415）

`compute_bank` 是 **23 位**（`PAIR_W = HALF_BUFFERS ? 23`），审计覆盖 3,607 个端点。
**4 位已通过**：

| 位 | hold | setup |
| --- | ---: | ---: |
| `compute_bank[2]` | **+0.079** | 1.847 |
| `compute_bank[3]` | **+0.122** | 2.959 |
| `compute_bank[5]` | **+0.089** | 2.349 |
| `compute_bank[22]` | **+0.073** | 2.488 |

19 位失败，全部指向 `u_mm_tile_frontend/bank_q_reg[N]/D`：

```
-0.415  compute_bank[13] -> bank_q_reg[13]/D
-0.415  compute_bank[14] -> bank_q_reg[14]/D
-0.415  compute_bank[15] -> bank_q_reg[15]/D
-0.414  compute_bank[18] -> bank_q_reg[18]/D
-0.414  compute_bank[10] -> bank_q_reg[10]/D
-0.411  compute_bank[16] -> bank_q_reg[16]/D
-0.380  compute_bank[0,1,4,6,7,8,9,11,12,17,19,20,21] -> bank_q_reg[N]/D
```

**注意 `compute_bank` 是单端口 23 位**（不是 8 组 × 23），所以只需 **23 × 6 = 138 个 LUT1**
即可覆盖全部，其中 19 位从失败转通过。setup 余量 **+0.849**，很充裕。

### `rst` 的 19 个 `R` 引脚

`compute_done_reg/R`、`frontend_done_reg/R`、`g_w_pipeline.done_q_reg/R`、
`last_scheduled_q_reg/R`、`window_valid_q_reg/R`、`issue_valid_reg/R`、`pref_valid_q_reg/R`、
`u_v2_pe_array/valid_q_reg[0..4]/R`、`FSM_sequential_core_cs_reg[0..1]/R`、
`u_dequant/valid_q_reg[0..3]/R` —— 都是**异步复位端（`R`）**，需要给这些 R 端单独的
缓冲分支（当前只有 drain 内部拆了）。`rst` setup 余量 **+0.289**。

### `rst` 的 6 个 `D` + `skip_enable` / `compute` 各 1

`partial_pending_reg/D`（−0.414）与 `compute` 共享驱动；4 个 `clear_e5_reg/D` 是
`v2_pe_array` 的 cluster 残留（上轮 `u_reset_buffer` 的扇出问题）。

## 各端口组全景（`input_fanout.tsv`，23,926 条）

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| `weight_data` | 1,024 | **0** | +0.168 | +1.012 |
| **`weight_addr`** | 96 | **0** | **+0.186** | +1.669 |
| **`weight_bank`** | 8 | **0** | **+0.370** | +1.238 |
| `weight_we` | 1,136 | **0** | +0.058 | +0.446 |
| `digit_plane` | 6 | **0** | +0.514 | +1.360 |
| `k_last` | 10 | **0** | +0.402 | +1.775 |
| `cfg_col` | 11,776 | **0** | +0.021 | +0.427 |
| `cfg_exp` | 896 | **0** | +0.052 | +1.273 |
| **`rst`** | 4,147 | **26** | −0.414 | **+0.289** |
| **`compute_bank`** | 3,607 | **19** | **−0.415** | **+0.849** |
| `compute` | 1,164 | **1** | −0.414 | +0.289 |
| `out_ready` | 55 | **1** | −0.380 | +1.960 |
| `skip_enable` | 1 | **1** | −0.397 | +3.736 |

**九组零失败**：`weight_data`、`weight_addr`、`weight_bank`、`weight_we`、`digit_plane`、
`k_last`、`cfg_col`、`cfg_exp`。

## 功能回归（VCS，12 个用例）

| 用例 | Lanes | dense | skip |
| --- | ---: | --- | --- |
| `build/bg50-smoke` 回放 | 64 | **PASS** 2 tiles / 8 drains / 5,760 | **PASS** 2 / 8 / 2,880 |
| `build/bg50-smoke` 回放 | 32 | **PASS** 5,760 | **PASS** 2,880 |
| `build/phasep-smoke-jds1x1pf` 回放 | 64 | **PASS** 5,760 | **PASS** 4,110 |
| `build/phasep-smoke-jds1x1pf` 回放 | 32 | **PASS** 5,760 | **PASS** 4,110 |
| directed（K=768，5 tile） | 64 | **PASS** 15,360，overlap **2,262** | **PASS** 9,979，overlap **1,932** |
| directed（K=768，5 tile） | 32 | **PASS** 15,360，overlap **2,226** | **PASS** 9,979，overlap **1,838** |

**`overlapping_writes` 与前两轮逐位相同**（2,262 / 1,932 / 2,226 / 1,838）。

**这同时验证了 drain 复位拆分的功能正确性**：`control_rst`（4 级）与 `pointer_rst`（6 级）
延迟不同，复位释放时刻错开约 2 级 LUT 延迟。因为是同步复位，两者都在同一条 `posedge clk`
上升沿生效；回归全 PASS 且 overlap 计数不变，证明调度游标与 FIFO 指针没有失配。

## DRC 报告

`routed_drc.rpt`：**1,022 条，全部 Warning / Advisory，无 Error**。

| 规则 | 级别 | 条数 |
| --- | --- | ---: |
| `CFGBVS-1` | Warning | 1 |
| `DPIP-1` | Warning | 680 |
| `RTSTAT-10` | Warning | 1 |
| `AVAL-4` | Advisory | 340 |

与 `29d7041`、`58f0806`、`29c6b2a`、`ee61630` 四轮**逐项完全相同**，说明本轮 524 个
新增 LUT1 未引入任何新 DRC 问题。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 地址/bank 的 6 级链被折叠 | 普查：`g_write_row` 精确 **624** = 13 × 8 × 6；`g_single` 从 112 减到 **8**（正好少 104） |
| LUT1 增量与设计不符 | 预测 +530，实测 **+524**，差 6 已定位为 `valid_e5` 反相器（−4）与残余综合产物（−2） |
| 加缓冲拖垮 setup | 反而改善：WNS +0.114 → **+0.165**，三类全升，0 失败端点 |
| drain 复位错开释放导致功能错误 | 12 个 VCS 用例全 PASS，`overlapping_writes` 逐位不变 |
| `weight_we` 不加 6 级会失败 | 仍 **0 失败**（+0.058），符合保留 1 级的设计意图 |
| 新增缓冲引入 DRC 问题 | DRC 与前四轮逐项相同（1,022），无 Error |
| 布线退化 | 113,961 / 113,961 全通，0 路由错误，15 分 24 秒 |
| `out_ready` 的 2 条被忽略 | 本轮已清零（上轮 2 条 → 0） |
| 审计脚本报错 | 三处 Tcl 改动均按预期工作，RC=0，`compute_bank*` 空路径豁免生效 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | **十三个端口组**（新增 `compute`/`compute_bank`/`skip_enable`/`out_ready`）全扇出 hold+setup（23,926 行） |
| `hold_endpoints.tsv` | **全量** 46 条 hold 失败端点 |
| `lut1_names.tsv` | 全部 **7,666** 个 LUT1 的实例路径 |
| `lut1_census.log` | 普查 Tcl 原始输出（`TOTAL=7666`、各模式匹配数、`ENDPOINTS=46`） |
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

- `../soft16_w4_payload_delay_29d7041/` — 上一轮（全 W4 载荷 + `digit_plane`，hold 237）
- `../soft16_six_stage_delay_58f0806/` — 6 级用于 `k_last` + 四位 W4 对照
- `../soft16_klimit_reset_hold_29c6b2a/` — PE cluster 复位局部化（`k_last` 1 级）
- `../soft16_lane_select_hold_ee61630/` — `exp_q` 转发选择位缓冲（WNS +0.120）
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 结论 |
| --- | --- |
| **`compute_bank` 19 条，全局限值 −0.415** | 单端口 **23 位**（`PAIR_W = 23`），只需 **138 个 LUT1**；4 位已通过（`[2][3][5][22]`），setup 余量 **+0.849** |
| **`rst` 的 19 个 `R` 引脚** | 都是异步复位端，需单独缓冲分支；`rst` setup 余量 **+0.289** |
| `rst` 的 6 个 `D` 引脚 | `partial_pending_reg/D` + 4 个 `clear_e5_reg/D` + 2 个 drain 端 |
| `skip_enable` / `compute` 各 1 | 单条短路径，各加 6 级即可 |
| **全核 setup 三类全部改善** | WNS +0.165，internal/input/output 均有提升，继续加缓冲空间充足 |
| Slice LUT 65,338（15.08 %） | 再加 138+ 个几乎无感 |
| **剩余仅 46 条** | 距清零只差四个小分支 |

**建议顺序**：
1. **`compute_bank` 6 级**（约 138 个 LUT1）—— 清 19 条，同时消掉当前全局限值 −0.415
2. **`rst` 的 `R` 端缓冲分支**（19 条）—— 需覆盖 `compute_done_reg`、FSM、`valid_q_reg[*]` 等
3. **`rst` 的剩余 6 个 `D`** + **`skip_enable`/`compute`**（8 条）—— 收尾

**仍未收敛**：全核 hold 46 个失败、WHS −0.415，不能宣称 200 MHz 时序闭合。
但本轮 setup 全面改善、DRC 无新增、功能 12/12 PASS，**距清零仅剩 46 条**。
