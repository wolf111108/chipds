# 权重组写入口总线缓冲（`504ddc7`）

EN: Raw Vivado reports for per-group weight write-input buffering in the bare
    L64 core. Eight groups each instantiate 142 identity LUT1s (1,136 total) on
    {weight_we, weight_bank, weight_addr, 128-bit data} ahead of the existing
    write registers. Setup stays closed and WNS improves +0.041 -> +0.064. Hold
    endpoints drop 3419 -> 2281, but the split is lopsided: weight_we goes
    1136 -> 1 while weight_data (1024), weight_addr (96) and weight_bank (8)
    remain entirely failing at -0.415. The global worst hold has moved off the
    weight group to k_last[3] at -0.489. Files are unedited tool output.
CN: 裸核 L64 中按组缓冲权重写入口的原始报告。8 个权重组各实例化 142 个恒等 LUT1
    （共 1,136 个），作用于 `{weight_we, weight_bank, weight_addr, 128 位数据}` 并置于
    原写寄存器之前。setup 保持收敛，WNS +0.041 → +0.064。hold 失败 3,419 → 2,281，
    但分布极不均衡：`weight_we` 1,136 → 1，而 `weight_data`（1,024）、`weight_addr`（96）、
    `weight_bank`（8）**全部仍然失败**，最差 −0.415。全局最差 hold 已离开权重组，变为
    `k_last[3]` 的 −0.489。文件为工具原始输出。

## 结论先行

| 项 | `b33f3bb`（上一轮） | **`504ddc7`（本次）** | 判定 |
| --- | ---: | ---: | --- |
| **WNS** | +0.041 | **+0.064** | ✅ 仍为正且改善 |
| setup 失败 / TNS | 0 / 0.000 | **0 / 0.000** | ✅ 保持收敛 |
| **hold 失败** | 3,419 | **2,281** | ✅ −1,138 |
| THS | −1,166.270 | **−838.925** | ✅ +327.3 |
| 全局 WHS | −0.489 | **−0.489** | 持平（限值换人） |
| **LUT1** | 646 | **1,782** | +1,136（预算 1,783） |
| Slice LUT | 58,808（13.58 %） | **59,959（13.84 %）** | +1,151 |
| 布线 / 脉宽 | 107,987 全通 / 0 | 108,014 全通 / 0 | ✅ |

**验收两项的结论不同**：`summary.csv` 的 WNS 确实保住为正（+0.064，还改善 0.023）；
但 `audit/input_fanout.tsv` 中四类 `weight_*` 输入**只有 `weight_we` 被清掉**
（1,136 → 1），占绝大多数的 `weight_data` 1,024 个端点**一个都没清**。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@504ddc7` |
| 改动文件 | `v2/rtl/mm_tile_frontend.sv`（+21 / −4，单文件） |
| 命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-504ddc7 8 256 768 5.000` |
| 诊断命令 | `vivado -mode batch -source v2/impl/audit_bare_inputs.tcl -tclargs build/soft16-core-504ddc7/v2_gemm_core_routed.dcp build/soft16-core-504ddc7/audit` |
| 运行目录 | `build/soft16-core-504ddc7/`，诊断产物在 `audit/` |
| 检查点 SHA256 | `ae20a0aaf8b53897f1d19becf61c4d76f65e29a672a5cd848c992716712cec50` |
| 顶层 / 参数 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 器件 | `xc7vx690tffg1761-2` |
| 约束 | **未改动**：`core_clk` 5.000 ns、`set_clock_uncertainty 0.200`、输入 `-max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-27 12:47–12:58（布线）、13:03–13:07（审计与端点导出） |
| 退出码 | 0（`stage.txt` = `routed_timing_failed`，由 hold 造成） |

## 改动内容（`v2/rtl/mm_tile_frontend.sv`）

在 `g_w_pipeline` 的每个权重组内，于**原写寄存器之前**插入 142 个恒等 LUT1：

```systemverilog
localparam integer WRITE_BITS = 1 + W_BANK_W + W_ADDR_W + WIDTH;   // 1+1+12+128 = 142
wire [WRITE_BITS-1:0] write_inputs =
    {weight_we, weight_bank, weight_addr, weight_data[128*g +: WIDTH]};
wire [WRITE_BITS-1:0] write_local;
`ifdef V2_BARE_L64_WRITE_BUFFERS
    for (genvar b=0; b<WRITE_BITS; b=b+1) begin : g_write_bit
        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_write_buffer (
            .I0(write_inputs[b]), .O(write_local[b]));
    end
`else
    assign write_local = write_inputs;
`endif
wire write_enable = write_local[WRITE_BITS-1];
always @(posedge clk) begin
    wr_en_q <= write_enable;
    rd_en_q <= schedule;
    if (write_enable) begin
        wr_row_q <= write_local[WIDTH +: W_BANK_W+W_ADDR_W];
        data_q   <= write_local[WIDTH-1:0];
    end
    ...
```

位宽核对（`RESIDENT_TILES=2` → `W_BANK_W=1`、`W_ADDR_W=12`、`WIDTH=4*COLS=128`）：

| 检查项 | 结论 |
| --- | --- |
| `write_local[141]` | = `weight_we` |
| `write_local[128 +: 13]` | = `{weight_bank, weight_addr}` |
| `write_local[127:0]` | = `weight_data[128g +: 128]` |
| 尾组切片 | `128*7 +: 128` = bits 1023..896，正好用完 1024 位 |
| 实例总数 | 8 × 142 = **1,136** |
| 实测 LUT1 | 646 → **1,782**（+1,136）✅ 全部进网表 |
| 写入时钟沿 | `always @(posedge clk)` 未动 |

## 验收 ①：四类 `weight_*` 的剩余负 hold（`input_fanout.tsv`，3,160 行）

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| **`weight_we`** | 1,136 | **1** | −0.414 | +0.639 |
| **`weight_data`** | 1,024 | **1,024** | **−0.415** | +3.728 |
| **`weight_addr`** | 96 | **96** | **−0.415** | +3.728 |
| **`weight_bank`** | 8 | **8** | **−0.415** | +3.729 |
| `cfg_exp`（对照，本轮未动） | 896 | 448 | −0.415 | +1.122 |

- `weight_we`：1,136 → **1**（唯一残留在 `g_weight_group[2].wr_en_q_reg/D`，−0.414）
- `weight_data` / `weight_addr` / `weight_bank`：数量**完全没减**，只有最差值从 −0.489
  改善到 −0.415（**+0.074**）

## 验收 ②：全局 WNS

`summary.csv`：WNS **+0.064 ns**、TNS 0.000、setup 失败 **0**。
`routed_setup_endpoints.tsv` **只有表头**。三组分类报告：

| 组 | 最差 |
| --- | ---: |
| `routed_setup_internal` | **+0.064** |
| `routed_setup_input` | +0.393 |
| `routed_setup_output` | +0.329 |

即新增 1,136 个 LUT1 **没有吃掉**上一版的 +0.041，反而改善 0.023。

## 为什么 `weight_data` 没清：一级缓冲量级不够

对 `weight_data[101]` 的 hold 路径实测（`get_timing_paths`）：

```
slack = -0.415 ns
LOGIC_LEVELS = 1        ← 路径上只有 1 级 LUT，即本次插入的缓冲自身
DATAPATH_DELAY = 0.546 ns
```

结合 `cfg_exp` 同构路径报告的固定开销分解（`routed_hold_input.rpt`）：

```
fixed = DCD 0.537 + uncertainty 0.235 + FDRE Hold_d 0.189 = 0.961 ns
arrival = 0.546 ns  (net 0.510 + logic 0.036)
slack   = -0.415 ns
```

单个 LUT1 在重组上只贡献 **0.074 ns**（−0.489 → −0.415。逻辑延迟 0.036 + 走线改善）。
要闭合 0.415 ns 需要 **0.415 ÷ 0.074 ≈ 5.6 级**串联 LUT1，即 1,128 根 × 5–6 ≈
**5,600 个额外 LUT1**。

**尚未确定的部分**：`weight_we`（1,136 → 1）与 `weight_data`（1,024 → 1,024）同属
`write_local` 的位、都只有 1 级逻辑，却得到完全不同的结果。已确认的事实是：`weight_we`
**唯一残留的失败端点是 D 端**（`g_weight_group[2].wr_en_q_reg/D`，−0.414），其余 1,135 个
通过的都是 `data_q` / `wr_row_q` 的 **CE 端**；而 `weight_data` 的 1,024 个端点**全部是 D 端**
（`data_q_reg[*]/D`），`weight_addr` / `weight_bank` 同样落在 `wr_row_q_reg[*]/D`，`cfg_exp`
落在 `exp_q_reg[*]/D`。即**实测规律是「D 端全部失败、CE 端基本通过」**。至于 D 端与 CE 端
的差异来自保持时间要求还是走线长度，本轮探针未量化，**留作待查，不在此处下结论**。

## 全量 hold 归类（`after_hold_endpoints.tsv`，2,281 条）

`get_timing_paths -slack_lesser_than 0 -max_paths 65536 -nworst 1` 导出，与
`summary.csv` 的 `hold_failing = 2281` 精确一致。

| 终点类别 | `b33f3bb` | **`504ddc7`** | Δ | 最差（本次） |
| --- | ---: | ---: | ---: | ---: |
| **weight 写流水** | 2,265 | **1,130** | **−1,135** | −0.415（`weight_data[101]` → `data_q_reg[101]/D`） |
| `rst` 等控制 | 670 | **667** | −3 | −0.415（`rst` → `out_row_reg[1]/D`） |
| `exp_q` 寄存器 | 448 | **448** | **0** ✅ 对照保持 | −0.415（`cfg_exp[5]` → `exp_q_reg[5]/D`） |
| `bank_q` / `k_last` / `plane_q` | 36 | **36** | 0 | **−0.489（`k_last[3]` → `last_lane_q_reg[3]/D`）← 全局最差** |
| **合计** | **3,419** | **2,281** | **−1,138** | |

求和校验：1,130 + 667 + 448 + 36 = **2,281**。

按源端口：

| 源 | 数量 | 状态 |
| --- | ---: | --- |
| `weight_data` | **1,024** | ❌ 未清 |
| `rst` | 667 | 未处理 |
| `cfg_exp` | 448 | 对照（`exp_q` 转发，未动） |
| `weight_addr` | **96** | ❌ 未清 |
| `compute_bank` / `k_last` / `digit_plane` / `skip_enable` | 36 | 未处理 |
| `weight_bank` | **8** | ❌ 未清 |
| **`weight_we`** | **1** | ✅ **1,136 → 1** |

## 全局 WHS −0.489 已离开权重组

`routed_hold_input.rpt` 最差一条：

```
Source:      k_last[3]
Destination: u_mm_tile_frontend/last_lane_q_reg[3]/D
Slack:       -0.489 ns
Data Path Delay: 0.510 ns  (logic 0.000 ns 0 %，route 0.510 ns 100 %)
Logic Levels:    0
```

即一条**纯走线、0 逻辑级**的裸端口路径，只有 10 个端点（`k_last[0..9]`）。上一轮这个位置
是 `rst → g_row_drain…/out_row_reg[1]/D`（−0.382），本轮非 weight 组整体漂到 −0.415 ~ −0.489。

## 已排除的怀疑

| 怀疑 | 证据 |
| --- | --- |
| 1,136 个 LUT1 没进网表 | LUT1 646 → **1,782**（+1,136），源码用 `DONT_TOUCH` |
| 缓冲改变了写入节拍 | `always @(posedge clk)` 未动，仍同沿写入；`write_enable` 只是 `weight_we` 的缓冲副本 |
| 总线拼接/切片错位 | `WRITE_BITS=142`，`[141]`=we、`[128+:13]`={bank,addr}、`[127:0]`=data，尾组 1023..896 正确 |
| setup 被 1,136 个 LUT1 拖垮 | WNS +0.041 → **+0.064**，setup 失败仍为 **0** |
| `exp_q` 组被本轮改动影响 | 448 → 448，最差 −0.415，完全不变 |
| 约束被放宽 | `route_config.txt` 与 `core_ooc.xdc` 沿用 5 ns / 0.200 / `-min 0` / `-max 1` |
| 布线变差 | 108,014 / 108,014 全通，0 错误 |

## 文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 全局一行结果（本次核心证据） |
| `input_fanout.tsv` | 四类 `weight_*` + `cfg_exp` 全扇出 hold/setup（3,160 行） |
| `after_hold_endpoints.tsv` | **全量** 2,281 条 hold 失败端点（slack / startpoint / endpoint） |
| `routed_hold_input.rpt` | hold 输入 20 条最差（最差为 `k_last[3]` −0.489） |
| `routed_setup_endpoints.tsv` | **只有表头** —— 0 个 setup 失败端点 |
| `routed_setup_internal.rpt` | 核内 setup 20 条最差（最差 +0.064） |
| `ia_read_setup.rpt` / `ia_read_enable.tsv` | IA BRAM 读使能路径与反查网表 |
| `routed_timing.rpt` | `report_timing_summary` 全文 |
| `route_stage.txt` / `route_config.txt` / `route_status.rpt` | 最终阶段、参数与源码清单、布线状态 |
| `routed_util.rpt` / `opt_util.rpt` | 布线后与综合后资源（LUT1 = 1,782） |
| `README.md` | 本文件 |

未包含：检查点（63 MB）、`vivado.log`（被 `.gitignore` 忽略）。

## 相关目录

- `../soft16_window_readdata_hold_b33f3bb/` — 上一轮（setup 首次收敛 + scale 写数据缓冲）
- `../soft16_ia_addr_hold_152a38c/` — IA 地址/bank 缓冲（setup 曾退化到 −0.133）
- `../soft16_ia_data_hold_46ad772/` — IA 写数据缓冲的临时副本实验
- `../soft16_cfg_timing_audit_37b37ed/` — `cfg_col` 的 setup/hold 配对审计
- `../soft16_l64_ooc_a4d9244/` — 裸核 OOC 历史基线（+0.005 / −0.761 / 7,719）

## 对下一步的含义

| 观察 | 含义 |
| --- | --- |
| WNS +0.064、setup 0 失败 | 1,136 个 LUT1 **没有**破坏 setup，资源也未触顶（13.84 %） |
| `weight_we` 1,136 → 1 | 一级缓冲对**该组**有效 |
| `weight_data`/`addr`/`bank` 1,128 个未清，最差 −0.415 | 一级缓冲仅补 0.074；按固定开销 0.961 反推需 ~5.6 级串联，代价 ~5,600 LUT1，**不经济** |
| `k_last[0..9]` −0.489，0 逻辑级 | 全局限值现在是**只有 10 个端点**的裸端口路径，结构最简单 |
| `rst` 667（−0.415，`out_row_reg[1]/D`） | 数量第二，未处理 |
| `cfg_exp → exp_q` 448（−0.415），setup +1.122 | 对照保持；setup 余量足以再做一级缓冲 |

建议顺序：`k_last`（10 个，最简）→ `rst`（667 个）→ `exp_q` 转发（448 个，setup 余量充足）；
`weight_data` 那 1,028 个建议**先做结构探针**（确认 D 端与 CE 端的保持时间差异）再决定是否
值得花 5,600 个 LUT1。

注意：本版 RTL 已入库，**功能回归仍未做**。
