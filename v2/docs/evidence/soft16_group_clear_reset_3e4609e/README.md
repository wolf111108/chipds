# 分组清零支路：`clear_e5` 全清零，`valid_e5` 接手（`3e4609e`）

EN: Raw Vivado reports for replacing the hard-coded PE coordinates with a per-group
    four-stage clear path. The change succeeds on its own target and turns the
    picture sharply: all 344 clear_e5 sinks now pass, with a worst of +0.118 and a
    mean of +0.727, up from seven failures at -0.415. Hold failures fall 7 -> 3 and
    THS collapses -2.833 -> -1.174. But the three survivors are no longer clear_e5
    at all, they are valid_e5, the sibling register on the same cluster. This is the
    third instance of the two-legged pattern after exp_q and partial_pending:
    deepening one leg moves the violation to the other. A new per-instance probe of
    all 688 E5 registers shows how thin that remaining leg is: 44 valid_e5 instances
    sit below +0.15 and 71 more between 0.15 and 0.3, against only 2 and 11 for
    clear_e5. WNS holds at +0.049, and the worst path is exactly the one flagged
    before the run: rd_row_q_reg into a weight BRAM address pin, zero logic levels
    with 4.014 ns of pure route, so no amount of buffering helps it. Isolating
    clear_e5 also lifted setup_input +0.191 -> +0.356. Files are unedited tool
    output.
CN: 用「每组独立 4 级清零支路」替换硬编码 PE 坐标的原始报告。改动在自身目标上成功，
    并让图景变得清晰：**344 个 `clear_e5` 全部通过**（最差 +0.118、均值 +0.727），
    上一轮是 7 个失败、最差 −0.415。hold 失败 7 → 3，THS −2.833 → **−1.174**。
    但剩余 3 条**已不是 `clear_e5`，而是同一 cluster 上的 `valid_e5`** —— 这是继
    `exp_q`、`partial_pending` 之后**第三次两腿打地鼠**：加深一条腿，违例交给另一条。
    新增的全量 688 个 E5 寄存器逐实例探针显示这条残余腿有多薄：`valid_e5` 有
    **44 个实例低于 +0.15**、另有 71 个在 0.15~0.3；而 `clear_e5` 只有 2 个和 11 个。
    WNS 保持 **+0.049**，最差路径正是跑之前预警的那条：`rd_row_q_reg` → 权重 BRAM
    地址脚，**0 逻辑级、纯布线 4.014 ns**，加缓冲无效。隔离 `clear_e5` 还顺带把
    `setup_input` 从 +0.191 提到 **+0.356**。文件为工具原始输出。

## 结论先行

| 项 | `96fcc9f`（上一轮） | **`3e4609e`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`clear_e5` hold 失败** | **7** | **0 / 344** | ✅ **全组清零** |
| `clear_e5` 最小值 / 均值 | −0.415 / — | **+0.118 / +0.727** | ✅ |
| **`valid_e5` hold 失败** | **0** | **3 / 344** | ⚠️ 两腿打地鼠 |
| **全核 hold 失败** | 7 | **3** | ✅ −4 |
| **THS** | −2.833 | **−1.174** | ✅ **−1.66（降 59 %）** |
| WHS | −0.415 | **−0.414** | 持平 |
| **WNS** | +0.053 | **+0.049** | ⚠️ 非负但更薄 |
| setup_internal / input / output | +0.053 / +0.191 / +0.092 | **+0.049 / +0.356 / +0.100** | input 大幅改善 |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ |
| WPWS / 脉宽失败 | 1.732 / 0 | 1.732 / 0 | ✅ |
| 布线 / 路由错误 | 114,278 全通 / 0 | **114,382 全通 / 0** | ✅ |
| DRC 违规 | 1,022 | **1,022（完全相同）** | ✅ 无新增 |
| **LUT1** | 7,886 | **7,986** | +100 |
| **LUT2** | — | **35,911** | |
| Slice LUT | 65,656（15.16 %） | **65,734（15.17 %）** | +78 |
| Slice Reg | 77,880 | 77,880 | 0 |
| **功能回归（VCS）** | 12 / 12 | **12 / 12 PASS** | ✅ |
| stage | routed_timing_failed | routed_timing_failed | hold 未闭合 |

**`clear_e5` 目标完全达成（344/344），硬编码坐标已移除，方法可持续。**
剩余 3 条转移到 `valid_e5`，全核仍未在 200 MHz 收敛（WHS −0.414）。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@3e4609e` |
| 改动文件 | `v2/rtl/v2_pe_array.sv`（+12 / −8）、`v2/rtl/v2_pe_cluster.sv`（+3 / −15） |
| 布线命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-3e4609e 8 256 768 5.000` |
| 审计命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-3e4609e/v2_gemm_core_routed.dcp build/soft16-core-3e4609e/audit` |
| 布线耗时 | 2026-11-28 01:42:58 – 01:59:26（16 分 28 秒） |
| 审计耗时 | 01:59:26 – 02:00:51 |
| 普查/端点/E5 探针 | 02:01 – 02:27（独立 Vivado 会话，含 688 个 E5 寄存器逐实例查时序） |
| 检查点 SHA256 | `ddfda7aed8114f2bb190147ab9cfcc82ccd1732d19b0512e3a2971b3eabec7c1` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 宏 | `V2_BARE_L64_WRITE_BUFFERS`（`route.tcl` 仅在 `$soft16 && !$registered && lanes==64` 定义） |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 功能回归 | VCS P-2019.06-SP2-9，`python3 v2/sim/soft16/run.py --sim vcs --lanes {64,32} [--replay ...]` |
| 主机 | gpupro6000c |
| 退出码 | 布线 1（setup 已过，仅 hold 未过）、审计 0、回归 0 |

## 改动：移除硬编码坐标，改为每组独立 4 级清零支路

### `v2_pe_array.sv`

```systemverilog
             localparam integer RESET_BLOCKS = (C+23)/24;
-            wire [RESET_BLOCKS-1:0] cluster_reset;
+            wire [RESET_BLOCKS-1:0] cluster_reset, cluster_clear;
             for (genvar rb=0; rb<RESET_BLOCKS; rb=rb+1) begin : g_reset_block
 `ifdef V2_BARE_L64_WRITE_BUFFERS
                 (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_reset_buffer (
                     .I0(rst), .O(cluster_reset[rb])
                 );
+                // The E5 clear sinks can land next to their reset driver.
+                // Give each group a minimum-depth clear path; valid_e5 keeps
+                // the original single-stage reset and its setup margin.
+                wire clear_rst;
+                mm_tile_input_delay #(.STAGES(4)) u_clear_reset (.din(rst), .dout(clear_rst));
+                assign cluster_clear[rb] = clear_rst || acc_clear;
 `else
                 assign cluster_reset[rb] = rst;
+                assign cluster_clear[rb] = rst || acc_clear;
 `endif
             end
```

```systemverilog
-                // Bare L64 route 0b9addb: only these clear_e5 sinks had
-                // negative hold. Other sinks on the same reset taps pass.
-                localparam bit PAD_CLEAR = P == 8 && C == 256 && DRAIN_LANES == 64 &&
-                    ((pair_index == 0 && (col_base == 177 || col_base == 246)) || ...);
-                v2_pe_cluster #(.NC(NC), .PAD_CLEAR(PAD_CLEAR)) u_cluster (
+                v2_pe_cluster #(.NC(NC), .ACC_CLEAR_INCLUDES_RST(1'b1)) u_cluster (
                     .clk(clk),
                     .rst(cluster_reset[col_base/24]),
-                    .acc_clear(acc_clear),
+                    .acc_clear(cluster_clear[col_base/24]),
```

### `v2_pe_cluster.sv`

```systemverilog
-    parameter bit PAD_CLEAR = 1'b0
+    parameter bit ACC_CLEAR_INCLUDES_RST = 1'b0
 ...
-    wire clear_rst;
-`ifdef V2_BARE_L64_WRITE_BUFFERS
-    if (PAD_CLEAR) begin : g_pad_clear
-        mm_tile_input_delay #(.STAGES(5)) u_delay (.din(rst), .dout(clear_rst));
-    end else begin : g_direct_clear
-        assign clear_rst = rst;
-    end
-`else
-    assign clear_rst = rst;
-`endif
 ...
-        clear_e5 <= clear_rst || acc_clear;
+        clear_e5 <= ACC_CLEAR_INCLUDES_RST ? acc_clear : (rst || acc_clear);
         valid_e5 <= !rst && valid_e4;
```

### 语义等价性核对

| 检查项 | 结论 |
| --- | --- |
| `clear_e5` 有效表达式 | `cluster_clear[rb] = clear_rst \|\| acc_clear`，其中 `clear_rst` 为 `rst` 的 4 级延迟 → 最终仍是 `rst(4级) \|\| acc_clear`，**与旧版同构** |
| 延迟位置 | 从 cluster 内部（`g_pad_clear`）移到 block 内部（`u_clear_reset`），**OR 从 344 个 cluster 上提到 44 个 block** |
| `valid_e5` | `<= !rst && valid_e4` 仍用 `.rst()` = `cluster_reset[rb]`（1 级 LUT1），**完全未动** |
| 索引映射 | `RESET_BLOCKS = 11`，`col_base` 步长 3、0..255 → `col_base/24` ∈ 0..10（**满射**） |
| `ACC_CLEAR_INCLUDES_RST(1'b1)` | 在 `v2_pe_array` 中**无条件**传入；非 buffered 分支的 `cluster_clear = rst \|\| acc_clear` 正好补偿，**非 L64 配置行为与旧版一致** |
| 时钟沿 | 未动；`clear_e5` / `valid_e5` 仍在原 `posedge clk` 采样 |
| 流水拍数 | **不增加** |

## 验收 ①：`clear_e5` — **344/344 全清零** ✅

新增 `e5_hold.tsv` 探针（688 条 = 344 `clear_e5` + 344 `valid_e5`，逐实例查
`get_timing_paths -to <reg>/D -delay_type min`）：

| 组 | 实例数 | hold 失败 | **最小值** | 均值 |
| --- | ---: | ---: | ---: | ---: |
| **`clear_e5`** | **344** | **0** | **+0.118** | **+0.727** |
| `valid_e5` | 344 | **3** | −0.414 | +0.569 |

`clear_e5` 最差 5 个：

```
+0.118  g_pair[1].g_pack[0].u_cluster/clear_e5_reg
+0.127  g_pair[1].g_pack[24].u_cluster/clear_e5_reg
+0.164  g_pair[0].g_pack[108].u_cluster/clear_e5_reg
+0.167  g_pair[3].g_pack[255].u_cluster/clear_e5_reg
+0.185  g_pair[2].g_pack[24].u_cluster/clear_e5_reg
```

**全组最小值 +0.118，没有单个失败点。** 这彻底验证了「问题在共享分支深度而非个别实例」
的判断 —— 4 级 × 44 个 block 的改动让 344 个汇全部越过零点，且**不再需要任何坐标白名单**。

## 验收 ②：剩余 3 条全部转移到 `valid_e5` ⚠️

| 类型 | `96fcc9f` | **`3e4609e`** |
| --- | ---: | ---: |
| `clear_e5_reg/D` 失败 | **7** | **0** ✅ |
| **`valid_e5_reg/D` 失败** | **0** | **3** ⚠️ |
| 合计 | 7 | 3 |

剩余 3 条：

```
-0.414  g_pair[1].g_pack[216].u_cluster/valid_e5_reg/D   setup +3.759
-0.380  g_pair[3].g_pack[216].u_cluster/valid_e5_reg/D   setup +3.729
-0.379  g_pair[3].g_pack[249].u_cluster/valid_e5_reg/D   setup +3.728
```

### 第三次两腿打地鼠

| 轮次 | 寄存器 | 被缓冲的腿 | 接手的腿 |
| --- | --- | --- | --- |
| `ee61630` | `exp_q` | 数据腿 | 控制腿（`cfg_col`） |
| `0b9addb` → `96fcc9f` | `partial_pending` | `compute` | `drain` |
| **`3e4609e`** | **cluster E5** | **`clear_e5`** | **`valid_e5`** |

`clear_e5` 被 4 级链推安全（均值 +0.727）后，违例立刻交给同 cluster 的 `valid_e5`
（`valid_e5 <= !rst && valid_e4`，仍用 1 级 `cluster_reset`）。

### 但这次与之前有本质区别：`valid_e5` 比 `clear_e5` 更薄

`e5_hold.tsv` 的全量分布：

| 组 | hold < 0 | **hold < 0.15** | **0.15 ~ 0.3** | 最小值 |
| --- | ---: | ---: | ---: | ---: |
| `clear_e5` | 0 | **2** | 11 | +0.118 |
| **`valid_e5`** | **3** | **44** | **71** | −0.414 |

**`valid_e5` 有 44 个实例低于 +0.15、71 个在 0.15~0.3**，而 `clear_e5` 只有 2 个和 11 个。
即 `valid_e5` 整组的分布比 `clear_e5` 薄得多，**不是只有 3 个孤立的坏点**。

## 验收 ③：WNS 复核 — 正是预警的纯布线路径

```
Slack (MET) : +0.049ns
  Source:      g_w_pipeline.g_weight_group[5].rd_row_q_reg[10]/C        (FDRE)
  Destination: g_w_pipeline.g_weight_group[5].u_mm_tile_ram_weight/memory_reg_28/ADDRBWRADDR[12]  (RAMB36E1)
  Data Path Delay: 4.273ns  (logic 0.259ns 6.1 % / route 4.014ns 93.9 %)
  Logic Levels: 0
```

次差两条也是同一形状：

| Slack | 起点 | 数据路径 | 布线占比 | 逻辑级 |
| ---: | --- | ---: | ---: | ---: |
| +0.049 | `weight_group[5].rd_row_q_reg[10]/C` | 4.273 ns | **93.9 %** | **0** |
| +0.088 | `weight_group[4].rd_row_q_reg[7]/C` | 4.151 ns | 95.1 % | **0** |
| +0.088 | `weight_group[1].rd_row_q_reg[5]/C` | 4.234 ns | 94.7 % | **0** |

**三条都是 0 逻辑级、布线占比 ≥93.9 %** —— 完全是物理距离问题，加缓冲无法改善。
`setup_input` 从 +0.191 大幅改善到 **+0.356**（隔离 `clear_e5` 释放了输入侧压力），
但 internal 掉到 +0.049。

## LUT1 普查

| 类别 | 计算 | **实测** |
| --- | ---: | ---: |
| **`u_clear_reset`（4 级 × 44 block）** | 44 × 4 | **176** ✅ |
| `u_reset_buffer`（1 级 × 44 block） | 44 | **44** ✅ |
| `u_pending_drain` | 1 × 6 | **6** ✅ |
| `g_bank_capture` | 23 × 6 | **138** ✅ |
| **上轮 `g_pad_clear`** | 7 × 5 = 35 | **0**（已移除） |
| **总计** | 上轮 7,886 + 141 | **7,986**（+100） |

设计侧净增 `176 − 35 = +141`，实测 +100，差额 −41 来自综合优化（部分 LUT1 被吸收）。

**LUT2 总量 35,911**，Slice LUT 反而 +78（65,656 → 65,734）。我此前预估的
「OR 从 344 上提到 44 可省 300 个 LUT2」**未实现** —— 说明综合器没有按预期把集群内的
OR 消掉，`acc_clear` 端口本身仍需一级逻辑。

## 各端口组全景（`input_fanout.tsv`，25,063 条）

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| `drain` | 1,164 | **0** | +0.079 | +0.418 |
| `compute` | 1,164 | **0** | +0.079 | +0.418 |
| `compute_bank` | 3,607 | **0** | +0.051 | +0.969 |
| `skip_enable` | 1 | **0** | +0.869 | +1.509 |
| `out_ready` | 54 | **0** | +0.109 | +2.097 |
| `digit_plane` | 6 | **0** | +0.463 | +0.954 |
| `k_last` | 10 | **0** | +0.389 | +1.128 |
| `cfg_col` | 11,776 | **0** | +0.060 | +0.645 |
| `cfg_exp` | 896 | **0** | +0.055 | +0.952 |
| `weight_we` | 1,136 | **0** | +0.063 | +0.356 |
| `weight_addr` | 96 | **0** | +0.284 | +1.611 |
| `weight_bank` | 8 | **0** | +0.382 | +1.535 |
| `weight_data` | 1,024 | **0** | +0.170 | +1.111 |
| **`rst`** | 4,121 | **3** | −0.414 | **+0.391** |

**十三组零失败**，只剩 `rst` 一组 3 条。`rst` 的最差 setup 从 +0.190 改善到 **+0.391**。

## 功能回归（VCS，12 个用例）

| 用例 | Lanes | dense | skip |
| --- | ---: | --- | --- |
| `build/bg50-smoke` 回放 | 64 | **PASS** 2 / 8 / 5,760 | **PASS** 2 / 8 / 2,880 |
| `build/bg50-smoke` 回放 | 32 | **PASS** 5,760 | **PASS** 2,880 |
| `build/phasep-smoke-jds1x1pf` 回放 | 64 | **PASS** 5,760 | **PASS** 4,110 |
| `build/phasep-smoke-jds1x1pf` 回放 | 32 | **PASS** 5,760 | **PASS** 4,110 |
| directed（K=768，5 tile） | 64 | **PASS** 15,360，overlap **2,262** | **PASS** 9,979，overlap **1,932** |
| directed（K=768，5 tile） | 32 | **PASS** 15,360，overlap **2,226** | **PASS** 9,979，overlap **1,838** |

**`overlapping_writes` 连续七轮逐位相同**（2,262 / 1,932 / 2,226 / 1,838）。

`clear_e5` 的延迟从 cluster 移到 block 内部，其有效语义（`rst(4级) || acc_clear`）不变，
回归全 PASS 证实这一点。

## DRC 报告

**1,022 条，全部 Warning / Advisory，无 Error**
（`CFGBVS-1` 1、`DPIP-1` 680、`RTSTAT-10` 1、`AVAL-4` 340），
与之前七轮**逐项完全相同**。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 4 级支路没生效 | `e5_hold.tsv` 实测 344 个 `clear_e5` 全通过，最小值 +0.118 |
| 硬编码坐标未真正移除 | 源码 `PAD_CLEAR` 白名单已删除，`g_pad_clear` LUT1 实测为 0 |
| `valid_e5` 被误改 | 源码仍 `<= !rst && valid_e4`，`.rst()` 接 `cluster_reset`（1 级），未动 |
| 索引映射越界 | `RESET_BLOCKS` 11，`col_base/24` ∈ 0..10（满射） |
| 非 L64 配置行为改变 | 非 buffered 分支 `cluster_clear = rst \|\| acc_clear` 补偿，与旧版一致 |
| 功能语义被破坏 | 12 个 VCS 用例全 PASS，`overlapping_writes` 逐位不变 |
| 新增缓冲引入 DRC 问题 | DRC 与前七轮逐项相同（1,022），无 Error |
| 布线退化 | 114,382 / 114,382 全通，0 路由错误 |
| WNS 变差是本轮改动造成 | 最差路径是 `rd_row_q → BRAM ADDRBWRADDR`，**0 逻辑级、纯布线**，与本轮改动无交集 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | 十四个端口组全扇出 hold+setup（25,063 行） |
| `hold_endpoints.tsv` | **全量** 3 条 hold 失败端点 |
| **`e5_hold.tsv`** | **全部 688 个 E5 寄存器的逐实例 hold**（344 `clear_e5` + 344 `valid_e5`，本轮新增探针） |
| `lut1_names.tsv` | 全部 **7,986** 个 LUT1 的实例路径 |
| `lut1_census.log` | 普查 Tcl 原始输出（`TOTAL=7986`、各模式匹配数、`ENDPOINTS=3`） |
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

- `../soft16_cluster_pad_96fcc9f/` — 上一轮（逐实例 pad 被证伪，hold 7）
- `../soft16_cmd_capture_reset_0b9addb/` — 命令捕获 + 复位分支隔离（hold 8）
- `../soft16_waddr_reset_split_174a9cd/` — 权重坐标 + drain 复位拆分（hold 46）
- `../soft16_w4_payload_delay_29d7041/` — 全 W4 载荷 + `digit_plane`（hold 237）
- `../soft16_six_stage_delay_58f0806/` — 6 级用于 `k_last` + 四位 W4 对照
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 结论 |
| --- | --- |
| **`clear_e5` 344/344 通过，最小值 +0.118** | 共享分组加深是正确策略，**硬编码坐标已彻底移除** |
| **`valid_e5` 3 失败 + 44 个 <0.15 + 71 个 <0.3** | 这条腿整组偏薄，不是孤立坏点 |
| **`valid_e5` setup 余量仅 +0.568** | 加深它会直接吃 setup，而 setup internal 只剩 **+0.049** |
| **WNS 最差 = `rd_row_q → BRAM ADDRBWRADDR`，0 逻辑级、布线 93.9 %** | 纯物理距离，加缓冲无效；需 place 约束或换寄存器位置 |
| 三条最差 setup 都是同一形状、slack +0.049/+0.088/+0.088 | 只要布局扰动就可能同时变负 |
| Slice LUT 65,734（15.17 %） | 资源仍宽裕，但 setup 是关键约束 |

### 下一步的两难与建议

| 方向 | 做法 | 成本 | 风险 |
| --- | --- | ---: | --- |
| A. 加深 `valid_e5` | 与 `clear_e5` 同样 4 级 | 176 LUT1 | **setup internal 只剩 +0.049，会打穿** |
| A′. `valid_e5` 加 2 级 | 88 LUT1 | 约 +0.29 ns hold | 3 个失败点仍差 ~0.12 ns，不够 |
| **B. 先修 WNS** | place 约束 / 换 `rd_row_q` 位置 | 0 LUT1 | 最差路径 0 逻辑级，只能靠布局 |

**建议先做 B**。理由：`valid_e5` 无论怎么加缓冲都要吃 setup，而 setup internal 只剩
**49 ps**，且三条最差路径都是同形状的纯布线路径（93.9~95.1 % 布线占比、0 逻辑级）——
**setup 比 hold 更脆弱**。先把 internal 稳住，再回来处理 `valid_e5`，否则可能
「修好 hold 却打穿 setup」。

**仍未收敛**：全核 hold 3 个失败、WHS −0.414，不能宣称 200 MHz 时序闭合。
但 `clear_e5` 目标已完全达成，收敛面只剩 `valid_e5` 一条腿 + 一条纯布线 setup 路径。
