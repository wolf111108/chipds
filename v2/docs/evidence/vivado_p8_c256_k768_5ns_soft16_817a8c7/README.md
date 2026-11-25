# VC709 P8/C256/K768 5 ns 布局布线（soft16 权重流水与分组，`817a8c7`）

EN: Raw Vivado reports for the soft16 plane profile after weight addressing was
    pipelined and the W stores were split into eight 32-channel groups. Setup,
    hold and pulse width all pass: WNS +0.152 ns with no failing endpoint.
    Files are unedited tool output.
CN: 权重读写地址流水化并按 32 通道分成 8 组之后的 soft16 单平面运行原始报告。
    setup、hold、脉宽三项全部通过：WNS +0.152 ns，零失败端点。文件为工具原始
    输出。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 布线 | **完成**：103,744 / 103,744 网络全通，0 路由错误 |
| setup | **通过**：WNS **+0.152 ns**，TNS 0.000，**0 个失败端点** |
| hold | **通过**：WHS 0.000 ns，THS 0.000，0 个失败端点 |
| 脉冲宽度 | **通过**：WPWS +1.732 ns，0 个失败端点 |
| `stage.txt` | **`complete`** |
| `routed_setup_endpoints.tsv` | 只有表头，没有任何负 setup 端点 |
| 定向回归 | **通过**：dense 15,360 / skip 9,979 issues，20 次 drain（与预期一致） |
| 相对上一版 | WNS 从 −1.545 改善 **+1.697 ns**，setup 失败端点从 8,163 降到 **0** |

**soft16 配置的 200 MHz 物理验收在本版取得。** 这是 8 组共 56 个 RAMB36 的 resident
存储结构首次通过 5 ns。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@817a8c7` |
| 顶层 | `v2_resident_registered` |
| 参数 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=32` |
| 配置开关 | `--soft16-plane`（`verilog_define V2_SOFT16_PLANE`，`acc_placement=soft16`） |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `sys_clk_p/n` 差分 5.000 ns，不确定性 0.200 ns（`vc709_registered.xdc`） |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-25 12:44:10–12:58:30（14 分 20 秒） |
| 命令 | `bash v2/scripts/run_route.sh --soft16-plane build/v2r-soft16-817a8c7` |

各阶段耗时：`synth_design` 2 分 54 秒、`opt_design` 0 分 49 秒、`place_design`
3 分 27 秒、`phys_opt_design` 0 分 14 秒、`route_design` 4 分 14 秒。上一版
`route_design` 为 9 分 54 秒，本版失败端点消失后布线时间缩短 58%。

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果：网络数、路由错误、WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `config.txt`、`vc709_registered.xdc` | 工具版本、器件、参数、源码清单与解析后的约束原文 |
| `stage.txt` | 流程最终阶段（`complete`） |
| `routed_setup_endpoints.tsv` | 负 setup 端点的 slack、起点、终点；本版只有表头 |
| `route_status.rpt` | 可布与完整布通网络计数 |
| `opt_*`、`placed_*`、`physopt_*`、`routed_*` 的 `_util.rpt`/`_timing.rpt` | 各阶段资源与时序 |
| `placed_congestion.rpt` | 布局后拥塞窗口与各资源占比 |
| `routed_setup_{internal,input,output,through}.rpt` | 20 条最差 setup 路径分组 |
| `routed_hold_{internal,input,output,through}.rpt` | 20 条最差 hold 路径分组 |
| `routed_drc.rpt`、`routed_fanout.rpt`、`routed_hierarchy.rpt` | DRC、扇出、层级 |
| `synth_hierarchy.rpt` | 综合后层级 |
| `vivado.log` | 完整工具日志（原文件） |
| **`soft16_directed_regression.log`** | `python3 v2/sim/soft16/run.py --sim vcs` 的完整输出（通过） |

布线后检查点未提交（`v2_resident_registered_routed.dcp`，56 MB）。

## 原文摘要（不作为结论替代）

`summary.csv`：

```
8,256,768,5.000,340,103744,0,0.152,0.0,0,0.0,0.0,0,1.732,0
```

`route_status.rpt`：`# of routable nets` 与 `# of fully routed nets` 同为
103,744，`# of nets with routing errors` 为 0。

`routed_setup_endpoints.tsv` 全文：

```
slack_ns        startpoint      endpoint
```

即布线后不存在任何 slack 为负的 setup 端点。

定向回归（`soft16_directed_regression.log`）：

```
PASS soft16 tiles=5 drains=20 issues=15360 overlapping_writes=2226
PASS soft16 tiles=5 drains=20 issues=9979 overlapping_writes=1838
```

`drains=20`、`issues` 分别为 15,360 与 9,979，与上游预期完全一致。`overlapping_writes`
为装载与计算并行的拍数；读侧加一级流水后相位整体平移一拍，该计数由上一版的
2,227 / 1,842 微调为 2,226 / 1,838，不影响功能断言（四平面 ACC32 与 FP32 逐拍比对、
`drains == 4×tiles`、issue 总数）。

## 分阶段时序

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.803 | 0.000 | 0 | −0.254 | 130,572 | 1.732 |
| `placed_timing.rpt` | **+0.115** | 0.000 | **0** | −0.386 | 25,664 | 1.732 |
| `physopt_timing.rpt` | +0.115 | 0.000 | 0 | −0.386 | 25,664 | 1.732 |
| `routed_timing.rpt` | **+0.152** | 0.000 | **0** | **0.000** | **0** | 1.732 |

**setup 在布局阶段就已收敛**（+0.115 / 0 个失败端点），布线反而把裕量提高到
+0.152。`placed`/`physopt` 的 25,664 个 hold 违例由布线期 hold fixing 全部消除。

## 分组报告

| 报告 | 违例 | 首条 slack | 末条 slack |
| --- | ---: | ---: | ---: |
| `routed_setup_internal.rpt` | **0** | **+0.152** | +0.317 |
| `routed_setup_input.rpt` | **0** | +0.351 | +0.479 |
| `routed_setup_output.rpt` | **0** | +0.281 | +0.689 |
| `routed_setup_through.rpt` | **0** | +1.954 | +3.580 |
| `routed_hold_internal.rpt` | **0** | +0.042 | +0.050 |
| `routed_hold_input.rpt` | **0** | +0.053 | +0.060 |
| `routed_hold_output.rpt` | **0** | +0.000 | +0.000 |
| `routed_hold_through.rpt` | **0** | +0.369 | +1.377 |

20 条最差内部 setup 路径的 slack 全部落在 +0.152…+0.317 ns 的窄带内，没有离群项。
`hold_output` 的首条为 +0.000（恰好满足），是纯组合端口路径，与上一版一致。

`Intra Clock Table`：全部 177,370 个端点位于 `core_clk` 域内，WNS +0.152、
WHS 0.000、WPWS +1.732；`Inter Clock Table` 与 `Other Path Groups Table` 为空。

## 与上一版两条基准路径的对照

上一版 `151e9e9` 的两条最差路径都已不再出现在任何分组报告的 20 条之内：

| 路径 | `151e9e9` | `817a8c7` |
| --- | ---: | --- |
| 计算侧读 W 地址（`remaining_q_reg[11]` → `u_mm_tile_ram_weight/ADDRBWRADDR[13]`） | −1.545 | 已消失 |
| 装载侧写 W 地址（`launch_q_reg[weight_addr][0]` → `u_mm_tile_ram_weight/ADDRARDADDR[2]`） | −1.133 | 已消失 |
| 全体 WNS | −1.545 | **+0.152** |
| setup 失败端点 | 8,163 | **0** |

## 新的最差路径：IA 存储读回

```
Source:      u_mm_tile_frontend/g_lane[4].g_present.u_mm_tile_ram_act/
             memory_reg_0/CLKBWRCLK   (RAMB36E1)
Destination: u_mm_tile_frontend/remaining_q_reg[4]/D   (FDRE)
数据路径 4.627 ns = 逻辑 2.015 ns（5 级：LUT2 + LUT6×4）+ 布线 2.612 ns（56.5%）
时钟偏斜 −0.020 ns（源 SCD 5.308、目的 DCD 4.908、CPR 0.380）
```

权重侧的三条路径现在都退到 +0.226 / +0.230 / +0.237 ns 之后（终点为
`g_w_pipeline.g_weight_group[2/1/5].u_mm_tile_ram_weight`），说明按 32 通道分组并把
地址/使能/数据就近寄存确实切断了原有的高扇出网。新的最差路径与 row32 原配置
`908528d` 的最差路径形状相同——`u_mm_tile_ram_act` RAMB36E1 → `remaining_q`——是
共享操作数 BRAM 读出的固有结构，在权重侧解决后重新显现。

## 资源

| 资源 | `151e9e9` | `817a8c7` | 变化 |
| --- | ---: | ---: | --- |
| Slice LUT | 54,289（12.53 %） | 54,349（**12.55 %**） | +60 |
| Slice Register | 74,294（8.58 %） | 75,462（**8.71 %**） | +1,168 |
| Block RAM Tile | 320（21.77 %） | 320（**21.77 %**） | 0 |
| DSP48E1 | 340（9.44 %） | 340（**9.44 %**） | 0 |

BRAM 数量不变：8 组 × 128 bit × 8,192 项与原先 1 × 1,024 bit × 8,192 项容量相同
（合计 1 MiB）。寄存器增加 1,168，对应 8 组各自的地址（13 位）、写使能、读使能
（各 1 位）与 128 位数据寄存副本，与改动描述一致。

DRC 汇总（`routed_drc.rpt`）：`Violations found: 1021`，全部为警告或建议，无 error。

| 规则 | 严重度 | 条数 | 说明 |
| --- | --- | ---: | --- |
| `CFGBVS-1` | Warning | 1 | 未设置 CFGBVS / CONFIG_VOLTAGE 属性 |
| `DPIP-1` | Warning | 680 | DSP 输入未加流水（340 颗 × 2 个输入） |
| `AVAL-4` | Advisory | 340 | `USE_DPORT=FALSE` 时的端口连接组合 |

## 三个配置的对照

| 指标 | `908528d` row32 原配置 | `151e9e9` soft16 | `817a8c7` soft16 |
| --- | ---: | ---: | ---: |
| 顶层 | `v2_buffered_registered` | `v2_resident_registered` | `v2_resident_registered` |
| 可布网络 | 166,297 | 102,719 | 103,744 |
| routed WNS | +0.005 | −1.545 | **+0.152** |
| setup 失败 | 0 | 8,163 | **0** |
| WHS / hold 失败 | 0.000 / 0 | 0.000 / 0 | 0.000 / 0 |
| Slice LUT | 42,556（9.82 %） | 54,289（12.53 %） | 54,349（12.55 %） |
| Slice Register | 65,464（7.56 %） | 74,294（8.58 %） | 75,462（8.71 %） |
| Block RAM Tile | 749（50.95 %） | 320（21.77 %） | 320（21.77 %） |
| DSP48E1 | 2,388（66.33 %） | 340（9.44 %） | 340（9.44 %） |

soft16 现在同时取得更好的时序裕量（+0.152 vs +0.005）、更少的 BRAM（320 vs 749）
和更少的 DSP（340 vs 2,388）。代价是 LUT 增加 11,793、寄存器增加 9,998。

## 尚未测量

- **加速比**：soft16 每个输出 tile 排出四次，读侧又多一拍流水，原先 row32 原配置的
  `streaming_core_speedup = 1.8992` 不能直接沿用，需重新回放测量。
- **工程裕量**：+0.152 ns 比上一配置的 +0.005 ns 宽 30 倍，但仍建议在换 seed 或
  电压温度档位后复测。

## 相关目录

- `../vivado_p8_c256_k768_5ns_soft16_151e9e9/` — 同配置改动前的布线（WNS −1.545）
- `../vivado_p8_c256_k768_5ns_row32_serpentine_908528d/` — row32 原配置，5 ns 已通过
- `../phasep_row32_bg50_1722bbf/` — row32 原配置的 50% 派生输入回放（1.899×）
