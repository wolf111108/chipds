# 逐实例 pad 的边界：`drain` 清零，`clear_e5` 失败点整体迁移（`96fcc9f`）

EN: Raw Vivado reports for padding seven specific cluster clear sinks and the drain
    ownership leg. The drain half succeeds completely: drain is now in the audit
    and all 1164 of its endpoints pass at +0.083, so partial_pending_reg has three
    safe legs. The clear_e5 half does not close. All seven padded instances do
    turn positive, ranging +0.584 to +1.030, but seven entirely different instances
    fail instead, with zero overlap between the two sets. Hold failures stay at 7
    and WHS stays at -0.415 while WNS falls from +0.153 to +0.053, because the 35
    added LUT1s sharpen local competition. The evidence therefore falsifies the
    instance-picking method rather than merely failing to finish: the clear_e5 sinks
    sit on a boundary where whichever seven are worst is decided by placement, so
    each round that pads seven simply moves the violation to seven others. Two
    alternatives are quantified from the same data: raising the shared cluster_reset
    branch from one to four stages costs 132 LUT1s and should lift all 88 sinks,
    while padding every cluster costs 440. Twelve functional tests pass with
    unchanged overlapping_writes counts. Files are unedited tool output.
CN: 为 7 个指定 cluster 清零汇与 drain 归属腿加 pad 的原始报告。`drain` 一半完全成功：
    `drain` 已纳入审计，其 1,164 个端点全部通过（最差 +0.083），`partial_pending_reg`
    的三条腿现已全部安全。`clear_e5` 一半**没有闭合**：7 个被 pad 的实例确实全部转正
    （+0.584 ~ +1.030），但**换成 7 个完全不同的实例失败**，两个集合**交集为空**。
    hold 失败数仍是 7、WHS 仍是 −0.415，而 WNS 从 +0.153 掉到 **+0.053** ——
    35 个新 LUT1 加剧了局部竞争。这组证据**证伪了「逐实例挑点」的方法**：
    `clear_e5` 的 88 个汇集中在临界处，哪 7 个最差由布局决定，每轮 pad 7 个只是把违例
    平移到另外 7 个。同一批数据给出两条替代量化：把共享的 `cluster_reset` 从 1 级提到
    4 级需 **132 个 LUT1**、应可抬升全部 88 个；全量 pad 需 440 个。
    12 个功能用例通过，`overlapping_writes` 不变。文件为工具原始输出。

## 结论先行

| 项 | `0b9addb`（上一轮） | **`96fcc9f`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`drain` hold 失败** | 未审计 | **0 / 1,164** | ✅ **纳入审计并全部通过** |
| `partial_pending_reg` 三条腿 | `drain` −0.380 | **`rst` +0.784 / `compute` +0.583 / `drain` +0.083** | ✅ **全安全** |
| **被 pad 的 7 个 `clear_e5`** | −0.414 ~ −0.379 | **+0.584 ~ +1.030** | ✅ pad 生效 |
| **`clear_e5` 失败数** | **7** | **7**（位置全换） | ❌ **未减少** |
| 两轮失败集合交集 | — | **∅（空集）** | ⚠️ 方法失效 |
| **全核 hold 失败** | 8 | **7** | ⚠️ 仅 −1 |
| WHS | −0.414 | **−0.415** | 持平 |
| THS | −3.108 | **−2.833** | +0.275 |
| **WNS** | +0.153 | **+0.053** | ⚠️ **余量掉到 1/3** |
| setup_internal / input / output | +0.158 / +0.190 / +0.153 | **+0.053 / +0.191 / +0.092** | ⚠️ internal 与 output 变薄 |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ |
| WPWS / 脉宽失败 | 1.732 / 0 | 1.732 / 0 | ✅ |
| 布线 / 路由错误 | 114,312 全通 / 0 | **114,278 全通 / 0** | ✅ |
| DRC 违规 | 1,022 | **1,022（完全相同）** | ✅ 无新增 |
| **LUT1** | 7,847 | **7,886** | +39（预测 +41） |
| Slice LUT | 65,508（15.12 %） | **65,656（15.16 %）** | +148 |
| **功能回归（VCS）** | 12 / 12 | **12 / 12 PASS** | ✅ |
| stage | routed_timing_failed | routed_timing_failed | hold 未闭合 |

**两半结果截然不同**：`drain` 目标**完全达成**；`clear_e5` 目标**方法被证伪** ——
pad 有效但失败点精确平移，数量不变。全核仍未在 200 MHz 收敛（WHS −0.415）。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@96fcc9f` |
| 改动文件 | `v2/rtl/v2_pe_cluster.sv`（+16 / −2）、`v2/rtl/v2_pe_array.sv`（+9 / −1）、`v2/rtl/v2_gemm_core.sv`（+7 / −3）、`v2/impl/audit_bare_inputs.tcl`（+1 / −1） |
| 布线命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-96fcc9f 8 256 768 5.000` |
| 审计命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-96fcc9f/v2_gemm_core_routed.dcp build/soft16-core-96fcc9f/audit` |
| 布线耗时 | 2026-11-28 01:01:13 – 01:16:45（15 分 32 秒） |
| 审计耗时 | 01:16:45 – 01:18:11 |
| 普查/端点导出 | 01:19 – 01:47（独立 Vivado 会话） |
| 检查点 SHA256 | `d929da0fe9235551490478044dd6857e37a3b00f0bc0c5b713b1075673344620` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 宏 | `V2_BARE_L64_WRITE_BUFFERS`（`route.tcl` 仅在 `$soft16 && !$registered && lanes==64` 定义） |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 功能回归 | VCS P-2019.06-SP2-9，`python3 v2/sim/soft16/run.py --sim vcs --lanes {64,32} [--replay ...]` |
| 主机 | gpupro6000c |
| 退出码 | 布线 1（setup 已过，仅 hold 未过）、审计 0、回归 0 |

## 改动 ①：`drain` 归属腿（`v2/rtl/v2_gemm_core.sv`）

```systemverilog
 `ifdef V2_BARE_L64_WRITE_BUFFERS
-    // Only the ownership FF uses this compute branch. Both commands asserted
+    // Only the ownership FF uses these command branches. Both commands asserted
     // together are rejected by cmd_ready, so ownership holds in that case.
-    wire pending_compute;
+    wire pending_compute, pending_drain;
+    mm_tile_input_delay u_pending_drain (.din(drain), .dout(pending_drain));
     mm_tile_input_delay u_pending_compute (.din(compute), .dout(pending_compute));
     always @(posedge clk) begin
         if (state_rst)
             partial_pending <= 1'b0;
-        else if (core_cs == ST_IDLE && (pending_compute ^ drain))
+        else if (core_cs == ST_IDLE && (pending_compute ^ pending_drain))
             partial_pending <= pending_compute;
     end
```

**✅ 完全达成。** `drain` 现已纳入审计（`input_fanout.tsv` 首次出现 **1,164** 条 drain 端点），
全部通过，最差 **+0.083**（较薄但为正）。`partial_pending_reg/D` 三条腿实测：

| 腿 | hold | setup |
| --- | ---: | ---: |
| `rst`（`state_rst` 6 级） | **+0.784** | 1.488 |
| `compute`（`u_pending_compute` 6 级） | **+0.583** | 2.104 |
| **`drain`（`u_pending_drain` 6 级）** | **+0.083** | 0.260 |

两腿都缓冲后 XOR 语义仍正确（回归 12/12 PASS 验证）。

## 改动 ②：逐实例 pad（`v2/rtl/v2_pe_cluster.sv` + `v2_pe_array.sv`）

```systemverilog
// v2_pe_cluster.sv
+    wire clear_rst;
+`ifdef V2_BARE_L64_WRITE_BUFFERS
+    if (PAD_CLEAR) begin : g_pad_clear
+        // The shared reset branch already supplies the first LUT stage.
+        mm_tile_input_delay #(.STAGES(5)) u_delay (.din(rst), .dout(clear_rst));
+    end else begin : g_direct_clear
+        assign clear_rst = rst;
+    end
+`else
+    assign clear_rst = rst;
+`endif
 ...
-        clear_e5 <= rst || acc_clear;
+        clear_e5 <= clear_rst || acc_clear;
+        valid_e5 <= !rst && valid_e4;
```

```systemverilog
// v2_pe_array.sv —— 硬编码 7 个 (pair_index, col_base)
+                localparam bit PAD_CLEAR = P == 8 && C == 256 && DRAIN_LANES == 64 &&
+                    ((pair_index == 0 && (col_base == 177 || col_base == 246)) ||
+                     (pair_index == 1 && (col_base == 87  || col_base == 246)) ||
+                     (pair_index == 2 && (col_base == 66  || col_base == 87))  ||
+                     (pair_index == 3 && col_base == 87));
                 v2_pe_cluster #(.NC(NC), .PAD_CLEAR(PAD_CLEAR)) u_cluster (
```

| 检查项 | 结论 |
| --- | --- |
| `g_pad_clear` LUT1 | 7 × 5 = **35**（实测精确 35） |
| `g_direct_clear` LUT1 | **0**（`assign` 直连，不耗 LUT1） |
| `valid_e5` | **仍用原始 `rst`**，未被 pad 影响 |
| pad 级数 | 5 级 + 共享 `cluster_reset` 的 1 级 = 6 级 |

## 验收 ①：被 pad 的 7 个 → **全部通过** ✅

| pair | pack | `0b9addb` | **`96fcc9f`** | Δ |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 177 | −0.414 | **+0.840** | +1.254 |
| 2 | 66 | −0.414 | **+0.676** | +1.090 |
| 0 | 246 | −0.380 | **+0.943** | +1.323 |
| 1 | 87 | −0.380 | **+1.030** | +1.410 |
| 3 | 87 | −0.380 | **+0.858** | +1.238 |
| 1 | 246 | −0.379 | **+0.584** | +0.963 |
| 2 | 87 | −0.379 | **+0.954** | +1.333 |

pad 本身完全有效，平均收益 **+1.23 ns**（5 级 × 0.143 ns/级 ≈ 0.72 加上布局变化）。
setup 代价 1.38 ~ 2.08，原余量 3.73，仍很宽裕。

## 验收 ②：`clear_e5` 失败数 — **仍是 7，位置全换** ❌

**本轮剩余 7 条**：

| pair | pack | hold | setup |
| ---: | ---: | ---: | ---: |
| 0 | **249** | −0.415 | 3.760 |
| 1 | **117** | −0.415 | 3.760 |
| 0 | **117** | −0.414 | 3.759 |
| 0 | **162** | −0.414 | 3.759 |
| 1 | **192** | −0.414 | 3.759 |
| 3 | **192** | −0.380 | 3.729 |
| 3 | **48** | −0.380 | 3.729 |

**集合对比**：

| | 位置集合 |
| --- | --- |
| `0b9addb` 失败 | `{0·177, 2·66, 0·246, 1·87, 3·87, 1·246, 2·87}` |
| `96fcc9f` 失败 | `{0·249, 1·117, 0·117, 0·162, 1·192, 3·192, 3·48}` |
| **交集** | **∅（空集）** |

**这是本轮最重要的发现**：pad 的 7 个全部转正（+0.58~+1.03），但**换成 7 个完全不同
的实例失败**，且新失败点的 setup 余量（3.729~3.760）与旧失败点**几乎相同**
（3.728~3.760）。这说明 `clear_e5` 的 88 个汇集中在同一临界带上，**哪 7 个最差
由布局竞争决定，而非结构差异**。

### 方法层面的结论

**「逐实例挑点 → pad → 重跑」这个循环不会收敛。** 每轮 pad 7 个，就有另外 7 个
顶上来。这不是实现细节问题，而是**问题的解空间结构**决定的：

- 88 个 `clear_e5` 共享 44 个 `cluster_reset` buffer
- 失败阈值（hold 要求 0.960 ns，实际到达 0.546 ns）对所有实例相同
- 布局把每个实例推到 0.545~0.550 ns 的窄带内，谁最低谁失败
- 抬升 7 个 → 剩下 81 个里最低的 7 个暴露出来

## 验收 ③：WNS 掉到 +0.053

| 类别 | `0b9addb` | **`96fcc9f`** | Δ |
| --- | ---: | ---: | ---: |
| **internal** | +0.158 | **+0.053** | **−0.105** |
| input | +0.190 | **+0.191** | +0.001 |
| output | +0.153 | **+0.092** | **−0.061** |

setup 仍 0 失败、三类全正，但 **internal 余量只剩 53 ps**。35 个新 LUT1 加剧了
`v2_pe_array` 内的局部竞争，把 setup 也压薄了。

**这意味着继续加缓冲的空间正在收窄** —— 若下一轮加到 132 或 440 个 LUT1，
必须重新审视 internal 路径的余量。

## LUT1 普查：7,886（预测 7,888，差 2）

| 类别 | 计算 | **实测** |
| --- | ---: | ---: |
| **`g_pad_clear`** | 7 × 5 | **35** ✅ |
| **`g_direct_clear`** | — | **0** ✅（`assign` 直连） |
| **`u_pending_drain`** | 1 × 6 | **6** ✅ |
| `u_pending_compute` | 1 × 6 | **6** ✅（未变） |
| `g_bank_capture` | 23 × 6 | **138** ✅（未变） |
| `u_reset_buffer` | — | **44** ✅（未变） |
| **总计** | 上轮 7,847 + 41 | **7,886**（+39） |

差额 −2 为残余综合产物波动，与设计无关。

## 各端口组全景（`input_fanout.tsv`，25,042 条）

**首次包含 `drain`（+1,164 条）**。

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| **`drain`** | **1,164** | **0** | **+0.083** | +0.260 |
| `compute` | 1,164 | **0** | +0.083 | +0.260 |
| `compute_bank` | 3,607 | **0** | +0.053 | +0.860 |
| `skip_enable` | 1 | **0** | +0.466 | +2.316 |
| `out_ready` | 47 | **0** | +0.081 | +1.719 |
| `digit_plane` | 6 | **0** | +0.635 | +0.801 |
| `k_last` | 10 | **0** | +0.264 | +1.907 |
| `cfg_col` | 11,776 | **0** | +0.055 | +0.191 |
| `cfg_exp` | 896 | **0** | +0.057 | +1.245 |
| `weight_we` | 1,136 | **0** | +0.065 | +0.481 |
| `weight_addr` | 96 | **0** | +0.190 | +1.707 |
| `weight_bank` | 8 | **0** | +0.382 | +1.894 |
| `weight_data` | 1,024 | **0** | +0.160 | +0.986 |
| **`rst`** | 4,107 | **7** | −0.415 | +0.191 |

**十三组零失败**，只剩 `rst` 一组 7 条。

## 功能回归（VCS，12 个用例）

| 用例 | Lanes | dense | skip |
| --- | ---: | --- | --- |
| `build/bg50-smoke` 回放 | 64 | **PASS** 2 / 8 / 5,760 | **PASS** 2 / 8 / 2,880 |
| `build/bg50-smoke` 回放 | 32 | **PASS** 5,760 | **PASS** 2,880 |
| `build/phasep-smoke-jds1x1pf` 回放 | 64 | **PASS** 5,760 | **PASS** 4,110 |
| `build/phasep-smoke-jds1x1pf` 回放 | 32 | **PASS** 5,760 | **PASS** 4,110 |
| directed（K=768，5 tile） | 64 | **PASS** 15,360，overlap **2,262** | **PASS** 9,979，overlap **1,932** |
| directed（K=768，5 tile） | 32 | **PASS** 15,360，overlap **2,226** | **PASS** 9,979，overlap **1,838** |

**`overlapping_writes` 连续六轮逐位相同**（2,262 / 1,932 / 2,226 / 1,838）。

`partial_pending` 现在**两条命令腿都有 6 级**（`pending_compute` + `pending_drain`），
XOR 语义仍正确；`PAD_CLEAR` 的 5 级只影响 `clear_e5`，`valid_e5` 仍用原始 `rst`，
两者无冲突。

## DRC 报告

**1,022 条，全部 Warning / Advisory，无 Error**，与 `0b9addb`、`174a9cd`、`29d7041`、
`58f0806`、`29c6b2a`、`ee61630` 六轮**逐项完全相同**。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| pad 未生效 | 被 pad 的 7 个实测 **+0.584 ~ +1.030**，全部转正 |
| `PAD_CLEAR` 选错实例 | 7 个 (pair, pack) 与上轮失败清单**逐条吻合**，且实测全部转正 |
| `drain` 缓冲无效 | `drain` 1,164 端点全通过（+0.083），首次进入审计 |
| `partial_pending` XOR 语义被破坏 | 回归 12/12 PASS，`overlapping_writes` 不变 |
| 新失败点是旧失败点的残留 | **两轮集合交集为空**，新位置 setup 余量与旧位置几乎相同 |
| 加缓冲拖垮 setup | WNS 仍 +0.053 非负、0 失败端点，但 internal 余量已从 +0.158 压到 +0.053 |
| 新增缓冲引入 DRC 问题 | DRC 与前六轮逐项相同（1,022），无 Error |
| 布线退化 | 114,278 / 114,278 全通，0 路由错误 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | **十四个端口组**（首次含 `drain`）全扇出 hold+setup（25,042 行） |
| `hold_endpoints.tsv` | **全量** 7 条 hold 失败端点 |
| `lut1_names.tsv` | 全部 **7,886** 个 LUT1 的实例路径（验证 35 + 6） |
| `lut1_census.log` | 普查 Tcl 原始输出（`TOTAL=7886`、各模式匹配数、`ENDPOINTS=7`） |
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

- `../soft16_cmd_capture_reset_0b9addb/` — 上一轮（命令捕获 + 复位分支隔离，hold 8）
- `../soft16_waddr_reset_split_174a9cd/` — 权重坐标 + drain 复位拆分（hold 46）
- `../soft16_w4_payload_delay_29d7041/` — 全 W4 载荷 + `digit_plane`（hold 237）
- `../soft16_six_stage_delay_58f0806/` — 6 级用于 `k_last` + 四位 W4 对照
- `../soft16_klimit_reset_hold_29c6b2a/` — PE cluster 复位局部化（`k_last` 1 级）
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 结论 |
| --- | --- |
| **pad 有效但失败点精确平移** | 逐实例挑点**不会收敛**；每轮 pad 7 个就换来 7 个新的 |
| `clear_e5` 有 88 个实例、44 个共享 `cluster_reset` | 问题在**共享分支的深度**，不在个别实例 |
| 新失败点 setup 余量 3.73~3.76（与旧点相同） | 所有实例处于同一临界带，无结构性差异 |
| **WNS internal 只剩 +0.053** | 继续加缓冲的空间在收窄，需同时关注 setup |
| `drain` 与 `compute` 两腿已全 6 级 | `partial_pending` 不再有未缓冲的腿 |
| 十三组零失败、只剩 `rst` 一组 | 收敛面已收窄到单一结构问题 |

### 两条从本批数据推出的替代方案

| 方案 | 改动 | LUT1 | 预期 |
| --- | --- | ---: | --- |
| 现状（逐实例 7 × 5 级） | 白名单 | 35 | 每轮 7 个新失败 |
| **`cluster_reset` 1 → 4 级** | 44 个 buffer 各 +3 | **+132** | 全部 88 个汇共享 +0.57，应可全清 |
| 全量 `PAD_CLEAR`（88 × 5） | 去掉白名单 | +440 | 全部 +0.72，余量最厚 |

**推荐中间那条**：加在**共享的 `cluster_reset`** 上而非每个 `clear_e5`，是同一处
结构改动、对所有 88 个实例同时生效、成本只有全量 pad 的 30 %。

**仍未收敛**：全核 hold 7 个失败、WHS −0.415，不能宣称 200 MHz 时序闭合。
`drain` 目标已达成；`clear_e5` 需改用共享分支加深的策略。
