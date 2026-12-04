# IA BRAM 写数据缓冲的定向对照实验（`46ad772`）

EN: Raw Vivado reports for a targeted hold experiment on the IA BRAM write
    data. 256 DONT_TOUCH LUT1s buffer each of the 64 `act_data` bits once per
    four K positions in the scratch RTL copy, then the core is re-placed and
    re-routed on top of the scale-address variant. All 1,024 `act_data` hold
    violations clear (worst -0.544 -> +0.056 ns) and global hold endpoints drop
    5,622 -> 4,596, but the same module's address group (704 endpoints) becomes
    the new limiter at -0.542 ns and two 8-level internal setup paths sit at
    -0.015 ns, so the core is not timing closed. Files are unedited tool output.
CN: IA BRAM 写数据定向 hold 实验的原始报告。在临时 RTL 副本中对 64 位 `act_data`
    每位每四个 K 位置各加一个 `DONT_TOUCH` LUT1（共 256 个），在上一轮 scale 地址变体
    的基础上重新布局布线。1,024 个 `act_data` hold 违例全部清零（最差 −0.544 → +0.056
    ns），全局 hold 失败 5,622 → 4,596，但同一模块的地址组（704 个）成为新限值 −0.542
    ns，另有两条 8 级核内 setup 路径为 −0.015 ns，故全核仍未时序闭合。文件为工具原始输出。

## 结论先行

| 项 | `0553cfa`（上一轮） | 本次实验 | 判定 |
| --- | ---: | ---: | --- |
| **`act_data` hold 失败** | **1,024** | **0** | ✅ **全部清零** |
| `act_data` 最差 hold | −0.544 | **+0.056** | ✅ |
| `act_data` 最差 setup | 3.556 | **0.848** | ✅ 仍为正 |
| `act_addr` hold 失败 | 640 | **640** | ❌ 未处理（本次只改数据） |
| `act_bank` hold 失败 | 64 | **64** | ❌ 未处理 |
| **全局 hold 失败** | 5,622 | **4,596** | ✅ −1,026 |
| THS | −2,325.267 | **−1,768.624** | ✅ +556.6 |
| **全局 WHS** | −0.544 | **−0.542** | ≈ 不动（瓶颈换人） |
| **全局 WNS** | −0.017 | **−0.015** | ≈ 不动 |
| **setup 失败端点** | 1 | **2** | ❌ +1 |
| 布线 | 107,705 / 107,705，0 错误 | 107,947 / 107,947，0 错误 | ✅ 仍全通 |
| 脉宽 | 1.732 / 0 | 1.732 / 0 | 无变化 |
| Slice LUT / **LUT1** | 58,753 / 292 | 59,003 / **548** | LUT1 **+256** ✅ 与设计一致 |

**目标达成，整体未收敛。** `act_data` 的 1,024 个违例 100 % 消除，且只花掉 2.71 ns setup
（3.556 → 0.848）。但全局 WHS 几乎不动，因为**同一模块的地址组立刻顶上来**（−0.542），
两组的缺口本来只差 0.002 ns。按「全核 setup、hold 均满足才算 200 MHz 收敛」的标准，
本版**未通过**。

## 运行条件

| 项 | 值 |
| --- | --- |
| 输入检查点 | `build/scale-addr-im1991iw/route/v2_gemm_core_routed.dcp`（上一轮 `0553cfa` 结果，58 MB） |
| 输入源码 | `build/scale-addr-im1991iw/source/v2`（已含 `u_addr_buffer` 的 16 个 scale 地址 LUT1） |
| 脚本 | `v2/scripts/try_ia_write_hold.py`（`46ad772`） |
| 命令 | `python3 v2/scripts/try_ia_write_hold.py build/scale-addr-im1991iw` |
| 运行目录 | `build/ia-write-nou5s5xw/` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-27 02:36–02:59 |
| 退出码 | 0 |

## 步骤 1：`act_*` 全扇出审计（`ia_before.tsv`）

对 `act_*` 全部端口 `-max_paths 65536 -nworst 1`，只保留终点匹配 `*u_mm_tile_ram_act/*` 的路径：

```
before_ia act_addr pins  896  hold failures  640  worst hold -0.542  worst setup 1.610
before_ia act_bank pins   64  hold failures   64  worst hold -0.542  worst setup 3.322
before_ia act_data pins 1024  hold failures 1024  worst hold -0.544  worst setup 3.556
before_ia act_we   pins   64  hold failures    0  worst hold  0.061  worst setup 1.610
```

合计 **1,728 个 IA BRAM 违例 = 1,024（`act_data`）+ 640（`act_addr`）+ 64（`act_bank`）**，
与上一轮 `../soft16_scale_addr_hold_6ab991b/` 的归类完全一致。

`act_addr` 的 896 个端点里只有 640 个失败（`act_addr[4..13]`，10 位 × 64 位），`act_addr[0..3]`
未违例 → 与 `fanout` 中 `pins 896 = 14 位 × 64` 吻合。

脚本的逐位初筛要求 `min_setup > max(0, −worst_hold)`，64 位全通过（最低 setup 3.556 ≫ 0.544），
因此进入步骤 2。

## 步骤 2：变体 RTL（`mm_tile_frontend_variant.diff`）

相对上一轮变体源码的唯一改动（仓库文件**未修改**，只存在于临时副本）：

```systemverilog
wire [8*P-1:0] ia_write_data [0:(WINDOW_SIZE+3)/4-1];
for (genvar block_id=0; block_id<(WINDOW_SIZE+3)/4; block_id=block_id+1) begin : g_ia_data_block
    for (genvar b=0; b<8*P; b=b+1) begin : g_bit
        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_data_buffer (
            .I0(act_data[b]), .O(ia_write_data[block_id][b])
        );
    end
end
...
        .wr_data(ia_write_data[lane/4]),     // 原为 .wr_data(act_data)
```

- `WINDOW_SIZE=16`、`8*P=64` → `(16+3)/4 = 4` 组 × 64 位 = **256 个 LUT1**。
- 索引 `lane/4`（`lane = 0..15`）→ 组 `0..3`，每组驱动 4 个 K 位置。
- 写入使能、bank、地址均未改动。
- 实测佐证：`routed_util.rpt` 的 **LUT1 用量 275（原始）+ 17（scale）+ 256（IA 数据）= 548**，
  与设计意图精确闭合。

## 步骤 3：重布线后的复查（`ia_after.tsv`）

| 组 | 端点 | after hold 失败 | after 最差 hold | after 最差 setup | setup Δ |
| --- | ---: | ---: | ---: | ---: | ---: |
| **`act_data`** | 1,024 | **0** | **+0.056** | **0.848** | 3.556 → 0.848（**−2.708**） |
| `act_addr` | 896 | 640 | −0.542 | **1.176** | 1.610 → 1.176（−0.434） |
| `act_bank` | 64 | 64 | −0.542 | 3.322 | 不变 |
| `act_we` | 64 | 0 | +0.063 | 1.176 | 1.610 → 1.176 |

`act_data` 的 hold 收益 **0.600 ns**（−0.544 → +0.056），setup 代价 **2.708 ns**，
比约 1 : 4.5——与上一轮 scale 地址那次（0.826 收益 / 3.365 代价）形状相同，仍属「用富余 setup
换 hold」，因为原始裕量是缺口的 6.5 倍。

`act_addr` 的 setup 被连带压低 0.434 ns（1.610 → 1.176），是布局变化所致，但**仍大于自身缺口
0.542**，所以下一轮可直接对其套用同一技巧。

## 步骤 4：上一轮 scale 地址修复在重新布线后仍成立（`scale_fanout_after.tsv`）

```
after_scale bit 0: RAM pins=1024 hold failures=0 worst hold=0.065 ns worst setup=0.655 ns
after_scale bit 1: RAM pins=1024 hold failures=0 worst hold=0.081 ns worst setup=0.756 ns
```

与上一轮（`+0.065 / +0.108`，setup `0.365 / 0.677`）相比，hold **仍为 0 失败**，说明 16 个
scale 地址 LUT1 的修复**经受住了第二次独立重布线**，不是一次性布局侥幸。setup 侧小幅上浮
（bit 0 的 0.365 → 0.655、bit 1 的 0.677 → 0.756）来自最差端点的位置变化，属布局噪声，
仍保持为正。

## 全局结果（`route_summary.csv`）

```csv
p,c,k_max,period_ns,dsp48e1_synth,full_nets,route_errors,wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing
8,256,768,5.000,340,107947,0,-0.015,-0.027,2,-0.542,-1768.624,4596,1.732,0
```

## 剩余 hold 的分组归属（`after_hold_endpoints.tsv`，全量 4,596 条）

| 终点类别 | 本次 | 上一轮 `0553cfa` | Δ | 最差（本次） |
| --- | ---: | ---: | ---: | ---: |
| weight 写流水 | 2,264 | 2,264 | 0 | −0.489（`weight_data[56]` → `data_q_reg[56]/D`） |
| `rst` 等单比特控制 | 732 | 734 | −2 | −0.456（`k_last[1]` → `last_lane_q_reg[1]/D`） |
| **IA BRAM** | **704** | 1,728 | **−1,024 ✅** | **−0.542（`act_addr[10]` → `ADDRARDADDR[10]`）** |
| scales RAM 数据/使能 | 448 | 448 | 0 | −0.494（`cfg_exp[0]` → `scales_reg…/I`） |
| `exp_q` 寄存器 | 448 | 448 | 0 | −0.415（`cfg_exp[2]` → `exp_q_reg[2]/D`） |
| scales RAM 写地址 | 0 | 0 | 0 | — |
| **合计** | **4,596** | **5,622** | **−1,026** | |

IA BRAM 细分：**`act_addr` 640 + `act_bank` 64 = 704**，`act_data` 已归零。

⇒ 全局 WHS 的限值已从 `act_data` 转移到 **`act_addr`**（−0.542，0 逻辑级，纯走线 0.510 ns），
与刚修好的支路**结构完全同构**。`act_bank` 与本组的 −0.542 相同（同一批 net 的最差形状）。

## setup 未收敛：两条 8 级核内路径

`routed_setup_endpoints.tsv`：

```
slack_ns	startpoint	endpoint
-0.015	u_mm_tile_frontend/remaining_q_reg[2]/C	u_mm_tile_frontend/g_lane[15].g_present.u_mm_tile_ram_act/memory_reg_3/ENBWREN
-0.012	u_mm_tile_frontend/remaining_q_reg[2]/C	u_mm_tile_frontend/g_lane[12].g_present.u_mm_tile_ram_act/memory_reg_3/ENBWREN
```

```
Data Path Delay:  4.424 ns  (logic 0.986 ns 22.3 %，route 3.438 ns 77.7 %)
Logic Levels:     8  (CARRY4=3, LUT6=1, LUT5=1, LUT4=1, LUT3=1, LUT1=1)
Clock Path Skew:  -0.027 ns
```

这是 baseline 那条 WNS 限值路径（`remaining_q → IA BRAM ENBWREN`）的同一形状：

| 轮次 | setup 限值路径 | WNS |
| --- | --- | ---: |
| `aa195d0`（原始） | `remaining_q_reg[4]` → `g_lane[3].../memory_reg_0/ENBWREN` | +0.005 |
| `0553cfa`（scale） | `remaining_q_reg[7]` → `g_weight_group[5].rd_row_q_reg[8]` | −0.017 |
| **本次** | `remaining_q_reg[2]` → `g_lane[15]/[12].../memory_reg_3/ENBWREN` | **−0.015** |

三轮的起终点都在 `u_mm_tile_frontend`、都是 8–9 级组合逻辑、route 占 77–80 %，**在 0 附近
来回抖动 ±0.02 ns**。属重新实现的布局噪声，与 256 个 LUT1 无因果（本次违例端点是 IA BRAM
`ENBWREN`，LUT1 缓冲的是 `wr_data`）。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 256 个 LUT1 被优化掉 | `routed_util.rpt` LUT1 = 548 = 275 + 17 + 256，精确闭合；源码用 `DONT_TOUCH` |
| 写数据被缓冲后时序语义改变 | `wr_en` / `wr_bank` / `wr_addr` 全部未改动，只换 `wr_data` 的来源网 |
| `act_addr` 变差是本次改动造成 | `act_addr` 的 hold 数与最差值（640 / −0.542）与 `ia_before.tsv` **完全相同** |
| setup 转负是 IA 数据缓冲造成的 | 违例端点在 IA BRAM `ENBWREN`（读使能通路），与被缓冲的 `wr_data` 不同网；且三轮均在 0 附近抖动 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |
| 上一轮 scale 修复失效 | `after_scale` 两位仍 **0 失败**（+0.065 / +0.081） |
| 布线变差 | 107,947 / 107,947 全通，0 错误 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `ia_before.tsv` | 步骤 1：`act_*` × IA BRAM 端点的 hold / setup（审计前） |
| `ia_after.tsv` | 步骤 3：同一端点集在重布线后 |
| `scale_fanout_after.tsv` | 步骤 4：上一轮 scale 地址端点在新网表中仍全通过 |
| `mm_tile_frontend_variant.diff` | 相对上一轮变体的全部改动（仅此一处） |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `route_stage.txt` / `route_config.txt` / `route_status.rpt` | 最终阶段、参数与源码清单、布线状态 |
| `routed_timing.rpt` | `report_timing_summary` 全文 |
| `routed_setup_endpoints.tsv` | 2 个负 setup 端点 |
| `routed_setup_internal.rpt` | 最差核内 setup 路径（`-max_paths 20`） |
| `routed_hold_input.rpt` | 20 条最差 hold 输入路径 |
| `routed_util.rpt` | 重布线后资源（LUT1 = 548） |
| `after_hold_endpoints.tsv` | **全量** 4,596 条 hold 失败端点（slack / startpoint / endpoint） |
| `README.md` | 本文件 |

未包含：两轮 DCP（各约 58 MB）、`vivado.log`（被 `.gitignore` 忽略）。

## 相关目录

- `../soft16_scale_addr_hold_6ab991b/` — 上一轮 scale 地址修复（本轮的基线，1,728 → 704）
- `../soft16_cfg_timing_audit_37b37ed/` — `cfg_col` 的 setup/hold 配对审计
- `../soft16_core_holdfix_4cf082f/` — 失败的 `ExploreWithAggressiveHoldFix` 尝试（对照组）
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 含义 |
| --- | --- |
| `act_data` 1,024 → 0，setup 3.556 → 0.848 | LUT1 缓冲技巧**在数据组同样有效**，收益/代价比（1 : 4.5）与 scale 地址那次一致 |
| WHS −0.544 → −0.542 | 瓶颈是**同模块的 `act_addr`（640）**，其 setup 仍有 1.176 ns > 缺口 0.542 → **可直接套用同一技巧** |
| `act_addr` setup 被压低 0.434 | 重新布局的连带代价；若再叠加缓冲需重新审计其 setup 裕量 |
| `act_bank`（64）与 `act_addr` 同为 −0.542 | 同一批 net 的最差形状，修地址组时应一并验证 |
| setup 2 个失败在 `remaining_q → IA BRAM ENBWREN` | 三轮在 0 附近抖动 ±0.02，属布局噪声；需布局/拥塞手段，加缓冲无效 |
| `after_scale` 二次重布线仍 0 失败 | 已验证的修复可放心转正 |

注意：本实验的 RTL 改动**未进入仓库**，重布线网表也未提交。若要转正，需把两轮的
`row_drain_variant.diff` 与 `mm_tile_frontend_variant.diff` 落到 `v2/rtl/`，并补完整功能回归
（`v2/sim/soft16/run.py --soft16-plane`），确认 272 个 LUT1 不影响 64 路排空与 IA 写入行为。
