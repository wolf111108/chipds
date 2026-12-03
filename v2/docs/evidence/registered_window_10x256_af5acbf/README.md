# 10×256 + 160 B IA 窗口 + 24-bit 解耦半区的板级 200 MHz 实现：`serial` 与 `snapshot` 均一次布线收敛（`af5acbf`）

> 记录时间：2026-12-04 · 主机 `gpupro6000a` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`af5acbf`** `feat/v2-sparse-gemm-10x256`
> 脚本：`v2/scripts/run_route.sh --registered-window-serial|--registered-window-snapshot`
> 配套功能回放：[`pi05_bg50_mqa_10x256_af5acbf`](../pi05_bg50_mqa_10x256_af5acbf/README.md)

---

## 结论先行

**10×256（`P=10, C=256, K_MAX=768, L64, IA_WINDOW_WRITE=1`，24-bit 解耦 `compute_bank`）的两组板级寄存顶层（`v2_resident_registered`）在 5.000 ns（200 MHz）约束下均一次布线收敛：setup / hold / 脉宽失败端点全为 0，100 % 布通，0 路由错误，0 DRC 错误。**

| 指标 | **10×256 `serial`（`af5acbf`）** | **10×256 `snapshot`（`af5acbf`）** | 8×256 `snapshot`（`a6c094b`） | 10×128 `snapshot`（`48844ae`） |
| --- | ---: | ---: | ---: | ---: |
| `stage.txt` / 退出码 | **`complete` / 0** | **`complete` / 0** | `complete` / 0 | `complete` / 0 |
| **WNS (ns)** | **+0.099** | **+0.166** | +0.005 | +0.044 |
| TNS / setup 失败端点 | 0.000 / **0** | 0.000 / **0** | 0.000 / 0 | 0.000 / 0 |
| **WHS (ns)** / hold 失败端点 | **0.000 / 0** | **0.000 / 0** | 0.000 / 0 | 0.000 / 0 |
| WPWS / 脉宽失败端点 | 1.732 / **0** | 1.732 / **0** | 1.732 / 0 | 1.732 / 0 |
| 可布 / 已布通 / 路由错误 | 136,974 / 136,974 / **0** | 178,273 / 178,273 / **0** | 147,095 / 147,095 / 0 | 100,617 / 100,617 / 0 |
| DRC Error | **0** | **0** | 0 | 0 |
| Slice LUTs | **72,466**（16.73 %） | **91,166**（21.04 %） | 74,627（17.23 %） | 51,907（11.98 %） |
| Slice Registers | **100,425**（11.59 %） | **141,506**（16.33 %） | 117,277（13.54 %） | 79,631（9.19 %） |
| Block RAM Tile | **328**（22.31 %，320×B36+16×B18） | **328**（22.31 %） | 320（21.77 %） | 200（13.61 %） |
| DSP48E1 | **425**（11.81 %） | **425**（11.81 %） | 340（9.44 %） | 215（5.97 %） |
| `drain_q` 快照寄存器 | 0 | **40,960**（`=10×256×16`） | 32,768 | 20,480 |

---

## 一、从 `95193bd`（`snapshot` WNS −0.391 ns）到 `af5acbf`（WNS +0.166 ns）的收敛机制

在未做微架构切分的前序提交 `95193bd` 上，10×256 `serial` 虽以 `+0.025 ns` 擦边通过，但 `snapshot` 出现 `WNS = −0.391 ns`（`TNS = −6.311 ns`，134 个失败端点）：
1. **前端 IA BRAM 读出路径（10 条失败，最差 `−0.391 ns`）**：`P=10` 使每条 stripe 扩至 80 bit（5 颗 BRAM），无输出寄存的 `RAMB36E1`（`1.800 ns`）在同一拍内驱动 5 级 10-token 非零或归约进 `remaining_q_reg`（数据路径 `5.023 ns`）。`af5acbf` 在 `mm_tile_ram` 为 `HALF_BUFFERS` 开启输出寄存级（被 Vivado 直接吸收进硬核 `DOB_REG=1`，零新增 Slice FF，`snapshot` 总寄存器反而由 `141,789` 降至 `141,506`）并配合两级零气泡窗口预取，彻底消除该路径违例。
2. **全阵列 40,960 个 `drain_q` 快照控制扇出（120 条失败，最差 `−0.157 ns`）**：`drain_start` 原在握手当拍组合广播至 2,560 个 PE 的 40,960 个 `drain_q` `/CE` 与 `/R`（走线 `4.201 ns`）。利用 `clear_e5` 在下一轮 `compute_start` 后第 3 拍才到达累加器 `A` 的固有时间窗，`af5acbf` 将 `drain_start` 经核内 `drain_start_q` 与 `v2_pe_array` 内 55 个按 `2×24` 分块的本地 `snapshot_q` 副本二级扇出（同步对齐 `u_row_drain.start`）。修复后 `snapshot_setup_to_bank.rpt` 最差裕量由 `−0.157 ns` 跃升至 **`+0.563 ns`**，`snapshot_setup_from_bank.rpt` 达 **`+0.945 ns`**，四向 hold 最差 `+0.047 ns`。
3. **PE 簇 `digit_e1` 扇出限幅**：为 `v2_pe_cluster.digit_e1` 添加 `(* max_fanout = 16 *)`，防止综合将同行对 86 个簇的输入寄存器合并为单根跨芯片高扇出网。

优化后时序演进对比（`snapshot`）：
- `95193bd`：`opt +0.741` → `placed −0.487`（6,336 失败）→ `physopt −0.341`（2,547 失败）→ `routed −0.391`（134 失败）
- `af5acbf`：`opt +1.135`（0 失败）→ `placed +0.503`（**0 失败**）→ `physopt +0.503`（**0 失败**）→ `routed +0.166`（**0 失败**）

当前最紧内部 setup 路径：
- `serial`（`+0.099 ns`）：`u_mm_tile_frontend/remaining_q_reg[3]/C → g_w_pipeline.g_weight_group[6].rd_row_q_reg[7]/D`（`4.433 ns`）
- `snapshot`（`+0.166 ns`）：`u_row_drain/g_lane[33].sum_q_reg[10]/C → g_lane[33].u_dequant/acc_q_reg[2][10]_srl3/D`（`3.863 ns`，0 逻辑级，纯跨区走线 `3.604 ns` + 时钟偏斜）

---

## 二、分组时序摘要与引用限制

| 路径组 | `serial` Setup / Hold (ns) | `snapshot` Setup / Hold (ns) |
| --- | ---: | ---: |
| `internal` (`u_dut → u_dut`) | `+0.099 / +0.049` | `+0.166 / +0.039` |
| `input` (`launch_q → u_dut`) | `+0.363 / +0.053` | `+0.490 / +0.054` |
| `output` (`u_dut → capture_q`) | `+0.363 / 0.000` | `+0.337 / 0.000` |
| `through` (`launch_q → capture_q`) | `+2.320 / +0.400` | `+3.004 / +0.228` |
| `snapshot_bank` (`to / from`) | — | `+0.563 / +0.945`（hold `+0.047 / +0.047`） |

**引用限制**：本报告为 VC709 板级寄存顶层 `v2_resident_registered`（`vc709_registered.xdc`，真实 `sys_clk_p/n` H19/G18 差分时钟、`BUFG` 及端口 launch/capture 寄存器）实测结果，包含夹具自身逻辑，不可与裸核 OOC 结果互换引用；`output` 组 WHS 恰为 `0.000 ns` 属边界通过；外部 DDR 控制器与真实业务 IO 时序不在本实验范围内。

原始报告见 [`serial/`](serial/) 与 [`snapshot/`](snapshot/)。
