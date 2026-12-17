# 结果记录（Results）

> 本文档在实验**过程中与结束后**更新。章节为固定结构，不可删除；无内容写「无」。
> 引用任何指标时必须附带物理边界与限制说明。图片放 `docs/figures/`，原始工具输出放 `../evidence/`。

- **实验名称**：`2026-12-05_power_row-zero-gating-10x256`
- **状态**：`done`
- **最后更新**：2026-12-06

---

## 1. 摘要

本实验在 `xc7vx690tffg1761-2` 上以编译宏 `V2_ROW_ZERO_GATE` 实现**行对级（E1–E3）+ 单行级（E4–E6）零值操作数隔离**，利用 FPGA Slice `FDRE` 与 `DSP48E1` 原生 `CE` 引脚，在行对全零或气泡拍冻结操作数寄存器与 DSP `MREG/PREG`，并与无约束基线 `baseline_af5acbf` 在实采 π₀.₅ 的三档稀疏度全量门级 SAIF 工况上逐项对比。核心结果：**门控使 `425/425` 颗 `DSP48E1` 的 `CEM` 全部可门控（基线 `0/425`），`PE array` 动态功耗按零值率单调下降**——`qkv`（已发射内行对零 `15.40%`）省 `0.155 W`、`down`（`22.02%`）省 `0.194 W`、`pv`（`39.09%`）省 `0.146 W`；`u_dut` 核动态功耗在纯 RTL 门控下分别降 **`1.50% / 3.07% / 14.82%`**，叠加 6-CR 紧凑 Pblock 后进一步降 **`4.11% / 5.84% / 22.10%`**。

三档工况的周期数与 `metrics.txt` 相对基线 **100% 逐字相同**（`34,971 / 9,671 / 10,438`），证明该特性是**纯功耗优化、零周期代价**。代价为 `FF +8,483 ~ +9,461`（`+6.0% ~ +6.7%`）与 `Signals` 反升 `0.020–0.064 W`（使能分发网络自身翻转），后者抵消约 `1/4` 的 `PE array` 收益。两个 200 MHz 路由 arm 均一次收敛（`WNS +0.196 / +0.011 ns`，`WHS 0.000`，0 违例、0 路由错误）。

在后续归档的 **π₀.₅ Action Expert Block 9 整块复测（`1,073,561,600` MAC，6 组 GEMM）**中，纯 RTL `rzg_unconstrained` 将整块 `u_dut` 动态功耗与能耗分别压降 **`1.58%`**（`KV-INT8`: `24.545 → 24.158 mJ`）与 **`1.48%`**（`KV-INT4`: `21.549 → 21.230 mJ`）；叠加 6-CR 紧凑 Pblock 的 `rzg_pblock_6cr` 分别降 **`4.21%`**（`23.511 mJ`，核 $\text{EDAP}/N_{\text{MAC}}^2$ 达 `12.634`，`-4.15%`）与 **`4.14%`**（`20.657 mJ`，核能效升至 **`103.94 GOPS/W`**，核 $\text{EDAP}/N_{\text{MAC}}^2$ 压至 **`9.683`**，`-4.08%`），周期与基线保持 `0.0%` 变化、最低 SAIF 匹配率均达 `97%`。

## 2. 总结果表

完整机器可读汇总见 [`../evidence/ab_comparison.csv`](../evidence/ab_comparison.csv) 与 [`../evidence/ab_summary.json`](../evidence/ab_summary.json)。

### 2.1 物理实现与门控覆盖率总表（目标 `5.000 ns / 200 MHz`）

| 组名 | 200 MHz 收敛 | WNS / WHS (ns) | Setup / Hold 违例 | `u_dut` 活跃时钟区 | `DSP48E1` `CEM` 门控覆盖 | LUT / FF | DSP48E1 | 原始证据 |
| :--- | :---: | :---: | :---: | :---: | :---: | ---: | ---: | :--- |
| `baseline_af5acbf` | ✅ | `+0.166 / 0.000` | `0 / 0` | `10 / 20`（全片 `12`） | **`0 / 425`** | `91,166 / 141,506` | 425 | [`cr_audit`](../evidence/baseline_af5acbf_cr_audit.txt) |
| **`rzg_unconstrained`** | ✅ | **`+0.196 / 0.000`** | **`0 / 0`** | `12 / 20`（全片 `13`） | **`425 / 425`** | `91,295 / 149,989` (`+129 / +8,483`) | 425 | [`route/`](../evidence/rzg_unconstrained/route/summary.csv) |
| **`rzg_pblock_6cr`** | ✅ | **`+0.011 / 0.000`** | **`0 / 0`** | **`6 / 20`**（全片 `8`） | **`425 / 425`** | `91,240 / 150,967` (`+74 / +9,461`) | 425 | [`route/`](../evidence/rzg_pblock_6cr/route/summary.csv) |

### 2.2 门级全量 SAIF 200 MHz 功耗总表（`97%` 网表匹配率，`High` 置信度，`BW_PASS` 且周期逐字相同）

| 工况（全量 SAIF） | 组名 | 合规签核 | 周期 / 时长 | 加速比 | `u_dut` 动态功耗 (W) | 相对基线变化 | 全片总功耗 (W) | `PE array` (W) | `Clocks` (W) | `Signals` (W) | `Slice Logic` (W) | `DSPs` (W) | 核动态能耗 (μJ) | 原始证据 |
| :--- | :--- | :---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `qkv_proj_k256`（50 tiles，K=256） | `baseline_af5acbf` | ✅ | `34,971` / `174.86 μs` | `1.000×` | `4.671` | 基线 | `5.136` | `3.406` | `0.867` | `1.618` | `0.934` | `0.329` | `816.75` | [`device_power.rpt`](../evidence/baseline_af5acbf/power/qkv_proj_k256/device_power.rpt) |
| `qkv_proj_k256` | **`rzg_unconstrained`** | ✅ | `34,971` / `174.86 μs` | `1.000×` | **`4.601`** | **`-0.070 W` (`-1.50%`)** | `5.061` (`-1.46%`) | **`3.251` (`-0.155`)** | `0.855` (`-0.012`) | `1.643` (**`+0.025`**) | `0.863` (`-0.071`) | `0.314` (`-0.015`) | `804.51` | [`device_power.rpt`](../evidence/rzg_unconstrained/power/qkv_proj_k256/device_power.rpt) |
| `qkv_proj_k256` | **`rzg_pblock_6cr`** | ✅ | `34,971` / `174.86 μs` | `1.000×` | **`4.479`** | **`-0.192 W` (`-4.11%`)** | `4.934` (`-3.93%`) | **`3.131` (`-0.275`)** | **`0.691` (`-0.176`)** | `1.682` (**`+0.064`**) | `0.863` (`-0.071`) | `0.314` (`-0.015`) | **`783.18`** | [`device_power.rpt`](../evidence/rzg_pblock_6cr/power/qkv_proj_k256/device_power.rpt) |
| `down_proj_k256`（20 tiles，K=256） | `baseline_af5acbf` | ✅ | `9,671` / `48.36 μs` | `1.000×` | `4.043` | 基线 | `4.504` | `2.867` | `0.835` | `1.357` | `0.775` | `0.254` | `195.50` | [`device_power.rpt`](../evidence/baseline_af5acbf/power/down_proj_k256/device_power.rpt) |
| `down_proj_k256` | **`rzg_unconstrained`** | ✅ | `9,671` / `48.36 μs` | `1.000×` | **`3.919`** | **`-0.124 W` (`-3.07%`)** | `4.372` (`-2.93%`) | **`2.673` (`-0.194`)** | `0.775` (`-0.060`) | `1.380` (**`+0.023`**) | `0.701` (`-0.074`) | `0.235` (`-0.019`) | `189.50` | [`device_power.rpt`](../evidence/rzg_unconstrained/power/down_proj_k256/device_power.rpt) |
| `down_proj_k256` | **`rzg_pblock_6cr`** | ✅ | `9,671` / `48.36 μs` | `1.000×` | **`3.807`** | **`-0.236 W` (`-5.84%`)** | `4.257` (`-5.48%`) | **`2.557` (`-0.310`)** | **`0.624` (`-0.211`)** | `1.418` (**`+0.061`**) | `0.701` (`-0.074`) | `0.235` (`-0.019`) | **`184.09`** | [`device_power.rpt`](../evidence/rzg_pblock_6cr/power/down_proj_k256/device_power.rpt) |
| `pv_kv4_k768`（40 tiles，K=768） | `baseline_af5acbf` | ✅ | `10,438` / `52.19 μs` | `1.000×` | `1.154` | 基线 | `1.556` | `0.616` | `0.668` | `0.129` | `0.036` | `0.002` | `60.23` | [`device_power.rpt`](../evidence/baseline_af5acbf/power/pv_kv4_k768/device_power.rpt) |
| `pv_kv4_k768` | **`rzg_unconstrained`** | ✅ | `10,438` / `52.19 μs` | `1.000×` | **`0.983`** | **`-0.171 W` (`-14.82%`)** | `1.374` (`-11.70%`) | **`0.470` (`-0.146`)** | `0.490` (`-0.178`) | `0.129` (`0.000`) | `0.034` (`-0.002`) | `0.002` (`0.000`) | `51.30` | [`device_power.rpt`](../evidence/rzg_unconstrained/power/pv_kv4_k768/device_power.rpt) |
| `pv_kv4_k768` | **`rzg_pblock_6cr`** | ✅ | `10,438` / `52.19 μs` | `1.000×` | **`0.899`** | **`-0.255 W` (`-22.10%`)** | `1.286` (`-17.35%`) | **`0.378` (`-0.238`)** | **`0.382` (`-0.286`)** | `0.149` (**`+0.020`**) | `0.034` (`-0.002`) | `0.002` (`0.000`) | **`46.92`** | [`device_power.rpt`](../evidence/rzg_pblock_6cr/power/pv_kv4_k768/device_power.rpt) |

> **吞吐列说明**：本实验为纯功耗特性，三档工况周期数与基线**逐字相同**，故加速比恒为 `1.000×`。等效吞吐/能效提升等于 `u_dut` 降幅（`qkv 4.671/4.601 → 1.015×`、`down 4.043/3.919 → 1.032×`、`pv 1.154/0.983 → 1.174×`；叠加 6-CR 后 `1.043× / 1.062× / 1.284×`）。跨工况绝对 GOPS 未列出：三档 `tiles × K` 的等效 dense MAC 口径不同，且 `pv` 高跳过率下按名义 tile 计算会超出 `P×C×f = 512 GMAC/s` 阵列上限，列出无物理意义。

> **分量口径（必读）**：`PE array` 来自 `power.rpt` 的 **`u_dut` 层次分解**（与 `Weight buffer` / `IA buffer` / `Drain FIFO` / `Dequantizers` 等互斥且求和等于 `u_dut`）；`Signals` / `Slice Logic` / `DSPs` / `Clocks` / `BRAM` 来自 `device_power.rpt` 的 **全片资源类型分解**（求和等于全片动态功耗，比 `u_dut` 多出夹具 `0.023–0.059 W`）。**两套口径不可相加、也不可互相相减。**

### 2.3 π₀.₅ Block 9 整块复测总表（`KV-INT8` & `KV-INT4`，6 组 GEMM，`1.074 GMAC`）

整块汇总与哈希身份见 [`../evidence/full_block/block_comparison.csv`](../evidence/full_block/block_comparison.csv) 与 [`../evidence/full_block/run_identity.json`](../evidence/full_block/run_identity.json)（混合全长 / 双前缀 SAIF 口径与已归档 `af5acbf` 基线一致，全部 `97%` 最小匹配率、`0.0%` 周期变化、`WNS >= 0`）。

| KV 精度 | 组名 | 合规签核 | 延迟 (ms) / 吞吐 (GOPS) | `u_dut` 均功耗 (W) | 核动态能耗 (mJ) | 相对基线 | 全片总功耗 (W) / 能耗 (mJ) | 核能效 (GOPS/W) | 核 $\text{EDAP}/N_{\text{MAC}}^2$ ($/\text{GMAC}^2$) | 全片 $\text{EDAP}/N_{\text{MAC}}^2$ ($/\text{GMAC}^2$) | 原始证据 |
| :---: | :--- | :---: | :---: | ---: | ---: | ---: | :---: | ---: | ---: | ---: | :--- |
| `KV-INT8` | `baseline_af5acbf` | ✅ | `5.185 / 414.11` | `4.734` | `24.545` | 基线 | `5.195 / 26.937` | `87.48` | `13.181` | `14.756` | [edap_summary](../../2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/edap_summary.csv) |
| `KV-INT8` | **`rzg_unconstrained`** | ✅ | `5.185 / 414.11` | `4.659` | `24.158` | `-1.58%` | `5.116 / 26.528` (`-1.52%`) | `88.88` | `12.987` (`-1.47%`) | `14.547` (`-1.42%`) | [vs_gate_off](../evidence/full_block/rzg_unconstrained/kv_int8/power/vs_gate_off.csv) · [ops](../evidence/full_block/rzg_unconstrained/kv_int8/power/operators_power.csv) |
| `KV-INT8` | **`rzg_pblock_6cr`** | ✅ | `5.185 / 414.11` | **`4.534`** | **`23.511`** | **`-4.21%`** | **`4.985 / 25.849` (`-4.04%`)** | **`91.32`** | **`12.634` (`-4.15%`)** | **`14.168` (`-3.98%`)** | [vs_gate_off](../evidence/full_block/rzg_pblock_6cr/kv_int8/power/vs_gate_off.csv) · [ops](../evidence/full_block/rzg_pblock_6cr/kv_int8/power/operators_power.csv) |
| `KV-INT4` | `baseline_af5acbf` | ✅ | `4.523 / 474.75` | `4.765` | `21.549` | 基线 | `5.227 / 23.639` | `99.64` | `10.094` | `11.295` | [edap_summary](../../2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/edap_summary.csv) |
| `KV-INT4` | **`rzg_unconstrained`** | ✅ | `4.523 / 474.75` | `4.694` | `21.230` | `-1.48%` | `5.152 / 23.299` (`-1.44%`) | `101.14` | `9.955` (`-1.38%`) | `11.145` (`-1.33%`) | [vs_gate_off](../evidence/full_block/rzg_unconstrained/kv_int4/power/vs_gate_off.csv) · [ops](../evidence/full_block/rzg_unconstrained/kv_int4/power/operators_power.csv) |
| `KV-INT4` | **`rzg_pblock_6cr`** | ✅ | `4.523 / 474.75` | **`4.567`** | **`20.657`** | **`-4.14%`** | **`5.019 / 22.699` (`-3.97%`)** | **`103.94`** | **`9.683` (`-4.08%`)** | **`10.853` (`-3.92%`)** | [vs_gate_off](../evidence/full_block/rzg_pblock_6cr/kv_int4/power/vs_gate_off.csv) · [ops](../evidence/full_block/rzg_pblock_6cr/kv_int4/power/operators_power.csv) |

## 3. 分组结果与分析

### 3.1 门控覆盖率与功能等价性（前置门禁全通过）

- `cr_audit`：基线 `PE_DSP_GATING: gated_cem = 0 / 425`（`CEM` 恒 `1'b1`），两个 rzg arm 均为 **`425 / 425`**（[`baseline_af5acbf_cr_audit.txt`](../evidence/baseline_af5acbf_cr_audit.txt)、[`rzg_unconstrained/route/cr_audit.txt`](../evidence/rzg_unconstrained/route/cr_audit.txt)、[`rzg_pblock_6cr/route/cr_audit.txt`](../evidence/rzg_pblock_6cr/route/cr_audit.txt)）。
- VCS 门禁（开 `+define+V2_ROW_ZERO_GATE`）：`tb_v2_pe` / `tb_resident_slots` / `tb_plane` / `tb_snapshot_reset` 全部 `PASS`；实采 π₀.₅ 三档回放 `BW_PASS` 且 `metrics.txt` 与基线逐字一致；**`512` 拍输出反压检查 `PASS`**。
- 九组门级 `metrics.txt` 与 RTL 基线**完全相同**（`280 35251 30290 33030 9800 442 1 4049 2305 2560` / `280 9951 6952 8240 3920 442 1 1384 825 1024` / `280 10718 240 8904 7840 1325 1 3705 3319 768`），是「零周期代价」的直接证据。

### 3.2 `PE array` 收益随零值率单调放大

| 工况 | 已发射内行对零 | 单行零 | `PE array` 基线 (W) | 纯 RTL 省 (W / %) | +6-CR 省 (W / %) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `qkv_proj_k256` | `15.40%` | `30.47%` | `3.406` | `0.155 / 4.55%` | `0.275 / 8.07%` |
| `down_proj_k256` | `22.02%` | `34.85%` | `2.867` | `0.194 / 6.77%` | `0.310 / 10.81%` |
| `pv_kv4_k768` | `39.09%` | `48.61%` | `0.616` | `0.146 / 23.70%` | `0.238 / 38.64%` |

- `PE array` 占全片动态功耗的 `72.0% / 69.8% / 51.6%`，`Signals` 占 `34.2% / 33.0% / 10.8%`（qkv / down / pv，均以全片动态功耗为分母）。门控只作用在 `u_dut` 内的 `PE array` 层次，却被上层 `Signals` 反升部分抵消，故核级净降幅低于 `PE array` 降幅。
- `Slice Logic` 降幅为 `-0.071 / -0.074 / -0.002 W`，说明被冻结的不只是 DSP：`magnitude_e1`、`signs_e1..e3`、`signed_e4`、`term_e5` 这几拍 Slice 寄存器同样停摆；`pv` 的 `Slice Logic` 基数只有 `0.036 W`，故几乎无收益。
- `DSPs` 分量降 `-0.015 / -0.019 / 0.000 W`，与 `425` 颗 DSP 的 `CEM/CEP` 全部切换为门控一致（`pv` 的 DSP 内翻转本已极低）。

### 3.3 `Signals` 反升：门控的自反代价

- 三个工况 `Signals` 分别 `+0.025 / +0.023 / 0.000 W`（unconstrained）与 `+0.064 / +0.061 / +0.020 W`（6-CR）。
- 机制：`V2_ROW_ZERO_GATE` 在前端新增 `issue_pair_ce`（`5 对 × 11 分块 = 55` 位）与 `issue_row_valid`（`10` 位）两条寄存器化使能树，并在阵列每个 `g_reset_block` 增加 `pair_ce_t1/t2` 与 `row_v_t1..t4` 共 `6` 个影子寄存器（`11 块 × 5 对` 复制），这些网络每拍翻转，直接计入 `Signals`；其扇出跨 8 个 PE 簇，与上一轮 Pblock 实验认定的「横向广播主导 `Signals`」相互印证。
- 定量：`Signals` 的 `+0.064 W` 抵消了 qkv `PE array` 收益的 `23%`（`0.064 / 0.275`），是该特性当前最大的可优化项。
- 6-CR 的 `Signals` 增量比 unconstrained 更大（`+0.064` vs `+0.025`），原因是紧凑布局下使能网络绕线更长、局部开关矩阵负载更高，与上一轮 `arm2` 中 `Signals` 反升 `+0.039 W` 的结论方向一致。

### 3.4 时钟区与 `Clocks`：两个 arm 差异的主要来源

- 纯 RTL 门控使 `u_dut` 活跃时钟区从 `10/20` **升到 `12/20`**（新增使能寄存器的放置把设计摊到两个额外时钟区），因此 `Clocks` 仅 `-0.012 W`（qkv）/ `-0.060 W`（down）/ `-0.178 W`（pv）。`pv` 之所以例外，是因其数据路径活动量本已极低，而 `Clocks` 在基线上就占全片动态功耗的 `56.0%`（`0.668 / 1.193 W`），PE 侧冻结带来的时钟树负载下降被完整体现。
- 叠加 6-CR 紧凑 Pblock 后时钟区压回 **`6/20`**，`Clocks` 才出现稳定大幅下降：`-0.176 / -0.211 / -0.286 W`（`-20.3% / -25.3% / -42.8%`）。
- **结论**：`rzg_pblock_6cr` 相对 `rzg_unconstrained` 的额外收益（`-0.122 / -0.112 / -0.084 W`）**主要来自时钟网络**（`Clocks` 差 `-0.164 / -0.151 / -0.108 W`），而非更多 PE 冻结（`PE array` 差 `-0.120 / -0.116 / -0.092 W` 系同一 RTL 在紧凑布局下的映射差异，`Signals` 反而多 `+0.039 / +0.038 / +0.020 W`）。

### 3.5 资源代价

| arm | LUT | FF | ΔLUT / ΔFF | 说明 |
| :--- | ---: | ---: | ---: | :--- |
| `baseline_af5acbf` | 91,166 | 141,506 | — | — |
| `rzg_unconstrained` | 91,295 | 149,989 | `+129 / +8,483 (+6.0%)` | 前端 `issue_pair_ce`（55 位）+ `issue_row_valid`（10 位）与阵列 `6` 个影子使能寄存器 × 复制 |
| `rzg_pblock_6cr` | 91,240 | 150,967 | `+74 / +9,461 (+6.7%)` | 同一 RTL，紧凑布局额外 FF 复制 `+978` |

LUT 仅 `+74 ~ +129`（`+0.08% ~ +0.14%`），DSP 数量不变（`425`），BRAM 不变。

### 3.6 整块模块功耗、校准精度与面积核算

- **差分能量校准精度**：以 `qkv_proj (K=256, 50 tiles)` 的直接全长 SAIF 对比双前缀差分重建（`10 / 20 tiles`），[`calibration.csv`](../evidence/full_block/rzg_pblock_6cr/kv_int4/power/calibration.csv) 显示能量误差仅 **`-0.020%`**（`rzg_unconstrained`，[`kv_int8/calibration.csv`](../evidence/full_block/rzg_unconstrained/kv_int8/power/calibration.csv)）与 **`-0.012%`**（`rzg_pblock_6cr`）。
- **`KV-INT4` 整块分层功耗构成**：在 `KV-INT4` 整块中，`PE array` 动态功耗在 `rzg_unconstrained` 下为 **`3.318 W`（占核动态 `70.67%`，`15.004 mJ`，[`component_power.csv`](../evidence/full_block/rzg_unconstrained/kv_int4/power/component_power.csv)）**，在 `rzg_pblock_6cr` 下为 **`3.198 W`（`70.01%`，`14.463 mJ`，[`component_power.csv`](../evidence/full_block/rzg_pblock_6cr/kv_int4/power/component_power.csv)）**；`Weight buffer` 为 `1.082 / 1.085 W`（`~23.1%–23.8%`）。
- **审计等效面积（Eq.LUT = LUT + 72 × DSP）**：直接读取复用同一 DCP 产出的 [`rzg_unconstrained/audit/routed_hierarchy.rpt`](../evidence/full_block/rzg_unconstrained/audit/routed_hierarchy.rpt) 与 [`rzg_pblock_6cr/audit/routed_hierarchy.rpt`](../evidence/full_block/rzg_pblock_6cr/audit/routed_hierarchy.rpt)：纯核 Eq.LUT 从基线 `119,373`（`88,773 + 72×425`）微增至 **`119,501 (+128)`** / **`119,450 (+77)`**，顶层 Eq.LUT 从 `121,766` 微增至 **`121,895 (+129)`** / **`121,840 (+74)`**；因此纯核 $\text{EDAP}/N_{\text{MAC}}^2$ 的净降幅（`-1.47% / -4.15%` at `KV8`；`-1.38% / -4.08%` at `KV4`）几乎全部转化为真实能效比提升。

---

## 4. 结论与适用限制

- **核心结论**：
  1. **行级零值操作数隔离是有效的 RTL 级降功耗手段，且收益随稀疏度放大**：`PE array` 省 `4.55% → 23.70%`（对应已发射内行对零率 `15.40% → 39.09%`），`u_dut` 净省 `1.50% / 3.07% / 14.82%`；极高稀疏的 `pv` 层收益最大。
  2. **可与物理布局收益正交叠加**：`V2_ROW_ZERO_GATE` 与 6-CR 紧凑 Pblock 在 200 MHz 合规前提下叠加，达到 `4.11% / 5.84% / 22.10%`，其中时钟网络贡献 `0.164–0.286 W`。
  3. **零周期、零精度代价**：所有工况周期与输出相对基线 100% 逐拍逐位相同（含 `512` 拍反压），可视为纯功耗开关，不影响任何吞吐或数值结论。
  4. **当前上限受 `Signals` 自反代价与 FF 开销约束**：`Signals` 反升 `+0.025 ~ +0.064 W` 抵消约 `1/4` 的 `PE array` 收益；`FF +6.0% ~ +6.7%` 在高占用设计中需评估余量。
- **引用限制（必标）**：
  1. 三组数据均为 **VCS 门级全量 SAIF + Vivado `report_power`**，网表匹配率 `97%`、置信度 `High`，**不含片外 DRAM**；`u_dut` 为核心层次动态功耗，`Total` 另含 `v2_resident_registered` 顶层夹具与片上静态功耗（`0.355–0.402 W`）。
  2. 仅 `rzg_unconstrained`（`WNS +0.196 ns`）与 `rzg_pblock_6cr`（`WNS +0.011 ns`）为 200 MHz 收敛配置，两者均可签核引用；`baseline_af5acbf` 沿用上一轮 `WNS +0.166 ns` 检查点。
  3. `rzg_pblock_6cr` 的 `WNS` 裕量仅 `+0.011 ns`，属「刚好收敛」，不宜在该配置上再叠加其他逻辑改动后沿用本结论。
  4. 工况为**单算子级**回放（`qkv_proj` / `down_proj` / `pv`），非整层或整模型端到端；`pv` 为 `INT4 KV` 配对路径（`reuse=40`）。
  5. 三档工况的 `tiles` 与 `K` 不同，`u_dut` 功耗绝对值**不可横向相加**，只能在同一工况内跨 arm 比较。
  6. 本实验**未做** `power_opt_design` 叠加（上一轮已证明其收益 `< 0.015 W` 且恶化时序）。
  7. **Block 9 整块复测范围限制**：覆盖 `pi05_phaseq_gemm_samples.zip` 中的 6 组 GEMM 算子（`qkv_proj`, `qk`, `pv`, `o_proj`, `gate_up_proj`, `down_proj`，`8` 个查询头沿用采样头复制，共 `1,073,561,600` MAC），**不含 softmax、归一化与片外 DDR 能耗**；沿用混合全长 / 双前缀 SAIF 协议以对齐基线；`rzg_pblock_6cr` 与未门控无约束基线 `af5acbf` 的差值同时包含 `V2_ROW_ZERO_GATE` RTL 门控与 6-CR Pblock 的共同影响（该 arm `WNS = +0.011 ns`）。

---

## 5. 问题与后续

- **`Signals` 自反代价**是下一步首要优化点：`issue_pair_ce`（55 位）与 `row_v_t1..t4` 影子寄存器的每拍翻转成本，可通过一次性寄存 `pair_nz` 后仅在 E1 解码（减少 2 级影子）、或把 `RESET_BLOCKS=11` 的分块使能改为按 `BANK_BITS` 粒度广播来降低。目标：把 `Signals` 增量压到 `< 0.02 W`。
- **FF 开销**（`+6%`）的主要来源是每个 `g_reset_block` 内的 `pair_ce_t1/t2` 与 `row_v_t1..t4` 复制。若改为全局 1 份使能 + `max_fanout` 约束，FF 可下降但时序风险上升，需在 200 MHz 下重新验证。
- **配置与实跑不一致已修正**：`configs/experiment.json` 原 `saif_benchmarks` 声明 `down_proj_k768` 与 `pv 80 tiles`，与实际运行的 `down_proj_k256`（20 tiles）与 `pv_kv4_k768`（40 tiles，`reuse=40`）不符，已按实际工况更新。
- 建议把该特性纳入下一轮整层（Block 9）端到端功耗与 EDAP 复测，量化其在 `4.523 ms / 21.549 mJ` 基线之上的绝对收益。

---

## 6. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-05 | 创建文档 | wolf111108 |
| 2026-12-05 | 完成 2 组 200 MHz 路由收敛与 `3 × 3` 全量门级 SAIF 功耗分析，归档 `evidence/` 并填写结论 | wolf111108 |
| 2026-12-06 | 完成 π₀.₅ Block 9（KV8 / KV4）整块 46/46 门级 SAIF 复测，归档 `evidence/full_block/` 并补齐 EDAP 对比 | wolf111108 |

π₀.₅ Block 9 的完整 GEMM 负载复测沿用实采实验的 KV8/KV4 基线，归档对比总表见 [`../evidence/full_block/block_comparison.csv`](../evidence/full_block/block_comparison.csv)，运行方法与统计口径见[整块复测说明](../../2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/experiment_setup.md#9-行级零值门控的整块复测)。
