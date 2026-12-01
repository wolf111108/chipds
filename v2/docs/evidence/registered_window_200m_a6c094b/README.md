# 板级寄存顶层的 200 MHz 实现：窄口与宽口双 ACC 均通过（`a6c094b`）

> 记录时间：2026-12-01 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`a6c094b`** `feat/v2-minimal-sparse-gemm`（运行启动时 HEAD，见第二节）
> 脚本：`v2/scripts/run_route.sh --registered-window-serial|--registered-window-snapshot`
> 前序：OOC 裸核的两次失败见 [`gate_snapshot_200m_9ca27d5`](../gate_snapshot_200m_9ca27d5/README.md)
> 与 [`gate_snapshot_200m_3f25e4e`](../gate_snapshot_200m_3f25e4e/README.md)

---

## 结论先行

**两组板级寄存顶层都在 5 ns 下收敛：setup、hold、脉宽失败端点全为 0，100 % 布通，0 路由错误。**

| 指标 | `--registered-window-serial` | `--registered-window-snapshot` |
| --- | ---: | ---: |
| `stage.txt` | **`complete`** | **`complete`** |
| 脚本退出码 | **0** | **0** |
| WNS | **+0.162** | **+0.005** |
| TNS / setup 失败 | 0.000 / **0** | 0.000 / **0** |
| WHS | **0.000** | **0.000** |
| THS / hold 失败 | 0.000 / **0** | 0.000 / **0** |
| WPWS / 脉宽失败 | 1.732 / **0** | 1.732 / **0** |
| 可布 / 已布通 / 路由错误 | 114,493 / 114,493 / **0** | 147,095 / 147,095 / **0** |
| DRC error | **0** | **0** |
| Slice LUTs | 60,682（14.01 %） | 74,627（17.23 %） |
| Slice Registers | 84,246（9.72 %） | 117,277（13.54 %） |
| Block RAM Tile | 320（21.77 %） | 320（21.77 %） |
| DSP48E1 | 340（9.44 %） | 340（9.44 %） |
| 时序端点总数 | 201,332 | 271,165 |

四条可直接引用的结论：

1. **`3f25e4e` 的 RTL 修复在板级语境下成立**。`act_we → BRAM ENARDEN` 那 64 条 hold 违例在两组中都是 0，
   `routed_hold_{input,internal,output,through}.rpt` 四份全 0；上轮 OOC 的 setup 塌到 −2.43
   **不是 RTL 退化**，而是 OOC 约束建模（`HD.CLK_SRC` 给出 1.57–1.90 ns 输入 DCD，而输入仍按
   `-min 0.000` 检查）造成的。板级约束 `vc709_registered.xdc` 不含 `HD.CLK_SRC`，`u_bufg` 是真实实例。
2. **布线阶段在本轮是改善 setup 的**，与 OOC 相反。snapshot 从 `placed` 的 **−0.221 / 836** 经
   `physopt` 的 −0.141 / 36 收敛到 `routed` 的 **+0.005 / 0**；serial 全程为正（+0.243 → +0.162）。
3. **上轮指认的两个瓶颈在板级都不成立**：IA 读地址端点 **704 → 0**，快照写入端点 **8,934 → 0**。
   快照银行四向报告全 0 违例（`matched_drain_registers=32768`），写入最差 **+0.168**、读出最差 **+0.584**。
4. **下一处真正的瓶颈换人了**：两组的最差内部路径都是**权重 BRAM 读出/写入到 PE 寄存器**，
   而不是 IA 地址。snapshot 的 `+0.005` 来自 `g_weight_group[6]/u_mm_tile_ram_weight/memory_reg_23/CLKBWRCLK
   → g_pair[3].g_pack[213]/g_abs_w4[2]/magnitude_e1_reg[8]/D`，其中 RAM 的 SCD 5.101 ns 比
   目标 FF 的 DCD 4.434 ns 深 **0.667 ns**，几乎吃掉全部预算。

**引用限制**：这是**板级寄存顶层**（`v2_resident_registered`）的结果，含真实差分时钟、BUFG 与每端口位一对
launch/capture FF；**裸核 OOC 仍未收敛**，两者不能互相替代。snapshot 的 +0.005 ns 属脆弱通过，
换工具版本或重跑可能翻转。外部 DDR 与真实 IO 时序不在本实验范围内。

---

## 一、运行条件

| 项 | serial | snapshot |
| --- | --- | --- |
| 顶层 | `v2_resident_registered` | 同左 |
| generics | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 IA_WINDOW_WRITE=1` | 同左 |
| 宏定义 | `V2_SOFT16_PLANE` | `V2_SOFT16_PLANE V2_ACC_SNAPSHOT` |
| 约束 | `vc709_registered.xdc`（`sys_clk_p/n` H19/G18，`create_clock` 5.000 ns，uncertainty 0.200） | 同左 |
| 时钟实现 | `IBUFDS 0.823 + clk_in 2.343 + BUFG 0.093 = 3.259 ns` | 同左 |
| 工具 | Vivado v2018.3 build 2405991 | 同左 |
| 主机 | `gpupro6000c` | 同左 |
| 墙钟 | 20:48:13 → 21:03:33（**15 min 20 s**） | 21:03:33 → 21:27:18（**23 min 45 s**） |

两组均**未**使用 `--postroute-opt`：首次布线即收敛，未触发补救轮（目录中无 `postroute/`）。

与 OOC 的关键差异（重要）：

| 项 | OOC 裸核 | 本轮板级 |
| --- | --- | --- |
| `HD.CLK_SRC` | 追加 `BUFGCTRL_X0Y16` | **不追加**（真实 `u_bufg` 实例） |
| 端口收发寄存器 | 无 | 每端口位一对 launch/capture FF |
| `V2_BARE_L64_WRITE_BUFFERS` | 启用 | **不启用**（`!$registered` 分支） |
| IA 端口 | 裸核 1,024 bit 单口 | 同一 1,024 bit，经寄存器对齐 |

---

## 二、`source_revision.txt` 缺失的说明

`route_standalone_core.sh` 会写 `source_revision.txt`，但本实验使用的 `run_route.sh` **不写**该文件，
因此两个目录中都没有它。源码版本由启动时的 `git rev-parse --short HEAD` 记录在
`/tmp/route_reg.sh` 的输出中：

```
START a6c094b 2026-12-01T20:48:13+08:00
```

运行期间未对 `v2/rtl`、`v2/impl`、`v2/scripts` 做任何修改，因此 `a6c094b` 即为两组的源码基线。
`config.txt` 中的 `impl_scripts` 与 `files` 字段原样保留了当次使用的脚本与 RTL 清单。

---

## 三、收敛过程

`Design Timing Summary` 的 WNS / setup 失败 | WHS / hold 失败：

| 阶段 | serial | snapshot |
| --- | ---: | ---: |
| `opt_timing.rpt` | +0.741 / 0 | +0.628 / 0 |
| `placed_timing.rpt` | +0.243 / 0 | **−0.221 / 836** |
| `physopt_timing.rpt` | +0.243 / 0 | −0.141 / 36 |
| `routed_timing.rpt` | **+0.162 / 0** | **+0.005 / 0** |

全部阶段的 hold：

| 阶段 | serial | snapshot |
| --- | ---: | ---: |
| `opt_timing.rpt` | −0.254 / 150,656 | −0.254 / 216,180 |
| `placed_timing.rpt` | −0.417 / 31,621 | −0.412 / 37,087 |
| `physopt_timing.rpt` | −0.417 / 31,621 | −0.412 / 37,099 |
| `routed_timing.rpt` | **0.000 / 0** | **0.000 / 0** |

读法：与 OOC 完全相反——**布线阶段同时把 setup 与 hold 收干净**。OOC 之所以塌陷，是
`HD.CLK_SRC` 把输入 DCD 抬到 1.57–1.90 ns 后布局阶段产生 3.9 万–7.6 万条 hold，布线器被迫用绕线换 hold；
板级有真实收发寄存器对齐时钟通路，布局阶段 hold 只有 3.1 万–3.7 万条且都在核内，布线器正常消化。

---

## 四、最差路径（板级）

### serial

| 组 | slack | 起点 → 终点 | 数据通路 |
| --- | ---: | --- | --- |
| internal | **+0.162** | `g_weight_group[6].wr_row_q_reg[8]/C` → `…/u_mm_tile_ram_weight/memory_reg_4/ADDRARDADDR[10]` | 3.878 ns（逻辑 0.236 / 走线 3.642，**0 逻辑级**） |
| input | +0.276 | `launch_q_reg[act_addr][11]/C` → `g_lane[10]/…u_mm_tile_ram_act/memory_reg_3/ADDRARDADDR[11]` | 3.617 ns（逻辑 0.223 / 走线 3.394） |
| output | +0.399 | `g_row_drain…/rd_ptr_q_reg[2]_replica_3/C` → `capture_q_reg[out_fp32][103]/D` | 4.676 ns（逻辑 0.266 / 走线 4.410） |
| hold input | +0.052 | `launch_q_reg[weight_data][804]/C` → `…g_weight_group[6].data_q_reg[36]/D` | 0.328 ns |
| hold internal | +0.050 | `g_lane[26].u_dequant/normalized_q_reg[28]/C` → `…/out_fp32_reg[20]/D` | 0.352 ns |

最差内部路径逐段：`sys_clk_p → IBUFDS 0.823 → clk_in 2.343 → BUFG 0.093 → 核时钟 1.764 = SCD 5.023`，
`wr_row_q` 出 0.236，`net (fo=32) 3.642`，RAM 侧 DCD 4.493，`Clock Path Skew −0.227`。
即**权重写地址的 32 扇出网络是唯一的 3.6 ns 级跨距**。

### snapshot

| 组 | slack | 起点 → 终点 | 数据通路 |
| --- | ---: | --- | --- |
| internal | **+0.005** | `g_weight_group[6]/u_mm_tile_ram_weight/memory_reg_23/CLKBWRCLK` → `g_pair[3].g_pack[213]/g_abs_w4[2]/magnitude_e1_reg[8]/D` | 4.377 ns（逻辑 1.800 / 走线 2.577） |
| input | +0.113 | `launch_q_reg[compute]/C` → `g_lane[1]/…u_mm_tile_ram_act/memory_reg_3/ADDRBWRADDR[11]` | 3.945 ns（逻辑 0.694 / 走线 3.251） |
| output | +0.242 | `g_row_drain…/rd_ptr_q_reg[1]_replica_8/C` → `capture_q_reg[out_acc][500]/D` | 4.550 ns（逻辑 0.269 / 走线 4.281） |
| hold input | +0.055 | `launch_q_reg[weight_data][340]/C` → `…g_weight_group[2].data_q_reg[84]/D` | 0.323 ns |
| hold internal | +0.047 | `g_pair[1].g_pack[255]/…u_acc/partial_q_reg[13]/C` → `…drain_q_reg[13]/D` | 0.357 ns |

最差内部路径逐段：

```
源  g_weight_group[6]/u_mm_tile_ram_weight/memory_reg_23/CLKBWRCLK  SCD 5.101 ns
    RAMB36E1 CLKBWRCLK→DOBDO                1.800 ns
    net                                      2.577 ns
终点 g_pair[3].g_pack[213]/g_abs_w4[2]/magnitude_e1_reg[8]/D      DCD 4.434 ns
    Clock Path Skew −0.364 ns，Required−Arrival = +0.005 ns
```

**结论：这一段由「RAM 时钟比目标 FF 时钟深 0.667 ns」+「BRAM 输出 1.8 ns」共同吃掉预算**，
不是布线可以再优化的 0 逻辑级长线（本路径逻辑 1.800 ns 占 41 %，是真实的 BRAM→LUT 组合逻辑）。

---

## 五、上轮两个瓶颈的实测结论

### IA 读地址：704 → 0

| 项 | OOC（`3f25e4e`） | 板级（本轮） |
| --- | ---: | ---: |
| `ADDRARDADDR/ADDRBWRADDR` setup 失败端点 | **704**（每版） | **0**（两版） |
| 最差 IA 地址路径 | 6.846 / 7.073 ns，走线占 90 %，单根 fo=64 网络 3.403 / 3.263 ns | 3.617 / 3.945 ns，走线占 93.8 / 82.4 %，最差 `net (fo=65) 3.394 ns` |
| 该路径 slack | 不可达（−2.43 / −2.51） | **+0.276 / +0.113** |

板级 IA 地址路径仍有 3.39 ns 的 65 扇出网络，但发射端是 `launch_q_reg`、接收端是 BRAM，
两侧时钟同步增长（SCD 5.039 / DCD 4.282，skew −0.456），所以只剩 0.28 / 0.11 ns 余量。
**这不是「地址网络变短了」，而是「时钟对齐了」。** OOC 的 3.4 ns 单网是布局被迫避让的结果。

### 快照写入控制：8,934 → 0

| 项 | OOC（`3f25e4e`） | 板级（本轮） |
| --- | ---: | ---: |
| `drain_q` 相关 setup 失败端点 | **8,934**（占 10,085 的 88.6 %） | **0**（总失败端点本就是 0） |
| `snapshot_setup_to_bank.rpt` | 20 条（`-max_paths 20` 下限），最差 −1.311 | **0 违例**，最差 **+0.168** |
| `snapshot_setup_from_bank.rpt` | 0 违例，最差 +0.717 | **0 违例**，最差 **+0.584** |
| `snapshot_hold_{to,from}_bank.rpt` | 0 / 0 | **0 / 0** |
| `matched_drain_registers` | 32,768 | **32,768** |
| 写入最差路径 | `FSM_cs_reg[1] → …drain_q_reg[10]/D`，6.456 ns，单根 fo=1,007 网络 3.893 ns | `launch_q_reg[compute] → g_pair[2].g_pack[21]…drain_q_reg[10]/CE`，4.492 ns，走线 4.140 |

OOC 里 `drain_active` / `partial_pending` / `core_cs[1]` 三个发端合计 8,934 条，在板级只剩
「`launch_q[compute]` 一条 4.140 ns 走线」，且 slack 为正。**因此捕获命令的分发在板级不是瓶颈。**

---

## 六、与历史基线的对照

| 实验 | 顶层 | IA 写口 | ACC | WNS | LUT | FF |
| --- | --- | --- | --- | ---: | ---: | ---: |
| `a4d9244` | `v2_resident_registered` | 窄 | 单 | +0.146 | 59,860 | 83,193 |
| **本轮 serial `a6c094b`** | `v2_resident_registered` | **128 B 窗口** | 单 | **+0.162** | 60,682 | 84,246 |
| **本轮 snapshot `a6c094b`** | `v2_resident_registered` | **128 B 窗口** | **双（快照）** | **+0.005** | 74,627 | 117,277 |

- 宽 IA 写口相对窄口的代价：**LUT +822、FF +1,053**，WNS 反而 +0.016。
- 双 ACC 快照相对单 ACC 的代价：**LUT +13,945、FF +33,031**（FF +39.2 %），WNS **−0.157**。
  FF 增量中 32,768 是 `drain_q` 银行本身（`matched_drain_registers=32768`），其余 263 为控制逻辑，
  与此前按代码推算的 +32,768 相差 0.8 %。
- 四组之间**加速比不能相乘**：本目录只给实现结果，性能数字见
  [`gate_acc_snapshot_6a37d3b`](../gate_acc_snapshot_6a37d3b/README.md) 与
  [`gate_snapshot_bg50_35238ba`](../gate_snapshot_bg50_35238ba/README.md)。

---

## 七、自洽校验

| 检查 | 结果 |
| --- | --- |
| `stage.txt == complete` | 两组均是 ✓ |
| `summary.csv` 三类失败数为 0 | setup 0 / hold 0 / pulse 0 ✓ |
| 八份 `routed_{setup,hold}_{input,internal,output,through}.rpt` | 全 0 违例 ✓ |
| 布通完整性 | 114,493 / 114,493 与 147,095 / 147,095，0 错误 ✓ |
| `routed_setup_endpoints.tsv` | 两组都**只有表头**（0 行数据）✓ |
| DRC 分类求和 | 1 + 680 + 340 = **1,021**（两组相同）✓ |
| 快照银行四向报告 | 0 违例 × 4 ✓ |
| `matched_drain_registers` | 32,768，与上轮 OOC 一致 ✓ |
| 时序端点总数增量 | 271,165 − 201,332 = 69,833，**不等于** FF 增量 33,031（该计数非 FF 数） |
| 原始文件逐字节一致 | 57 个归档文件 `cmp` 全部相同（serial 26 + snapshot 31，BAD=0）✓ |

---

## 八、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| `3f25e4e` 的 RTL 修复本身导致 setup 退化 | 板级两组均 0 setup 失败；OOC 的塌陷只出现在含 `HD.CLK_SRC` 的约束下 |
| IA 读地址是 200 MHz 的真实瓶颈 | 板级 0 个失败端点，最差 +0.276 / +0.113 |
| 快照捕获分发是真实瓶颈 | 板级 0 个失败端点，银行四向报告 0 违例，写入最差 +0.168 |
| 快照银行的 32,768 FF 被改名或合并 | `matched_drain_registers=32768` 与 OOC 及代码推算一致 |
| 板级结果只是因为「没有 `HD.CLK_SRC`」 | 板级约束本来就用真实 `u_bufg`，`vc709_registered.xdc` 不含该属性，时钟路径由实现决定 |
| 布线阶段必然牺牲 setup | 本轮相反：snapshot 从 −0.221 / 836 收敛到 +0.005 / 0 |
| 结论可外推到裸核 OOC | 不可。OOC 仍未收敛，两者顶层、约束、端口寄存器均不同 |

---

## 九、仍未确定 / 下一步

| 项 | 状态 |
| --- | --- |
| 权重 BRAM → `abs_w4` 这一跳（snapshot 唯一瓶颈） | **已定位，未优化**。RAM 时钟比目标 FF 深 0.667 ns，逻辑 1.800 ns 占 41 % |
| snapshot 的 +0.005 ns 鲁棒性 | **脆弱**。未做种子/工具重复性验证，重跑可能翻转 |
| 裸核 OOC 的 signoff 意义 | **未解决**。需给输入加正的 `set_input_delay -min`，或用虚拟时钟 + 上游 latency，属改约束 |
| hold 侧最差 0.047–0.055 ns | 已通过但余量很薄；`routed_hold_output.rpt` 为 **0.000 ns**（恰好满足） |
| 32 tile 门级功耗 / SAIF | 与本实验无关，见 [`soft16_power_bare_2tile_d843a93`](../soft16_power_bare_2tile_d843a93/README.md) |

按影响排序的候选（均未执行）：先处理 `abs_w4` 前的权重读出（例如按权重组本地复制读数据缓冲，
或把 `abs` 计算挪到下一级），再决定是否为裸核 OOC 补输入保持预算。

---

## 十、文件清单

### `serial/`（26 文件）

| 文件 | 内容 |
| --- | --- |
| `config.txt` | 工具版本、器件、顶层、generics、宏、脚本与 RTL 清单 |
| `vc709_registered.xdc` | 板级时钟与 IO 约束（H19/G18、5.000 ns、uncertainty 0.200） |
| `stage.txt`、`summary.csv` | 终止阶段（`complete`）与全局限值/失败端点 |
| `route_status.rpt` | 布通计数（114,493 / 114,493，0 错误） |
| `routed_timing.rpt`、`routed_util.rpt`、`routed_hierarchy.rpt`、`routed_fanout.rpt`、`routed_drc.rpt` | 时序汇总、资源、层次、扇出、DRC（0 error，1,021 warning/advisory） |
| `routed_setup_endpoints.tsv` | 只有表头（0 个失败端点） |
| `routed_setup_{input,internal,output,through}.rpt`、`routed_hold_{input,internal,output,through}.rpt` | 八份分类报告，全 0 违例 |
| `opt_*`、`placed_*`、`physopt_*` | 各阶段时序、资源与布局拥塞 |

### `snapshot/`（31 文件）

结构同上，另含 `snapshot_bank.txt`（`matched_drain_registers=32768`）与
`snapshot_{setup,hold}_{to,from}_bank.rpt` 四份专项报告。

**未提交**：`v2_resident_registered_routed.dcp`、`v2_resident_registered_physopt.dcp`、
`vivado.log`、`vivado.jou`、`synth_hierarchy.rpt`。DCP 按约定从不入库。

全部 57 个归档文件均 `cmp` 逐字节校验与 `build/` 一致（serial 26 + snapshot 31，BAD=0），共 11 MB。

---

## 十一、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # a6c094b
source /usr/share/Modules/init/bash
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh

bash v2/scripts/run_route.sh --registered-window-serial   build/gate-registered-serial-a6c094b
bash v2/scripts/run_route.sh --registered-window-snapshot build/gate-registered-snapshot-a6c094b
```

收敛判据：`stage.txt == complete`、`route_status.rpt` 中 `routing errors == 0`、
`summary.csv` 的 `setup_failing` / `hold_failing` / `pulse_failing` 全为 0。
`run_route.sh` 的直接退出码就是 vivado 的退出码，本文两次均为 **0**。
该脚本**不写** `source_revision.txt`，复现时请自行记录 `git rev-parse --short HEAD`。
