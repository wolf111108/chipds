# soft16 64 路 core-only OOC 实现（`a4d9244`）

EN: Raw Vivado reports for the core-only out-of-context implementation of the
    64-lane soft16 configuration. Setup closes with no failing endpoint, hold
    does not close; every hold violator runs from a bare input port into a RAM
    write address. Files are unedited tool output.
CN: 64 路 soft16 配置的 core-only OOC 实现原始报告。setup 无失败端点，hold 未收敛；
    全部 hold 违例都是裸输入端口到 RAM 写地址的路径。文件为工具原始输出。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 布线 | **完成**：107,592 / 107,592 网络全通，0 路由错误 |
| **setup** | **通过**：WNS **+0.005 ns**，TNS 0.000，**0 个失败端点** |
| **hold** | **未通过**：WHS **−0.761 ns**，THS −3,894.186，**7,719 个失败端点** |
| 脉冲宽度 | **通过**：WPWS +1.732 ns，0 个失败端点 |
| `stage.txt` | `routed_timing_failed`（由 hold 造成，setup 已通过） |
| `routed_setup_endpoints.tsv` | 只有表头 |

**本实现不是时序闭合的网表**。它只能作为功能活动的 SAIF 来源；引用任何基于它的功耗
数值时，必须同时标注上表的 setup +0.005 / hold −0.761。

## 用途与边界

该检查点供 `v2/sim/soft16/measure.py power` 生成布线后动态功耗估计。按
`v2/sim/soft16/README.md`：

- 功耗范围为**裸 core**，含核内 IA/W BRAM、稀疏前端、PE 与排出逻辑，不含板级寄存器夹具
- 排除共享 BRAM、器件静态功耗与外部供数
- 矢量驱动的功能网表估计**忽略延时毛刺**
- OOC 为独立布局，需单独检查本次 5 ns 路由和时序
- 每个带宽点用相同输入跑 XSim，逐拍校验输出并比对 RTL 周期，再用同一计时窗口的 SAIF
  估算动态功耗

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@a4d9244` |
| 顶层 | `v2_gemm_core`（`-mode out_of_context`） |
| 参数 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2` |
| 配置开关 | `--soft16-core`（`acc_placement=soft16`） |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `core_clk` 5.000 ns，不确定性 0.200 ns（`core_ooc.xdc`） |
| 端口预算 | 全部输入 `set_input_delay -max 1.000 / -min 0.000`；全部输出 `set_output_delay -max 1.000 / -min 0.000` |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-25 17:47:23–18:02:20（14 分 57 秒） |
| 命令 | `bash v2/scripts/run_route.sh --soft16-core build/soft16-l64-ooc` |

各阶段耗时：`synth_design` 3 分 20 秒、`opt_design` 0 分 50 秒、`place_design`
3 分 40 秒、`phys_opt_design` 0 分 29 秒、`route_design` 4 分 16 秒。

## 分阶段时序

| 阶段 | WNS | TNS | setup 失败 | WHS | THS | hold 失败 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.941 | 0.000 | 0 | −0.761 | −5,541.856 | 56,465 |
| `placed_timing.rpt` | −0.026 | −0.046 | 4 | −0.761 | −4,878.537 | 29,497 |
| `physopt_timing.rpt` | −0.026 | −0.046 | 2 | −0.761 | −4,878.535 | 29,498 |
| `routed_timing.rpt` | **+0.005** | 0.000 | **0** | **−0.761** | −3,894.186 | **7,719** |

`opt_design` 的 setup 裕量最宽（+0.941），布局后掉到 −0.026（4 个失败端点），
`phys_opt` 减到 2 个，布线阶段全部消除并转为 +0.005。WHS 在四个阶段**恒为 −0.761**，
说明这条 hold 违例与布局布线无关，是端口预算决定的量。

## setup：通过

`routed_setup_internal.rpt` 的最差路径为 +0.005 ns：

```
Source:      u_mm_tile_frontend/remaining_q_reg[4]/C   (FDRE)
Destination: u_mm_tile_frontend/g_lane[3].g_present.u_mm_tile_ram_act/
             memory_reg_0/ENBWREN   (RAMB36E1 使能端)
数据路径 4.404 ns = 逻辑 0.811 ns（18.4%）+ 布线 3.593 ns（81.6%）
```

即 IA 存储的读使能分发路径，与板级实现的最差形状一致。`routed_setup_endpoints.tsv`
只有表头，无任何负 slack 端点。

## hold：未通过，全部来自裸输入端口

`routed_hold_input.rpt` 有 20 条违例，`routed_hold_internal.rpt` 与
`routed_hold_output.rpt` 均为 **0** 条。最差一条：

```
Source:      cfg_col[0]   (input port clocked by core_clk)
Destination: g_row_drain.u_row_drain/g_lane[0].scales_reg_0_3_0_5/RAMA/WADR0
             (RAMD32)
数据路径 0.510 ns = 逻辑 0.000 ns（0 级）+ 布线 0.510 ns（100%）
Input Delay: 0.000 ns
时钟偏斜 0.537 ns（DCD 0.537、SCD 0.000、CPR 0.000）
```

`core_ooc.xdc` 对全部输入使用 `set_input_delay -min 0.000`，端口自身不带保持时间预算，
因此 `cfg_col` 这类直接驱动 RAM 写地址的裸端口在 fast corner 上无法满足 0 ns 保持要求。

关键佐证：**该 −0.761 ns 与 32 路版本逐位相同**（见
`../soft16_stream_5303e3a/` 的 32 路 OOC 结果也是 −0.761 / 7,719 级量级），说明它与
排空路数无关，纯粹由端口预算决定。内部 hold 违例为 0，证明时序结构本身是干净的。

若需要真正闭合的 OOC 网表，应在 `core_ooc.xdc` 中为输入端口加入正的
`set_input_delay -min`（模拟上游寄存器的保持预算），而不需要改 RTL。

## 资源

| 资源 | 用量 | 占比 |
| --- | ---: | ---: |
| Slice LUT | 58,667 | 13.54 % |
| Slice Register | 77,818 | 8.98 % |
| Block RAM Tile | 320 | 21.77 % |
| DSP48E1 | 340 | 9.44 % |

与板级 64 路实现（59,860 LUT、83,193 寄存器、320 BRAM、340 DSP）相比，OOC 少了板级
寄存器夹具，因此 LUT −1,193、寄存器 −5,375，BRAM 与 DSP 相同。

DRC（`routed_drc.rpt`）：`Violations found: 1022`，全部为警告或建议，无 error。

## 文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果 |
| `config.txt` / `core_ooc.xdc` | 参数、源码清单与 OOC 约束原文 |
| `stage.txt` | 流程最终阶段（`routed_timing_failed`） |
| `routed_setup_endpoints.tsv` | 负 setup 端点；本版只有表头 |
| `opt_*` / `placed_*` / `physopt_*` / `routed_*` 的 `_timing.rpt`、`_util.rpt` | 各阶段时序与资源 |
| `routed_setup_{internal,input,output}.rpt` | 20 条最差 setup 路径分组 |
| `routed_hold_{internal,input,output}.rpt` | 20 条最差 hold 路径分组 |
| `route_status.rpt` / `routed_drc.rpt` | 布线状态与 DRC |
| `routed_fanout.rpt` / `routed_hierarchy.rpt` / `synth_hierarchy.rpt` | 扇出与层级 |
| `placed_congestion.rpt` | 布局后拥塞 |
| `vivado.log` / `console_ooc.log` | 完整工具日志 |

检查点未提交（`v2_gemm_core_routed.dcp`，60.7 MB）。

## 相关目录

- `../soft16_l64_a4d9244/` — 同源码的七档带宽扫描与板级 5 ns 布线（WNS +0.146，0 失败）
- `../soft16_stream_5303e3a/` — 32 路的 OOC 结果（setup −0.022 / hold −0.761）
- `../vivado_p8_c256_k768_5ns_soft16_817a8c7/` — 32 路的板级 5 ns 布线
