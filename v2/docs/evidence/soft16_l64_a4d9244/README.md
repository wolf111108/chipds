# soft16 64 路反量化器：带宽扫描与 200 MHz 布线（`a4d9244`）

EN: Raw results for the 64-lane soft16 configuration. Each drain lane owns four
    consecutive output channels, so one 8x256 plane drains in 32 beats instead
    of 64. The full sweep, the three SVGs and the VC709 5 ns implementation are
    unedited tool output.
CN: 64 路 soft16 配置的原始结果。每个排空 lane 负责 4 个连续输出通道，因此一个
    8×256 平面只需 32 拍排出。扫描、三幅 SVG 与 VC709 5 ns 实现均为工具原始输出。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 定向回归 | **PASS**：dense / skip 各 20 次 drain，issues 15,360 / 9,979 |
| **`cycles_per_drain`** | **39.0**（32 路为 71），与预期一致 |
| `drain_cycles` 总量 | **87,360** = 2,240 × 39（32 路为 159,040 = 2,240 × 71） |
| **端到端加速比** | **1.85105**（32 路为 1.79020） |
| dense / skip 周期 | 1,723,281 / 930,977（32 路为 1,794,961 / 1,002,657） |
| 带宽扫描 | **14 点全过**；32 / 64 / 128 GB/s 三档逐位相同 |
| 吞吐饱和 | dense **85.57 GMAC/s**，skip **158.39 GMAC/s** |
| PE 利用率饱和 | dense **93.59 %**，skip **86.62 %** |
| **VC709 5 ns** | **通过**：WNS **+0.146 ns**，TNS 0.000，**0 个失败端点** |
| hold / 脉宽 | WHS 0.000 / WPWS +1.732，均 0 个失败端点 |
| `stage.txt` | **`complete`** |

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@a4d9244` |
| 输入 | `build/phasep-full-96l85t12`（`expert.layers.0.mlp.gate_proj`，M=50 K=720 N=2048） |
| 派生参数 | BG50、seed 42，`achieved_skip_fraction=0.5` |
| 阵列 | P=8、C=256、K_MAX=768、**`ROW_DRAIN_LANES=64`**、`RESIDENT_TILES=2`、`V2_SOFT16_PLANE` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `sys_clk_p/n` 差分 5.000 ns，不确定性 0.200 ns |
| 仿真器 / 工具 | VCS P-2019.06-SP2-9；Vivado v2018.3 (lin64) build 2405991 |
| 主机 | gpupro6000c |

命令：

```bash
python3 v2/sim/soft16/run.py --sim vcs
python3 v2/sim/soft16/measure.py sweep build/phasep-full-96l85t12 build/soft16-l64-bw
bash    v2/scripts/run_route.sh --soft16-plane build/soft16-l64-route
```

## 定向回归

```
PASS soft16 tiles=5 drains=20 issues=15360 overlapping_writes=2262
PASS soft16 tiles=5 drains=20 issues=9979  overlapping_writes=1932
```

`drains=20`（4 平面 × 5 tile）、issues 与参考模型一致。`overlapping_writes` 由 32 路的
2,226 / 1,838 变为 2,262 / 1,932，是 64 路排出相位变化导致的并行拍数微调，不影响功能
断言（逐拍核对 32/64 路 ACC32 与 FP32、坐标、lane mask）。

## 七档带宽扫描（`metrics_sweep.csv`）

`metrics.csv` 新增 `cycles_per_drain` 与 `drain_lanes` 两列，`drain_lanes` 全表为 **64**，
`cycles_per_drain` 全表恒为 **39.0**。

| GB/s | dense 周期 | skip 周期 | **加速比** | dense 延迟 ms | skip 延迟 ms | dense GMAC/s | skip GMAC/s | dense PE % | skip PE % |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 2 | 5,486,597 | 5,485,187 | **1.00026** | 27.4330 | 27.4259 | 26.88 | 26.88 | 29.40 | 14.70 |
| 4 | 2,744,837 | 2,743,427 | **1.00051** | 13.7242 | 13.7171 | 53.72 | 53.75 | 58.76 | 29.39 |
| 8 | 1,725,009 | 1,372,547 | **1.25679** | 8.6250 | 6.8627 | 85.48 | 107.43 | 93.50 | 58.75 |
| 16 | 1,723,785 | 931,481 | **1.85059** | 8.6189 | 4.6574 | 85.54 | 158.30 | 93.56 | 86.57 |
| 32 | 1,723,281 | 930,977 | **1.85105** | 8.6164 | 4.6549 | 85.57 | 158.39 | 93.59 | 86.62 |
| 64 | 1,723,281 | 930,977 | 1.85105 | 8.6164 | 4.6549 | 85.57 | 158.39 | 93.59 | 86.62 |
| 128 | 1,723,281 | 930,977 | 1.85105 | 8.6164 | 4.6549 | 85.57 | 158.39 | 93.59 | 86.62 |

32 / 64 / 128 GB/s 三档的周期与全部计数逐位相同，脚本的饱和一致性检查通过。200 MHz 下
每拍最多接收 136 B，物理上限 27.2 GB/s，因此 32 GB/s 以上不再节流。

### 三处值得注意

**1. dense PE 利用率由 89.85 % 升到 93.59 %**

排出缩短后 dense 的总周期减少而计算量不变，利用率随之上升。这是"排出不再是尾部瓶颈"
的直接体现。

**2. 8 GB/s 档加速比反而下降（32 路的 1.30890 → 1.25679）**

| 项 | 32 路 | 64 路 |
| --- | ---: | ---: |
| dense `load_only_cycles` | 2,448 | 2,448（不变） |
| skip `load_only_cycles` | 370,738 | **442,290**（+71,552） |

64 路 skip 计算完成得更早，更早回到等待输入的状态，未被隐藏的装载时间因此增加 71,552
拍——几乎等于排出节省的 71,680 拍。这是"排出加速暴露内存等待"的权衡，仅出现在带宽受限
区间（8–16 GB/s）。

**3. 16 GB/s 已基本饱和**

16 GB/s 时 `load_only_cycles` 只剩 1,224（dense 与 skip 相同），加速比 1.85059 距饱和值
1.85105 仅差 0.00046。

### 与 32 路的端点周期对照

| 项 | 32 路（`817a8c7`） | 64 路（`a4d9244`） | 变化 |
| --- | ---: | ---: | ---: |
| `cycles_per_drain` | 71 | **39.0** | −45.1 % |
| `drain_cycles` | 159,040 | **87,360** | −71,680 |
| dense 周期 | 1,794,961 | **1,723,281** | −71,680 |
| skip 周期 | 1,002,657 | **930,977** | −71,680 |
| **加速比** | 1.79020 | **1.85105** | +0.0609 |

两种模式各减 71,680 拍，**正好等于排出周期的减少量**，说明排出缩短的收益全部转化为端到端
改善，没有被其他开销吸收。

## 图表

三幅双折线 SVG（横轴 2 的幂带宽，dense / skip 各一条）：

| 文件 | 纵轴 |
| --- | --- |
| `latency_ms.svg` | 端到端延迟（ms） |
| `pe_util_pct.svg` | PE 发射利用率（%） |
| `throughput_gmac_s.svg` | 有效吞吐（GMAC/s） |

本轮按要求**未执行功耗扫描**，故无 `core_dynamic_w.svg` 与 `power.csv`。

## VC709 5 ns 实现（`route_summary.csv`）

```
8,256,768,5.000,340,113385,0,0.146,0.0,0,0.0,0.0,0,1.732,0
```

| 项 | 结果 |
| --- | --- |
| 配置 | `ROW_DRAIN_LANES=64`（`route_config.txt`） |
| 布线 | **113,385 / 113,385 全通，0 路由错误** |
| setup | **通过**：WNS **+0.146 ns**，TNS 0.000，**0 个失败端点** |
| hold | **通过**：WHS 0.000 ns，0 个失败端点 |
| 脉冲宽度 | **通过**：WPWS +1.732 ns，0 个失败端点 |
| `route_stage.txt` | `complete` |
| `route_routed_setup_endpoints.tsv` | 只有表头 |

分阶段：

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 |
| --- | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.803 | 0.000 | 0 | −0.254 | 150,204 |
| `placed_timing.rpt` | **+0.131** | 0.000 | **0** | −0.394 | 31,665 |
| `physopt_timing.rpt` | +0.131 | 0.000 | 0 | −0.394 | 31,665 |
| `routed_timing.rpt` | **+0.146** | 0.000 | **0** | **0.000** | **0** |

布局阶段即零失败端点，布线把裕量从 +0.131 提到 +0.146。`placed`/`physopt` 的 31,665 个
hold 违例由布线期 hold fixing 全部消除。

分组报告：

| 报告 | 违例 | 首条 slack |
| --- | ---: | ---: |
| `routed_setup_internal.rpt` | 0 | +0.156 |
| `routed_setup_input.rpt` | **0** | **+0.146**（全局限值） |
| `routed_setup_output.rpt` | 0 | +0.214 |
| `routed_setup_through.rpt` | 0 | +2.332 |
| `routed_hold_internal.rpt` | 0 | +0.049 |
| `routed_hold_input.rpt` | 0 | +0.054 |
| `routed_hold_output.rpt` | 0 | +0.000 |
| `routed_hold_through.rpt` | 0 | +0.390 |

全局限值 +0.146 出现在 input 组，内部组为 +0.156。

最差路径：

```
u_mm_tile_frontend/g_w_pipeline.g_weight_group[5].rd_row_q_reg[11]/C
  → u_mm_tile_frontend/g_w_pipeline.g_weight_group[5]/u_mm_tile_ram_weight/
    memory_reg_7/ADDRBWRADDR[13]
数据路径 4.009 ns = 逻辑 0.259 ns（0 级）+ 布线 3.750 ns（93.5%）
时钟偏斜 −0.183 ns
```

这是 `817a8c7` 引入的组内地址寄存器到本组 BRAM 的路径，**逻辑级数 0**，3.75 ns 全为
组内走线。64 路没有引入新的结构瓶颈。

资源：

| 资源 | 32 路 | **64 路** | 变化 |
| --- | ---: | ---: | --- |
| Slice LUT | 54,349（12.55 %） | **59,860（13.82 %）** | +5,511 |
| Slice Register | 75,462（8.71 %） | **83,193（9.60 %）** | +7,731 |
| Block RAM Tile | 320（21.77 %） | **320（21.77 %）** | 0 |
| DSP48E1 | 340（9.44 %） | **340（9.44 %）** | 0 |

反量化器由 32 路变 64 路，LUT +5,511、寄存器 +7,731（64 路反量化与指数表），BRAM 与 DSP
不变，裕量几乎持平（+0.152 → +0.146）。

运行时间 16:40:23–16:55:20（14 分 57 秒）：synth 3:22 / opt 0:54 / place 4:03 /
phys_opt 0:14 / route 3:33。

DRC（`route_routed_drc.rpt`）：`Violations found: 1021`，全部为警告或建议，无 error。

| 规则 | 严重度 | 条数 |
| --- | --- | ---: |
| `CFGBVS-1` | Warning | 1 |
| `DPIP-1` | Warning | 680 |
| `AVAL-4` | Advisory | 340 |

## 三代配置对照

| 指标 | `908528d` row32 原配置 | `817a8c7` soft16 L32 | `a4d9244` soft16 L64 |
| --- | ---: | ---: | ---: |
| 顶层 | `v2_buffered_registered` | `v2_resident_registered` | `v2_resident_registered` |
| 排出路数 | 32 | 32 | **64** |
| `cycles_per_drain` | 71 | 71 | **39** |
| routed WNS | +0.005 | +0.152 | **+0.146** |
| setup 失败 | 0 | 0 | **0** |
| Slice LUT | 42,556（9.82 %） | 54,349（12.55 %） | 59,860（13.82 %） |
| Slice Register | 65,464（7.56 %） | 75,462（8.71 %） | 83,193（9.60 %） |
| Block RAM Tile | 749（50.95 %） | 320（21.77 %） | 320（21.77 %） |
| DSP48E1 | 2,388（66.33 %） | 340（9.44 %） | 340（9.44 %） |
| **端到端加速比** | **1.8992** | 1.7902 | **1.8511** |

64 路把 soft16 的加速比从 1.7902 拉回 1.8511，与 row32 原配置的 1.8992 差距缩小到 2.5 %，
同时保持 BRAM 749→320、DSP 2,388→340 的资源优势。

## 文件

| 文件 | 内容 |
| --- | --- |
| `metrics_sweep.csv` | 七点带宽 × 两模式共 14 行，含 `cycles_per_drain` 与 `drain_lanes` |
| `sweep_raw/` | 14 组原始 RTL 回放日志与计数，见下节 |
| `latency_ms.svg` / `pe_util_pct.svg` / `throughput_gmac_s.svg` | 三幅双折线图 |
| `workload.json` | 输入清单与 issue 数 |
| `console_sweep.log` | 定向回归 + 扫描的完整标准输出 |
| `route_summary.csv` / `route_config.txt` / `route_vc709_registered.xdc` | 5 ns 结果、参数与约束原文 |
| `route_stage.txt` | 流程最终阶段（`complete`） |
| `route_routed_setup_endpoints.tsv` | 负 setup 端点；本版只有表头 |
| `route_opt_timing.rpt` … `route_routed_timing.rpt` | 四阶段时序摘要 |
| `route_opt_util.rpt` … `route_routed_util.rpt` | 四阶段资源 |
| `route_routed_setup_{internal,input,output,through}.rpt` | 20 条最差 setup 路径分组 |
| `route_routed_hold_{internal,input,output,through}.rpt` | 20 条最差 hold 路径分组 |
| `route_route_status.rpt` / `route_routed_drc.rpt` | 布线状态与 DRC |
| `route_routed_fanout.rpt` / `route_routed_hierarchy.rpt` / `route_synth_hierarchy.rpt` | 扇出与层级 |
| `route_placed_congestion.rpt` | 布局后拥塞 |
| `route_vivado.log` / `console_route.log` | 完整工具日志 |

### 扫描原始日志 `sweep_raw/`

七个带宽点（2 / 4 / 8 / 16 / 32 / 64 / 128 GB/s）× 两种模式，每个组合一份目录：

```
sweep_raw/<gbps>/<mode>/{rtl.log, metrics.txt}
sweep_raw/INDEX.tsv
```

| 文件 | 内容 |
| --- | --- |
| `rtl.log` | 该点的 VCS 回放标准输出，末行 `BW_PASS`（14/14 全部通过） |
| `metrics.txt` | 十个整数：`start end issues compute drain loadonly control load_compute_overlap load_drain_overlap input_rows` |
| `INDEX.tsv` | 14 行清单，列出 `bw_pass`、`rtl_log_bytes` 与完整 `metrics_fields` |

**自洽性已验证**：14 组全部满足 `end − start == metrics_sweep.csv` 的 `cycles`。

| gbps | mode | `end` | `start` | `end−start` | CSV `cycles` |
| ---: | --- | ---: | ---: | ---: | ---: |
| 2 | dense | 5,486,877 | 280 | 5,486,597 | 5,486,597 |
| 2 | skip | 5,485,467 | 280 | 5,485,187 | 5,485,187 |
| 4 | dense | 2,745,117 | 280 | 2,744,837 | 2,744,837 |
| 4 | skip | 2,743,707 | 280 | 2,743,427 | 2,743,427 |
| 8 | dense | 1,725,289 | 280 | 1,725,009 | 1,725,009 |
| 8 | skip | 1,372,827 | 280 | 1,372,547 | 1,372,547 |
| 16 | dense | 1,724,065 | 280 | **1,723,785** | 1,723,785 |
| 16 | skip | 931,761 | 280 | **931,481** | 931,481 |
| 32 | dense | 1,723,561 | 280 | 1,723,281 | 1,723,281 |
| 32 | skip | 931,257 | 280 | 930,977 | 930,977 |
| 64 | dense | 1,723,561 | 280 | 1,723,281 | 1,723,281 |
| 64 | skip | 931,257 | 280 | 930,977 | 930,977 |
| 128 | dense | 1,723,561 | 280 | 1,723,281 | 1,723,281 |
| 128 | skip | 931,257 | 280 | 930,977 | 930,977 |

起始拍固定为 280，故 `cycles` 与绝对 `end` 相差 280——引用时勿混用两者。
表中 16 GB/s 的 `1,723,785` / `931,481` 就是端到端加速比 1.850585 的分子分母。

检查点与仿真二进制未提交（`v2_resident_registered_routed.dcp` 58 MB、
`build/soft16-l64-bw` 等）。

## 相关目录

- `../soft16_stream_5303e3a/` — 32 路的完整回放与带宽扫描（加速比 1.7902）
- `../vivado_p8_c256_k768_5ns_soft16_817a8c7/` — 32 路的板级 5 ns 布线（WNS +0.152）
- `../vivado_p8_c256_k768_5ns_row32_serpentine_908528d/` — row32 原配置的 5 ns 布线
