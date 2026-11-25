# soft16 完整 Phase P 回放与带宽扫描（`5303e3a`）

EN: Measured soft16 end-to-end result on the full 560-tile Phase P workload, the
    seven-point input-bandwidth sweep, and the core-only OOC implementation that
    the power step requires. Files are unedited tool output.
CN: soft16 在完整 560 tile Phase P 工作负载上的端到端实测、七点输入带宽扫描，
    以及功耗步骤所需的 core-only OOC 实现。文件为工具原始输出。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 完整回放 | **PASS**：560 tile、1,024,000 有效输出、2,240 次 drain，dense 与 skip 逐拍核对全部通过 |
| **端到端加速比** | **1.79020×**（1,794,961 / 1,002,657 周期） |
| 带宽扫描 | **14 点全部通过**；32 / 64 / 128 GB/s 三档周期与计数逐位相同 |
| 吞吐饱和值 | dense **82.15 GMAC/s**，skip **147.07 GMAC/s** |
| PE 利用率饱和值 | dense **89.85 %**，skip **80.43 %** |
| 延迟饱和值 | dense **8.9748 ms**，skip **5.0133 ms** |
| core-only OOC 布线 | **未收敛**：setup WNS **−0.022 ns**（1 个端点），hold WHS **−0.761 ns**（6,749 个端点） |
| 功耗步骤 | **失败**：`power.tcl` 的设计名检查与 `open_checkpoint` 实际行为不兼容（见下文） |

**加速比由 row32 原配置的 1.8992× 变为 soft16 的 1.79020×**，下降 0.109。原因是 soft16 每个
输出 tile 排出四次（2,240 次 drain，原配置 560 次），排出周期总量由 39,760 增至 159,040
（4 倍），而计算周期因跳过而减少不足以抵消。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@5303e3a` |
| 输入 | `build/phasep-full-96l85t12`（`expert.layers.0.mlp.gate_proj`，M=50 K=720 N=2048） |
| 派生参数 | BG50、seed 42；`measured_skip_fraction` 目标 0.50，`achieved_skip_fraction=0.5` |
| 阵列 | P=8、C=256、K_MAX=768、row32 L32、`RESIDENT_TILES=2`、`V2_SOFT16_PLANE` |
| 时钟 | 200 MHz（5 ns） |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9 |
| 工具 | Vivado / XSim v2018.3（OOC 布线） |
| 主机 | gpupro6000c |

命令：

```bash
python3 v2/sim/soft16/measure.py full  build/phasep-full-96l85t12 build/soft16-full
python3 v2/sim/soft16/measure.py sweep build/phasep-full-96l85t12 build/soft16-bw
bash    v2/scripts/run_route.sh --soft16-core build/soft16-ooc
python3 v2/sim/soft16/measure.py power build/soft16-bw \
          --core-dcp build/soft16-ooc/v2_gemm_core_routed.dcp   # 失败
```

## 输入校验

`workload.json` 记录：

| 项 | 值 |
| --- | --- |
| `tiles` / `k` | 560 / 720 |
| `issues`（dense, skip） | 1,612,800 / 806,400 |
| `effective_macs` | 737,280,000 |
| **`checked_previous_outputs`** | **true** |
| `input_variant` | `synthetic_bg_zeroed` |
| `sha256` | `act.mem` / `weight.mem` / `plane.mem` 三项均记录 |

`checked_previous_outputs=true` 表示 Python 参考模型已把 560 个 tile 全部坐标的四平面
加权和与旧版已验证的 `rtl_outputs.mem` 逐位比对通过（`make_reference` 的 `previous`
分支），因此四个平面按 1/4/16/64 求和与原始 A8×W4 点积一致。

## 完整回放结果（`metrics_full.csv`）

| 指标 | dense | skip |
| --- | ---: | ---: |
| `cycles` | 1,794,961 | **1,002,657** |
| `latency_ms` | 8.974805 | 5.013285 |
| `issues` | 1,612,800 | 806,400 |
| `compute_cycles` | 1,635,200 | 842,896 |
| `drain_cycles` | 159,040 | 159,040 |
| `load_only_cycles` | 720 | 720 |
| `control_cycles` | 1 | 1 |
| `load_compute_overlap` | 1,632,280 | 841,386 |
| `load_drain_overlap` | 158,756 | 158,756 |
| `input_rows` | 403,200 | 403,200 |
| `output_beats` | 143,360 | 143,360 |
| `pe_util_pct` | 89.8515 | 80.4263 |
| `throughput_gmac_s` | 82.1500 | 147.0652 |
| **`speedup_vs_dense`** | 1.0 | **1.7902044268378918** |

四项互斥周期相加与端到端一致：dense 1,635,200 + 159,040 + 720 + 1 = 1,794,961；
skip 842,896 + 159,040 + 720 + 1 = 1,002,657。

两种模式的 `drain_cycles` 与 `input_rows` 完全相同（159,040 / 403,200），符合"每块只装载
一次、四个平面各排出一次"的协议；差异全部来自 `compute_cycles`（1,635,200 → 842,896）。

## 带宽扫描（`metrics_sweep.csv`）

| GB/s | dense 周期 | skip 周期 | **加速比** | dense 延迟 ms | skip 延迟 ms | dense GMAC/s | skip GMAC/s | dense PE % | skip PE % |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | 5,486,725 | 5,485,315 | **1.00026** | 27.4336 | 27.4266 | 26.88 | 26.88 | 29.39 | 14.70 |
| 4 | 2,744,965 | 2,743,555 | **1.00051** | 13.7248 | 13.7178 | 53.72 | 53.75 | 58.75 | 29.39 |
| 8 | 1,796,689 | 1,372,675 | **1.30890** | 8.9834 | 6.8634 | 82.07 | 107.42 | 89.77 | 58.75 |
| 16 | 1,795,465 | 1,003,161 | **1.78981** | 8.9773 | 5.0158 | 82.13 | 146.99 | 89.83 | 80.39 |
| 32 | 1,794,961 | 1,002,657 | **1.79020** | 8.9748 | 5.0133 | 82.15 | 147.07 | 89.85 | 80.43 |
| 64 | 1,794,961 | 1,002,657 | **1.79020** | 8.9748 | 5.0133 | 82.15 | 147.07 | 89.85 | 80.43 |
| 128 | 1,794,961 | 1,002,657 | **1.79020** | 8.9748 | 5.0133 | 82.15 | 147.07 | 89.85 | 80.43 |

关键读数：

- **32 / 64 / 128 GB/s 三档逐位相同**，脚本的饱和一致性检查通过。200 MHz 下每拍最多接收
  136 B，物理上限 27.2 GB/s，因此 32 GB/s 以上不再有任何节流。
- **拐点在 8→16 GB/s**：加速比由 1.3089 升至 1.7898，dense 的 `load_only_cycles` 由
  2,448 降到 1,224。
- **低带宽时跳过优势被带宽吃掉**：2 GB/s 只有 1.0003×、4 GB/s 1.0005×。原因是两种模式的
  装载量完全相同（403,200 行），bandwidth-bound 时谁也算不快。
- dense 的 `compute_cycles` 在所有带宽下恒为 1,635,200，skip 恒为 842,896，说明带宽只影响
  装载等待，不影响计算本身。

## 图表

`sweep` 生成三幅双折线 SVG（横轴为 2 的幂带宽，dense 与 skip 各一条）：

| 文件 | 纵轴 |
| --- | --- |
| `latency_ms.svg` | 端到端延迟（ms） |
| `pe_util_pct.svg` | PE 发射利用率（%） |
| `throughput_gmac_s.svg` | 有效吞吐（GMAC/s） |

第四幅 `core_dynamic_w.svg` 与 `power.csv` 未生成，因功耗步骤失败（见下节）。

## core-only OOC 实现（`ooc_summary.csv`）

```
8,256,768,5.000,340,100211,0,-0.022,-0.022,1,-0.761,-3267.669,6749,1.732,0
```

| 项 | 结果 |
| --- | --- |
| 布线 | 100,211 / 100,211 全通，0 路由错误 |
| setup | **未通过**：WNS −0.022 ns，TNS −0.022，**1 个失败端点** |
| hold | **未通过**：WHS −0.761 ns，THS −3,267.669，**6,749 个失败端点** |
| 脉冲宽度 | 通过：WPWS +1.732 ns，0 个失败端点 |

分阶段：

| 阶段 | WNS | TNS | setup 失败 | WHS | THS | hold 失败 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.757 | 0.000 | 0 | −0.761 | −4,183.690 | 42,843 |
| `placed_timing.rpt` | −0.209 | −0.209 | 1 | −0.761 | −4,078.752 | 26,043 |
| `physopt_timing.rpt` | +0.009 | 0.000 | 0 | −0.761 | −4,079.359 | 26,045 |
| `routed_timing.rpt` | **−0.022** | −0.022 | **1** | **−0.761** | −3,267.669 | **6,749** |

两条违例的性质不同：

**setup 只差 1 个端点、−0.022 ns**，路径形状与板级版本一致：

```
Source:      u_mm_tile_frontend/g_lane[7].g_present.u_mm_tile_ram_act/memory_reg_2/CLKBWRCLK
Destination: u_mm_tile_frontend/remaining_q_reg[7]/D
数据路径 4.794 ns = 逻辑 2.015 ns（5 级：LUT5 + LUT6×4）+ 布线 2.779 ns（58.0%）
```

`routed_setup_endpoints.tsv` 仅有此 1 行。

**hold 全部来自裸输入端口**，例如最差一条：

```
Source:      cfg_col[0]   (input port clocked by core_clk)
Destination: g_row_drain.u_row_drain/g_lane[0].scales_reg_0_7_0_5/RAMA/WADR0
数据路径 0.510 ns（逻辑 0 级，全部走线）
Input Delay: 0.000 ns；Clock Path Skew: 0.537 ns
```

`core_ooc.xdc` 对全部输入用 `set_input_delay -min 0.000`，端口自身不带保持时间预算，
因此 `cfg_col`、`weight_addr` 等直接进 RAM 写地址的路径在 fast corner 上无法满足
0 ns 保持要求。这是 OOC 端口预算的已知性质，不是内部结构缺陷。6,749 个端点分布在
`routed_hold_input.rpt` 中，`routed_hold_internal.rpt` 的违例条数为 0。

**因此该 OOC 网表不能用于"时序已收敛"的功耗报告**，只能作为功能性 SAIF 来源，且必须在
报告中同时标注上表的 −0.022 / −0.761。

## 功耗步骤失败（`power_export_error.log`）

执行

```bash
python3 v2/sim/soft16/measure.py power build/soft16-bw \
  --core-dcp build/soft16-ooc/v2_gemm_core_routed.dcp
```

在第一步导出网表时就失败：

```
invoked from within
"if {[get_property NAME [current_design]] ne "v2_gemm_core"} {
    error "Expected a core-only v2_gemm_core routed checkpoint"
}"
    (file "/home/lfwang/lrn/chipds/v2/sim/bandwidth/power.tcl" line 3)
```

用独立只读探针检查同一个 DCP，`open_checkpoint` 之后：

```
DESIGN_NAME=checkpoint_v2_gemm_core_routed
PART=xc7vx690tffg1761-2
CLOCKS=core_clk
CLK_PERIOD=5.000
ALL_CLOCKS=core_clk
```

即 Vivado 把设计名设为 `checkpoint_<文件名>`，`v2_gemm_core` 的严格相等判断永不成立，
`power.tcl` 第 3 行必然报错。时钟检查（唯一 `core_clk`、5.000 ns）本身是通过的。

这是脚本与 `open_checkpoint` 行为不兼容，与 RTL、布线结果无关。**本目录未修改任何仓库
文件**，只记录现象。功耗数值因此尚未获得。

## 与 row32 原配置的对比

| 指标 | `908528d` row32 原配置（`v2_buffered_registered`） | `817a8c7` soft16 板级 | `5303e3a` soft16 |
| --- | ---: | ---: | ---: |
| 5 ns 板级 WNS | +0.005 | +0.152 | 未重测 |
| 5 ns setup 失败 | 0 | 0 | 未重测 |
| BRAM tile | 749 | 320 | — |
| DSP48E1 | 2,388 | 340 | — |
| **端到端加速比** | **1.899184** | — | **1.79020** |
| drain 次数（560 tile） | 560 | 2,240 | 2,240 |
| 排出周期总量 | 39,760 | 159,040 | 159,040 |

加速比由 1.8992 降到 1.7902，损失 5.7 %，直接来自"每 tile 排出四次"的结构性代价。

## 文件

| 文件 | 内容 |
| --- | --- |
| `metrics_full.csv` | 完整回放的两行（dense / skip），含全部周期分解 |
| `metrics_sweep.csv` | 七点带宽 × 两模式共 14 行 |
| `workload.json` | 输入清单、issue 数、有效 MAC 数、三项 sha256、`checked_previous_outputs` |
| `console_full.log` / `console_sweep.log` | 两次测量的完整标准输出 |
| `latency_ms.svg` / `pe_util_pct.svg` / `throughput_gmac_s.svg` | 三幅双折线图 |
| `ooc_summary.csv` / `ooc_config.txt` / `core_ooc.xdc` | core-only OOC 的结果、参数与约束原文 |
| `ooc_opt_timing.rpt` … `ooc_routed_timing.rpt` | 四阶段时序摘要 |
| `ooc_routed_util.rpt` | 布线后资源 |
| `ooc_routed_setup_endpoints.tsv` | 唯一的负 setup 端点 |
| `ooc_routed_setup_internal.rpt` / `ooc_routed_hold_input.rpt` | 最差路径分组 |
| `ooc_routed_drc.rpt` / `ooc_route_status.rpt` | DRC 与布线状态 |
| `ooc_vivado.log` | OOC 布线的完整工具日志 |
| `power_export_error.log` / `console_power.log` | 功耗步骤的失败输出 |

检查点与仿真二进制未提交（`v2_gemm_core_routed.dcp` 54 MB、`build/soft16-bw` 113 MB、
`build/soft16-full` 110 MB）。

## 相关目录

- `../vivado_p8_c256_k768_5ns_soft16_817a8c7/` — 同 RTL 谱系的板级 5 ns 布线（WNS +0.152）
- `../vivado_p8_c256_k768_5ns_soft16_151e9e9/` — soft16 首个版本的失败记录（WNS −1.545）
- `../phasep_row32_bg50_1722bbf/` — row32 原配置的同一输入回放（1.899184×）
- `../vivado_p8_c256_k768_5ns_row32_serpentine_908528d/` — row32 原配置的板级 5 ns 布线
