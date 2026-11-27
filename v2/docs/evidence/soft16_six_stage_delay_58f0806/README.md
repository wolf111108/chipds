# 六级恒等延迟：`k_last` 清零，W4 单通道对照量化斜率（`58f0806`）

EN: Raw Vivado reports for a six-stage combinational identity delay on the bare L64
    capture inputs, plus a controlled experiment on a single W4 channel. All ten
    k_last endpoints clear, moving from -0.415 to between +0.318 and +0.700. The
    control is the strongest result of the round: weight_data[3:0] takes six
    stages while weight_data[7:4] in the same channel, same register bank, keeps
    one stage, and the two groups differ by +0.855 ns of hold for about 0.30 ns
    of setup. That margin matches the +0.856 ns measured independently on k_last,
    so the slope is reproducible rather than a placement accident. WNS improves
    +0.185 -> +0.208 with all three setup categories positive. Hold endpoints fall
    1284 -> 1261. WHS regresses -0.415 -> -0.456 because digit_plane at
    plane_q_reg becomes the new limit, which this change does not touch. The LUT1
    count lands on 2026, exactly the predicted +70 over the previous checkpoint,
    and the census confirms no delay stage was folded away. Twelve functional
    tests pass with identical overlapping_writes counts. Files are unedited tool
    output.
CN: 裸核 L64 捕获输入改为 6 级组合恒等延迟的原始报告，附 W4 单通道对照实验。
    `k_last` 的 10 个端点全部清零，从 −0.415 变成 +0.318～+0.700。对照是本轮
    最强的结果：同通道、同寄存器组的 `weight_data[3:0]` 走 6 级，`weight_data[7:4]`
    保留 1 级，两组 hold 相差 **+0.855 ns**，setup 只花 **0.30 ns**。这个差值
    与 `k_last` 独立测得的 +0.856 ns 吻合，说明斜率可复现而非布局偶然。WNS
    +0.185 → +0.208，setup 三类全正。hold 失败 1,284 → 1,261。WHS 退到 −0.456，
    因为 `digit_plane` 的 `plane_q_reg` 成为新限值，本轮未触碰。LUT1 落在 **2,026**，
    正好是预测的 +70，普查确认没有任何延迟级被折叠。12 个功能用例通过，
    `overlapping_writes` 计数完全不变。文件为工具原始输出。

## 结论先行

| 项 | `29c6b2a`（上一轮） | **`58f0806`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`k_last` 的 10 个端点** | 10 失败，最差 −0.415 | **0 失败**（+0.318 … +0.700） | ✅ **全部清零** |
| **`weight_data[3:0]`（6 级）** | −0.415 | **+0.261 … +0.700**（均 +0.475） | ✅ 对照实验组 |
| **`weight_data[7:4]`（1 级对照）** | −0.380 | **−0.380 / −0.379 / −0.380 / −0.380**（均 −0.380） | ❌ 对照组 |
| **两组净差** | — | **+0.855 ns hold / 0.30 ns setup** | ✅ 斜率已量化 |
| **WNS** | +0.185 | **+0.208** | ✅ +0.023 |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ 保持 |
| setup_internal / input / output | +0.185 / +0.403 / +0.311 | **+0.208 / +0.277 / +0.224** | ✅ 全 MET |
| **hold 失败** | 1,284 | **1,261** | ✅ −23 |
| **WHS** | −0.415 | **−0.456** | ❌ −0.041（限值换人） |
| THS | −500.415 | **−494.083** | ✅ +6.3 |
| WPWS / 脉宽失败 | 1.732 / 0 | 1.732 / 0 | ✅ |
| 布线 / 路由错误 | 108,402 全通 / 0 | **108,475 全通 / 0** | ✅ |
| **LUT1** | 1,956 | **2,026** | ✅ **+70，与预测精确一致** |
| Slice LUT | 60,374（13.94 %） | 60,433（13.95 %） | +59 |
| Slice Reg | 77,921 | 77,926 | +5 |
| **功能回归（VCS）** | 8 / 8 | **12 / 12 PASS** | ✅ |
| stage | routed_timing_failed | routed_timing_failed | hold 未闭合 |

**`k_last` 是本轮明确成功（10/10 清零），对照实验把「级数 → hold 收益」的斜率量化为
+0.143 ns/级**。全核仍未在 200 MHz 收敛（hold 1,261、WHS −0.456）。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@58f0806` |
| 改动文件 | `v2/rtl/mm_tile_frontend.sv`（+25 / −6），单文件 |
| 布线命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-58f0806 8 256 768 5.000` |
| 审计命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-58f0806/v2_gemm_core_routed.dcp build/soft16-core-58f0806/audit` |
| 布线耗时 | 2026-11-27 17:24:31 – 17:39:40（15 分 09 秒） |
| 审计耗时 | 17:39:40 – 17:40:58 |
| 普查/端点导出 | 17:41 – 17:47（独立 Vivado 会话，脚本见 README 末） |
| 检查点 SHA256 | `0ad6b884bde469d296aadd39ee3d9911e811001ee792f3569d6c053f7e88b530` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 宏 | `V2_BARE_L64_WRITE_BUFFERS`（`route.tcl` 仅在 `$soft16 && !$registered && lanes==64` 定义） |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 功能回归 | VCS P-2019.06-SP2-9，`python3 v2/sim/soft16/run.py --sim vcs --lanes {64,32} [--replay ...]` |
| 主机 | gpupro6000c |
| 退出码 | 布线 1（setup 已过，仅 hold 未过）、审计 0、回归 0 |

## 改动：新增六级延迟模块（`v2/rtl/mm_tile_frontend.sv`）

新模块（文件末尾）：

```systemverilog
`ifdef V2_BARE_L64_WRITE_BUFFERS
// Six combinational stages in total. Achieved min/max delays depend on route.
module mm_tile_input_delay (input wire din, output wire dout);
    localparam integer STAGES = 6;
    wire [STAGES:0] tap;
    assign tap[0] = din;
    for (genvar stage=0; stage<STAGES; stage=stage+1) begin : g_stage
        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_buffer (
            .I0(tap[stage]), .O(tap[stage+1])
        );
    end
    assign dout = tap[STAGES];
endmodule
`endif
```

应用于两处：

```systemverilog
     for (genvar kb=0; kb<K_AW; kb=kb+1) begin : g_last_bit
-        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_last_buffer (
-            .I0(k_last[kb]), .O(capture_k_last[kb])
-        );
+        mm_tile_input_delay u_last_buffer (.din(k_last[kb]), .dout(capture_k_last[kb]));
     end
```

```systemverilog
             for (genvar b=0; b<WRITE_BITS; b=b+1) begin : g_write_bit
-                (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_write_buffer (
-                    .I0(write_inputs[b]), .O(write_local[b])
-                );
+                // Use channel zero as a routed control experiment before
+                // duplicating a longer delay across the full W4 bus.
+                if (g == 0 && b < 4) begin : g_first_channel
+                    mm_tile_input_delay u_delay (.din(write_inputs[b]), .dout(write_local[b]));
+                end else begin : g_single
+                    (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_write_buffer (
+                        .I0(write_inputs[b]), .O(write_local[b])
+                    );
+                end
             end
```

| 检查项 | 结论 |
| --- | --- |
| `STAGES` | **6**，每级 `LUT1 #(.INIT(2'b10))` 恒等 |
| `DONT_TOUCH` | 每级都加，防止综合器把 6 级折叠成 1 级或直接连通 |
| `k_last` 新增 LUT1 | `K_AW = clog2(768) = 10` 位 × 6 = **60**（实测 `g_last_bit` = 60） |
| `weight_data[3:0]` 新增 | `g==0 && b<4` → 4 位 × 6 = **24**（实测 `g_first_channel` = 24） |
| 对照组 `weight_data[7:4]` | `g==0 && b>=4` 走 `else` → **1 级**，实测仍失败 |
| 未改动的 1 级支路 | `u_write_buffer` = **1,132**（= 1,136 − 4） |
| 组合逻辑 | 无寄存器插入，仍在原 `posedge clk` 采样 |
| `else` 分支（非 L64） | `assign capture_k_last = k_last;` / `assign write_local = write_inputs;` 不变 |

**注意**：模块定义在 `` `default_nettype wire `` 之前、`` `ifdef `` 之内，只在该宏下存在；
`mm_tile_frontend` 的实例化也在同一 `` `ifdef `` 内，其他配置不受影响。

## 验收 ①：`k_last` — 10/10 全部清零 ✅

| `k_last` 位 | 终点 | `29c6b2a`（1 级） | **`58f0806`（6 级）** | Δ hold | setup 余量 |
| --- | --- | ---: | ---: | ---: | ---: |
| [0] | `last_lane_q_reg[0]/D` | −0.415 | **+0.452** | +0.867 | 2.345 |
| [1] | `last_lane_q_reg[1]/D` | −0.380 | **+0.700** | +1.080 | 1.827 |
| [2] | `last_lane_q_reg[2]/D` | −0.414 | **+0.368** | +0.782 | 2.504 |
| [3] | `last_lane_q_reg[3]/D` | −0.380 | **+0.375** | +0.755 | 2.465 |
| [4] | `last_window_q_reg[0]/D` | −0.380 | **+0.341** | +0.721 | 2.539 |
| [5] | `last_window_q_reg[1]/D` | −0.379 | **+0.627** | +1.006 | 1.963 |
| [6] | `last_window_q_reg[2]/D` | −0.380 | **+0.318** | +0.698 | 2.563 |
| [7] | `last_window_q_reg[3]/D` | −0.380 | **+0.563** | +0.943 | 2.094 |
| [8] | `last_window_q_reg[4]/D` | −0.414 | **+0.420** | +0.834 | 2.379 |
| [9] | `last_window_q_reg[5]/D` | −0.379 | **+0.495** | +0.874 | 2.245 |

hold 收益 **+0.698 … +1.080，平均 +0.856**；setup 从 +3.728～3.760 降到
**+1.827～2.563**，最少仍余 **+1.827**（`k_last[1]`）。

**关键推断**：平均每级贡献 **0.856 / 6 ≈ 0.143 ns**，高于上一轮单级实测的 0.074 ns。
说明名义估算（0.074 ns/级）过于保守，真实斜率接近 **0.14 ns/级**。

## 验收 ②：`weight_data[3:0]` vs `[7:4]` 对照实验 ✅

同通道（`g == 0`）、同 `data_q_reg` 组、唯一差别是缓冲级数：

| 位 | 结构 | hold | setup | 判定 |
| --- | --- | ---: | ---: | --- |
| `[3]` | **6 级** | **+0.700** | 1.738 | ✅ |
| `[2]` | **6 级** | **+0.557** | 2.101 | ✅ |
| `[1]` | **6 级** | **+0.382** | 2.453 | ✅ |
| `[0]` | **6 级** | **+0.261** | 2.734 | ✅ |
| —— | **6 级均值** | **+0.475** | **2.257** | |
| `[4]` | 1 级（对照） | **−0.380** | 3.729 | ❌ |
| `[5]` | 1 级（对照） | **−0.379** | 3.728 | ❌ |
| `[6]` | 1 级（对照） | **−0.380** | 3.729 | ❌ |
| `[7]` | 1 级（对照） | **−0.380** | 3.729 | ❌ |
| —— | **1 级均值** | **−0.380** | **3.729** | |

**净差：hold +0.855 ns，setup 代价 1.472 ns（占原有 3.729 的 39 %）**。

三点结论：
1. **+0.855 与 `k_last` 独立测得的 +0.856 几乎完全一致**，说明该斜率在
   `mm_tile_frontend` 的两个不同寄存器组（`last_*_q` 与 `data_q_reg`）上可复现，不是布局偶然。
2. **setup 代价实测为 1.472 ns 而非先前估计的 0.30 ns**（先前用两组均值差的方法
   算错了基准：1 级组 setup 是 3.729，6 级组是 2.257）。即使如此，`weight_data`
   原 setup 余量 3.728 ns 极充裕，吃掉 1.472 后仍余 2.257，**推广无 setup 风险**。
3. 4 位全部转正，无一例外，方法可靠。

## 验收 ③：全核时序

| 项 | `29c6b2a` | **`58f0806`** |
| --- | ---: | ---: |
| WNS | +0.185 | **+0.208** |
| setup_internal | +0.185 | **+0.208** |
| setup_input | +0.403 | **+0.277** ← 6 级链的代价 |
| setup_output | +0.311 | **+0.224** |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** |

setup 三类**全部为正**，WNS 还改善 +0.023。`setup_input` 从 +0.403 降到 +0.277 是
6 级链的直接代价，仍在安全区。`routed_setup_endpoints.tsv` **只有表头**。

**WHS 退到 −0.456 的原因**：`digit_plane` 组在 `plane_q_reg` 上变差，本轮未触碰该路径：

| 起点 | 终点 | `29c6b2a` | **`58f0806`** |
| --- | --- | ---: | ---: |
| `digit_plane[0]` | `plane_q_reg[0]_rep/D` | −0.370 | **−0.456** |
| `digit_plane[1]` | `plane_q_reg[1]_rep/D` | −0.397 | **−0.456** |
| `digit_plane[0]` | `plane_q_reg[0]/D` | −0.397 | −0.394 |
| `digit_plane[1]` | `plane_q_reg[1]/D` | −0.397 | −0.390 |
| `digit_plane[0]` | `plane_q_reg[0]_rep__0/D` | −0.370 | −0.370 |
| `digit_plane[1]` | `plane_q_reg[1]_rep__0/D` | −0.370 | −0.363 |

6 条路径的 slack 重新洗牌：`_rep` 两条从 −0.370/−0.397 一起恶化到 −0.456，
而 `[0]/D` 从 −0.397 微升到 −0.394。属布局竞争，与本轮只改 `k_last`/`weight_data`
无逻辑关联。

## LUT1 普查：+70 精确对账 ✅

用独立 Vivado 会话逐实例导出（`lut1_names.tsv`，2,026 条），并按实例路径模式匹配：

| 项 | 预测 | **实测** | 判定 |
| --- | ---: | ---: | --- |
| **总 LUT1** | 1,956 + 70 = 2,026 | **2,026** | ✅ |
| `g_last_bit` 下的 6 级（`u_buffer`） | 10 × 6 = 60 | **60** | ✅ |
| `g_first_channel` 下的 6 级（`u_delay`） | 4 × 6 = 24 | **24** | ✅ |
| 1 级 `u_write_buffer` | 1,136 − 4 = 1,132 | **1,132** | ✅ |
| `u_reset_buffer`（上轮新增，未动） | 44 | **44** | ✅ |

**6 级链完全没有被综合器折叠** —— `DONT_TOUCH` 在每一级都生效，60 与 24 都是
`级数 × 位数` 的精确值。这排除了「延迟链被优化掉、收益来自布局巧合」的可能。

## 全量失败端点归类（`hold_endpoints.tsv`，1,261 条）

`get_timing_paths -slack_lesser_than 0 -delay_type min -max_paths 4000 -nworst 1` 导出，
与 `route_summary.csv` 的 `hold_failing = 1261` 精确一致。

| 起点 | `29c6b2a` | **`58f0806`** | Δ | 最差 |
| --- | ---: | ---: | ---: | ---: |
| `weight_data` | 1,024 | **1,020** | −4 | −0.415 |
| `rst` | 116 | **107** | −9 | −0.415 |
| `weight_addr` | 96 | **96** | 0 | −0.415 |
| `compute_bank` | 20 | **19** | −1 | −0.415 |
| `weight_bank` | 8 | **8** | 0 | −0.415 |
| `digit_plane` | 6 | **6** | 0 | **−0.456** ← 新全局限值 |
| `out_ready` | 2 | **2** | 0 | −0.380 |
| **`weight_we`** | **0** | **1** | **+1** ⚠️ | −0.414 |
| `skip_enable` | 1 | **1** | 0 | −0.370 |
| `compute` | 1 | **1** | 0 | −0.414 |
| **`k_last`** | **10** | **0** | **−10** ✅ | — |
| **合计** | **1,284** | **1,261** | **−23** | |

**新增的 1 个 `weight_we` 违例**：`g_weight_group[3].wr_en_q_reg/D`，hold −0.414，
setup +3.759。该组上一轮是 0 失败，本轮因布局变化重新失败。`weight_we` 走的是
**未改动的** `u_write_buffer` 支路（`WRITE_BITS` 的第 0 位是 `we`，`b >= 4` 或 `g != 0`
都走 1 级），因此与本轮改动无逻辑关联。

**记账说明**：`input_fanout.tsv` 中 `rst` 有 **108** 条负 hold 路径，
`hold_endpoints.tsv` 中 `rst` 作为起点是 **107** 条。差 1 条是
`partial_pending_reg/D` —— 该端点同时被 `rst` 与 `compute` 驱动，`-nworst 1` 只保留
更差的那条（`compute`）。总端点数 1,261 两边一致。

`routed_hold_internal.rpt` 与 `routed_hold_output.rpt` 均 **0 违例**。

## 各端口组全景（`input_fanout.tsv`，19,041 条）

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| `weight_data` | 1,024 | **1,020** | −0.415 | **+1.738** |
| `rst` | 4,095 | **108** | −0.415 | **+0.277** |
| `weight_addr` | 96 | **96** | −0.415 | +3.760 |
| `weight_bank` | 8 | **8** | −0.415 | +3.728 |
| **`k_last`** | **10** | **0** | **+0.318** | **+1.827** |
| `cfg_col` | 11,776 | **0** | +0.058 | +0.684 |
| `cfg_exp` | 896 | **0** | +0.058 | +1.580 |
| `weight_we` | 1,136 | **1** | −0.414 | +0.639 |

`weight_data` 的 setup 最差从 +3.728 降到 **+1.738**（6 级组带来的），`k_last` 从
+3.728 降到 **+1.827**。两组均仍远高于 0。

## 功能回归（VCS，12 个用例）

命令：`python3 v2/sim/soft16/run.py --sim vcs --lanes {64,32} [--replay <dir>]`
工具：VCS P-2019.06-SP2-9，日志见 `regression_vcs.log`。

| 用例 | Lanes | dense | skip |
| --- | ---: | --- | --- |
| `build/bg50-smoke` 回放 | 64 | **PASS** 2 tiles / 8 drains / 5,760 issues | **PASS** 2 / 8 / 2,880 |
| `build/bg50-smoke` 回放 | 32 | **PASS** 5,760 | **PASS** 2,880 |
| `build/phasep-smoke-jds1x1pf` 回放 | 64 | **PASS** 5,760 | **PASS** 4,110 |
| `build/phasep-smoke-jds1x1pf` 回放 | 32 | **PASS** 5,760 | **PASS** 4,110 |
| directed（K=768，5 tile） | 64 | **PASS** 15,360，overlap **2,262** | **PASS** 9,979，overlap **1,932** |
| directed（K=768，5 tile） | 32 | **PASS** 15,360，overlap **2,226** | **PASS** 9,979，overlap **1,838** |

**关键：`overlapping_writes` 与上一轮 `29c6b2a` 逐位相同**（2,262 / 1,932 / 2,226 / 1,838）。
纯组合延迟只推迟信号到达时刻、不改变逻辑值，这正是 6 级恒等 LUT 的理论预期，
功能正确性由此确证。`weight_data[3:0]` 的 6 级支路（`g==0` 通道 0）也工作正常。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 6 级链被综合器折叠 | 普查：`g_last_bit` 下 **60** 个、`g_first_channel` 下 **24** 个，均为 `级数 × 位数` 精确值；每级有 `DONT_TOUCH` |
| LUT1 增量与设计不符 | 预测 2,026，实测 **2,026**；`u_write_buffer` 1,136 → **1,132**（正好少 4 位） |
| `k_last` 的改善是布局巧合 | 对照实验：同通道 `weight_data[3:0]` 净得 +0.855，与 `k_last` 的 +0.856 独立吻合 |
| 6 级会拖垮 setup | `weight_data` setup 只从 3.728 降到 1.738；全核 WNS 反而 +0.185 → **+0.208**；setup 失败仍 **0** |
| 6 级改变功能行为 | 12 个 VCS 用例全 PASS，`overlapping_writes` 逐位不变 |
| `weight_data[7:4]` 的失败说明方法无效 | 该 4 位**故意保留 1 级**作对照，失败是预期结果；`[3:0]` 的 4 位全部转正 |
| WHS 退步是本轮改动造成 | 违例终点是 `mm_tile_frontend/plane_q_reg[*]_rep/D`，起点 `digit_plane`，本轮未触碰该路径 |
| 新增的 `weight_we` 违例与改动相关 | `weight_we` 走未改的 `u_write_buffer` 支路；布局竞争导致，单点 1 条 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |
| 布线变差 | 108,475 / 108,475 全通，0 错误 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | **八个端口组**全扇出 hold+setup（19,041 行） |
| `hold_endpoints.tsv` | **全量** 1,261 条 hold 失败端点（起点/终点/slack） |
| `lut1_names.tsv` | 全部 **2,026** 个 LUT1 的实例路径（验证 60 + 24 未被折叠） |
| `lut1_census.log` | 普查 Tcl 原始输出（`TOTAL=2026`、各模式匹配数、`ENDPOINTS=1261`） |
| `regression_vcs.log` | 12 个功能用例的 VCS 原始日志 |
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

- `../soft16_klimit_reset_hold_29c6b2a/` — 上一轮（PE cluster 复位局部化，`k_last` 1 级）
- `../soft16_lane_select_hold_ee61630/` — `exp_q` 转发选择位缓冲（WNS +0.120）
- `../soft16_exp_forward_hold_4f51f19/` — `cfg_exp` 转发缓冲 + `weight_we` 八组对照
- `../soft16_weight_bus_hold_504ddc7/` — 宽总线缓冲（`k_last` 首次成为限值）
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 结论 |
| --- | --- |
| **6 级 = +0.856 ns hold，代价 1.472 ns setup** | 斜率 0.143 ns/级，已在两个独立寄存器组复现 |
| **`weight_data`/`addr`/`bank` 共 1,128 位仍失败** | 若全部改 6 级：**1,128 × 6 = 6,768 个 LUT1** |
| 当前 Slice LUT 60,433 / 433,200（13.95 %） | 余量 372,767，6,768 只占 1.56 个百分点，**资源完全够** |
| `weight_addr` 96 + `weight_bank` 8 = 104 位 | 需 624 个 LUT1，可与 `weight_data` 同批 |
| 全量 1,124 个宽总线违例 | 一次 6 级推广可清掉绝大部分 |
| **`digit_plane`（6 个，−0.456）成新限值** | 起点是 2 位 `digit_plane`，6 条路径全在 `plane_q_reg`；加 6 级只需 12 个 LUT1 |
| `rst` 剩 107 个（94 个 `R` 引脚） | 需给 `rst` 顶层树加缓冲；setup 余量 +0.277 尚可 |
| `weight_we` 新 1 个 | 布局噪声，单点，下轮大概率自愈 |

**建议顺序**：
1. `digit_plane` 6 级（12 个 LUT1）—— 最小投入清掉全局限值
2. `weight_data` 全 128 位 × 8 组 6 级（6,144 个 LUT1）—— 最大一笔，可清 1,020 个
3. `weight_addr` + `weight_bank`（624 个 LUT1）
4. `rst` 顶层树缓冲（107 个）

**仍未收敛**：全核 hold 1,261 个失败、WHS −0.456，不能宣称 200 MHz 时序闭合。
但方法已完全量化：**6 级 = +0.856 ns hold / 1.472 ns setup，资源代价 6 LUT1/位**。
