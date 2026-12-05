# 结果记录（Results）

> 本文档在实验**过程中与结束后**更新。章节为固定结构，不可删除；无内容写「无」。
> 引用任何指标时必须附带物理边界与限制说明。图片放 `docs/figures/`，原始工具输出放 `../evidence/`。

- **实验名称**：`2026-12-05_power_pblock-colocation-10x256`
- **状态**：`done`
- **最后更新**：2026-12-05

---

## 1. 摘要

本实验在不修改任何可综合 RTL（`v2/rtl/`）的前提下，从同一份综合优化检查点 `v2_resident_registered_opt.dcp` 分叉测试了 4 组 `xc7vx690t` Pblock 布局共置与 `power_opt_design` 方案，并与无约束基线 `baseline_af5acbf` 在实采 π₀.₅ 的两个代表性全量门级 SAIF 工况（计算密集 `qkv_proj K=256` 与极高稀疏 `pv K=768 KV-INT4`）上进行逐项功耗对比。核心结果：**6 时钟区紧凑共置 `arm2_pblock_6cr_compact`（`CLOCKREGION_X0Y2:CLOCKREGION_X1Y4` + 东西半区共置）一次布线完全满足 200 MHz 时序签核（`WNS +0.047 ns, WHS 0.000 ns`，0 违例）**，将 `u_dut` 活跃时钟区从 `10/20` 压至 **`6/20`**，使时钟网络功耗 `Clocks` 在双工况下稳定下降 **`0.079–0.080 W`（`-9.23% ~ -11.83%`）**，高稀疏 `pv` 层核动态功耗降低 **`5.03%`**（`1.154 -> 1.096 W`）。同时，实验定量证伪了“纵向通道跨区连线主导 `1.618 W Signals`”的猜想：即便将权重 BRAM 至 PE 跨时钟区跳数压至 `0.00`（`arm1`），`Signals` 仅微降 `-0.024 W`，证明 `Signals` 主要由横向全阵列广播树与 PE 簇内超短距高频翻转网络（`partial_q -> drain_q` 均值仅 `1.86` Slices 的扇出电容）主导，后续大幅降功耗必须进入 **RTL 级细粒度零值操作数隔离**。

## 2. 总结果表

完整机器可读汇总见 [`../evidence/ab_comparison.csv`](../evidence/ab_comparison.csv) 与 [`../evidence/ab_summary.json`](../evidence/ab_summary.json)。

### 2.1 物理实现与线长审计总表（`xc7vx690tffg1761-2`，目标 `5.000 ns / 200 MHz`）

| 组名 | 200 MHz 收敛 | WNS / WHS (ns) | Setup / Hold 违例 | `u_dut` 活跃时钟区 | `ACC_A -> ACC_B` 均值 (Slices) | `sum_q -> u_dequant` 均值 / 最大 (Slices) | `Weight_BRAM -> PE` 跨 CR 跳数均值 / 最大 | 原始证据 |
| :--- | :---: | :---: | :---: | :---: | ---: | ---: | ---: | :--- |
| `baseline_af5acbf` | ✅ | `+0.166 / 0.000` | `0 / 0` | `10 / 20`（全片 `12`） | `1.86` | `53.86 / 179` | `1.23 / 3` | [`baseline_grid_audit`](../evidence/baseline_af5acbf_grid_audit.txt) |
| **`arm2_pblock_6cr_compact`** | ✅ | **`+0.047 / 0.000`** | **`0 / 0`** | **`6 / 20`（全片 `8`）** | `2.21` | **`37.67 / 116` (`-30.1%`)** | **`0.97 / 2`** | [`arm2/route/`](../evidence/arm2_pblock_6cr_compact/route/summary.csv) |
| `arm1_pblock_8grp_cr` | ❌ 诊断态 | `-1.054 / 0.000` | `9,423 / 0` | `8 / 20`（全片 `9`） | `1.94` | `25.67 / 87` (`-52.3%`) | **`0.00 / 0`** | [`arm1/route/`](../evidence/arm1_pblock_8grp_cr/route/summary.csv) |
| `arm3_pblock_8grp_cr_pwropt` | ❌ 诊断态 | `-0.793 / 0.000` | `24,697 / 0` | `8 / 20`（全片 `9`） | `2.11` | `22.56 / 76` (`-58.1%`) | `0.00 / 0` | [`arm3/route/`](../evidence/arm3_pblock_8grp_cr_pwropt/route/summary.csv) |
| `arm4_pblock_6cr_compact_pwropt` | ❌ 诊断态 | `-0.236 / 0.000` | `1 / 0` | `6 / 20`（全片 `8`） | `3.43` | `39.47 / 183` (`-26.7%`) | `0.78 / 2` | [`arm4/route/`](../evidence/arm4_pblock_6cr_compact_pwropt/route/summary.csv) |

### 2.2 门级全量 SAIF 200 MHz 功耗总表（`97%` 网表匹配率，`High` 置信度，`BW_PASS` 逐拍一致）

| 工况（全量 SAIF） | 组名 | 合规签核 | 周期 / 时长 | `u_dut` 动态功耗 (W) | 相对基线变化 | 全片总功耗 (W) | `Clocks` (W) | `Signals` (W) | `Slice Logic` (W) | `BRAM` / `DSP` (W) | 核动态能耗 (μJ) | 原始证据 |
| :--- | :--- | :---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `qkv_proj_k256`（50 tiles） | `baseline_af5acbf` | ✅ | `34,971` / `174.86 μs` | `4.671` | 基线 | `5.136` | `0.867` | `1.618` | `0.934` | `0.982 / 0.329` | `816.75` | [`device_power.rpt`](../evidence/baseline_af5acbf/power/qkv_proj_k256/device_power.rpt) |
| `qkv_proj_k256`（50 tiles） | **`arm2_pblock_6cr_compact`** | ✅ | `34,971` / `174.86 μs` | **`4.631`** | **`-0.040 W` (`-0.86%`)** | **`5.095`** | **`0.787` (`-0.080`)** | `1.657` (`+0.039`) | `0.935` | `0.982 / 0.329` | **`809.75`** | [`device_power.rpt`](../evidence/arm2_pblock_6cr_compact/power/qkv_proj_k256/device_power.rpt) |
| `qkv_proj_k256`（50 tiles） | `arm1_pblock_8grp_cr` | ❌ | `34,971` / `174.86 μs` | `4.641` | `-0.030 W` (`-0.64%`) | `5.108` | `0.862` (`-0.005`) | **`1.594` (`-0.024`)** | `0.935` | `0.982 / 0.329` | `811.50` | [`device_power.rpt`](../evidence/arm1_pblock_8grp_cr/power/qkv_proj_k256/device_power.rpt) |
| `pv_kv4_k768`（80 tiles） | `baseline_af5acbf` | ✅ | `10,438` / `52.19 μs` | `1.154` | 基线 | `1.556` | `0.668` | `0.129` | `0.036` | `0.358 / 0.002` | `60.23` | [`device_power.rpt`](../evidence/baseline_af5acbf/power/pv_kv4_k768/device_power.rpt) |
| `pv_kv4_k768`（80 tiles） | **`arm2_pblock_6cr_compact`** | ✅ | `10,438` / `52.19 μs` | **`1.096`** | **`-0.058 W` (`-5.03%`)** | **`1.496`** | **`0.589` (`-0.079`)** | `0.148` (`+0.019`) | `0.036` | `0.358 / 0.002` | **`57.20`** | [`device_power.rpt`](../evidence/arm2_pblock_6cr_compact/power/pv_kv4_k768/device_power.rpt) |
| `pv_kv4_k768`（80 tiles） | `arm1_pblock_8grp_cr` | ❌ | `10,438` / `52.19 μs` | `1.157` | `+0.003 W` (`+0.26%`) | `1.560` | `0.664` (`-0.004`) | `0.136` (`+0.007`) | `0.037` | `0.358 / 0.002` | `60.38` | [`device_power.rpt`](../evidence/arm1_pblock_8grp_cr/power/pv_kv4_k768/device_power.rpt) |

## 3. 分组结果与分析

### 3.1 时钟树压缩效应（`arm2_pblock_6cr_compact` vs `baseline_af5acbf`）
- 无约束基线将 `u_dut` 分散在下半片 10 个时钟区（`X0Y0..X1Y4`），激活了 10 条水平时钟脊（`BUFH` / HROW）。
- `arm2` 用外框 `CLOCKREGION_X0Y2:CLOCKREGION_X1Y4` 将 `u_dut` 聚拢在紧贴 `BUFGCTRL_X0Y16` 的 **6 个时钟区**内，直接关停 4 个时钟区的叶子时钟分支，使 `Clocks` 在 `qkv_proj`（`-0.080 W`）与 `pv`（`-0.079 W`）上取得完全一致的固定节电，且 180,690 条网络 100% 布通、`WNS = +0.047 ns`。

### 3.2 为什么通道 Pblock 几乎无法削减 `Signals`（`1.618 W`）？
- 在 `arm1` 中，8 个单时钟区子 Pblock 将每组 32 块权重 `RAMB36` 与对应 PE 簇的跨时钟区跳数压到了 **`0.00`**，`sum_q -> u_dequant` 平均跨度从 `53.86` 降到 `25.67` Slices（`-52.3%`），但 `Signals` 仅从 `1.618 W` 降至 `1.594 W`（`-0.024 W`）；而在 `arm2`（局部密度 ~71% LUT / 75% BRAM）中，交换矩阵绕线使 `Signals` 反升 `+0.039 W`。
- **物理机制解释**：`Signals` 的主导电容并非纵向跨区通道线，而是：(1) 横跨全部列宽的 `issue_digit/valid/clear` 横向广播树；(2) `2,560` 个 PE 簇内部每拍高频翻转的短距网络（基线中 `partial_q -> drain_q` 间距已仅 `1.86` Slices，双缓冲新增的 `+0.485 W` 源于 `40,960` 根高频累加网扇出由 `fo=1` 增至 `fo=2` 的引脚与局部开关矩阵负载）。
- 同时，`arm1` 出现 `WNS = -1.054 ns`（[`routed_setup_internal.rpt`](../evidence/arm1_pblock_8grp_cr/route/routed_setup_internal.rpt)）是因为综合阶段将前端全局共享的 8 级组合地址加法链 `read_row` 归入了 `g_weight_group[0]` 层次名，单 CR 约束将其锁死在左下角 `X0Y2` 后跨 4 个时钟区走线 `1.938 ns` 驱动右上角 `X1Y5`。

### 3.3 `power_opt_design`（`arm3` / `arm4`）评估结论
- [`pwropt_summary.rpt`](../evidence/arm4_pblock_6cr_compact_pwropt/route/pwropt_summary.rpt) 证实：全片 `336/336` 块 BRAM 在 RTL 中已达 **100.0% 用户门控（`TOOL GATED = 0`）**；全片 `141,506` 个 Slice FF 的动态功耗总和在 `qkv_proj` 中仅 **`0.084 W`**（`pv` 中仅 **`0.003 W`**），工具自动门控其中 `18,245` 个 FF 的理论节电上限不足 **`0.015 W`**，却因插入 `cooolgate` 门控 LUT 将 6-CR 布局的 `WNS` 从 `+0.047 ns` 恶化至 `-0.236 ns`（[`arm4/routed_setup_internal.rpt`](../evidence/arm4_pblock_6cr_compact_pwropt/route/routed_setup_internal.rpt)）。
- 此外，直接在闭环移位夹具 `v2_resident_registered` 上运行 `power_opt_design` 会触发跨周期序列无关项（Sequential ODC）将 `launch_q <= launch_q << 1` 移位约束编码进 `u_dut` 的 `CE` 锥，导致切开 `launch_q` 灌入外部测试向量时在 `beat=0` 失配（[`gate_sim.log`](../evidence/arm4_pblock_6cr_compact_pwropt/power/qkv_proj_k256/gate_sim.log)）。

## 4. 结论与适用限制

- **核心结论**：
  1. **不改 RTL 的物理实现降功耗上限已探明**：6-CR 紧凑 Pblock（`arm2`）可在满足 200 MHz 收敛前提下稳定节省 `~0.080 W` 时钟功耗（高算力层净省 `0.040 W / 0.86%`，高稀疏层净省 `0.058 W / 5.03%`）；`power_opt_design` 在本设计上收益上限 `< 0.015 W` 且负向影响时序，不予采用。
  2. **大幅削减计算动态功耗必须转向 RTL 级操作数隔离**：唯有利用实采激活中行对级（15%–39%）与单行级（26%–49%）的残余位平面零值以及非发射拍气泡，通过原生硬件 `CE` 冻结 `magnitude_e1`、`DSP48` 与 `signed_e4/term_e5/u_acc`，才能直接削减占比 `73%` 的 `PE array`（`3.406 W`）翻转率 $\alpha$。
- **引用限制（必标）**：
  1. 仅 `baseline_af5acbf`（`WNS +0.166 ns`）与 `arm2_pblock_6cr_compact`（`WNS +0.047 ns`）为 200 MHz 时序收敛配置；`arm1`（`WNS -1.054 ns`）仅供线长机理对照，严禁作为 200 MHz 达标结果引用。
  2. 表中 `u_dut` 为核动态功耗，`Total` 含 `v2_resident_registered` 顶层夹具与片上静态功耗（`0.357–0.402 W`），均不含片外 DRAM 功耗。

## 5. 问题与后续

- 新建独立实验 `2026-12-05_power_row-zero-gating-10x256`，以编译宏 `V2_ROW_ZERO_GATE` 实现行对级 + 单行级零值操作数隔离，在 200 MHz 路由检查点与实采 π₀.₅ 全量门级 SAIF 上实测降功耗幅度。

## 6. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-05 | 创建文档 | wolf111108 |
| 2026-12-05 | 完成 5 组布线审计与双工况全量门级 SAIF 功耗分析并归档 | wolf111108 |
