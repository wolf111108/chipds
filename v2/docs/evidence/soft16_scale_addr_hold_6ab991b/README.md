# scale RAM 写地址缓冲的定向对照实验（`6ab991b`）

EN: Raw Vivado reports for a targeted hold experiment. Sixteen identity LUT1s
    buffer the two `cfg_col` address bits per eight lanes in the temporary RTL
    copy, then the core is re-placed and re-routed under the original 5 ns clock
    and `-min 0 / -max 1 ns` input budget. All 2,048 scale RAM write-address hold
    violations clear (worst hold -0.761 / -0.755 -> +0.065 / +0.108 ns), global
    hold endpoints drop 7,719 -> 5,622 and WHS improves -0.761 -> -0.544 ns, but
    one unrelated internal setup path goes to -0.017 ns, which is what still
    decides the overall verdict. Files are unedited tool output.
CN: 定向 hold 实验的原始报告。在临时 RTL 副本中对每 8 个 lane 的两位 `cfg_col` 地址加
    恒等 LUT1（共 16 个），再按原 5 ns 时钟与 `-min 0 / -max 1 ns` 输入预算重新布局布线。
    2,048 个 scale RAM 写地址 hold 违例全部清零（最差 −0.761 / −0.755 → +0.065 / +0.108
    ns），全局 hold 失败 7,719 → 5,622、WHS −0.761 → −0.544 ns，但一条**无关**的核内
    setup 路径降到 −0.017 ns，这仍决定整体判定。文件为工具原始输出。

## 结论先行

| 项 | baseline（`aa195d0`） | 本次实验 | 判定 |
| --- | ---: | ---: | --- |
| **目标支路 hold 失败**（`cfg_col[0..1]` → scale RAM 写地址） | **2,048** | **0** | ✅ **全部清零** |
| 目标支路最差 hold | −0.761 / −0.755 | **+0.065 / +0.108** | ✅ 通过 |
| 目标支路最差 setup | +3.730 / +3.732 | +0.365 / +0.677 | ✅ 仍为正 |
| 全局 hold 失败 | 7,719 | **5,622** | ✅ −2,097 |
| **全局 WHS** | **−0.761** | **−0.544** | ✅ +0.217 |
| THS | −3,894.186 | −2,325.267 | ✅ +1,568.9 |
| **全局 WNS** | **+0.005** | **−0.017** | ❌ −0.022 |
| **setup 失败端点** | **0** | **1** | ❌ 新增 1 个 |
| 布线 | 107,592 / 107,592，0 错误 | 107,705 / 107,705，0 错误 | ✅ 仍全通 |
| 脉宽 | 1.732 / 0 | 1.732 / 0 | 无变化 |
| Slice LUT | 58,667 | 58,753（+86） | LUT1 275 → **292（+17）** |

**定向目标 100 % 达成**：加 16 个 LUT1 后，2,048 个写地址违例全部消失，且延迟量恰好在可
接受区间（最差 setup 从 3.730 降到 0.365，仍为正）。**但整体仍未时序闭合**：一条位于
`u_mm_tile_frontend` 权重流水线的 setup 路径降到 **−0.017 ns**，属于重新实现带来的布局噪声，
与插入的缓冲无关（见下文）。

## 运行条件

| 项 | 值 |
| --- | --- |
| 输入检查点 | `build/soft16-core-l64-hEHgTdX5/v2_gemm_core_routed.dcp` |
| 检查点 SHA256 | `69566c6a23eb76233e77806d412d35b261467df633c8bdd5cfe33a5b0fc91f07` |
| 脚本 | `v2/scripts/try_scale_write_hold.py`（`6ab991b`） |
| 命令 | `python3 v2/scripts/try_scale_write_hold.py build/soft16-core-l64-hEHgTdX5/v2_gemm_core_routed.dcp` |
| 运行目录 | `build/scale-addr-im1991iw/` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-27 02:04–02:26（约 22 分钟，含两轮审计） |
| 退出码 | 0 |

## 步骤 1：全扇出审计（`fanout_before.tsv`）

`get_timing_paths -max_paths 65536 -nworst 1` 对 `cfg_col[0]`、`cfg_col[1]` 枚举**全部**扇出
端点，取 `*scales_reg*` 子集：

```
before bit 0: RAM pins=1024 hold failures=1024 worst hold=-0.761 ns worst setup=3.730 ns
before bit 1: RAM pins=1024 hold failures=1024 worst hold=-0.755 ns worst setup=3.732 ns
```

- 两位各 **1,024** 个 RAM 端点，**全部** hold 失败。
- 全扇出最差 setup 就是 +3.730 / +3.732，与 `../soft16_cfg_timing_audit_37b37ed/` 中
  lane 0 单引脚的 `max` 完全一致 → **lane 0 本来就是最差的那个**，此前的外推成立。
- 筛选条件 `min_setup > max(0, −worst_hold)`：`3.730 > 0.761` 与 `3.732 > 0.755` 均满足，
  脚本进入步骤 2。

## 步骤 2：变体 RTL（`row_drain_variant.diff`）

`v2/row_drain.sv` 的唯一改动（仓库文件**未修改**，只存在于临时副本）：

```systemverilog
wire [GROUP_W-1:0] scale_write_address [0:(LANES+7)/8-1];
for (genvar block_idx=0; block_idx<(LANES+7)/8; block_idx=block_idx+1) begin : g_write_addr_block
    for (genvar addr_bit=0; addr_bit<GROUP_W; addr_bit=addr_bit+1) begin : g_write_addr_bit
        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_addr_buffer (
            .I0(cfg_group[addr_bit]), .O(scale_write_address[block_idx][addr_bit])
        );
    end
end
...
                scales[scale_write_address[lane/8]] <= cfg_exp;   // 原为 scales[cfg_group]
```

- `LANES=64`、`GROUP_W=log2(GROUPS)=2` → `8 × 2 = 16` 个 LUT1，与设计意图一致。
- 地址仍是同拍写入（`always @(posedge clk) if (write_lane)` 未动）。
- `exp_q` 旁路比较继续使用原始 `cfg_group`（该行未替换）。
- 实测佐证：`routed_util.rpt` 的 **LUT1 用量 275 → 292（+17）**，多出的 1 个属重新实现噪声。

## 步骤 3：重新布线后的复查（`fanout_after.tsv`）

```
after bit 0: RAM pins=1024 hold failures=0 worst hold=0.065 ns worst setup=0.365 ns
after bit 1: RAM pins=1024 hold failures=0 worst hold=0.108 ns worst setup=0.677 ns
```

| 位 | hold 失败 | 最差 hold | 最差 setup | 单次 LUT1 净贡献（推算） |
| --- | ---: | ---: | ---: | --- |
| 0 | 1,024 → **0** | −0.761 → **+0.065** | 3.730 → 0.365 | ≈ 0.826 ns |
| 1 | 1,024 → **0** | −0.755 → **+0.108** | 3.732 → 0.677 | ≈ 0.863 ns |

setup 侧代价：`3.730 → 0.365`（−3.365）与 `3.732 → 0.677`（−3.055）。**hold 收益（≈0.83）
与 setup 代价（≈3.1–3.4）之比约 1 : 4**，但 setup 并未见底，因为原始裕量本来是缺口的 4.9 倍。
这也是本次实验能成立的根本原因——把「用同一端点的 setup 换 hold」换成「用一条纯走线支路的
富余 setup 换 hold」。

## 全局结果（`route_summary.csv`）

```csv
p,c,k_max,period_ns,dsp48e1_synth,full_nets,route_errors,wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing
8,256,768,5.000,340,107705,0,-0.017,-0.017,1,-0.544,-2325.267,5622,1.732,0
```

## 唯 1 的 setup 违例与本次改动无关

`routed_setup_endpoints.tsv` 只有一行：

```
slack_ns	startpoint	endpoint
-0.017	u_mm_tile_frontend/remaining_q_reg[7]/C	u_mm_tile_frontend/g_w_pipeline.g_weight_group[5].rd_row_q_reg[8]/D
```

```
Path Type:          Setup (Max at Slow Process Corner)
Data Path Delay:    4.652 ns  (logic 0.931 ns 20.0 %，route 3.721 ns 80.0 %)
Logic Levels:       9  (CARRY4=3, LUT6=2, LUT4=2, LUT5=1, LUT2=1)
Clock Path Skew:    -0.027 ns
```

三点判定：

1. **位于 `u_mm_tile_frontend` 的权重读流水**（`remaining_q` → `g_weight_group[5].rd_row_q`），
   与 `g_row_drain` 的地址缓冲**不是同一条路径**，也不是同一个模块。
2. baseline 的 WNS +0.005 出自同一模块的另一条路径（`remaining_q_reg[4]` → IA BRAM
   `ENBWREN`，见 `../soft16_l64_ooc_a4d9244/`）。两者同属「该模块内最紧的 9 级组合逻辑」，
   在重新布局后由 0 个失败变成 1 个 −0.017 → 属**布局噪声**，不是 16 个 LUT1 的直接后果。
3. 该路径延迟 4.652 ns 中 **route 占 3.721 ns（80 %）**，逻辑只有 0.931 ns，与 baseline 那条
   3.593 / 0.811 的形状一致。

⇒ 若后续继续推进，这条路径对应的是布局/拥塞问题，而非逻辑深度问题。

## 剩余 hold 的分组归属（`after_hold_endpoints.tsv`，全量 5,622 条）

| 终点类别 | 本次 | baseline（`../soft16_core_holdfix_4cf082f/`） | Δ | 最差 |
| --- | ---: | ---: | ---: | ---: |
| weight 写流水 | 2,264 | 2,264 | **0** | −0.489（`weight_data[112]` → `data_q_reg[112]/D`） |
| **IA BRAM 目标** | **1,728** | 1,728 | **0** | **−0.544（`act_data[0]` → `u_mm_tile_ram_act/memory_reg_0/DIADI[0]`）** |
| `rst` 等单比特控制 | 734 | 783（750 + 33） | −49 | −0.456（`k_last[0]` → `last_lane_q_reg[0]/D`） |
| scales RAM 数据/使能 | 448 | 448 | 0 | −0.494（`cfg_exp[0]` → `scales_reg…/I`） |
| `exp_q` 寄存器 | 448 | 448 | 0 | −0.415（`cfg_col[4]` → `exp_q_reg[0]/D`） |
| **scales RAM 写地址** | **0** | **2,048** | **−2,048 ✅** | — |
| 合计 | **5,622** | **7,719** | **−2,097** | |

**只有写地址一组被消除，其余各组保持原位**（`rst` 的 −49 属布局噪声）。因此：

- 全局 WHS 已从 `cfg_col` 转移到 **IA BRAM 组的 `act_data[0]`（−0.544）**。
- 下一处必须处理的是 `act_data[0..63]` → `u_mm_tile_ram_act/memory_reg_0/DIADI[*]`，
  1,728 个端点、0 逻辑级、纯走线 0.510 ns，与本次 `cfg_col` 的形状完全同构。
- `exp_q` 组（448）仍是上一轮审计证明「两侧见底」的那批端点（setup 0.709 / hold −0.380），
  但它的 −0.415 已不再是全局最差。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 插入的 LUT1 被综合优化掉 | `routed_util.rpt` LUT1 275 → 292（+17），且改用了 `DONT_TOUCH` |
| 地址延迟改变了写入节拍 | `always @(posedge clk) if (write_lane)` 未改动，仍同拍写入；`exp_q` 旁路仍用原始 `cfg_group` |
| setup 转负是地址缓冲造成的 | 违例在 `u_mm_tile_frontend` 权重流水线，与 `g_row_drain` 无交集；baseline 同一模块亦为 WNS 限值来源 |
| 约束被放宽 | `config.txt` 与 `core_ooc.xdc` 均沿用原始 5 ns / 0.200 / `-min 0` / `-max 1` |
| 布线变差 | 107,705 / 107,705 全通，0 错误 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `fanout_before.tsv` | 步骤 1：两位 × 1,024 个 RAM 端点的 hold / setup |
| `fanout_after.tsv` | 步骤 3：同一端点集在重布线后的 hold / setup |
| `row_drain_variant.diff` | 临时副本相对仓库 RTL 的全部改动（仅此一处） |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `route_stage.txt` / `route_config.txt` / `route_status.rpt` | 最终阶段、参数与源码清单、布线状态 |
| `routed_timing.rpt` | `report_timing_summary` 全文 |
| `routed_setup_endpoints.tsv` | 唯 1 的负 setup 端点 |
| `routed_setup_internal.rpt` | 该违例的完整路径（`-max_paths 20` 中最差） |
| `routed_hold_input.rpt` | 20 条最差 hold 输入路径 |
| `routed_util.rpt` | 重布线后资源 |
| `after_hold_endpoints.tsv` | **全量** 5,622 条 hold 失败端点（slack / startpoint / endpoint） |
| `README.md` | 本文件 |

未包含：基线 DCP（58 MB）、重布线 DCP（约 60 MB）、`vivado.log`（被 `.gitignore` 忽略）。

## 相关目录

- `../soft16_cfg_timing_audit_37b37ed/` — 本实验的前置审计（`cfg_col` 的 +3.730 setup 裕量）
- `../soft16_core_holdfix_4cf082f/` — 失败的 `ExploreWithAggressiveHoldFix` 尝试（对照组）
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 的历史基线（+0.005 / −0.761 / 7,719）
- `../soft16_l64_a4d9244/` — 板级 64 路实现（WNS +0.146，0 失败端点）

## 对下一步的含义

| 观察 | 含义 |
| --- | --- |
| 写地址支路 2,048 → 0，而 setup 仍有 0.365 / 0.677 | 该技巧**有效且可复用**，但不是「一把钥匙开所有锁」：它只对**setup 富余的纯走线支路**成立 |
| 全局 WHS 现由 `act_data[0]` 决定（−0.544，1,728 个） | 下一个候选是同构的 IA BRAM 写数据支路，需先按同样方式审计其 setup 裕量 |
| `exp_q` 组 hold −0.415 / setup 0.709 | 两侧见底，缓冲方案**不适用**；要解决必须改逻辑结构或接口预算 |
| setup 新违例 −0.017 在权重流水线 | 属布局噪声；若要消掉需布局/拥塞手段，与本次改动无关 |

注意：本实验的 RTL 改动**未进入仓库**，重布线网表也未提交。若要转正，需把 `row_drain_variant.diff`
落到 `v2/rtl/v2_row_drain.sv`，并补一次完整功能回归（`v2/sim/soft16/run.py --soft16-plane`），
确认 16 个 LUT1 不影响 64 路排空的写入行为。
