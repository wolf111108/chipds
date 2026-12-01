# 128 B IA 写口裸核的 200 MHz 布线：双 ACC 快照 setup 未闭合，hold 缺口与快照无关（`9ca27d5`）

> 记录时间：2026-12-01 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`9ca27d5`** `feat/v2-minimal-sparse-gemm`
> 脚本：`v2/scripts/route_standalone_core.sh --window-snapshot|--window-serial --postroute-opt`
> 前序：[`soft16_l64_a4d9244`](../soft16_l64_a4d9244/README.md)（宽 IA 写口之前的窄口板级 5 ns）、
> [`gate_acc_snapshot_6a37d3b`](../gate_acc_snapshot_6a37d3b/README.md)（快照的功能回放，未综合）

---

## 结论先行

**两个配置都完整布通，但都没有在 5 ns 下闭合。双 ACC 快照版的缺口是 4 个 setup 端点（优化后 1 个）；
两种配置的 hold 缺口完全相同，都是 64 条输入端口路径。**

| 指标 | `--window-serial`（单 ACC 对照） | `--window-snapshot`（双 ACC 快照） |
| --- | ---: | ---: |
| `stage.txt` | `routed_timing_failed` | `routed_timing_failed` |
| WNS / setup 失败（首次布线） | **+0.017 / 0** | **−0.041 / 4** |
| TNS | 0.000 | −0.078 |
| WHS / hold 失败（首次布线） | **−0.436 / 64** | **−0.436 / 65** |
| THS | −27.917 | −28.331 |
| WPWS / 脉宽失败 | 1.732 / 0 | 1.732 / 0 |
| 可布网络 / 已布通 | 115,073 / 115,073 | 147,698 / 147,698 |
| 路由错误 | **0** | **0** |
| DRC error | 0 | 0 |
| 优化后 WNS / setup 失败 | +0.017 / 0（无变化） | **−0.010 / 1** |
| 优化后 WHS / hold 失败 | −0.436 / 64（无变化） | −0.436 / **64** |
| Slice LUTs | 66,189（15.28 %） | 80,133（18.50 %） |
| Slice Registers | 77,892（8.99 %） | 111,012（12.81 %） |
| Block RAM Tile | 320（21.77 %） | 320（21.77 %） |
| DSP48E1 | 340（9.44 %） | 340（9.44 %） |

四条可以直接引用的事实：

1. **hold 缺口不来自快照**。两种配置的最差 hold 都是
   `act_we` → `u_mm_tile_frontend/g_lane[0].g_present.u_mm_tile_ram_act/memory_reg_0/ENARDEN`
   的 **−0.436 ns**，数据通路 0.510 ns **全是走线（逻辑 0.000 ns、0 级）**。
   根因是该 DCP 的 `core_ooc.xdc` 对全部输入用 `set_input_delay -min 0.000`，端口没有保持预算。
   它和 `a4d9244` 记录的 −0.761 是同一类缺口但**不是同一条路径**（那次最差是
   `cfg_col[0]` → `scales_reg` 的 RAMD32 `WADR0`，本轮是 `act_we` → RAM `ENARDEN`），
   两者数值不同来自终点单元类型、时钟插入与不确定度设置，不是 RTL 结构差异。
2. **快照寄存器银行自己不在关键路径上**。`snapshot_{setup,hold}_{to,from}_bank.rpt` 四份报告
   在**布线后和优化后都是 0 违例**；按综合名匹配到的快照触发器数 `matched_drain_registers=32768`，
   与 `6a37d3b` 文档里「按 8×256 PE 推算约 +32,768 FF」的估算一致。
3. **快照的代价是资源 + 控制分发**。相对单 ACC：LUT +13,944（+21.1 %）、FF +33,120（+42.5 %）、
   可布网络 +32,625；BRAM / DSP 不变。新增的 4 个 setup 违例中有 3 个终点是
   `valid_e5` / `clear_e5` / `drain_active` 这类**复位与有效控制**寄存器。
4. **`--postroute-opt` 对 hold 无效**。一轮 `ExploreWithHoldFix` 只把快照版
   `out_ready` 那条 −0.414 ns 清掉（65 → 64），64 条 `act_we` 一条未动（−0.436 不变），
   代价是把 setup 最差路径换成插入的 LUT1 缓冲链（−0.041 → −0.010，失败端点 4 → 1）。

**引用限制**：本目录的 DCP **不能宣称时序闭合**，也不能据此宣称「快照版在 200 MHz 可运行」。
需要分别给出 setup 与 hold 两个数字（见上表），或先修接口预算后再测。

---

## 一、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `9ca27d5`（`source_revision.txt`，无未提交的 `v2/rtl`、`v2/impl`、`v2/scripts` 改动） |
| 顶层 | `v2_gemm_core` |
| generics | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2 IA_WINDOW_WRITE=1` |
| 宏定义 | 公共：`V2_SOFT16_PLANE V2_BARE_L64_WRITE_BUFFERS`；快照版额外 `V2_ACC_SNAPSHOT` |
| 时钟 | 5.000 ns（200 MHz），`set_clock_uncertainty 0.200` |
| OOC 端口延迟 | max 1.000 ns / min 0.000 ns（`core_ooc.xdc`，已随证据归档） |
| 实现脚本 | `v2/impl/route.tcl`、`v2/impl/setup_endpoints.tcl`；快照版额外 `v2/impl/report_snapshot_paths.tcl` |
| 工具 | Vivado v2018.3 build 2405991 |
| 主机 | `gpupro6000c` |
| 墙钟 | 快照 02:42:28 → 03:06（约 24 min，含 postroute）；单 ACC 03:06:53 → 03:25（约 19 min） |

两次运行共用同一份 RTL 文件列表（12 个源文件 + 2 个共享缓冲模块），唯一差别是
`window_profile`（`serial` / `snapshot`）与对应的宏。

---

## 二、首次布线结果

两组 `stage.txt` 均为 `routed_timing_failed`，脚本按设计返回 1（因此 `--postroute-opt` 触发了补救轮），
但**布线本身是完整的**：

| 项 | 单 ACC | 双 ACC 快照 |
| --- | ---: | ---: |
| 逻辑网络 | 246,254 | 276,857 |
| 需要布线的网络 | 115,073 | 147,698 |
| 已布通 | 115,073 | 147,698 |
| 布线错误 | 0 | 0 |

`routed_setup_endpoints.tsv` 在单 ACC 版**只有表头**（0 个 setup 失败端点）；
快照版 4 行，见第四节。

DRC 无 error。警告/建议共 **1,020**（快照）与 **1,022**（单 ACC）：

| 规则 | 单 ACC | 双 ACC 快照 |
| --- | ---: | ---: |
| `CFGBVS-1`（缺配置电压属性） | 1 | 1 |
| `DPIP-1`（输入未流水） | 680 | 678 |
| `RTSTAT-10`（无负载网络） | 1 | 1 |
| `AVAL-4`（DSP 端口连常值） | 340 | 340 |

---

## 三、`--postroute-opt` 的补救轮

补救轮从首次布线的 routed DCP 重开，跑一次 `phys_opt_design -directive ExploreWithHoldFix`
（`postroute/config.txt`：`source_dcp=…/gate-snapshot-200m/v2_gemm_core_routed.dcp`）。

| 阶段 | 配置 | WNS | TNS | setup 失败 | WHS | THS | hold 失败 | 可布 / 已布通 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `baseline` | 单 ACC | +0.017 | 0.000 | 0 | −0.436 | −27.917 | 64 | 115,073 / 115,073 |
| `postopt` | 单 ACC | +0.017 | 0.000 | 0 | −0.436 | −27.917 | 64 | 115,073 / 115,073 |
| `baseline` | 双 ACC | −0.041 | −0.078 | 4 | −0.436 | −28.331 | 65 | 147,698 / 147,698 |
| `postopt` | 双 ACC | **−0.010** | **−0.010** | **1** | −0.436 | **−27.917** | **64** | 147,700 / 147,700 |

- 单 ACC 版 **逐项不变**（它 setup 已通过，hold 缺口又不在核内可修范围）。
- 双 ACC 版的 `postopt` 与单 ACC 版的 `baseline` 在 **WHS / THS / hold 失败 / WPWS 上完全相同**
  （−0.436 / −27.917 / 64 / 1.732），说明补救后两配置的 hold 侧已经收敛到同一组 `act_we` 路径。
- 资源变化：快照版 Slice LUT 80,133 → **80,135**（+2，即插入的 LUT1），寄存器 / BRAM / DSP 不变。

---

## 四、setup 违例明细（快照版，首次布线）

`routed_setup_endpoints.tsv` 四行，**TNS −0.078 恰为这四条 slack 之和**
（0.041 + 0.026 + 0.006 + 0.005 = 0.078），无遗漏端点：

| slack | 起点 | 终点 |
| ---: | --- | --- |
| **−0.041** | `u_v2_pe_array/valid_q_reg[3]/C` | `u_v2_pe_array/g_pair[2].g_pack[63].u_cluster/valid_e5_reg/D` |
| −0.026 | `rst`（输入端口） | `u_v2_pe_array/g_pair[3].g_pack[39].u_cluster/clear_e5_reg/D` |
| −0.006 | `u_mm_tile_frontend/remaining_q_reg[7]/C` | `u_mm_tile_frontend/g_w_pipeline.g_weight_group[7].rd_row_q_reg[10]/D` |
| −0.005 | `FSM_sequential_core_cs_reg[0]_replica/C` | `u_mm_tile_frontend/g_lane[7].g_present.u_mm_tile_ram_act/memory_reg_1/ADDRBWRADDR[13]` |

最差一条的数据通路 **4.760 ns = 逻辑 0.223（4.7 %） + 走线 4.537（95.3 %）**，
即**布线主导**，不是逻辑级数问题。

四条终点里有三条属于「有效 / 清零 / 复位」控制接收端，只有一条是 BRAM 地址。
这与快照版新增 32,768 个 `drain_q` 后控制分发扇出与布局压力上升的预期方向一致
（`routed_fanout.rpt` 中 1,007 扇出的 LUT6 网络全部是 `drain_q[15]_i_*_n_0` 这一类新增网络）。

补救后的唯一 setup 违例换成：

```
Slack (VIOLATED) : -0.010ns
Source:      rst (input port)
Destination: drain_active_reg/D
Data Path:   4.191ns (logic 0.348 / route 3.843), Logic Levels 8 (LUT1=7 LUT6=1)
```

7 个 LUT1 就是 `ExploreWithHoldFix` 插入的保持缓冲（`u_state_reset/g_stage[*].u_buffer`），
**剩余 10 ps 是补救动作自身的开销**，不是新的 RTL 结构路径。

单 ACC 版最差 setup（通过）：

```
Slack (MET) : +0.017ns
Source:      u_mm_tile_frontend/g_w_pipeline.g_weight_group[7].rd_row_q_reg[3]/C
Destination: u_mm_tile_frontend/g_w_pipeline.g_weight_group[7].u_mm_tile_ram_weight/memory_reg_24/ADDRBWRADDR[5]
Data Path:   4.223ns (logic 0.204 / route 4.019, 95.2 % 走线)
```

即两个版本的 setup 都是**组内地址寄存器 → 本组 BRAM** 或**控制扇出**类长走线，
与 `a4d9244` 记录的「组内核内地址路径」同型。

---

## 五、hold 违例明细

`routed_hold_internal.rpt` 与 `routed_hold_output.rpt` 在两组中**都是 0 违例**。
全部违例都在 `routed_hold_input.rpt`（报告只打印前 20 条，全为 `act_we`），
完整端点表在 `postroute/baseline_hold.tsv`（65 行）与 `postroute/postopt_hold.tsv`（64 行）。

| 配置 | 条数 | slack | 起点 | 终点 |
| --- | ---: | ---: | --- | --- |
| 单 ACC | 64 | −0.436 | `act_we` | `u_mm_tile_frontend/g_lane[0..15].g_present.u_mm_tile_ram_act/memory_reg_{0..3}/ENARDEN` |
| 双 ACC（首次） | 64 | −0.436 | 同上 | 同上 |
| 双 ACC（首次，额外 1 条） | 1 | −0.414 | `out_ready` | `drain_active_reg/D` |
| 双 ACC（优化后） | 64 | −0.436 | 同上 | 同上 |

构成是 **16 个 lane × 4 个 memory_reg bank = 64**，每条 slack 精确相同（−0.436），
说明是同一个扇出网络 + 同一段 0 级纯走线（0.510 ns）。`out_ready` 那条是唯一被
`ExploreWithHoldFix` 清掉的路径，也解释了 THS 的差值：

$$28.331 - 27.917 = 0.414$$

**为什么修不动**：与 `soft16_core_holdfix_4cf082f` 的结论相同——端口无保持预算（`-min 0.000`）时，
`act_we` 到 RAM `ENARDEN` 的固定开销（RAMD32 保持时间 + 不确定度 + DCD−SCD）远大于 0.510 ns 走线，
把走线降为 0 也不够。`ExploreWithHoldFix` 实测 `WHS Gain = 0.000 ns`，与本节一致。

---

## 六、快照银行专项报告

`v2/impl/report_snapshot_paths.tcl` 按综合名匹配 `drain_q` 触发器（`matched_drain_registers=32768`），
分别报告「进入银行」和「离开银行」的最差路径：

| 报告 | 布线后 | 优化后 |
| --- | ---: | ---: |
| `snapshot_setup_to_bank.rpt` | **0 违例** | **0 违例** |
| `snapshot_setup_from_bank.rpt` | **0 违例** | **0 违例** |
| `snapshot_hold_to_bank.rpt` | **0 违例** | **0 违例** |
| `snapshot_hold_from_bank.rpt` | **0 违例** | **0 违例** |

绑定时间为 `drain_start`、复制来源 `local_sums`、读出终点 `drain_out` 都不构成新的关键路径。
**结论：双 ACC 快照的 5 ns 问题不是「银行本身慢」，而是银行占地带来的布线资源与控制分发代价。**
两份目录分别保留：`snapshot/` 为首次布线，`snapshot/postroute/` 为优化后（另含 `snapshot_bank.txt`）。

---

## 七、资源与规模

| 项 | 单 ACC | 双 ACC 快照 | 差 |
| --- | ---: | ---: | ---: |
| Slice LUTs | 66,189（15.28 %） | 80,133（18.50 %） | +13,944 |
| — LUT as Logic | 62,545 | 76,489 | +13,944 |
| — LUT as Memory | 3,644 | 3,644 | 0 |
| Slice Registers | 77,892（8.99 %） | 111,012（12.81 %） | **+33,120** |
| Block RAM Tile | 320（21.77 %） | 320（21.77 %） | 0 |
| DSP48E1 | 340（9.44 %） | 340（9.44 %） | 0 |
| 可布网络 | 115,073 | 147,698 | +32,625 |
| `TNS Total Endpoints` | 199,235 | 269,178 | +69,943 |

FF 增量中 **32,768** 是 `drain_q` 银行本身，其余 **352** 是控制/状态逻辑。
相对报告里的代码推算（+32,768，约 +39 %），实测为 **+33,120（+42.5 %）**——推算偏低 1.1 %。
`TNS Total Endpoints` 的增量（+69,943）**大于** FF 增量，说明该计数并不等价于触发器数，不应用于推算资源。

---

## 八、自洽校验

| 检查 | 结果 |
| --- | --- |
| 布通完整性 | 115,073 / 115,073 与 147,698 / 147,698，**0 路由错误** |
| `TNS == Σ 4 条 slack` | 0.041 + 0.026 + 0.006 + 0.005 = **0.078** ✓ |
| `THS` 差值等于被清掉的路径 | 28.331 − 27.917 = **0.414** = `out_ready` 那条 ✓ |
| 补救后 hold 失败数与单 ACC 相同 | 64 = 64 ✓ |
| 补救后 WHS / THS / WPWS 与单 ACC 相同 | −0.436 / −27.917 / 1.732 ✓ |
| hold 违例构成 | 16 lane × 4 bank = 64，slack 全为 −0.436 ✓ |
| 快照路径四向报告 | 0 违例 × 4（布线后与优化后各一遍） ✓ |
| 快照 FF 计数与代码推算 | 32,768（匹配名）vs 33,120（util 差），差 352 为控制逻辑 ✓ |
| DRC 分类求和 | 1 + 678 + 1 + 340 = 1,020（快照）；1 + 680 + 1 + 340 = 1,022（单 ACC） ✓ |
| `source_revision.txt` | `9ca27d5`，且 `git status -- v2/rtl v2/impl v2/scripts` 为空 ✓ |
| 原始文件逐字节一致 | 65 个归档文件 `cmp` 与 `build/` 全部相同 |

---

## 九、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| 快照寄存器银行拖慢了 setup | 四份 `snapshot_*_bank.rpt` 在布线后与优化后都是 0 违例 |
| hold 缺口由快照引入 | 单 ACC 版 hold 完全相同的 64 条 `act_we`、相同 −0.436 |
| 布线不完整 / 拥塞导致时序差 | 两组均 100 % 布通、0 路由错误；`placed_congestion.rpt` 与 `routed_drc.rpt` 无 error |
| 补救轮能修 hold | `postopt` WHS 与 64 条 slack 逐位不变，只有 `out_ready` 一条被清掉 |
| 补救后 −0.010 是新的结构路径 | 8 级逻辑中 7 个是插入的 LUT1 缓冲，起点是输入端口 `rst` |
| setup 失败源于逻辑级数 | 最差路径 4.760 ns 中走线 4.537（95.3 %） |
| 双 ACC 的资源代价可以忽略 | 实测 +13,944 LUT / +33,120 FF，FF 增幅 42.5 % |
| 两个 DCP 已经时序闭合 | 两者 `stage.txt` 均为 `routed_timing_failed`，脚本退出码 1 |

---

## 十、与其它实验的关系

| 实验 | 变的东西 | 关键结论 |
| --- | --- | --- |
| [`soft16_l64_a4d9244`](../soft16_l64_a4d9244/README.md) | 窄 IA 写口的板级寄存顶层 | 5 ns 通过：WNS +0.146 / WHS 0.000 |
| [`soft16_l64_ooc_a4d9244`](../soft16_l64_ooc_a4d9244/README.md) | 窄口裸核 OOC | setup +0.005 / hold −0.761（端口无保持预算） |
| [`soft16_core_holdfix_4cf082f`](../soft16_core_holdfix_4cf082f/README.md) | 裸核 hold 补救 | `WHS Gain = 0.000`，setup 转负 |
| [`gate_acc_snapshot_6a37d3b`](../gate_acc_snapshot_6a37d3b/README.md) | 双寄存器功能回放 | drain 与 compute 重叠 8,474 拍，**未综合** |
| **本轮 `9ca27d5`** | 128 B IA 写口 + 双 ACC 综合实现 | **FF +33,120；银行自身 0 违例；setup 未闭合；hold 缺口与快照无关** |

这三轮数字**不能相乘**：`6a37d3b` 的 8,474 拍重叠是功能/周期结果，本轮是硬件实现结果，
两者说明的是不同维度。若要引用「双 ACC 是否值得」，需要同时给出周期收益（1.0512× ~ 1.3976×）
和实现代价（+13,944 LUT / +33,120 FF / 5 ns 未闭合）。

---

## 十一、文件清单

### `snapshot/`（首次布线，31 文件）

| 文件 | 内容 |
| --- | --- |
| `config.txt`、`core_ooc.xdc`、`source_revision.txt`、`stage.txt` | 运行条件（generics、宏、约束、commit、阶段） |
| `summary.csv` | 首次布线的 WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `timing_overview.txt` | 脚本汇总的各组最差路径首行 |
| `route_status.rpt` | 布通计数（147,698 / 147,698，0 错误） |
| `routed_timing.rpt`、`routed_util.rpt`、`routed_hierarchy.rpt`、`routed_fanout.rpt` | 时序汇总、资源、层次与扇出 |
| `routed_{setup,hold}_{input,internal,output}.rpt` | 分类报告（hold 侧违例全在 input） |
| `routed_drc.rpt` | DRC 明细（0 error，1,020 warning/advisory） |
| `routed_setup_endpoints.tsv` | 4 条 setup 失败端点全表 |
| `snapshot_{setup,hold}_{to,from}_bank.rpt`、`snapshot_bank.txt` | 快照银行四向路径（0 违例）与匹配计数 32,768 |
| `postroute_vivado.log` | 补救轮日志 |

### `snapshot/postroute/`（优化后，15 文件）

`summary.csv`（baseline/postopt 两行）、`config.txt`、`{baseline,postopt}_hold.tsv`（65 / 64 行全表）、
`{baseline,postopt}_{route,timing}.rpt`、`postopt_setup.rpt`（唯一 setup 违例）、`postopt_util.rpt`、
以及四份 `snapshot_*_bank.rpt` 与 `snapshot_bank.txt` 的优化后版本。

### `serial/` 与 `serial/postroute/`（30 文件）

结构相同，无 `snapshot_*` 系列。`routed_setup_endpoints.tsv` 只有表头。

**未提交**：`v2_gemm_core_routed.dcp`（62–72 MB）、`v2_gemm_core_physopt.dcp`、
`vivado.log`（1.4 MB）、`timing_evidence.tar.gz`。DCP 按规定从不入库，
需要时用第十二节的命令重跑即可重建。

---

## 十二、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 9ca27d5
source /usr/share/Modules/init/bash
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh

bash v2/scripts/route_standalone_core.sh --window-snapshot --postroute-opt build/gate-snapshot-200m
bash v2/scripts/route_standalone_core.sh --window-serial   --postroute-opt build/gate-serial-200m
```

脚本在 `stage.txt=routed_timing_failed` 时会自动跑一轮 `ExploreWithHoldFix`，
并把首次与补救结果分别写进 `summary.csv` 与 `postroute/summary.csv`；
两种情形下退出码都为 **1**，成功与否应读 `summary.csv` 而不是看退出码。
