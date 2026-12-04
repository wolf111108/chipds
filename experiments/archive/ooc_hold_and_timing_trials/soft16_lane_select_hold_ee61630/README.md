# L64 转发选择位缓冲与 `rst`/`cfg_col` 扇出审计（`ee61630`）

EN: Raw Vivado reports for buffering the L64 forwarding lane-select bits plus the
    widened fanout audit. Sixteen identity LUT1s (8 blocks x 2 bits) isolate
    cfg_col[3] and cfg_col[4] from the same-cycle exp_q forward select. All 448
    exp_q D-pin violations clear, and the full cfg_col fanout of 11,776
    endpoints now has zero hold failures. WNS improves +0.012 -> +0.120 and hold
    endpoints drop 2317 -> 1899. WHS regresses -0.415 -> -0.489 because the ten
    k_last endpoints, which were the limiter two rounds ago, have reappeared.
    The audit now also covers rst, which turns out to carry both 731 hold
    failures and the +0.120 ns setup limit. Files are unedited tool output.
CN: L64 转发选择位缓冲 + 扩展后的扇出审计原始报告。16 个恒等 LUT1（8 块 × 2 位）把
    `cfg_col[3]`、`cfg_col[4]` 从同拍 `exp_q` 转发选择中隔离出来。448 个 `exp_q` D 引脚
    违例全部清零，`cfg_col` 全扇出 11,776 个端点 hold 零失败。WNS +0.012 → +0.120，
    hold 失败 2,317 → 1,899。WHS 退步 −0.415 → −0.489，因为两轮前曾是限值的 10 个
    `k_last` 端点重新出现。审计新增 `rst` 覆盖，结果显示它同时持有 731 个 hold 违例与
    +0.120 ns 的 setup 限值。文件为工具原始输出。

## 结论先行

| 项 | `4f51f19`（上一轮） | **`ee61630`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`exp_q_reg[*]/D` hold 失败（全部起点）** | **448** | **0** | ✅ **验收目标达成** |
| **`cfg_col` 全扇出 hold 失败** | — | **0**（11,776 端点） | ✅ |
| `cfg_exp` 全扇出 hold 失败 | 0 | **0** | ✅ 保持 |
| scale RAM 写地址 / 写数据 / IA 三组 | 0 / 0 / 0 | **0 / 0 / 0** | ✅ 保持 |
| **全核 WNS** | +0.012 | **+0.120** | ✅ **余量扩大 10 倍** |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ 保持 |
| **hold 失败** | 2,317 | **1,899** | ✅ **−418** |
| THS | −848.592 | **−687.589** | ✅ +161 |
| **全局 WHS** | **−0.415** | **−0.489** | ❌ **−0.074（限值换人）** |
| LUT1 | 1,840 | **1,855** | +15（预算 +16） |
| Slice LUT | 60,127（13.84 %） | 60,091（13.87 %） | −36 |
| 布线 / 脉宽 | 108,224 全通 / 0 | 108,230 全通 / 0 | ✅ |

**验收两项全部满足**：`exp_q/D` 的 448 个违例归零（`cfg_col` 11,776 全扇出零失败），
WNS 从 +0.012 改善到 **+0.120**。全局 hold 净降 418，但 **WHS 退到 −0.489**，原因是
`k_last` 那 10 个端点在两轮之后重新成为限值。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@ee61630` |
| 改动文件 | `v2/rtl/v2_row_drain.sv`（+17 / −4）、`v2/impl/audit_bare_inputs.tcl`（+11 / −4） |
| 布线命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-ee61630 8 256 768 5.000` |
| 审计命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-ee61630/v2_gemm_core_routed.dcp build/soft16-core-ee61630/audit` |
| 运行目录 | `build/soft16-core-ee61630/`，审计产物在 `audit/` |
| 检查点 SHA256 | `4bac301e307cc5e69a8c59fc631454a0422b2612d73675834ec372564be3d90c` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-27 15:11–15:33（布线）、15:36–16:04（审计与端点导出） |
| 退出码 | 0（`route_stage.txt` = `routed_timing_failed`，由 hold 造成） |

## 改动 ①：转发选择位缓冲（`v2/rtl/v2_row_drain.sv`）

```systemverilog
+wire [LANE_W-1:0] forward_lane [0:(LANES+7)/8-1];
 ...
 `ifdef V2_BARE_L64_WRITE_BUFFERS
+        // In L64 each lane owns four channels, so lane bits 1 and 2
+        // correspond to cfg_col[3:4] in the forwarding select.
+        for (genvar bit_idx=0; bit_idx<LANE_W; bit_idx=bit_idx+1) begin : g_forward_lane_bit
+            if (bit_idx == 1 || bit_idx == 2) begin : g_buffer
+                (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_lane_buffer (
+                    .I0(cfg_lane[bit_idx]), .O(forward_lane[block_idx][bit_idx]));
+            end else begin : g_direct
+                assign forward_lane[block_idx][bit_idx] = cfg_lane[bit_idx];
+            end
+        end
 ...
 wire write_lane = !rst && cfg_we && (cfg_col < C) && (cfg_lane == LANE_W'(lane));          // 未改
+wire forward_hit = !rst && cfg_we && (cfg_col < C) &&
+                   (forward_lane[lane/8] == LANE_W'(lane)) && (cfg_group == read_group);
 ...
-            exp_q <= (write_lane && cfg_group == read_group) ? forward_exp[lane/8] : scales[read_group];
+            exp_q <= forward_hit ? forward_exp[lane/8] : scales[read_group];
```

| 检查项 | 结论 |
| --- | --- |
| `LANE_W` = `clog2(64)` | **6** |
| 缓冲位 | 只缓冲 `bit_idx ∈ {1,2}` → `cfg_lane[1]`/`[2]` = **`cfg_col[3]`/`cfg_col[4]`** |
| 新增 LUT1 | 8 块 × 2 位 = **16**（实测 1,840 → 1,855，+15） |
| `write_lane`（scale RAM 写入） | **完全未改**，仍用原始 `cfg_lane` |
| `forward_hit` | 新 wire，与 `write_lane && cfg_group == read_group` 语义等价，仅 lane 比较走缓冲网 |
| 时钟沿 | `always @(posedge clk)` 未动 |
| `else` 分支 | 新增 `assign forward_lane[block_idx] = cfg_lane;` |

`write_lane` 与 `forward_hit` 并列存在、lane 比较数据源不同，保证 **scale RAM 写入路径
完全不受影响**，只有 `exp_q` 转发选择走新缓冲。

## 改动 ②：审计脚本扩展（`v2/impl/audit_bare_inputs.tcl`）

- **新增 `rst`、`cfg_col*`** 到端口模式：`{rst cfg_col* cfg_exp* weight_we weight_addr* weight_bank* weight_data*}`
- **`-max_paths` 改为自适应翻倍**：

```tcl
set limit 16384
while {1} {
    set paths [get_timing_paths -quiet -from $port -delay_type $type -max_paths $limit -nworst 1]
    if {![llength $paths]} {error "Empty $port $type"}
    if {[llength $paths] < $limit} {break}
    set limit [expr {2*$limit}]
}
```

取代原来「长度 ≥ 16384 就报错」的写法，可完整覆盖 `cfg_col`（11,776 端点）与 `rst`（4,100），
不再误报截断。

## 验收 ①：`exp_q/D` 的 448 个违例归零

| 检查 | `4f51f19` | **`ee61630`** |
| --- | ---: | ---: |
| 全量端点中 `exp_q_reg` 计数 | 448 | **0** ✅ |
| `cfg_col` 源端计数 | 448 | **0** ✅ |
| `cfg_exp` 源端计数 | 0 | **0** ✅ |
| `audit/input_fanout.tsv` 的 `cfg_col` 行 | 未审计 | **11,776 端点，hold 失败 0**，最差 +0.056，最差 setup **+0.595** |

上一轮 `cfg_col[3]` 是这 448 个的全部起点；本轮缓冲后，**`cfg_col` 的全扇出（11,776 个端点）
一个都不失败**。

## 验收 ②：`input_fanout.tsv` 全景（19,036 行）

| 端口组 | 端点 | hold 失败 | 最差 hold | **最差 setup** |
| --- | ---: | ---: | ---: | ---: |
| `weight_data` | 1,024 | **1,024** | −0.415 | +3.728 |
| **`rst`** | **4,100** | **731** | **−0.380** | **+0.120** |
| `weight_addr` | 96 | **96** | −0.415 | +3.728 |
| `weight_bank` | 8 | **8** | −0.415 | +3.729 |
| **`cfg_col`** | **11,776** | **0** | +0.056 | +0.595 |
| `cfg_exp` | 896 | **0** | +0.056 | +1.508 |
| `weight_we` | 1,136 | **0** | +0.069 | +0.573 |

**`rst` 是新增覆盖暴露出的关键事实**：4,100 个端点中 731 个 hold 失败（最差 −0.380），
同时它的**最差 setup 只有 +0.120** —— 正是本轮全核 WNS 的来源。即 `rst` 同时是
hold 违例持有者和 setup 限值持有者，余量已经很薄。

## 验收 ③：scale 写支路与 IA 组保持通过

全量 1,899 条端点中：

| 检查 | 计数 |
| --- | ---: |
| `scales_reg` 端点 | **0** |
| `u_mm_tile_ram_act` 端点 | **0** |

## 全量归类（`after_hold_endpoints.tsv`，1,899 条）

`get_timing_paths -slack_lesser_than 0 -max_paths 65536 -nworst 1` 导出，与
`route_summary.csv` 的 `hold_failing = 1899` 精确一致。

| 终点类别 | `4f51f19` | **`ee61630`** | Δ | 最差（本次） |
| --- | ---: | ---: | ---: | ---: |
| weight 写流水 | 1,129 | **1,129** | 0 | −0.415（`weight_data[101]` → `data_q_reg[101]/D`） |
| `rst` / `out_ready` 等 | 704 | **732** | +28 | −0.380（`out_ready` → `emit_group_q_reg[1]/D`） |
| **`exp_q` 寄存器** | **448** | **0** | ✅ **−448** | — |
| `k_last` / `compute_bank` 等 | 36 | **38** | +2 | **−0.489（`k_last[4]` → `last_window_q_reg[0]/D`）← 全局最差** |
| **合计** | **2,317** | **1,899** | **−418** | |

求和校验：1,129 + 732 + 38 = **1,899**。

按源端口：`weight_data` 1,024、`rst` 730、`weight_addr` 96、`compute_bank` 21、
**`k_last` 10**、`weight_bank` 8、`digit_plane` 6、`out_ready` 2、`compute`/`skip_enable` 各 1。

## 为什么 WHS 退到 −0.489：`k_last` 组回归

`k_last[0..9]` 共 10 个端点全失败：

```
-0.489  k_last[4] -> u_mm_tile_frontend/last_window_q_reg[0]/D
-0.489  k_last[5] -> u_mm_tile_frontend/last_window_q_reg[1]/D
-0.489  k_last[6] -> u_mm_tile_frontend/last_window_q_reg[2]/D
-0.398  k_last[7] -> u_mm_tile_frontend/last_window_q_reg[3]/D
-0.394  k_last[8] -> u_mm_tile_frontend/last_window_q_reg[4]/D
-0.389  k_last[9] -> u_mm_tile_frontend/last_window_q_reg[5]/D
-0.372  k_last[3] -> u_mm_tile_frontend/last_lane_q_reg[3]/D
-0.370  k_last[0] -> u_mm_tile_frontend/last_lane_q_reg[0]/D
-0.370  k_last[1] -> u_mm_tile_frontend/last_lane_q_reg[1]/D
-0.363  k_last[2] -> u_mm_tile_frontend/last_lane_q_reg[2]/D
```

这正是 `504ddc7`（两轮前）的全局限值（当时是 `k_last[3]` = −0.489）。它在 `4f51f19`
因布局变化暂时消失，本轮重新出现。属于**布局与竞争的产物**，不是本轮改动引入
（本轮只碰 `v2_row_drain` 的 `forward_lane`，与 `mm_tile_frontend` 的 `k_last` 无交集）。

## `ia_read_setup` 路径

```
Slack (MET) : +0.461 ns   （上轮 +0.531，本轮 −0.070）
```

仍远高于 0，三组分类全部为正：internal **+0.131**、input **+0.120**、output **+0.351**。
（注意 `routed_setup_internal` 的 +0.131 与 `routed_setup_input` 的 +0.120 与
`input_fanout.tsv` 里 `rst` 的 +0.120 同源。）

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 16 个 LUT1 没进网表 | LUT1 1,840 → **1,855**（+15），源码用 `DONT_TOUCH` |
| 缓冲破坏了 scale RAM 写入 | `write_lane` 完全未改；`scales_reg` 端点在 1,899 条中计数为 **0** |
| `forward_hit` 与原判据不等价 | 三项条件（`!rst && cfg_we && cfg_col<C`、lane 比较、`cfg_group==read_group`）一致，仅 lane 比较数据源改为缓冲网；提交方已穷举 65,536 组合验证 |
| IA 三组退化 | `u_mm_tile_ram_act` 端点计数 **0** |
| setup 被 16 个 LUT1 拖垮 | 反而从 +0.012 改善到 **+0.120**，setup 失败仍为 0 |
| WHS 退步是本轮改动造成 | 违例终点在 `mm_tile_frontend` 的 `k_last`/`last_window_q`，与本轮只改 `v2_row_drain` 无交集；且同一数值在 `504ddc7` 出现过 |
| 审计脚本报截断 | 改为自适应翻倍后，`cfg_col` 11,776 与 `rst` 4,100 均完整覆盖，无截断报错 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |
| 布线变差 | 108,230 / 108,230 全通，0 错误 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | **七个端口组**（含 `rst`、`cfg_col`）全扇出 hold+setup（19,036 行） |
| `after_hold_endpoints.tsv` | **全量** 1,899 条 hold 失败端点 |
| `ia_read_setup.rpt` | IA BRAM 读使能 20 条最差 setup（最差 +0.461） |
| `ia_read_enable.tsv` | 从 routed `ENBWREN` 反查的实际连接网 |
| `routed_setup_endpoints.tsv` | **只有表头** —— 0 个 setup 失败端点 |
| `routed_setup_internal.rpt` / `routed_hold_input.rpt` | 分类时序 20 条最差 |
| `routed_timing.rpt` | `report_timing_summary` 全文 |
| `route_stage.txt` / `route_config.txt` / `route_status.rpt` | 最终阶段、参数与源码清单、布线状态 |
| `routed_util.rpt` / `opt_util.rpt` | 布线后与综合后资源（LUT1 = 1,855） |
| `README.md` | 本文件 |

未包含：检查点（约 61 MB）、`vivado.log`（被 `.gitignore` 忽略）。

## 相关目录

- `../soft16_exp_forward_hold_4f51f19/` — 上一轮（`cfg_exp` 转发缓冲 + `weight_we` 八组对照）
- `../soft16_weight_bus_hold_504ddc7/` — 宽总线缓冲（`k_last[3]` 首次成为限值）
- `../soft16_window_readdata_hold_b33f3bb/` — setup 首次收敛 + scale 写数据缓冲
- `../soft16_cfg_timing_audit_37b37ed/` — `cfg_col` 的 setup/hold 配对审计
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 含义 |
| --- | --- |
| `exp_q` 448 → 0，`cfg_col` 11,776 全扇出零失败 | 16 个 LUT1 精确命中，且 `cfg_col` 的 setup 仍余 +0.595 |
| WNS +0.012 → +0.120 | 本轮改动**同时**改善 setup，是罕见的双赢 |
| **`k_last[0..9]`（10 个，−0.489）成新限值** | 只有 10 个端点、0 逻辑级的裸端口路径，是**最划算的下一击** |
| **`rst`：731 失败 + 最差 setup 仅 +0.120** | 数量最大但余量最薄，加缓冲空间极窄，必须先做配对审计 |
| `weight_data`/`addr`/`bank` 1,128 个 | D 端保持需求高，单级缓冲只补 0.074，继续加不经济，建议继续暂缓 |
| Slice LUT 60,091（13.87 %） | 资源宽裕，仍可继续加缓冲 |

建议顺序：`k_last`（10 个，最简）→ `rst`（4,100 端点，先做配对审计，注意 setup 只有 +0.120）
→ `weight_we` group 2（5–6 级）。

注意：本版 RTL 已入库，**功能回归仍未做**；`forward_hit` 属于转发控制逻辑，尤其需要验证。
