# 正式 RTL 的 IA 写数据 / 行地址 / bank 与 scale 地址缓冲（`152a38c`）

EN: Raw Vivado reports for the formal RTL buffering commit, routed through the
    normal `--soft16-core` entry. The three previously verified buffer groups
    (scale write address, IA write data) move from scratch copies into
    `v2/rtl`, and 44 new identity LUT1s buffer `act_addr[13:4]` plus `act_bank`
    for four K-stripe groups. All 704 remaining IA BRAM hold violators clear
    (1,728 -> 0 across the three IA groups), global hold endpoints drop
    4596 -> 3895 and WHS improves -0.542 -> -0.494, but one internal setup path
    degrades from -0.015 to -0.133 ns, so the core is not timing closed.
    Files are unedited tool output.
CN: 正式 RTL 缓冲提交的原始报告，走正常的 `--soft16-core` 入口布线。此前已验证的两组
    缓冲（scale 写地址、IA 写数据）从临时副本移入 `v2/rtl`，并新增 44 个恒等 LUT1 对
    四个 K 条带组缓冲 `act_addr[13:4]` 与 `act_bank`。上一轮剩余 704 个 IA BRAM hold
    违例全部清零（IA 三组合计 1,728 → 0），全局 hold 失败 4,596 → 3,895、WHS
    −0.542 → −0.494，但一条核内 setup 路径从 −0.015 退化到 −0.133 ns，故全核仍未时序
    闭合。文件为工具原始输出。

## 结论先行

| 项 | `aa22f80`（上一轮） | **`152a38c`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **`act_addr[13:4]` + `act_bank` hold 失败** | **704** | **0** | ✅ **全部清零（验收目标）** |
| `act_data` hold 失败 | 0 | **0** | ✅ 保持 |
| scale RAM 写地址 hold 失败 | 0 | **0** | ✅ 保持 |
| **IA BRAM 三组合计** | **1,728** | **0** | ✅ **−1,728** |
| 全局 hold 失败 | 4,596 | **3,895** | ✅ −701 |
| THS | −1,768.624 | **−1,385.113** | ✅ +383.5 |
| **全局 WHS** | −0.542 | **−0.494** | ✅ +0.048 |
| 全局 WNS | −0.015 | **−0.133** | ❌ **−0.118 退化** |
| TNS | −0.027 | −0.145 | ❌ |
| setup 失败端点 | 2 | 2 | 持平（但深度变差） |
| 布线 | 107,947 / 107,947，0 错误 | 107,992 / 107,992，0 错误 | ✅ 仍全通 |
| 脉宽 | 1.732 / 0 | 1.732 / 0 | 无变化 |
| Slice LUT | 59,003 | 59,053 | +50 |
| **LUT1** | 548 | **592** | +44（预期 591，差 1 属综合噪声） |

**验收目标达成，全核仍未收敛。** 704 个 IA hold 端点全部清零，`act_data` 与 scale 写地址
保持零违例，缓冲确实全部进了网表（LUT1 = 275 + 16 + 256 + 44 = 591，实测 592）。但
**setup 从 −0.015 退化到 −0.133 ns**，是此前四轮抖动幅度（+0.005 ~ −0.017）的约 7 倍，
按「全核 setup、hold 均满足才算 200 MHz 收敛」的标准，本版**未通过**。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@152a38c` |
| 改动文件 | `v2/impl/route.tcl`、`v2/rtl/mm_tile_frontend.sv`、`v2/rtl/v2_row_drain.sv`（+50 / −3） |
| 命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-152a38c 8 256 768 5.000` |
| 运行目录 | `build/soft16-core-152a38c/` |
| 检查点 SHA256 | `1fce99c5663641bad496eec93857403a5945906cff3645f04d65911de1d521eb` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-27 11:13–11:26 |
| 退出码 | 0（`stage.txt` = `routed_timing_failed`） |

## 正式 RTL 改动（3 处）

### ① `v2/impl/route.tcl` 第 106–112 行：启用条件

```tcl
if {$soft16} {
    set defines {V2_SOFT16_PLANE}
    if {!$registered && $row_drain_lanes == 64} {
        lappend defines V2_BARE_L64_WRITE_BUFFERS
    }
    set_property verilog_define $defines [current_fileset]
}
```

只有「`--soft16` + 非寄存顶层 + 64 路」同时满足才定义宏。因此板级 `--soft16-plane`
（`v2_resident_registered`，WNS +0.146 / 0 失败）**不受影响**。

### ② `v2/rtl/mm_tile_frontend.sv` 第 118–141、156–160 行：IA 写数据 + 行地址/bank

```systemverilog
localparam integer WRITE_BLOCKS = (WINDOW_SIZE+3)/4;              // = 4
wire [8*P-1:0] ia_write_data [0:WRITE_BLOCKS-1];                  // 64 位 × 4 组
wire [A_RAM_AW+A_BANK_W-1:0] ia_write_row [0:WRITE_BLOCKS-1];     // 11 位 × 4 组
wire [A_RAM_AW+A_BANK_W-1:0] write_row = {act_bank, write_a_window};
for (genvar block_id=0; block_id<WRITE_BLOCKS; block_id=block_id+1) begin : g_ia_data_block
`ifdef V2_BARE_L64_WRITE_BUFFERS
    for (genvar b=0; b<8*P; b=b+1) begin : g_bit
        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_data_buffer (
            .I0(act_data[b]), .O(ia_write_data[block_id][b]));      // 4 × 64 = 256
    end
    for (genvar b=0; b<A_RAM_AW+A_BANK_W; b=b+1) begin : g_row_bit
        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_row_buffer (
            .I0(write_row[b]), .O(ia_write_row[block_id][b]));      // 4 × 11 = 44
    end
`else
    assign ia_write_data[block_id] = act_data;                      // 未启用时为纯别名
    assign ia_write_row[block_id]  = write_row;
`endif
end
...
    .wr_en(act_we && (4'(act_addr) == 4'(lane))),      // 未改，低 4 位仍走原始路径
    .wr_bank(ia_write_row[lane/4][A_RAM_AW +: A_BANK_W]),
    .wr_addr(ia_write_row[lane/4][A_RAM_AW-1:0]),
    .wr_data(ia_write_data[lane/4]),
```

`RESIDENT_TILES=2` → `HALF_BUFFERS=1` → `A_RAM_AW=10`、`A_BANK_W=1`，故 `write_row` 为 11 位；
4 组 × 11 = **44 个** LUT1，与提交说明一致。`act_addr[3:0]` 仍直接参与 `wr_en` 选条带，
未经缓冲。

### ③ `v2/rtl/v2_row_drain.sv` 第 130–145、168 行：scale 写地址

```systemverilog
wire [GROUP_W-1:0] scale_write_address [0:(LANES+7)/8-1];
for (genvar block_idx=0; block_idx<(LANES+7)/8; block_idx=block_idx+1) begin : g_write_addr_block
`ifdef V2_BARE_L64_WRITE_BUFFERS
    for (genvar addr_bit=0; addr_bit<GROUP_W; addr_bit=addr_bit+1) begin : g_write_addr_bit
        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_addr_buffer (
            .I0(cfg_group[addr_bit]), .O(scale_write_address[block_idx][addr_bit]));
    end
`else
    assign scale_write_address[block_idx] = cfg_group;
`endif
end
...
        if (write_lane)
            scales[scale_write_address[lane/8]] <= cfg_exp;
```

`LANES=64`、`GROUP_W=2` → 8 组 × 2 = **16 个** LUT1。`exp_q` 旁路比较仍读原始 `cfg_group`。

### LUT1 预算核对

| 来源 | 数量 |
| --- | ---: |
| 原始设计 | 275 |
| scale 写地址（③`v2_row_drain.sv`） | 16 |
| IA 写数据（②`mm_tile_frontend.sv`） | 256 |
| IA 行地址 + bank（②`mm_tile_frontend.sv`，本次新增） | 44 |
| **预期合计** | **591** |
| **实测**（`routed_util.rpt`） | **592** |

差 1 属综合/重新实现噪声，可判定 44 个新增缓冲**全部生效**。

## 全量 hold 归类（`after_hold_endpoints.tsv`，3,895 条）

`get_timing_paths -slack_lesser_than 0 -max_paths 65536 -nworst 1` 导出，与
`summary.csv` 的 `hold_failing = 3895` 精确一致。

| 终点类别 | `aa22f80` | **`152a38c`** | Δ | 最差（本次） |
| --- | ---: | ---: | ---: | ---: |
| weight 写流水 | 2,264 | **2,264** | 0 | −0.489（`weight_we` → `data_q_reg` / `wr_en_q_reg`） |
| `rst` 等控制 | 732 | **735** | +3 | −0.415（`compute_bank[12]` → `bank_q_reg[12]/D`） |
| **IA BRAM** | **704** | **0** | **−704 ✅** | — |
| scales RAM 数据/使能 | 448 | **448** | 0 | **−0.494（`cfg_exp[0]` → `scales_reg…/RAMA/I`）** |
| `exp_q` 寄存器 | 448 | **448** | 0 | −0.415（`cfg_col[4]` → `exp_q_reg[0]/D`） |
| scales RAM 写地址 | 0 | **0** | ✅ 保持 | — |
| **合计** | **4,596** | **3,895** | **−701** | |

- IA 三组全部归零：`act_data`（1,024）、`act_addr[13:4]`（640）、`act_bank`（64）。
- 唯一剩下的 `scales RAM` 448 条**全部是 `cfg_exp` 驱动的数据/使能端口**（`RAMA/I`），
  不是写地址，故「scale 写地址保持零违例」成立。
- 全局 WHS **−0.494 已转移到 `cfg_exp[0]`**（448 个）。这批端点正是
  `../soft16_cfg_timing_audit_37b37ed/` 证明「两侧见底」的那组（hold −0.415 / setup 0.709）
  的邻居；缓冲方案对它不适用。
- weight 流水 2,264（−0.489）紧随其后，是下一个数量最大的未处理组。

## setup 退化：−0.015 → −0.133

`routed_setup_endpoints.tsv` 两条：

```
slack_ns	startpoint	endpoint
-0.133	u_mm_tile_frontend/remaining_q_reg[5]/C	u_mm_tile_frontend/g_lane[14].g_present.u_mm_tile_ram_act/memory_reg_1/ENBWREN
-0.012	u_mm_tile_frontend/g_lane[4].g_present.u_mm_tile_ram_act/memory_reg_2/CLKBWRCLK	u_mm_tile_frontend/remaining_q_reg[4]/D
```

最差一条的细节：

```
Path Type:        Setup (Max at Slow Process Corner)
Data Path Delay:  4.542 ns  (logic 0.925 ns 20.4 %，route 3.617 ns 79.6 %)
Logic Levels:     6  (CARRY4=2, LUT5=2, LUT4=1, LUT3=1)
Clock Path Skew:  -0.027 ns
其中单条 net: g_lane[14].../u_mm_tile_ram_act/read_a   FO=16  1.719 ns
路径中可见 phys_opt 痕迹: p_302_in_repN_alias, digit_q[23]_i_1_replica
```

历史对比（同一 `remaining_q → IA BRAM ENBWREN` 形状）：

| 轮次 | 限值路径终点 | WNS |
| --- | --- | ---: |
| `aa195d0`（原始） | `g_lane[3].../memory_reg_0/ENBWREN` | +0.005 |
| `0553cfa`（scale 地址缓冲） | `g_weight_group[5].rd_row_q_reg[8]` | −0.017 |
| `aa22f80`（IA 数据缓冲） | `g_lane[15]/[12].../memory_reg_3/ENBWREN` | −0.015 |
| **`152a38c`（本次）** | `g_lane[14].../memory_reg_1/ENBWREN` | **−0.133** |

前 3 轮抖动范围 +0.005 ~ −0.017（跨度 0.022），本次 **−0.133**，是跨度的约 6 倍，
**不能归为布局噪声**。方向上也自洽：本次在同一模块 `mm_tile_frontend` 内新增 300 个
LUT1（256 数据 + 44 行/bank），局部拥塞上升 → phys_opt 做更多 net 复制
（路径中的 `_repN_alias` / `_replica`）→ 读通路 `read_a` 被拉长到 1.719 ns。

第二条 −0.012 ns 是**反向路径**：起点是 BRAM 时钟脚 `memory_reg_2/CLKBWRCLK`、终点是
`remaining_q_reg[4]/D`，与此前几轮那条 `remaining_q → ENBWREN` 不是同一条。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 缓冲没进网表 | LUT1 = 592 ≈ 591 预算；源码用 `DONT_TOUCH` |
| 宏污染了板级配置 | `route.tcl` 的启用条件要求 `!$registered && $row_drain_lanes == 64`；板级 `--soft16-plane` 不满足 |
| 未启用时功能/资源变化 | `else` 分支是 `assign` 纯别名，功能等价 |
| `act_addr[3:0]` 被缓冲破坏条带选择 | `.wr_en(act_we && (4'(act_addr) == 4'(lane)))` 未改动，仍用原始 `act_addr` |
| scale 写地址退化 | `scales RAM` 剩余 448 条全为 `cfg_exp` 驱动的 `RAMA/I`（数据/使能），写地址为 0 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |
| 布线变差 | 107,992 / 107,992 全通，0 错误 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `route_summary.csv` | 全局一行结果（本次核心证据） |
| `after_hold_endpoints.tsv` | **全量** 3,895 条 hold 失败端点（slack / startpoint / endpoint） |
| `routed_setup_endpoints.tsv` | 2 个负 setup 端点（−0.133 / −0.012） |
| `routed_setup_internal.rpt` | 最差核内 setup 路径（`-max_paths 20`） |
| `routed_hold_input.rpt` | 20 条最差 hold 输入路径（最差为 `cfg_exp[0]`） |
| `routed_timing.rpt` | `report_timing_summary` 全文 |
| `route_stage.txt` / `route_config.txt` / `route_status.rpt` | 最终阶段、参数与源码清单、布线状态 |
| `routed_util.rpt` | 布线后资源（LUT1 = 592） |
| `opt_util.rpt` | 综合后资源，用于对照 LUT1 增量 |
| `synth_hierarchy.rpt` | 综合层级，含 `g_ia_data_block` / `g_write_addr_block` 生成块 |
| `README.md` | 本文件 |

未包含：检查点（约 58 MB）、`vivado.log`（被 `.gitignore` 忽略）。

## 相关目录

- `../soft16_ia_data_hold_46ad772/` — IA 写数据的临时副本实验（本次转正的前置验证）
- `../soft16_scale_addr_hold_6ab991b/` — scale 写地址的临时副本实验（本次转正的前置验证）
- `../soft16_cfg_timing_audit_37b37ed/` — `cfg_col` 的 setup/hold 配对审计
- `../soft16_core_holdfix_4cf082f/` — 失败的 `ExploreWithAggressiveHoldFix` 尝试（对照组）
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 含义 |
| --- | --- |
| IA 三组 1,728 → 0，LUT1 = 592 | 四组缓冲（scale 地址 16 + IA 数据 256 + IA 行/bank 44）全部在正式 RTL 中生效 |
| WHS −0.542 → −0.494，限值换成 `cfg_exp[0]`（448） | 该组两侧见底（hold −0.415 / setup 0.709），**缓冲方案不适用** |
| weight 流水 2,264（−0.489） | 数量最大且未处理的组，下一个主要目标 |
| **setup −0.015 → −0.133** | **本轮主要欠账**。在同模块再加缓冲会继续挤压 `read_a` 与 `ENBWREN` 通路，需拥塞/布局手段而非再加逻辑 |
| 反向路径 `CLKBWRCLK → remaining_q`（−0.012） | 新出现的形态，值得单独跟踪 |

注意：本版 RTL 改动**已提交到仓库**，但尚未做功能回归。转正到可交付状态前需补
`v2/sim/soft16/run.py --soft16-plane`，确认 316 个 LUT1 不影响 64 路排空与 IA 写入行为。
