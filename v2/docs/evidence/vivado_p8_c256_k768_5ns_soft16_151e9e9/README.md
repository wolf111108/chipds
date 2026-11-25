# VC709 P8/C256/K768 5 ns 布局布线（soft16 单平面 ACC16，`151e9e9`）

EN: Raw Vivado reports for the `--soft16-plane` profile at 151e9e9, plus the
    directed regression log that fails there. Setup does not meet 5 ns: WNS
    -1.545 ns with 8,163 failing endpoints. Hold, pulse width and routing are
    clean. A later upstream commit a839c5e fixes the regression; its passing
    log is included. Files are unedited tool output.
CN: `151e9e9` 上 `--soft16-plane` 配置的 Vivado 原始报告，以及在该提交上失败的
    定向回归日志。setup 未达 5 ns：WNS −1.545 ns，8,163 个失败端点。hold、脉宽与
    布线均正常。后续上游 `a839c5e` 修复了该回归，通过的日志一并收录。文件为工具
    原始输出。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 布线 | **完成**：102,719 / 102,719 网络全通，0 路由错误 |
| setup | **未通过**：WNS **−1.545 ns**，TNS −2,823.608，**8,163 个失败端点** |
| hold | **通过**：WHS 0.000 ns，THS 0.000，0 个失败端点 |
| 脉冲宽度 | **通过**：WPWS +1.732 ns，0 个失败端点 |
| DRC | 无 error；仅警告与建议（`DPIP-1` 680 条、`AVAL-4` 340 条、`CFGBVS-1` 1 条） |
| `stage.txt` | `routed_timing_failed` |
| **定向回归** | **在 `151e9e9` 上未通过**：`python3 v2/sim/soft16/run.py --sim vcs` 在 tile 1 plane 0 beat 0 失败；已由上游 `a839c5e` 修复，修复后两模式均通过（见下文"功能问题"） |

**本目录的布线数据全部对应 `151e9e9`**。该提交上功能与时序均未满足：定向回归失败，5 ns 时序未收敛。本目录只记录现象与原始数据，未对 RTL 做任何修改。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@151e9e9` |
| 顶层 | `v2_resident_registered` |
| 参数 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=32` |
| 配置开关 | `--soft16-plane`（`verilog_define V2_SOFT16_PLANE`，`acc_placement=soft16`） |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `sys_clk_p/n` 差分 5.000 ns，不确定性 0.200 ns（`vc709_registered.xdc`） |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-25 11:36:22–11:57:35（21 分 13 秒） |
| 命令 | `bash v2/scripts/run_route.sh --soft16-plane build/v2r-soft16` |

各阶段耗时：`synth_design` 2 分 57 秒、`opt_design` 0 分 50 秒、`place_design`
3 分 45 秒、`phys_opt_design` 0 分 44 秒、`route_design` 9 分 54 秒。

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果：网络数、路由错误、WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `config.txt`、`vc709_registered.xdc` | 工具版本、器件、参数、源码清单与解析后的约束原文 |
| `stage.txt` | 流程最终阶段（`routed_timing_failed`） |
| **`routed_setup_endpoints.tsv`** | 全部 8,163 个负 setup 端点的 slack、起点、终点（8,164 行） |
| **`routed_setup_endpoint_summary.csv`** | 上表按终点类别聚合的计数、最差与中位 slack（本目录生成，见"分类"节） |
| `route_status.rpt` | 可布与完整布通网络计数 |
| `opt_*`、`placed_*`、`physopt_*`、`routed_*` 的 `_util.rpt`/`_timing.rpt` | 各阶段资源与时序 |
| `placed_congestion.rpt` | 布局后拥塞窗口与各资源占比 |
| `routed_setup_{internal,input,output,through}.rpt` | 20 条最差 setup 路径分组 |
| `routed_hold_{internal,input,output,through}.rpt` | 20 条最差 hold 路径分组 |
| `routed_drc.rpt`、`routed_fanout.rpt`、`routed_hierarchy.rpt` | DRC、扇出、层级 |
| `vivado.log` | 完整工具日志（原文件） |
| **`soft16_directed_regression.log`** | `python3 v2/sim/soft16/run.py --sim vcs` 在 `151e9e9` 上的完整输出（失败） |
| **`soft16_directed_regression_after_a839c5e.log`** | 同一命令在上游修复 `a839c5e` 之后的完整输出（两模式 PASS） |
| **`soft16_pref_window_probe.log`** | `/tmp` 副本上的对照实验输出，用于定位失败点与检查候选修复（仓库文件未改） |

布线后检查点未提交（`v2_resident_registered_routed.dcp`，56 MB）。

## 功能问题：定向回归在 `151e9e9` 上失败

执行你提供的命令：

```bash
python3 v2/sim/soft16/run.py --sim vcs
```

输出（`soft16_directed_regression.log`）：

```
Fatal: "v2/sim/soft16/tb_plane.sv", 56: tb_plane: at time 30012500 ps
bad result tile=1 plane=0 beat=0
```

dense 与 skip 两种模式都在 **tile 1 的 plane 0、beat 0** 失败；tile 0 通过。失败
断言位于 `tb_plane.sv:56`，即逐拍比对 `out_acc_vec` / `out_fp32_vec` 与参考模型
`plane.mem` 的位置。

### 定位方法

在 `/tmp` 下复制 RTL 做对照，不改仓库文件。三组实验：

| 实验 | IA 半区基址 | W 半区基址 | 结果 |
| --- | --- | --- | --- |
| 仓库原样（`PAGE=2`） | 0 / 15616 交替 | 0 / 3328 交替 | **FAIL** tile 1 plane 0 beat 0 |
| 探针 A：`PAGE=1` | 恒 0 | 恒 0 | PASS |
| 探针 B：仅 W 基址非零 | **恒 0** | 3328 | PASS |

基址全为 0 时通过、只有 IA 基址非零时失败，说明问题只与 **IA 半区基址** 相关。

### 定位结论（仓库在 `151e9e9` 上未改动）

`v2/rtl/mm_tile_frontend.sv` 第 194–195 行：

```systemverilog
            if (read_a)
                pref_window_q <= read_a_window;
```

相关信号位宽与语义：

| 信号 | 位宽 | 语义 |
| --- | --- | --- |
| `pref_window_q` | `WINDOW_AW` = 6 bit（`WINDOW_COUNT=48`） | 预取窗口 |
| `read_a_window` | `A_RAM_AW` = 10 bit（`HALF_BUFFERS`） | 基址 + 相对窗口 = 绝对窗口 |
| `last_window_q` | 6 bit，取自 `k_last >> 4` = 47 | **相对**的最后窗口 |
| `next_window` | 6 bit，`pref_window_q + 1` | 相对窗口 |
| `window_q` | 6 bit | 用于 `{window_q, lane_index}` 生成权重行地址 |

`read_a_window = read_cmd[9:0] + next_window` 已经包含了基址（IA 半区起始窗口），
把它的 10 位结果写回 6 位的 `pref_window_q` 会造成：

1. **位宽截断**：绝对窗口最大 1023，超出 6 位范围。
2. **`pref_last` 永不成立**：`pref_window_q == last_window_q` 比较的是绝对值与相对值，
   基址非零时二者不相等，预取会越过 tile 尾部继续读。
3. **权重行地址错位**：`window_q <= pref_window_q`（第 201 行）本应保存相对窗口，
   第 112 行 `{window_q, lane_index}` 用它生成权重行地址。

IA 基址为 0 时"绝对值等于相对值"，因此该缺陷在基址恒 0 的最简用例下不显现。

### 候选修改（`151e9e9` 上未应用）

`/tmp` 副本上把该行换成相对窗口后，用**仓库自带的** `tb_plane.sv`（未改动）重跑：

```systemverilog
pref_window_q <= next_window;   // 只存相对窗口，基址仍在 RAM 端口相加
```

| 版本 | dense | skip |
| --- | --- | --- |
| `151e9e9` 仓库原样 | `Fatal` tile=1 plane=0 beat=0 | `Fatal` 同位置 |
| `/tmp` 副本改一行 | **PASS**：drains 20，issues 15,360，overlap 2,227 | **PASS**：drains 20，issues 9,979，overlap 1,842 |

对照输出见 `soft16_pref_window_probe.log`。

### 上游修复 `a839c5e` 与修复后验证

上游随后以**同一行、同一改法**修复：`a839c5e Keep prefetch window tile-relative
when reading IA at a nonzero base`，diff 就是
`pref_window_q <= read_a_window` → `pref_window_q <= next_window`。

在该提交之上重跑仓库自带回归：

```
PASS soft16 tiles=5 drains=20 issues=15360 overlapping_writes=2227
PASS soft16 tiles=5 drains=20 issues=9979 overlapping_writes=1842
```

两模式均通过，issue 数与 overlap 计数与 `/tmp` 探针完全一致。输出见
`soft16_directed_regression_after_a839c5e.log`。

**功能问题已由上上游修复；本文档记录的布线数据仍对应修复前的 `151e9e9`。**

## 时序结果

### 分阶段

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | **+0.741** | 0.000 | **0** | −0.254 | 124,928 | 1.732 |
| `placed_timing.rpt` | −1.571 | −1,911.382 | 2,866 | −0.328 | 24,517 | 1.732 |
| `physopt_timing.rpt` | −1.488 | −1,700.762 | 2,786 | −0.328 | 24,516 | 1.732 |
| `routed_timing.rpt` | **−1.545** | −2,823.608 | **8,163** | **0.000** | **0** | 1.732 |

关键点：`opt_design` 阶段完全通过（+0.741 / 0 个失败端点），布局一落地即降到
−1.571 / 2,866，布线又扩大到 8,163。问题不在逻辑级数，而在布局后的物理距离。

### 分组违例

| 报告 | 条数 | 首条 slack |
| --- | ---: | ---: |
| `routed_setup_internal.rpt` | 20 | **−1.545** |
| `routed_setup_input.rpt` | 20 | **−1.133** |
| `routed_setup_output.rpt` | 8 | −0.163 |
| `routed_setup_through.rpt` | 0 | +2.453 |
| `routed_hold_internal.rpt` | 0 | +0.049 |
| `routed_hold_input.rpt` | 0 | +0.055 |
| `routed_hold_output.rpt` | 0 | +0.000 |
| `routed_hold_through.rpt` | 0 | +0.112 |

`Intra Clock Table`：全部 174,967 个端点位于 `core_clk` 域内，`Inter Clock Table`
与 `Other Path Groups Table` 为空。

### 最差路径（两条都终止于权重 BRAM 的地址端口）

内部组 −1.545 ns：

```
Source:      u_mm_tile_frontend/remaining_q_reg[11]/C   (FDRE)
Destination: u_mm_tile_frontend/u_mm_tile_ram_weight/memory_reg_193/ADDRBWRADDR[13]
             (RAMB36E1)
数据路径 5.709 ns = 逻辑 0.900 ns（7 级：CARRY4×3 + LUT4 + LUT5 + LUT6×2）
                    + 布线 4.809 ns（84.2%）
时钟偏斜 −0.107 ns（源 SCD 4.656、目的 DCD 4.263、CPR 0.286）
```

`CARRY4×3` 对应 `mm_tile_frontend.sv` 第 174 行的 **12 位基址加法**
`weight_base + W_ADDR_W'(weight_read_addr)`，其中 `weight_base = bank_q[21:10]`。

输入组 −1.133 ns：

```
Source:      launch_q_reg[weight_addr][0]/C   (FDRE，寄存器夹具)
Destination: u_mm_tile_frontend/u_mm_tile_ram_weight/memory_reg_114/ADDRARDADDR[2]
数据路径 5.263 ns = 逻辑 0.223 ns（0 级！）+ 布线 5.040 ns（95.8%）
```

**逻辑级数为 0**，5.04 ns 全部是走线：从夹具寄存器到权重 BRAM 写地址口的纯距离。

## 失败端点分类

`routed_setup_endpoints.tsv` 的 8,163 个端点按终点聚合
（`routed_setup_endpoint_summary.csv`，本目录由脚本从 TSV 生成）：

| 类别 | 端点数 | 占比 | 最差 slack | 中位 slack |
| --- | ---: | ---: | ---: | ---: |
| **weight RAM 写地址口** | 2,818 | 34.5 % | **−1.545** | −0.626 |
| other（前端交叉） | 84 | 1.0 % | −1.282 | −0.334 |
| **weight RAM 读地址口** | 1,147 | 14.1 % | **−1.133** | −0.166 |
| row drain | 1,042 | 12.8 % | −0.814 | −0.206 |
| PE 乘法 DSP 输入 | 965 | 11.8 % | −0.793 | −0.186 |
| PE cluster 其他 | 1,536 | 18.8 % | −0.752 | −0.167 |
| act RAM | 93 | 1.1 % | −0.558 | −0.130 |
| PE acc（LUT 加法器） | 478 | 5.9 % | −0.462 | −0.125 |

分布特征：

- **slack 分布很浅**：中位数 −0.237 ns，p90 −0.052 ns；仅 465 个端点劣于 −1.0 ns，
  1,939 个劣于 −0.5 ns。
- **权重 BRAM 两个端口合计 3,965 个端点（48.6 %）**，且包揽两个最差值。
- **PE acc（`partial_q` LUT 加法器）最差仅 −0.462 ns**，只占 5.9 %——强制
  `use_dsp = "no"` 并未成为首要瓶颈。

### 权重 BRAM 规模

`mm_tile_ram` 在 `HALF_BUFFERS` 模式下参数为 `K_AW=12, K_MAX=4096, BANK_BITS=1`：

```
深度 = (1<<12) + 4096 = 8,192 项 × 256 bit = 2.0 Mibit ≈ 57 个 RAMB36
```

这是一块横跨大面积的单一存储，其地址端口同时被计算侧（带 12 位加法器）和主机侧
（纯走线）驱动，二者到这块分散 BRAM 的距离都很长。

## 资源

| 资源 | `placed` | `routed` | 占比（routed） |
| --- | ---: | ---: | ---: |
| Slice LUT | 54,275 | 54,289 | 12.53 % |
| Slice Register | 74,280 | 74,294 | 8.58 % |
| Block RAM Tile | 320 | 320 | 21.77 % |
| DSP48E1 | 340 | 340 | 9.44 % |
| F7 / F8 Mux | — / — | 572 / 32 | 0.26 % / 0.03 % |

DRC 汇总（`routed_drc.rpt`）：`Violations found: 1021`，全部为警告或建议——

| 规则 | 严重度 | 条数 | 说明 |
| --- | --- | ---: | --- |
| `CFGBVS-1` | Warning | 1 | 未设置 CFGBVS / CONFIG_VOLTAGE 属性 |
| `DPIP-1` | Warning | 680 | DSP 输入未加流水（340 颗 × 2 个输入） |
| `AVAL-4` | Advisory | 340 | `USE_DPORT=FALSE` 时的端口连接组合 |

`DPIP-1` 与 `routed_setup_endpoints.tsv` 中的 "PE 乘法 DSP 输入" 类别（965 个端点，
最差 −0.793 ns）指向同一条结构性路径。

## 与上一版对照（顶层不同，只作规模参考）

| 项 | `908528d`（`v2_buffered_registered`） | `151e9e9` soft16（`v2_resident_registered`） |
| --- | ---: | ---: |
| 可布网络 | 166,297 | 102,719 |
| routed WNS | **+0.005** | **−1.545** |
| setup 失败 | 0 | 8,163 |
| WHS / hold 失败 | 0.000 / 0 | 0.000 / 0 |
| Slice LUT | 42,556（9.82 %） | 54,289（12.53 %） |
| Slice Register | 65,464（7.56 %） | 74,294（8.58 %） |
| Block RAM Tile | 749（50.95 %） | 320（21.77 %） |
| DSP48E1 | 2,388（66.33 %） | **340（9.44 %）** |

DSP 减少 2,048 正好等于原设计中每输出通道一个的 ACC DSP（`2388 − 2048 = 340`），
与 soft16 把累加器移到 LUT 的做法一致。代价是 LUT +11,733、寄存器 +8,830。

## 数值范围核对（与上游描述一致）

单平面部分和上界按 P8/C256、K≤768、A8 幅值 ≤128、W4 幅值 ≤8 计算：

| 平面 | 单 K 最大 digit | 上界 = 768 × digit × 8 |
| --- | ---: | ---: |
| plane 0（含负值 +1 补偿） | 4 | **24,576** |
| plane 1–3 | 3 | 18,432 |

24,576 < 32,767，落在有符号 16 位范围内；`v2_pe_acc` 的 soft16 分支用
`signed [15:0] partial_q` 并在排出时符号扩展到 32 位，与此一致。`run.py` 的参考
模型也对每个平面断言 `-32768 <= partial <= 32767`。

## 相关目录

- `../vivado_p8_c256_k768_5ns_row32_serpentine_908528d/` — row32 原配置，5 ns 已通过
- `../phasep_row32_bg50_1722bbf/` — 原配置的 50% 派生输入回放（1.899×）
