# 修复提交 `3f25e4e` 的 200 MHz 裸核复验：hold 清零，setup 塌陷（负结果）

> 记录时间：2026-12-01 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：`serial` 记录 **`3f25e4e`**，`snapshot` 记录 **`9ca11e2`**（两者 `v2/rtl`、`v2/impl`、`v2/scripts` 逐字节相同，见第二节）
> 脚本：`v2/scripts/route_standalone_core.sh --window-serial|--window-snapshot --postroute-opt`
> 前序：[`gate_snapshot_200m_9ca27d5`](../gate_snapshot_200m_9ca27d5/README.md)（修复前基线）

---

## 结论先行

**修复达成了 hold 目标，但 setup 从「接近通过」塌到 −2.43 ns。净结果比修复前更差，不能宣称收敛。**

| 指标 | 修前 `9ca27d5` serial | **修后 `3f25e4e` serial** | 修前 snapshot | **修后 snapshot** |
| --- | ---: | ---: | ---: | ---: |
| WNS / setup 失败 | **+0.017 / 0** | **−2.430 / 1,458** | −0.041 / 4 | **−2.514 / 10,085** |
| TNS | 0.000 | −1,364.370 | −0.078 | −3,374.877 |
| WHS / hold 失败 | −0.436 / 64 | **+0.033 / 0** ✅ | −0.436 / 65 | **−1.410 / 2** |
| THS | −27.917 | **0.000** | −28.331 | −1.415 |
| 优化后 WNS / setup 失败 | +0.017 / 0 | −1.248 / 1,303 | −0.010 / 1 | −2.637 / 9,791 |
| 优化后 WHS / hold 失败 | −0.436 / 64 | **+0.033 / 0** | −0.436 / 64 | −1.142 / **13**（变多） |
| 可布 / 已布通 / 路由错误 | 115,073 / 115,073 / 0 | 115,293 / 115,293 / 0 | 147,698 / 147,698 / 0 | 147,700 / 147,700 / 0 |
| Slice LUTs | 66,189 | 66,182 | 80,133 | 80,247 |
| Slice Registers | 77,892 | 78,078 | 111,012 | 110,980 |

四条可直接引用的结论：

1. **hold 侧确实修好了**：serial 从 64 条 → **0 条**（WHS +0.033，THS 0.000），
   snapshot 从 65 条 → **2 条**。`act_we → BRAM ENARDEN` 那 64 条全部消失，
   `routed_hold_internal.rpt` / `routed_hold_output.rpt` 仍为 0 违例。
2. **但 setup 侧塌了**：serial 从 **+0.017 / 0** 变成 **−2.430 / 1,458**，snapshot 从 −0.041 / 4 变成 −2.514 / 10,085。
   TNS 从 0 掉到 −1,364 / −3,375，失败端点增长 365× / 2,521×。
3. **塌陷发生在 `route_design`，不是 RTL 或布局**：serial 在 `phys_opt` 时还是 **−0.003 / 4**
   （与修前同量级），布线一结束就是 −2.430；修前同样流程布线还能把 −0.026 修成 +0.017。
4. **根因是约束把 hold 压力放大了，布线器用绕线换 hold**：
   `HD.CLK_SRC BUFGCTRL_X0Y16` 让 `clk` 端口的 DCD 从 0.510–0.537 ns 涨到 1.567–1.899 ns，
   而输入仍是 `set_input_delay -min 0.000`，于是布局阶段输入 hold 从 **−0.436 / 25,127** 恶化到
   **−1.911 / 38,744**；`route_design` 耗时从 **4 min 51 s 涨到 1 h 13 min 52 s（15.2×）** 才把这些 hold 修完，
   代价是一条 fo=64 的共享地址网络被拉到 **3.403 ns**。

**引用限制**：两个 DCP 都仍是 `routed_timing_failed`。本文只能用于说明「hold 修复有效、setup 已被转换器牺牲」，
不能作为 200 MHz 可运行的证据，也不能用来否定 `3f25e4e` 的 RTL 改动（见第八节）。

---

## 一、运行条件

| 项 | serial | snapshot |
| --- | --- | --- |
| `source_revision.txt` | `3f25e4e2c44d7b7aa793fcac07dc9bc50e952445` | `9ca11e27a4dc542d9534cc63652bc7f945dd2e88` |
| `window_profile` | `serial` | `snapshot` |
| 宏定义 | `V2_SOFT16_PLANE V2_BARE_L64_WRITE_BUFFERS` | 同上 **+ `V2_ACC_SNAPSHOT`** |
| generics | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2 IA_WINDOW_WRITE=1` | 同左 |
| 时钟 | 5.000 ns（200 MHz），`set_clock_uncertainty 0.200` | 同左 |
| I/O 预算 | max 1.000 / **min 0.000**（`core_ooc.xdc`，已归档） | 同左 |
| 新增约束 | `set_property HD.CLK_SRC BUFGCTRL_X0Y16 [get_ports clk]` | 同左 |
| 工具 | Vivado v2018.3 build 2405991 | 同左 |
| 墙钟 | 16:44:23 → 18:16:07（**92 min**） | 18:16:08 → 19:26:30（**70 min**） |
| 修前对应墙钟 | 02:42:28 → 03:06（24 min） | 03:06:53 → 03:25（19 min） |

`route_design` 单阶段耗时：serial **4:51 → 1:13:52**，snapshot **5:18 → 49:17**。

---

## 二、两个 `source_revision` 不同的处理（必读）

`route_standalone_core.sh` 在每次运行开始时记录 `git rev-parse HEAD`。serial 于 16:44 启动时
HEAD = `3f25e4e`；snapshot 于 18:16 启动时仓库已被推进到 `9ca11e2`（期间 `9ca11e2` / `17e4a80` / `195b11d`
依次落地，内容为 Phase Q 回放与 PV 配对列实验，属仿真侧）。

已核对**实现输入完全一致**：

```bash
git diff --stat 3f25e4e 9ca11e2 -- v2/rtl v2/impl v2/scripts   # 空
git diff --stat 9ca11e2 195b11d -- v2/rtl v2/impl v2/scripts   # 空
```

因此两组结果对 `3f25e4e` 与当前 HEAD `195b11d` 同样成立；两个 `source_revision.txt` 原样保留，
未改写。

---

## 三、分阶段时序：塌陷点在布线

`Design Timing Summary` 的 WNS / setup 失败：

| 阶段 | serial 修前 | **serial 修后** | snapshot 修前 | **snapshot 修后** |
| --- | ---: | ---: | ---: | ---: |
| `placed_timing.rpt` | +0.017 / 0 | −0.125 / 140 | −0.803 / 5,668 | −0.332 / 146 |
| `physopt_timing.rpt` | +0.017 / 0 | **−0.003 / 4** | −0.367 / 861 | −0.332 / 146 |
| `routed_timing.rpt` | +0.017 / 0 | **−2.430 / 1,458** | −0.041 / 4 | **−2.514 / 10,085** |

同一个表的 WHS / hold 失败：

| 阶段 | serial 修前 | **serial 修后** | snapshot 修前 | **snapshot 修后** |
| --- | ---: | ---: | ---: | ---: |
| `placed_timing.rpt` | −0.436 / 25,127 | **−1.911 / 38,744** | −0.436 / 32,836 | **−1.844 / 75,580** |
| `physopt_timing.rpt` | −0.436 / 25,127 | −1.911 / 38,797 | −0.436 / 32,836 | −1.844 / 75,652 |
| `routed_timing.rpt` | −0.436 / 64 | **+0.033 / 0** | −0.436 / 65 | −1.410 / 2 |

读法：**hold 违例在布局阶段被新约束放大到 1.5–1.9 倍（数值同时变差），布线器把它们几乎全部修掉，
代价是把 setup 的关键网络拉长。** 修前布线只需处理 25k 条 hold 且 setup 不受影响；
修后要处理 38.7k–75.6k 条，setup 同时恶化 2.4 ns。

---

## 四、约束改动的量化证据

| 项 | 修前（无 `HD.CLK_SRC`） | 修后（`HD.CLK_SRC BUFGCTRL_X0Y16`） |
| --- | ---: | ---: |
| `[Timing 38-242] HD.CLK_SRC of clock port "clk" is not set` 告警 | **6 次** | **0 次** |
| 内部路径 DCD / SCD | 0.510 / 0.537 | **1.899 / 1.769** |
| 输入路径 DCD（SCD 恒为 0） | 0.537 | **1.567–1.773** |
| 最差输入 hold | −0.436（`act_we → ENARDEN`） | serial 无违例；snapshot −1.410（`rst → drain_done_reg/D`，DCD 1.567） |

时钟插入延迟增加约 **1.0–1.3 ns**，而输入仍按 `-min 0.000` 检查，于是**每条输入→FF 的 hold 要求
都被抬高同样幅度**。这解释了第三节 hold 违例数的放大，也解释了为何修复前 0.436 ns 的缺口
在新约束下会变成 1.4–1.9 ns。

内部路径不受此影响：DCD 与 SCD 同步增加，`Clock Path Skew` 只有 **0.148 ns**（serial 最差 setup）。
所以 setup 的 2.4 ns 不是时钟偏斜，而是走线（见下节）。

---

## 五、setup 塌陷的物理形态

serial 最差 setup（`routed_setup_internal.rpt`）：

```
Slack  -2.430ns   Requirement 5.000ns
Source       FSM_sequential_core_cs_reg[1]/C
Destination  u_mm_tile_frontend/g_lane[7].g_present.u_mm_tile_ram_act/memory_reg_0/ADDRBWRADDR[9]
Data Path    6.846ns = logic 0.672 (9.8%) + route 6.174 (90.2%)
Logic Levels 4 (CARRY4=2 LUT3=1 LUT6=1)
Clock Skew   0.148ns (DCD 1.899 / SCD 1.769)
```

逐段时延显示问题出在**一条 fo=64 的共享地址网络被拉到 3.403 ns**：

```
SLICE_X83Y46  LUT3/CARRY4            →  net (fo=64) 3.403 ns  →  RAMB36_X4Y3
u_mm_tile_frontend/g_lane[7].g_present.u_mm_tile_ram_act/memory_reg_3_2[5]
```

驱动实例位于 `SLICE_X83`，终点 RAM 在 `RAMB36_X4`，横向跨度约 79 列；snapshot 版形态相同
（`SLICE_X98Y34 → RAMB36_X8Y6`，该跳 3.263 ns）。

修前同一设计的最差 setup 只有 4.200–4.223 ns，且走线 4.019 ns 分布在**不同**网络上
（组内 `rd_row_q → u_mm_tile_ram_weight` 地址），不存在单条 3 ns 级共享网络。

---

## 六、失败端点构成

`routed_setup_endpoints.tsv`（本次全部列出，未截断）：

| 配置 | 总数 | frontend IA 地址 | `g_row_drain` | `u_v2_pe_array` |
| --- | ---: | ---: | ---: | ---: |
| serial | 1,458 | 759 | 647 | 52（`out_*_vec` 8、`g_vector_shift` 42、其他 2） |
| snapshot | 10,085 | 743 | 349 | **8,993** |

按起点归并：

| 起点 | serial | snapshot | 含义 |
| --- | ---: | ---: | --- |
| `FSM_sequential_core_cs_reg[1]/C` | 753 | 6,415 | 核状态机，扇出 86k |
| `u_drain_active/C` | — | 2,713 | 排空有效位 |
| `partial_pending_reg/C` | — | 517 | 部分和挂起位 |
| `cfg_col[7]` | 312 | 116 | 配置列总线 |
| `g_row_drain…/read_group_reg[*]` | 263 | 104 | 读组指针 |

**setup 失败已从「一个 hold 缺口」扩散为「核状态机 + 排空控制 + 配置总线」的全域问题**，
这是修复前（serial 0 条 setup 失败）完全没有的形态。

---

## 七、快照银行的追加剧退化

修前四份 `snapshot_{setup,hold}_{to,from}_bank.rpt` **全部 0 违例**；本次：

| 报告 | 修前 | 本次 |
| --- | ---: | ---: |
| `snapshot_setup_to_bank.rpt` | 0 | **20**（最差 −1.311） |
| `snapshot_setup_from_bank.rpt` | 0 | 0 |
| `snapshot_hold_to_bank.rpt` | 0 | 0 |
| `snapshot_hold_from_bank.rpt` | 0 | 0 |

最差一条同样是那条 FSM 扇出：

```
Slack -1.311ns
Source       FSM_sequential_core_cs_reg[1]/C
Destination  u_v2_pe_array/g_pair[1].g_pack[231].g_row_wire[0].g_col_wire[2].drain_q_reg[10]/D
Data Path    6.456ns (logic 0.388 / route 6.068, 94.0% 走线)
```

`matched_drain_registers` 仍为 **32768**，快照 FF 数量与修前一致（util 中 FF 110,980 vs 111,012，
差 −32，来自本轮 E4 复制与复位改接）。所以银行退化不是银行结构变化，而是共用那条被拉长的 FSM 分发网络。

---

## 八、`--postroute-opt` 的行为

| 配置 | 阶段 | WNS | setup 失败 | WHS | THS | hold 失败 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| serial | `baseline` | −2.430 | 1,458 | +0.033 | 0.000 | 0 |
| serial | `postopt` | **−1.248** | **1,303** | +0.033 | 0.000 | 0 |
| snapshot | `baseline` | −2.514 | 10,085 | −1.410 | −1.415 | 2 |
| snapshot | `postopt` | **−2.637** | 9,791 | **−1.142** | **−11.305** | **13** |

- serial：`ExploreWithHoldFix` 把 −2.430 收到 −1.248（仍失败 1,303 条），hold 保持 0。
- snapshot：setup 反而更差（−2.514 → −2.637），hold 条数从 2 涨到 13、THS 从 −1.415 恶化到 −11.305。
  最差 hold 从 `rst → drain_done_reg/D`（−1.410）换成 `compute_bank[3] → …/ADDRBWRADDR[7]`（−1.142）——
  **同一批前端 RAM 地址网络**，与 setup 失败端点重合，典型 setup/hold 对冲。

---

## 九、已确定与仍未确定

| 项 | 状态 | 依据 |
| --- | --- | --- |
| hold 修复有效（64→0 / 65→2） | **已确定** | `routed_timing.rpt` WHS/失败数、`routed_hold_internal/output.rpt` 均 0 |
| setup 塌陷发生在 `route_design` | **已确定** | physopt −0.003 / 4 → routed −2.430 / 1,458 |
| 约束抬高了输入 hold 要求 | **已确定** | DCD 0.537 → 1.567–1.899；`HD.CLK_SRC` 告警 6→0 |
| 布线器为修 hold 拉长了 setup 网络 | **推断** | 布线时长 15.2×、单网 3.403 ns、失败起点集中在 FSM 分发；未做「固定 hold 让网络自由布线」的对照 |
| RTL 改动（act_we 四支路、复位上 R 脚、E4 复制）本身有害 | **未证实，倾向否定** | 布局阶段 serial 反而更好（held 修前 0 → 修后 140，但 physopt 已回到 4）；资源几乎不变（LUT −7 / FF +186） |
| 快照版资源代价变化 | 已确定 | FF 111,012 → 110,980；LUT 80,133 → 80,247；BRAM/DSP 不变 |

---

## 十、下一步候选（均未执行）

1. **板级寄存入口**：`3f25e4e` 已新增 `--registered-window-serial|--registered-window-snapshot`
   （`run_route.sh` 第 28 行分支）。板级有真实收发寄存器，`HD.CLK_SRC` 才在正确上下文生效。
2. **单变量回退**：只撤掉 `route.tcl` 里追加的 `set_property HD.CLK_SRC …`，保留 RTL 修复重跑。
   若 setup 回到 +0.017 而 hold 缺口重现，即证明矛盾来自「时钟插入 + 零保持预算」。
3. **补输入保持预算**：在 `core_ooc.xdc.in` 给输入加正的 `set_input_delay -min`。这会改变 OOC 合同语义，
   必须同步更新 `v2/impl/README.md` 与 `docs/INTERFACE.md` 的表述。

以上任一项都需要改 `v2/impl`，**本证据目录不含任何仓库文件修改**。

---

## 十一、文件清单

### `serial/`（37 文件，含 `postroute/` 10 个）

`config.txt`、`core_ooc.xdc`、`source_revision.txt`、`stage.txt`、`summary.csv`、`timing_overview.txt`、
`route_status.rpt`、`routed_timing.rpt`、`routed_util.rpt`、`routed_hierarchy.rpt`、`routed_fanout.rpt`、
`routed_drc.rpt`、`routed_setup_endpoints.tsv`、`routed_setup_{input,internal,output}.rpt`、
`routed_hold_{input,internal,output}.rpt`、`opt_*`、`placed_*`、`physopt_*`、`postroute_vivado.log`、
`postroute/`（10 文件）。

### `snapshot/`（42 文件，含 `postroute/` 10 个）

结构同上，另含 `snapshot_bank.txt`（`matched_drain_registers=32768`）与
`snapshot_{setup,hold}_{to,from}_bank.rpt` 四份。

**未提交**：`v2_gemm_core_routed.dcp`（62–72 MB）、`v2_gemm_core_physopt.dcp`、`vivado.log`、
`timing_evidence.tar.gz`、`synth_hierarchy.rpt`。DCP 按约定从不入库。

全部 79 个归档文件均 `cmp` 逐字节校验与 `build/` 一致（serial 37 + snapshot 42，BAD=0）。

---

## 十二、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only
source /usr/share/Modules/init/bash
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh

bash v2/scripts/route_standalone_core.sh --window-serial   --postroute-opt build/gate-serial-200m-<rev>
bash v2/scripts/route_standalone_core.sh --window-snapshot --postroute-opt build/gate-snapshot-200m-<rev>
```

脚本在 `stage.txt=routed_timing_failed` 时自动跑一轮 `ExploreWithHoldFix`，两种情形退出码都是 **1**；
应读 `summary.csv` 与 `postroute/summary.csv` 判断结果，而不是看退出码。
