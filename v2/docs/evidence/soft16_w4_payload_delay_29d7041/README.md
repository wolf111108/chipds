# 六级延迟推广到全 W4 载荷与 digit_plane 捕获（`29d7041`）

EN: Raw Vivado reports for extending the six-stage identity delay from the four-bit
    control trial to the entire 1024-bit weight payload, plus the two digit_plane
    capture bits. Both target groups clear completely: weight_data goes 1020 -> 0
    and digit_plane 6 -> 0, taking core-wide hold failures 1261 -> 237, an 81
    percent drop and the largest single-round reduction of this campaign. THS
    collapses from -494.083 to -84.293. WNS stays non-negative at +0.114 with zero
    setup failures and all three categories positive, giving up 0.094 ns to the
    added depth. The measured setup cost on the full bus is 1.472 ns, exactly what
    the four-bit control predicted, and the worst bit still holds +1.172. The LUT1
    count lands on 7142 against a predicted 7138; the four extra are the
    synthesizer replicating the plane buffer's last stage to drive three plane_q
    register copies, which is what lets the two _rep copies clear. Routing completes
    with zero errors and the DRC report is byte-identical to the previous three
    rounds. Twelve functional tests pass with unchanged overlapping_writes counts.
    Files are unedited tool output.
CN: 6 级恒等延迟从四位对照推广到全部 1,024 位权重载荷，并覆盖 `digit_plane` 的两位
    捕获输入的原始报告。两组目标全部清零：`weight_data` 1,020 → 0，`digit_plane`
    6 → 0，全核 hold 失败 1,261 → 237，降幅 81 %，是本轮收敛进程里单轮降幅最大的一次。
    THS 从 −494.083 骤降到 −84.293。WNS 保持非负 +0.114，setup 零失败、三类全正，
    为新增级数付出 0.094 ns。全总线实测 setup 代价 1.472 ns，与四位对照的预测精确一致，
    最差位仍余 +1.172。LUT1 落在 7,142（预测 7,138），多出的 4 个是综合器复制
    plane 缓冲最后一级以驱动 3 个 `plane_q` 寄存器副本 —— 正是这一步让两个 `_rep`
    副本得以清零。布线零错误，DRC 报告与前三轮逐字节相同。12 个功能用例通过，
    `overlapping_writes` 计数不变。文件为工具原始输出。

## 结论先行

| 项 | `58f0806`（上一轮） | **`29d7041`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`weight_data` hold 失败** | **1,020** | **0** | ✅ **全部清零** |
| **`digit_plane` hold 失败** | **6** | **0** | ✅ **全部清零** |
| **全核 hold 失败** | 1,261 | **237** | ✅ **−1,024（−81 %）** |
| **THS** | −494.083 | **−84.293** | ✅ **−410（降 83 %）** |
| **WHS** | −0.456 | **−0.415** | ✅ +0.041 |
| **WNS** | +0.208 | **+0.114** | ✅ 非负（−0.094 代价） |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ 保持 |
| setup_internal / input / output | +0.208 / +0.277 / +0.224 | **+0.114 / +0.157 / +0.156** | ✅ 全 MET |
| WPWS / 脉宽失败 | 1.732 / 0 | 1.732 / 0 | ✅ |
| 布线 / 路由错误 | 108,475 全通 / 0 | **113,558 全通 / 0** | ✅ |
| DRC 违规 | 1,022（全 Warning/Advisory） | **1,022（完全相同）** | ✅ 无新增 |
| **LUT1** | 2,026 | **7,142** | +5,116（预测 +5,112） |
| Slice LUT | 60,433（13.95 %） | **64,948（14.99 %）** | +4,515 |
| Slice Reg | 77,926 | 77,902 | −24 |
| DSP / BRAM | 340 / 320 | **340 / 320** | 不变 |
| **功能回归（VCS）** | 12 / 12 | **12 / 12 PASS** | ✅ |
| stage | routed_timing_failed | routed_timing_failed | hold 未闭合 |

**三项验收全部通过**：`weight_data` 与 `digit_plane` 清零，全核 WNS 保持非负。
剩余 hold 失败 **237** 与预测的 235 相差 2。全核仍未在 200 MHz 收敛（WHS −0.415）。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@29d7041` |
| 改动文件 | `v2/rtl/mm_tile_frontend.sv`（+10 / −5）、`v2/impl/audit_bare_inputs.tcl`（+1 / −1） |
| 布线命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-29d7041 8 256 768 5.000` |
| 审计命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-29d7041/v2_gemm_core_routed.dcp build/soft16-core-29d7041/audit` |
| 布线耗时 | 2026-11-27 17:56:59 – 18:15:01（18 分 02 秒） |
| 审计耗时 | 18:15:01 – 18:16:20 |
| 普查/端点导出 | 18:16 – 19:32（独立 Vivado 会话） |
| 检查点 SHA256 | `a46d859769556897c7926a85618c20fa418da4ff7499e99642f422e299727e87` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 宏 | `V2_BARE_L64_WRITE_BUFFERS`（`route.tcl` 仅在 `$soft16 && !$registered && lanes==64` 定义） |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 功能回归 | VCS P-2019.06-SP2-9，`python3 v2/sim/soft16/run.py --sim vcs --lanes {64,32} [--replay ...]` |
| 主机 | gpupro6000c |
| 退出码 | 布线 1（setup 已过，仅 hold 未过）、审计 0、回归 0 |

## 改动 ①：`digit_plane` 捕获缓冲（`v2/rtl/mm_tile_frontend.sv`）

```systemverilog
     // Only the command capture registers consume this physical input branch.
+    wire [1:0] capture_plane;
     wire [K_AW-1:0] capture_k_last;
 `ifdef V2_BARE_L64_WRITE_BUFFERS
+    for (genvar pb=0; pb<2; pb=pb+1) begin : g_plane_bit
+        mm_tile_input_delay u_plane_buffer (.din(digit_plane[pb]), .dout(capture_plane[pb]));
+    end
     for (genvar kb=0; kb<K_AW; kb=kb+1) begin : g_last_bit
         mm_tile_input_delay u_last_buffer (.din(k_last[kb]), .dout(capture_k_last[kb]));
     end
 `else
+    assign capture_plane = digit_plane;
     assign capture_k_last = k_last;
 `endif
 ...
-                plane_q <= digit_plane;
+                plane_q <= capture_plane;
```

## 改动 ②：`weight_data` 全宽推广（同文件）

```systemverilog
             for (genvar b=0; b<WRITE_BITS; b=b+1) begin : g_write_bit
-                // Use channel zero as a routed control experiment before
-                // duplicating a longer delay across the full W4 bus.
-                if (g == 0 && b < 4) begin : g_first_channel
+                // The low WIDTH bits carry this group's W4 payload.
+                // Address, bank and write enable retain the single-stage path.
+                if (b < WIDTH) begin : g_write_data
                     mm_tile_input_delay u_delay (.din(write_inputs[b]), .dout(write_local[b]));
                 end else begin : g_single
                     (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_write_buffer (
                         .I0(write_inputs[b]), .O(write_local[b])
                     );
                 end
             end
```

## 改动 ③：审计范围（`v2/impl/audit_bare_inputs.tcl`）

```tcl
-foreach pattern {rst k_last* cfg_col* cfg_exp* weight_we weight_addr* weight_bank* weight_data*} {
+foreach pattern {rst digit_plane* k_last* cfg_col* cfg_exp* weight_we weight_addr* weight_bank* weight_data*} {
```

## 验收 ①：`weight_data` 全 1,024 位清零 ✅

| 指标 | 1 级（`58f0806`） | **6 级（`29d7041`）** |
| --- | ---: | ---: |
| hold 失败 | **1,020 / 1,024** | **0 / 1,024** |
| hold 最差 | −0.415 | **+0.155** |
| **setup 均值** | 3.728 | **2.256** |
| setup 最小 | 3.728 | **+1.172** |

**setup 代价 = 3.728 − 2.256 = 1.472 ns**，与上一轮四位对照实测的 1.472 ns **完全一致**。
最差 setup 仍余 **+1.172**。

关键对照：上一轮四位试验组（`[3:0]`）的 setup 均值是 **2.257**，本轮全 1,024 位的均值是
**2.256** —— 推广 256 倍范围后性质**完全稳定**，没有因局部密度上升而恶化。

## 验收 ②：`digit_plane` 6 条全部转正 ✅

| 位 | 终点 | `58f0806` | **`29d7041`** | Δ |
| --- | --- | ---: | ---: | ---: |
| [0] | `plane_q_reg[0]_rep/D` | −0.456 | **+0.316** | +0.772 |
| [0] | `plane_q_reg[0]_rep__0/D` | −0.370 | **+0.857** | +1.227 |
| [0] | `plane_q_reg[0]/D` | −0.394 | **+1.209** | +1.603 |
| [1] | `plane_q_reg[1]_rep/D` | −0.456 | **+0.470** | +0.926 |
| [1] | `plane_q_reg[1]_rep__0/D` | −0.363 | **+0.860** | +1.223 |
| [1] | `plane_q_reg[1]/D` | −0.390 | **+1.187** | +1.577 |

仅 **12 个 LUT1** 就让 6 条路径全部转正，最差 **+0.316**。`_rep` 副本受益最大
（+0.77 ~ +0.93），因为它们负载最重、原本持有全局限值。

## 验收 ③：全核时序

| 项 | `58f0806` | **`29d7041`** |
| --- | ---: | ---: |
| WNS | +0.208 | **+0.114** |
| setup_internal | +0.208 | **+0.114** |
| setup_input | +0.277 | **+0.157** |
| setup_output | +0.224 | **+0.156** |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** |

setup 三类**全部为正**，`routed_setup_endpoints.tsv` **只有表头**。
WNS 由 internal 决定（+0.114），6 级链共付出 0.094 ns。

**THS 从 −494.083 降到 −84.293，降幅 83 %** —— 这是本轮最显著的变化。前几轮 hold 违例
集中在 `weight_data` 的 1,024 位，每个端点 slack 都是 −0.415，累计量极大；清掉后总量骤降。

`ia_read_setup.rpt` 最差 **+0.166**（上轮 +0.704 的 IA 路径，本轮受整体密度影响）。

## LUT1 普查：7,142（预测 7,138，+4 已定位）

独立会话逐实例导出（`lut1_names.tsv`，7,142 条），按路径模式匹配：

| 类别 | 计算 | **实测** | 判定 |
| --- | ---: | ---: | --- |
| `g_write_data`（6 级，`weight_data` 1,024 位） | 128 × 8 × 6 | **6,144** | ✅ 精确，无折叠无复制 |
| `g_write_bit`（1 级，地址/bank/we 14 位） | 14 × 8 | **112** | ✅（上轮 1,132，正好少 1,020） |
| `g_last_bit`（6 级，`k_last` 10 位） | 10 × 6 | **60** | ✅ 不变 |
| **`g_plane_bit`（6 级，`digit_plane` 2 位）** | 2 × 6 = 12 | **16** | ⚠️ +4 |
| `u_reset_buffer` | 44 | **44** | ✅ 不变 |
| `u_data_buffer` / `u_row_buffer`（IA） | 256 / 44 | **256 / 44** | ✅ |
| `u_exp_buffer` / `u_forward_buffer` | 56 / 56 | **56 / 56** | ✅ |
| `u_lane_buffer` / `u_addr_buffer` | 16 / 16 | **16 / 16** | ✅ |
| **总计** | **7,138** | **7,142** | +4 |

**+4 的来源**：`g_plane_bit` 的第 5 级（最后一级）被综合器**物理复制**两次：

```
u_mm_tile_frontend/g_plane_bit[0].u_plane_buffer/g_stage[5].u_buffer
u_mm_tile_frontend/g_plane_bit[0].u_plane_buffer/g_stage[5].u_buffer_rep       ← 复制
u_mm_tile_frontend/g_plane_bit[0].u_plane_buffer/g_stage[5].u_buffer_rep__0    ← 复制
（g_plane_bit[1] 同样 3 个）
```

原因：`plane_q` 有三个寄存器副本（`plane_q_reg[0]`、`_rep`、`_rep__0`）作为负载，
最后一级被复制以分摊扇出。**这是有益的自动优化** —— 正是它让 `_rep` 副本的 hold
也达到 +0.316 / +0.470。`g_write_data` 的 6,144 个则**无一复制**，因为每个位只驱动
一个 `data_q_reg`。

## 全量失败端点归类（`hold_endpoints.tsv`，237 条）

与 `route_summary.csv` 的 `hold_failing = 237` 精确一致。

| 起点 | `58f0806` | **`29d7041`** | Δ | 最差 |
| --- | ---: | ---: | ---: | ---: |
| **`rst`** | 107 | **110** | +3 | **−0.415** |
| **`weight_addr`** | 96 | **96** | 0 | **−0.415** |
| `compute_bank` | 19 | **19** | 0 | −0.380 |
| **`weight_bank`** | 8 | **8** | 0 | **−0.415** |
| `out_ready` | 2 | **2** | 0 | −0.380 |
| `skip_enable` | 1 | **1** | 0 | −0.370 |
| `compute` | 1 | **1** | 0 | −0.414 |
| **`weight_data`** | **1,020** | **0** | ✅ **−1,020** | — |
| **`digit_plane`** | **6** | **0** | ✅ **−6** | — |
| **`weight_we`** | **1** | **0** | ✅ **−1** | — |
| **合计** | **1,261** | **237** | **−1,024** | |

求和校验：110 + 96 + 19 + 8 + 2 + 1 + 1 = **237** ✓

`routed_hold_internal.rpt` 与 `routed_hold_output.rpt` 均 **0 违例**。

**剩余三大块**：
1. `weight_addr` 96 + `weight_bank` 8 = **104 位**，与 `weight_data` 同属
   `g_write_bit` 生成器（只差 `b >= WIDTH` 分支），加 6 级需 **520 个 LUT1**
2. `rst` **110** 条（100 个 `R` 引脚、8 个 `D`、3 个 `S`），需顶层树缓冲
3. `compute_bank` 19 + `out_ready` 2 + 杂项 4 = **25 条**

## 各端口组全景（`input_fanout.tsv`，19,053 条）

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| `weight_data` | 1,024 | **0** | **+0.155** | **+1.172** |
| `digit_plane` | **6** | **0** | **+0.316** | **+1.247** |
| `k_last` | 10 | **0** | +0.306 | +2.001 |
| `cfg_col` | 11,776 | **0** | +0.055 | +0.700 |
| `cfg_exp` | 896 | **0** | +0.056 | +1.140 |
| `weight_we` | 1,136 | **0** | +0.060 | +0.505 |
| `rst` | 4,101 | **111** | −0.415 | **+0.157** |
| `weight_addr` | 96 | **96** | −0.415 | +3.728 |
| `weight_bank` | 8 | **8** | −0.415 | +3.728 |

**`weight_data`、`digit_plane`、`k_last`、`cfg_col`、`cfg_exp`、`weight_we` 六组全部零失败。**

**记账说明**：`input_fanout.tsv` 中 `rst` 有 **111** 条负 hold，`hold_endpoints.tsv` 中
`rst` 作为起点是 **110** 条。差 1 条仍是 `partial_pending_reg/D` —— 该端点同时被 `rst`
与 `compute` 驱动，`-nworst 1` 只保留更差的那条（`compute`）。总端点数 237 两边一致。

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

**关键：`overlapping_writes` 与上两轮逐位相同**（2,262 / 1,932 / 2,226 / 1,838）。

本轮把**全 1,024 位功能数据**（W4 权重载荷，而非控制信号）都换成 6 级链，计数不变
证明延迟不改变逻辑值；`capture_plane` 的新缓冲也正常，`plane_q` 捕获的 digit 平面值正确。

## DRC 报告

`routed_drc.rpt`：**1,022 条违规，全部为 Warning / Advisory，无 Error**。

| 规则 | 级别 | 条数 | 性质 |
| --- | --- | ---: | --- |
| `CFGBVS-1` | Warning | 1 | OOC 设计缺 CFGBVS/CONFIG_VOLTAGE 属性，固有 |
| `DPIP-1` | Warning | 680 | DSP 输入流水建议（`u_mul_dsp` 的 A/B 端口） |
| `RTSTAT-10` | Warning | 1 | 无 routable loads |
| `AVAL-4` | Advisory | 340 | DSP D 端口用法咨询 |

**与 `58f0806`、`29c6b2a`、`ee61630` 三轮的 DRC 逐项完全相同**（1+680+1+340 = 1,022），
说明本轮 5,116 个新增 LUT1 没有引入任何新的 DRC 问题，布线质量未退化。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 6 级链在大范围推广后被折叠 | 普查：`g_write_data` 精确 **6,144** = 1024 × 6，无折叠无复制；`g_write_bit` 从 1,132 减到 **112**（正好少 1,020） |
| 推广导致密度上升、setup 恶化 | `weight_data` setup 均值 **2.256**，与上轮四位试验组的 **2.257** 几乎相同；最差仍余 +1.172 |
| 5,100 个 LUT1 造成拥塞 / 布线错误 | 113,558 / 113,558 全通，**0 路由错误**；布线仅 18 分 02 秒（上轮 15 分 09 秒） |
| 新增缓冲引入 DRC 问题 | DRC 与前三轮逐项相同（1,022），无 Error |
| LUT1 增量与设计不符 | 预测 7,138、实测 **7,142**，差 4 已定位为 `g_plane_bit` 最后一级的扇出复制 |
| 6 级改变功能行为 | 12 个 VCS 用例全 PASS，`overlapping_writes` 逐位不变 |
| `digit_plane` 的 `_rep` 副本清不掉 | 6 条全部转正，最差 +0.316；综合器的最后一级复制正是为此 |
| `weight_addr`/`weight_bank` 未清说明方法有缺陷 | 本轮改动**刻意只覆盖 `b < WIDTH`**（载荷位），地址/bank/we 走 `else g_single` 保留 1 级 |
| setup 已被榨干 | setup 三类全正（+0.114 / +0.157 / +0.156），0 失败端点 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | **九个端口组**（新增 `digit_plane`）全扇出 hold+setup（19,053 行） |
| `hold_endpoints.tsv` | **全量** 237 条 hold 失败端点（起点/终点/slack） |
| `lut1_names.tsv` | 全部 **7,142** 个 LUT1 的实例路径（验证 6,144 全宽链） |
| `lut1_census.log` | 普查 Tcl 原始输出（`TOTAL=7142`、各模式匹配数、`ENDPOINTS=237`） |
| `regression_vcs.log` | 12 个功能用例的 VCS 原始日志 |
| `routed_drc.rpt` | 布线后 DRC 全文（1,022 Warning/Advisory，0 Error） |
| `ia_read_setup.rpt` | IA BRAM 读使能 20 条最差 setup（最差 +0.166） |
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

- `../soft16_six_stage_delay_58f0806/` — 上一轮（6 级用于 `k_last` + 四位 W4 对照）
- `../soft16_klimit_reset_hold_29c6b2a/` — PE cluster 复位局部化（`k_last` 1 级）
- `../soft16_lane_select_hold_ee61630/` — `exp_q` 转发选择位缓冲（WNS +0.120）
- `../soft16_weight_bus_hold_504ddc7/` — 宽总线缓冲（`k_last` 首次成为限值）
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 结论 |
| --- | --- |
| **`weight_addr` 96 + `weight_bank` 8 = 104 位** | 与 `weight_data` 同一 `g_write_bit` 生成器，只差 `b >= WIDTH` 分支；**520 个 LUT1** 可清 104 条 |
| **WHS −0.415 现由 `weight_addr`/`weight_bank` 持有** | 清掉这 104 条，WHS 有望明显改善 |
| `rst` **110** 条（100 个 `R` 引脚） | 需顶层树缓冲；`rst` 最差 setup 已降到 **+0.157**，加缓冲空间变窄 |
| `compute_bank` 19 等杂项 25 条 | 量小但分散，可后续处理 |
| 全核 setup 余量 **+0.114** | 比前几轮薄（+0.208），继续加缓冲需留意 internal 路径 |
| Slice LUT 64,948（14.99 %） | 加 520 个几乎无感（+0.12 个百分点） |
| **单轮降幅 −1,024（−81 %）** | 收敛进程里最大的一次 |

**建议顺序**：
1. **`weight_addr` + `weight_bank` 6 级**（520 LUT1）—— 清 104 条，WHS 有望从 −0.415 明显改善
2. **`rst` 顶层树缓冲**（110 条）—— 需配对审计，注意 setup 只剩 +0.157
3. `compute_bank` / `out_ready` 等 25 条杂项

**仍未收敛**：全核 hold 237 个失败、WHS −0.415，不能宣称 200 MHz 时序闭合。
但本轮是**单轮降幅最大的一轮（−1,024，−81 %）**，THS 从 −494 降到 −84，
且 setup 三类保持全正、DRC 无新增。
