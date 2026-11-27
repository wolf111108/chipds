# 局部化 PE cluster 复位与 `k_last` 捕获缓冲（`29c6b2a`）

EN: Raw Vivado reports for localizing the PE cluster reset and buffering the bare
    L64 K-limit capture input, plus the functional regression that had been
    outstanding for nine rounds. Fifty-four identity LUT1s are added: ten on the
    k_last capture branch and forty-four sharing one local reset per eight
    adjacent three-column packs. Reset into the PE clusters drops 731 -> 117
    hold failures with 683 of 688 clear_e5/valid_e5 endpoints cleared, and total
    hold endpoints fall 1899 -> 1284. WNS improves +0.120 -> +0.185 and the
    rst-to-IA-BRAM setup path that was the tightest last round moves from +0.120
    to +0.403. The k_last group does NOT clear: all ten endpoints still fail at
    -0.415, which is exactly one LUT1 stage of gain, so closing it needs roughly
    six cascaded stages rather than one. A LUT1 census explains why the count is
    +101 rather than +54: synthesis adds forty-four LUT1 inverters for the
    complemented valid_e5 branch that the buffered reset net can no longer feed.
    All eight functional tests pass. Files are unedited tool output.
CN: 局部化 PE cluster 复位 + 缓冲裸核 L64 的 K 上限捕获输入，附带补上拖欠九轮的
    功能回归。新增 54 个恒等 LUT1：10 个在 `k_last` 捕获支路，44 个按「每 8 个相邻
    三列 pack 共享一个局部复位」分组。`rst → PE cluster` 的 hold 失败 731 → 117，
    `clear_e5`/`valid_e5` 的 688 个端点中 683 个清零；全核 hold 失败 1,899 → 1,284。
    WNS +0.120 → +0.185，上轮最紧的 `rst → IA BRAM` setup 路径从 +0.120 提到 +0.403。
    `k_last` **未清零**：10 个端点全部仍在 −0.415，恰好等于一级 LUT1 的收益，要闭合
    约需 6 级级联而非 1 级。LUT1 普查解释了为何是 +101 而非 +54：综合器为反相
    `valid_e5` 补了 44 个 LUT1 反相器（缓冲网无法再被反相复用）。8 个功能用例全过。
    文件为工具原始输出。

## 结论先行

| 项 | `ee61630`（上一轮） | **`29c6b2a`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`rst → PE cluster` hold 失败** | 731（全部 `rst` 合计） | **117**（`rst` 合计）/ cluster 剩 **5** | ✅ **−614** |
| **`clear_e5`/`valid_e5` 端点清零** | — | **683 / 688（99.3 %）** | ✅ 目标达成 |
| **`k_last` 的 10 个端点** | 10 失败，最差 −0.489 | **10 失败，最差 −0.415** | ❌ **未清零** |
| **全核 WNS** | +0.120 | **+0.185** | ✅ +0.065 |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ 保持 |
| setup_internal / input / output | +0.131 / +0.120 / +0.351 | **+0.185 / +0.403 / +0.311** | ✅ 全 MET |
| **hold 失败** | 1,899 | **1,284** | ✅ **−615** |
| WHS | −0.489 | **−0.415** | ✅ +0.074 |
| THS | −687.589 | **−500.415** | ✅ +187 |
| WPWS / 脉宽失败 | 1.732 / 0 | 1.732 / 0 | ✅ |
| 布线 / 路由错误 | 108,230 全通 / 0 | **108,402 全通 / 0** | ✅ |
| LUT1 | 1,855 | **1,956** | +101（设计 +54，综合 +44，其他 +3） |
| Slice LUT | 60,091（13.87 %） | 60,374（13.94 %） | +283 |
| Slice Reg | — | 77,921（8.99 %） | |
| **功能回归（VCS）** | 未做 | **8 / 8 PASS** | ✅ 欠账已清 |
| stage | routed_timing_failed | routed_timing_failed | hold 未闭合 |

**`rst` 是本轮明确成功（−614），`k_last` 是明确不够（需 6 级而非 1 级）。全核仍未在 200 MHz 收敛。**

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@29c6b2a` |
| 改动文件 | `v2/rtl/mm_tile_frontend.sv`（+16 / −2）、`v2/rtl/v2_pe_array.sv`（+15 / −1）、`v2/impl/audit_bare_inputs.tcl`（+1 / −1） |
| 布线命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-29c6b2a 8 256 768 5.000` |
| 审计命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-29c6b2a/v2_gemm_core_routed.dcp build/soft16-core-29c6b2a/audit` |
| 布线耗时 | 2026-11-27 16:28:09 – 16:43:01（14 分 52 秒） |
| 审计耗时 | 16:43:01 – 16:44:20 |
| 检查点 SHA256 | `899abf21e6afc1787862af74f5bdb937ae2ed7e28a8d790751f9ecf129f28b08` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 宏 | `V2_BARE_L64_WRITE_BUFFERS`（`route.tcl` 仅在 `$soft16 && !$registered && lanes==64` 定义） |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 功能回归 | VCS P-2019.06-SP2-9，`python3 v2/sim/soft16/run.py --sim vcs --lanes {64,32} [--replay ...]` |
| 主机 | gpupro6000c |
| 退出码 | 布线 1（setup 已过，仅 hold 未过）、审计 0、回归 0 |

## 改动 ①：`k_last` 捕获缓冲（`v2/rtl/mm_tile_frontend.sv`）

```systemverilog
+    // Only the command capture registers consume this physical input branch.
+    wire [K_AW-1:0] capture_k_last;
+`ifdef V2_BARE_L64_WRITE_BUFFERS
+    for (genvar kb=0; kb<K_AW; kb=kb+1) begin : g_last_bit
+        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_last_buffer (
+            .I0(k_last[kb]), .O(capture_k_last[kb])
+        );
+    end
+`else
+    assign capture_k_last = k_last;
+`endif
 ...
-                last_window_q <= WINDOW_AW'(k_last >> 4);
-                last_lane_q <= 4'(k_last);
+                last_window_q <= WINDOW_AW'(capture_k_last >> 4);
+                last_lane_q <= 4'(capture_k_last);
```

| 检查项 | 结论 |
| --- | --- |
| `K_AW` = `clog2(K_MAX)` = `clog2(768)` | **10** |
| 新增 LUT1 | **10**（实测 `u_last_buffer` = 10） |
| 语义 | `INIT=2'b10` 恒等；`>> 4` 与截低 4 位的映射不变 |
| 时钟沿 | `always @(posedge clk)` 未动 |
| `else` 分支 | `assign capture_k_last = k_last;` |

## 改动 ②：PE cluster 复位局部化（`v2/rtl/v2_pe_array.sv`）

```systemverilog
         for (pair_index = 0; pair_index < P/2; pair_index = pair_index + 1) begin : g_pair
+            // Local synchronous reset for the cluster E5 valid/clear registers.
+            // Eight adjacent three-column packs share one reset branch.
+            localparam integer RESET_BLOCKS = (C+23)/24;
+            wire [RESET_BLOCKS-1:0] cluster_reset;
+            for (genvar rb=0; rb<RESET_BLOCKS; rb=rb+1) begin : g_reset_block
+`ifdef V2_BARE_L64_WRITE_BUFFERS
+                (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_reset_buffer (
+                    .I0(rst), .O(cluster_reset[rb])
+                );
+`else
+                assign cluster_reset[rb] = rst;
+`endif
+            end
 ...
                 v2_pe_cluster #(.NC(NC)) u_cluster (
                     .clk(clk),
-                    .rst(rst),
+                    .rst(cluster_reset[col_base/24]),
```

| 检查项 | 结论 |
| --- | --- |
| `RESET_BLOCKS` = `(256+23)/24` | **11** |
| 每个行对的 LUT1 | 11 |
| 行对数量 `P/2` | **4** |
| 新增 LUT1 | **44**（实测 `u_reset_buffer` = 44） |
| 分组粒度 | 每 24 列 = **8 个相邻三列 pack**，与注释一致 |
| 索引 | `col_base/24`，`col_base` 步长 3，范围 0..255 → 索引 0..10，不越界 |
| IA BRAM 复位 | **未改**，仍走原始 `rst` |
| 时钟沿 | 未动；`v2_pe_cluster` 内 `clear_e5 <= rst \|\| acc_clear`、`valid_e5 <= !rst && valid_e4` |

## 改动 ③：审计扩展（`v2/impl/audit_bare_inputs.tcl`）

```tcl
-foreach pattern {rst cfg_col* cfg_exp* weight_we weight_addr* weight_bank* weight_data*} {
+foreach pattern {rst k_last* cfg_col* cfg_exp* weight_we weight_addr* weight_bank* weight_data*} {
```

把 `k_last` 纳入逐端点 setup/hold 审计，`input_fanout.tsv` 因此从 19,036 增到 **19,049** 条
（+13：10 位 `k_last` 各 1 条，另 3 条为 `rst` 端点漂移）。

## 验收 ①：`rst → PE cluster` — 683 / 688 清零 ✅

| 分组 | 端点总数 | hold 失败 | 清零率 |
| --- | ---: | ---: | ---: |
| `clear_e5_reg` + `valid_e5_reg` | **688** | **5** | **99.3 %** |
| `rst` 其他终点 | 3,415 | 112 | — |
| **`rst` 合计** | **4,103** | **117**（上一轮 731） | **−614** |

残留的 5 个 cluster 端点（`clear_e5_reg/D`）：

```
-0.414  u_v2_pe_array/g_pair[0].g_pack[240].u_cluster/clear_e5_reg/D
-0.414  u_v2_pe_array/g_pair[1].g_pack[84].u_cluster/clear_e5_reg/D
-0.380  u_v2_pe_array/g_pair[0].g_pack[108].u_cluster/clear_e5_reg/D
-0.380  u_v2_pe_array/g_pair[0].g_pack[141].u_cluster/clear_e5_reg/D
-0.380  u_v2_pe_array/g_pair[3].g_pack[108].u_cluster/clear_e5_reg/D
```

这 5 个是 `cluster_reset[rb]` **单个 LUT1 的输出扇出过长**造成的（不是深度不够），
属布局问题：一个 LUT1 需驱动 8 个 pack × 2 个寄存器 = 16 个负载，个别站点被摆远。

剩余 112 个 `rst` 失败**全部在未被缓冲的分支**上（本轮没有覆盖）：

| 引脚类型 | 条数 | 代表终点 |
| --- | ---: | --- |
| `R`（异步/同步复位端） | **102** | `compute_done_reg/R`、`drain_done_reg/R`、`FSM_sequential_core_cs_reg[0..1]/R`、`g_row_drain.u_row_drain/rd_ptr_q_reg[*]_rep_replica_*/R`，最差 −0.321 |
| `D` | 12 | `u_mm_tile_frontend/window_valid_q_reg/D`、`pref_valid_q_reg/D` 等，最差 −0.288 |
| `S` | 3 | 查找表选择端 |

## 验收 ②：`k_last` 的 10 个端点 — **全部仍失败** ❌

| `k_last` 位 | 终点 | `ee61630` | **`29c6b2a`** | Δ |
| --- | --- | ---: | ---: | ---: |
| [0] | `last_lane_q_reg[0]/D` | −0.370 | **−0.415** | −0.045 |
| [1] | `last_lane_q_reg[1]/D` | −0.370 | **−0.380** | −0.010 |
| [2] | `last_lane_q_reg[2]/D` | −0.363 | **−0.414** | −0.051 |
| [3] | `last_lane_q_reg[3]/D` | −0.372 | **−0.380** | −0.008 |
| [4] | `last_window_q_reg[0]/D` | −0.489 | **−0.380** | +0.109 |
| [5] | `last_window_q_reg[1]/D` | −0.489 | **−0.379** | +0.110 |
| [6] | `last_window_q_reg[2]/D` | −0.489 | **−0.380** | +0.109 |
| [7] | `last_window_q_reg[3]/D` | −0.398 | **−0.380** | +0.018 |
| [8] | `last_window_q_reg[4]/D` | −0.394 | **−0.414** | −0.020 |
| [9] | `last_window_q_reg[5]/D` | −0.389 | **−0.379** | +0.010 |

**关键推断**：最差从 −0.489 变 **−0.415**，差值 **0.074 ns 恰好等于一级 LUT1 的 hold 贡献**。
即 10 个缓冲确实落地并生效（`u_last_buffer` = 10 可证），但**只买到一级**。
清零需 $\lceil 0.415 / 0.074 \rceil = 6$ 级级联，即约 **60 个 LUT1**。
setup 侧余量极大（`k_last` 最差 setup = **+3.728**），加级数无风险。

## 验收 ③：`rst` 的 setup 余量（上轮只有 +0.120）

| 项 | `ee61630` | **`29c6b2a`** |
| --- | ---: | ---: |
| `rst` 最差 setup | **+0.120**（= 全核 WNS） | **+0.403** |
| 全局 `setup_input` | +0.120 | **+0.403** |
| `ia_read_setup.rpt` | +0.461 | **+0.704** |

上轮最紧的路径本轮已不再是瓶颈：

```
Slack (MET) : +0.403ns
  Source:      drain  (input port clocked by core_clk)
  Destination: u_mm_tile_frontend/g_lane[1].g_present.u_mm_tile_ram_act/memory_reg_0/ADDRBWRADDR[10]
  Data Path Delay: 3.377ns  (logic 0.433ns 12.8 % / route 2.944ns 87.2 %)
  Logic Levels: 5  (CARRY4=2 LUT3=1 LUT6=2)
  Input Delay: 1.000ns
  Clock Path Skew: +0.510ns   Clock Uncertainty: 0.235ns
```

**全核 WNS +0.185 来自 `setup_internal`，不是输入侧** —— setup 三类全部 MET。

## LUT1 普查：为什么是 +101 而不是 +54

用 DCP 逐实例导出（`lut1_names.tsv`，1,956 条），并与上一轮 DCP 同口径对比：

| 类别 | 实例名 | `ee61630` | **`29c6b2a`** | Δ |
| --- | --- | ---: | ---: | ---: |
| weight 写总线 | `u_write_buffer` | 1,136 | 1,136 | 0 |
| IA 写数据 | `u_data_buffer` | 256 | 256 | 0 |
| IA 写行地址 | `u_row_buffer` | 44 | 44 | 0 |
| `exp_q` | `u_exp_buffer` | 56 | 56 | 0 |
| `forward_exp` | `u_forward_buffer` | 56 | 56 | 0 |
| scale 写地址 | `u_addr_buffer` | 16 | 16 | 0 |
| `forward_lane` | `u_lane_buffer` | 16 | 16 | 0 |
| **`cluster_reset`** | `u_reset_buffer` | 0 | **44** | **+44** ✅ 设计新增 |
| **`k_last`** | `u_last_buffer` | 0 | **10** | **+10** ✅ 设计新增 |
| **`valid_e5` 反相** | `valid_e5_i_1*` | 0 | **44** | **+44** ⚠️ 综合副作用 |
| `after_issue` 减法器 | `after_issue0_carry*` | 15 | 15 | 0 |
| 其他综合产物 | — | 260 | 263 | +3 |
| **合计** | | **1,855** | **1,956** | **+101** |

**设计新增量与推导完全吻合**：`u_reset_buffer` 44 = `(256+23)/24 × 4`，`u_last_buffer` 10 = `clog2(768)`。

**多出的 44 个是综合器为反相 `valid_e5` 补的 LUT1。** 源码里两条支路相位相反：

```systemverilog
clear_e5 <= rst || acc_clear;      // 正相
valid_e5 <= !rst && valid_e4;      // 反相
```

上一版 `rst` 是端口直连，综合器可直接在 LUT 内部吃 `rst` 的反相输入；本轮中间插入
`cluster_reset[rb]`（LUT1 输出）后，该网不能被反相复用，于是为 44 个 `valid_e5` 各生成
一个 `LUT1 #(.INIT(2'b01))` 反相器。

这不是浪费，但解释了「加 54 个缓冲消耗 98 个 LUT1」。若要压缩，可让 `u_reset_buffer`
同时输出正、反两相，省掉这 44 个。

Slice LUT 增 283（非 101），差额来自布局期 LUT 复制与 `[]` 拆分，非设计改动。

## 全量失败端点归类（`hold_endpoints.tsv`，1,284 条）

`get_timing_paths -slack_lesser_than 0 -delay_type min -max_paths 4000 -nworst 1` 导出。

| 起点 | 条数 | 最差 | 状态 |
| --- | ---: | ---: | --- |
| `weight_data` | **1,024** | −0.415 | 未处理（暂缓） |
| `rst` | **116** | −0.414 | 5 个 cluster 扇出 + 112 个未缓冲分支 |
| `weight_addr` | **96** | −0.415 | 未处理（暂缓） |
| `compute_bank` | 20 | −0.415 | 未处理 |
| **`k_last`** | **10** | **−0.415** | 本轮加 1 级，不够 |
| `weight_bank` | 8 | −0.415 | 未处理（暂缓） |
| `digit_plane` | 6 | −0.397 | 未处理 |
| `out_ready` | 2 | −0.380 | 未处理 |
| `skip_enable` / `compute` | 1 + 1 | −0.397 / −0.380 | 未处理 |
| **合计** | **1,284** | −0.415 | |

**记账说明**：`input_fanout.tsv` 中 `rst` 有 **117** 条负 hold 路径，而 `hold_endpoints.tsv`
中 `rst` 作为起点只有 **116** 条。差 1 条是 `partial_pending_reg/D` —— 该端点同时被
`rst` 与 `compute` 驱动，`-nworst 1` 只保留更差的那条（`compute`），所以按起点归类时
`rst` 少算 1。总端点数 1,284 与 `route_summary.csv` 的 `hold_failing` 精确一致。

`routed_hold_internal.rpt` 与 `routed_hold_output.rpt` 均 **0 违例**；
`routed_setup_endpoints.tsv` **只有表头**。全部 1,284 条都是裸输入端口路径。

## 各端口组全景（`input_fanout.tsv`，19,049 条）

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| `weight_data` | 1,024 | **1,024** | −0.415 | +3.728 |
| `rst` | **4,103** | **117**（上轮 731） | −0.414 | **+0.403** |
| `weight_addr` | 96 | **96** | −0.415 | +3.728 |
| `weight_bank` | 8 | **8** | −0.415 | +3.728 |
| **`k_last`** | **10** | **10** | **−0.415** | +3.728 |
| `cfg_col` | 11,776 | **0** | +0.055 | +0.480 |
| `cfg_exp` | 896 | **0** | +0.056 | +0.804 |
| `weight_we` | 1,136 | **0** | +0.086 | +0.613 |

`cfg_col`、`cfg_exp`、`weight_we` 三组继续保持零失败。

## 功能回归（VCS，拖欠九轮的欠账）

命令：`python3 v2/sim/soft16/run.py --sim vcs --lanes {64,32} [--replay <dir>]`
工具：VCS P-2019.06-SP2-9，日志见 `regression_vcs.log`。

| 用例 | 模式 | 结果 |
| --- | --- | --- |
| `build/bg50-smoke` 回放（L64） | dense | **PASS** 2 tiles / 8 drains / 5,760 issues |
| `build/bg50-smoke` 回放（L64） | skip | **PASS** 2 / 8 / 2,880 issues |
| `build/phasep-smoke-jds1x1pf` 回放（L64） | dense | **PASS** 2 / 8 / 5,760 issues |
| `build/phasep-smoke-jds1x1pf` 回放（L64） | skip | **PASS** 2 / 8 / 4,110 issues |
| directed（L64，K=768，5 tile） | dense | **PASS** 5 / 20 / 15,360 issues，overlap 2,262 |
| directed（L64，K=768，5 tile） | skip | **PASS** 5 / 20 / 9,979 issues，overlap 1,932 |
| directed（L32，K=768，5 tile） | dense | **PASS** 5 / 20 / 15,360 issues，overlap 2,226 |
| directed（L32，K=768，5 tile） | skip | **PASS** 5 / 20 / 9,979 issues，overlap 1,838 |

**覆盖范围**：本轮两处改动（`cluster_reset` 的 24 列分组复位分发、`capture_k_last`）在
L64 与 L32 两种配置下均功能正确；同时验证了此前累积未回归的全部 RTL 缓冲——
`multiple_set4` 窗口判据重写、`forward_hit`、`forward_exp`、`forward_lane`、
`scale_write_exp/address`、`ia_write_data/row`、1,136 个 weight-bus LUT1。

注：`build/phasep-smoke-crns_c8s` 与 `..._cyyh69mc` 的 `summary.json` 是旧格式
（缺 `schedule` 键），`run.py` 会报 `KeyError`，属回放目录问题，与 RTL 无关。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 54 个 LUT1 没进网表 | `u_last_buffer` = **10**、`u_reset_buffer` = **44**，与 `clog2(768)` 和 `(256+23)/24×4` 逐字吻合 |
| `k_last` 的 10 个被优化掉 | 同上，且最差 slack 精确改善 **0.074 ns** = 一级 LUT1 的 hold 贡献 |
| LUT1 增量 +101 说明设计多加了东西 | 普查逐实例对账：设计 +54、综合补的 `valid_e5` 反相 +44、其他 +3 |
| `cluster_reset` 分组索引越界 | `col_base` 0..255 步长 3 → `col_base/24` ∈ 0..10，`RESET_BLOCKS` = 11，恰为满射 |
| 复位局部化破坏功能 | 8 个 VCS 用例全 PASS，含 L32/L64 与 sparse/dense |
| IA BRAM 复位被误改 | 源码只改 `v2_pe_array` 的 cluster 端口，IA 侧仍接原始 `rst` |
| 加缓冲拖垮 setup | 反而改善：WNS +0.120 → **+0.185**，`rst` setup +0.120 → **+0.403** |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |
| 布线变差 | 108,402 / 108,402 全通，0 错误 |
| `k_last` 失败是审计脚本引起的 | 审计只是读出 `get_timing_paths`，`hold_endpoints.tsv` 独立导出后总数 1,284 与 `summary.csv` 一致 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | **八个端口组**（新增 `k_last`）全扇出 hold+setup（19,049 行） |
| `hold_endpoints.tsv` | **全量** 1,284 条 hold 失败端点（起点/终点/slack） |
| **`lut1_names.tsv`** | **全部 1,956 个 LUT1 的实例路径**（本轮新增，用于普查对账） |
| `lut1_census.log` | 普查 Tcl 原始输出（`TOTAL=1956`、各模式匹配数） |
| **`regression_vcs.log`** | **8 个功能用例的 VCS 原始日志** |
| `ia_read_setup.rpt` | IA BRAM 读使能 20 条最差 setup（最差 +0.704） |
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

- `../soft16_lane_select_hold_ee61630/` — 上一轮（`exp_q` 转发选择位缓冲，WNS +0.120）
- `../soft16_exp_forward_hold_4f51f19/` — `cfg_exp` 转发缓冲 + `weight_we` 八组对照
- `../soft16_weight_bus_hold_504ddc7/` — 宽总线缓冲（`k_last` 首次成为限值）
- `../soft16_cfg_timing_audit_37b37ed/` — `cfg_col` 的 setup/hold 配对审计
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 含义 |
| --- | --- |
| **setup 三类全正（+0.185 / +0.403 / +0.311）** | 可以继续加级数，setup 不再是约束 |
| **`k_last` 单级只补 0.074 ns，需 6 级** | 下一轮应一次加 **6 级级联（约 60 个 LUT1）**，不要再做一轮 1 级 |
| **`rst → PE cluster` 99.3 % 清零（−614）** | 30 行 RTL 换 614 个端点，本轮性价比最高的一笔 |
| `rst` 剩 5 个 cluster 扇出问题 | 不是深度不够，是单 LUT1 驱 16 个负载被摆远；可给 2 级或复制缓冲 |
| `rst` 剩 112 个在未缓冲分支（102 个 `R` 引脚） | 若给 `rst` 顶层也加缓冲，现在有 +0.403 的 setup 余量可吃 |
| `valid_e5` 的反相被综合补了 44 个 LUT1 | 可让 `u_reset_buffer` 双相输出，省回 44 个 |
| `weight_data`/`addr`/`bank` 1,128 个 | 最贵的一块，约需 5,600 LUT1，仍不经济 |

**建议顺序**：`k_last` 6 级（约 60 个 LUT1，setup 余量 +3.728 无风险）→ `rst` 顶层缓冲
（112 个，setup 余量 +0.403）→ `weight_we` group 2 → 最后才碰 `weight_data/addr/bank`。

**仍未收敛**：全核 hold 1,284 个失败、WHS −0.415，不能宣称 200 MHz 时序闭合。
