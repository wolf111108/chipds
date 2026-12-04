# 10×256 板级 200 MHz 真实采样 π₀.₅（`INT8 KV` 与 `INT4 KV`）门级 SAIF 功耗与 EDAP 归档（`fb22ccb`）

## 1. 结论先行表

在 **VC709（`xc7vx690tffg1761-2`）200 MHz（`5.000 ns`）已一次布线收敛** 的两份 `10×256` 板级寄存顶层网表（`af5acbf`：`serial` `WNS +0.099 ns / WHS 0.000 ns`，`snapshot` `WNS +0.166 ns / WHS 0.000 ns`）上，使用真实推理抓取的 π₀.₅ Action Expert 单层样本（Block 9，`logical_macs = 1,073,561,600` MAC = `2.1471232 GOPS`，8 头 MQA 沿 `M=400` 跨头共享单份 KV，片外输入带宽上限 `16 GB/s`），完成 **VCS RTL 全量周期测量 + VCS 门级 `funcsim` SAIF + Vivado `report_power` 实测**（全部门级任务 `BW_PASS`，Vivado `Design Nets Matched = 97%`、`Confidence = High`）：

| KV 精度 | 配置 | 周期 | 延迟 (ms) | 等效吞吐 (GOPS) | 片外输入 (MB) | 核动态功耗 `u_dut` (W) | 核动态能耗 $E_{\text{core}}$ (mJ) | 核能效 (GOPS/W) | 全片总能耗 $E_{\text{chip}}$ (mJ) | 核 EDAP ($\text{J}\cdot\text{s}\cdot\text{Eq.LUT}$) | 归一化核 $\text{EDAP}/N_{\text{MAC}}^2$ ($/\text{GMAC}^2$) |
| :---: | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **INT8** | `dense_l64` | 2,265,400 | 11.327 | 189.56 | 69.18 | 3.569 | 40.422 | 53.12 | 45.651 | 46.094 | 39.994 |
| **INT8** | `skip_l64` | 1,297,510 | 6.488 | 330.96 | 69.18 | 4.344 | 28.180 (−30.28%) | 76.19 | 31.325 (−31.38%) | 18.405 | 15.969 |
| **INT8** | `skip_l64_snapshot_reuse` | 1,036,983 | 5.185 | 414.11 | 14.19 | 4.734 | **24.545** (−39.28%) | **87.48** | **26.937** (−40.99%) | **15.192** | **13.181** |
| **INT4** | `dense_l64` | 1,883,000 | 9.415 | 228.05 | 57.91 | 3.623 | 34.110 | 62.95 | 38.463 | 32.331 | 28.052 |
| **INT4** | `skip_l64` | 1,086,502 | 5.433 | 395.24 | 57.91 | 4.449 | 24.169 | 88.84 | 26.813 | 13.218 | 11.469 |
| **INT4** | **`skip_l64_snapshot_reuse`** | **904,527** | **4.523** | **474.75** | **13.11** | 4.765 | **21.549** (−46.69% vs KV8 dense) | **99.64** | **23.639** (−48.22% vs KV8 dense) | **11.634** | **10.094** |

> **核心结论**：
> 1. **真实稀疏 + 双 ACC 快照 + 片上权重驻留（`KV-INT8`）**：单层延迟从 `11.327 ms` 降至 **`5.185 ms`（`2.185×`）**，片外权重流量从 `64.16 MB` 降至 **`9.17 MB`（−85.70%）**，核动态能耗下降 **39.28%**（全片总能耗下降 **40.99%**）；计入 `drain_q` 40,960 FF 带来的 `+18.58%` 等效面积代价（`Eq.LUT: 100,673 → 119,373`）后，核 EDAP 仍从 `46.094` 降至 **`15.192`（降低 67.04%，优 `3.034×`）**。
> 2. **注意力 KV Cache 从 `INT8` 对称量化为按列 `INT4`（Scheme A）**：消除 `qk` 的串行双趟扫描（`230,955 → 115,723` 拍，`1.996×`）与 `pv` 的高低半字节配对翻倍（`36,288 → 19,064` 拍，`1.903×`），二者能耗分别下降 **51.74%** 与 **52.56%**、单算子归一化 EDAP 分别改善 **`4.135×`** 与 **`4.013×`**；整层 `skip_l64_snapshot_reuse` 进一步推进至 **`4.523 ms`（相对 KV8 dense `2.505×`）、`474.75 GOPS`、`99.64 GOPS/W`**，归一化核 $\text{EDAP}/N_{\text{MAC}}^2$ 达 **`10.094` $/\text{GMAC}^2$（相对 KV8 dense 降低 74.76%，优 `3.962×`；全片口径降低 75.57%，优 `4.094×`）**。

---

## 2. 运行条件与输入 / 网表哈希溯源

| 项目 | 值 |
| :--- | :--- |
| 主机 | `gpupro6000a`（Linux x86_64） |
| 源码分支与提交 | `feat/v2-sparse-gemm-10x256` @ **`fb22ccb`**（DCP 布线基线提交 `af5acbf`） |
| 仿真与功耗工具链 | Synopsys VCS `P-2019.06-SP2-9` · Xilinx Vivado `2018.3`（build 2405991） |
| 目标器件与时钟 | `xc7vx690tffg1761-2`（VC709），`5.000 ns`（`200.0 MHz`），片外输入速率 `80 B/cycle`（`16 GB/s`） |
| 阵列与硬件配置 | `P=10, C=256, K_MAX=768, ROW_DRAIN_LANES=64, IA_WINDOW_WRITE=1`，`V2_SOFT16_PLANE` |
| `serial` 路由检查点 | `build/registered-serial-10x256-af5acbf/v2_resident_registered_routed.dcp`（`WNS +0.099 ns / WHS 0.000 ns`，`u_dut` `70,073 LUT / 425 DSP`，顶层 `72,466 LUT / 425 DSP`）<br>SHA256: `b2c053cd58cecbbbad8a6aaec3cc399d860fd519893bbd117a225f1bacfee3b6` |
| `snapshot` 路由检查点 | `build/registered-snapshot-10x256-af5acbf/v2_resident_registered_routed.dcp`（`WNS +0.166 ns / WHS 0.000 ns`，`u_dut` `88,773 LUT / 425 DSP`，顶层 `91,166 LUT / 425 DSP`）<br>SHA256: `e59d3385186d86cff7df8d7d95c438585032d97b4c1932feda7f01f7286cbdb1` |
| 真实抓取样本包 | `pi05_phaseq_gemm_samples.zip`（`candidates/expert/`，Block 9 / 18 层，`denoise flow_step=0`，968 前缀 + 50 动作槽位 = 1018 KV 长度）<br>SHA256: `2d2861c4059cb201add3954e6cd7600be14422a236016736f7cc1dd4e793bbb1` |
| 原始 `manifest.json` SHA256 | `1dcaba826ab15b461696855bd8cd390854298fff02ca739cb5ce92871e225f04` |
| 派生输入清单 SHA256 | `kv_int8/inputs_manifest.json`: `9e8459e0cd785fa6f8e56c2ce8dae7edefc7330776fa0cb95286f3bb202a6aee`<br>`kv_int4/inputs_manifest.json`: `0e54b65f990bf51c04b9903ab9c42ed1120614021a67914184eb415d71d36246` |
| 6 个融合 GEMM 真实 P=10 BG 跳零率 | `qkv_proj` `41.23%` · `qk` `37.83%` · `pv` **`98.48%`** · `o_proj` `46.43%` · `gate_up_proj` `41.13%` · `down_proj` `65.46%` |

---

## 3. 原始复现命令

```bash
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh

# 一键串行完成 Round 1 (kv_int8) + Round 2 (kv_int4) 的 VCS RTL 测量、门级 SAIF 与 Vivado 功耗汇总
bash v2/scripts/run_pi05_captured_suite.sh \
  pi05_phaseq_gemm_samples.zip build/pi05-captured-suite-10x256
```

等价 Python 入口（支持断点续跑）：

```bash
python3 v2/sim/soft16/pi05_captured.py run-suite \
  pi05_phaseq_gemm_samples.zip build/pi05-captured-suite-10x256 \
  --serial-dcp build/registered-serial-10x256-af5acbf/v2_resident_registered_routed.dcp \
  --snapshot-dcp build/registered-snapshot-10x256-af5acbf/v2_resident_registered_routed.dcp \
  --vcs-jobs 6 --vivado-jobs 4 --sim-tmp-parent /dev/shm
```

---

## 4. 通过的阶段与校准校验

1. **VCS RTL 全量回放**：`kv_int8`（10 个 `(operator, K)` 组 × 3 配置 = 30 组）与 `kv_int4`（9 个 `(operator, K)` 组 × 3 配置 = 27 组，因 `pv` 单趟 `N=256` 仍按 `K=768 + K=250` 切分、`qk` 单趟 `K=256`）全部记分板逐拍比对 `BW_PASS`。
2. **门级 `funcsim` + VCS 原生 SAIF + Vivado `report_power`**：
   - `kv_int8` 共 60 个门级任务（模拟门级总拍数 `1,345,709` 拍），`kv_int4` 共 58 个门级任务（仅重跑发生变化的 `qk` 与 `pv` 共 13 个任务，`405,157` 拍，其余 4 个线性层直接精确复用同一 W4 实测值）；全部任务输出 `BW_PASS`，所有 Vivado 报告均达到 **`Design Nets Matched = 97% (325,226 / 334,049)`、`Confidence Level = High`**。
3. **两前缀精确差分（`exact_differential`）对全量 50-tile SAIF 校准（`kv_int8/power/calibration.csv`）**：
   在 `qkv_proj (K=256, 50 tiles)` 上对比全量 50-tile 门级 SAIF 与两前缀精确差分法（消去 `w_group < 2` 启动瞬态与 `w_group == w_groups` 收尾瞬态）：
   - `dense_l64`（`short=4, long=12`）：全量 `1,150.71 µJ` vs 差分 `1,151.91 µJ`，误差 **`+0.105%`**；
   - `skip_l64`（`short=4, long=12`）：全量 `899.05 µJ` vs 差分 `899.33 µJ`，误差 **`+0.032%`**；
   - `skip_l64_snapshot_reuse`（`short=10, long=20`）：全量 `816.75 µJ` vs 差分 `816.78 µJ`，误差 **`+0.0039%`**。
4. **原始报告逐字节 `cmp` 审计**：从 `build/pi05-captured-suite-10x256/` 原样复制 74 份原始报告/CSV/JSON/日志至本目录后，使用 `filecmp.cmp(..., shallow=False)` 逐字节核对：**`OK=74, BAD=0`**。

---

## 5. 失败的阶段与恢复记录

- **初次汇总阶段叶级 0 mW 过滤异常（已于 `fb22ccb` 修复并无损续跑）**：
  在 `kv_int8` 60/60 个门级 SAIF + Vivado 任务全部跑完（`BW_PASS`）后，汇总脚本解析 `pv (skip_l64_snapshot_reuse)` 的 `power.rpt` 时抛出 `ValueError: hierarchy dequant: matched 63/64 rows in power.rpt`（见 `logs/pi05_captured_suite.log` 末尾）。
  **原因**：`pv` 的真实 P=10 跳零率高达 `98.48%`，其中 1 个 `u_dequant` 通道动态功耗低于 Vivado 文本表阈值（`< 0.001 W`，四舍五入为 `0 mW`）而被 `By Hierarchy` 省略。
  **处理**：在 `pi05_power.py` 的 `parse_components()` 中允许叶子实例数组匹配 `0 <= count <= expected`（总核动态功耗仍严格读取父级 `u_dut` 行，守恒不受影响），随后续跑一次通过（见 `logs/pi05_captured_suite_resume.log` 末尾 `=== ALL CAPTURED PI05 RUNS (INT8 KV & INT4 KV) COMPLETED SUCCESSFULLY ===`）。

---

## 6. 逐算子与分模块功耗、能耗及 EDAP 明细

### 6.1 逐算子对比（`skip_l64_snapshot_reuse`：`KV-INT8` vs `KV-INT4`）

| 算子 | `[M, K, N]` | P=10 跳零率 | KV8 周期 / 延迟 | KV4 周期 / 延迟 | KV4 加速比 | KV8 核功耗 / 能耗 | KV4 核功耗 / 能耗 | 能耗降幅 | KV8 归一化核 EDAP ($/\text{GMAC}^2$) | KV4 归一化核 EDAP ($/\text{GMAC}^2$) |
| :--- | :---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `qkv_proj` | `[50,1024,2560]` | 41.23% | 130,935 / 0.655 ms | 同左（W4 线性层） | 1.000× | 4.837 W / 3,166.6 µJ | 同左 | 0.00% | 14.405 | 14.405 |
| **`qk`** | `[400,256,1018]` | 37.83% | 230,955 / 1.155 ms | **115,723 / 0.579 ms** | **1.996×** | 4.765 W / 5,502.0 µJ | **4.589 W / 2,655.3 µJ** | **−51.74%** | 69.796 | **16.877** (`4.135×`) |
| **`pv`** | `[400,1018,256]` | **98.48%** | 36,288 / 0.181 ms | **19,064 / 0.095 ms** | **1.903×** | 1.560 W / 283.1 µJ | **1.409 W / 134.3 µJ** | **−52.56%** | 0.564 | **0.141** (`4.013×`) |
| `o_proj` | `[50,2048,1024]` | 46.43% | 95,543 / 0.478 ms | 同左（W4 线性层） | 1.000× | 4.924 W / 2,352.2 µJ | 同左 | 0.00% | 12.200 | 12.200 |
| `gate_up_proj` | `[50,1024,8192]` | 41.13% | 414,313 / 2.072 ms | 同左（W4 线性层） | 1.000× | 4.952 W / 10,257.9 µJ | 同左 | 0.00% | 14.419 | 14.419 |
| `down_proj` | `[50,4096,1024]` | 65.46% | 128,949 / 0.645 ms | 同左（W4 线性层） | 1.000× | 4.626 W / 2,982.8 µJ | 同左 | 0.00% | 5.220 | 5.220 |

### 6.2 核内分模块动态功耗与单层能耗拆解（`u_dut`）

| 子模块 | KV8 `dense` (W / mJ) | KV8 `skip` (W / mJ) | KV8 `snapshot_reuse` (W / mJ) | KV4 `snapshot_reuse` (W / mJ) |
| :--- | ---: | ---: | ---: | ---: |
| PE array (`u_pe_array`) | 2.132 / 24.149 | 2.844 / 18.450 | 3.468 / 17.981 | 3.479 / 15.732 |
| Weight buffer (`u_mm_tile_ram_w*`) | 1.193 / 13.513 | 1.221 / 7.922 | 0.999 / **5.182** | 1.024 / **4.630** |
| Dequantizers (`u_dequant*`) | 0.088 / 0.994 | 0.083 / 0.541 | 0.081 / 0.422 | 0.076 / 0.345 |
| Output drain & FIFO | 0.072 / 0.821 | 0.087 / 0.565 | 0.077 / 0.401 | 0.078 / 0.354 |
| Sparse frontend & operand ctrl | 0.062 / 0.708 | 0.068 / 0.444 | 0.054 / 0.280 | 0.055 / 0.251 |
| IA buffer (`u_mm_tile_ram_act`) | 0.021 / 0.238 | 0.039 / 0.256 | 0.053 / 0.274 | 0.052 / 0.235 |
| Control, clocks & residual | <0.001 / <0.001 | <0.001 / 0.003 | 0.001 / 0.004 | <0.001 / 0.002 |
| **Core dynamic total (`u_dut`)** | **3.569 / 40.422** | **4.344 / 28.180** | **4.734 / 24.545** | **4.765 / 21.549** |

### 6.3 EDAP 与工作负载归一化 $\text{EDAP} / N_{\text{MAC}}^2$（`edap_summary.csv`）

定义：
$$\text{Area}_{\text{eq}} = \text{LUT} + 72 \times \text{DSP}, \qquad \text{EDAP} = E_{\text{block}} \times D_{\text{block}} \times \text{Area}_{\text{eq}}, \qquad \text{Norm-EDAP} = \frac{\text{EDAP}}{N_{\text{MAC}}^2}$$

其中 $N_{\text{MAC}} = 1,073,561,600 = 1.0735616\text{ GMAC}$，$N_{\text{MAC}}^2 = 1.15253450899456 \times 10^{18}\text{ MAC}^2 = 1.1525345\text{ GMAC}^2$，`DSP = 425`（`72 × 425 = 30,600 Eq.LUT`）：
- **纯核口径（`u_dut`）**：`serial` 为 `70,073 + 30,600 = 100,673 Eq.LUT`，`snapshot` 为 `88,773 + 30,600 = 119,373 Eq.LUT`（`+18.58%`）；
- **全片板级顶层口径（`v2_resident_registered` + 器件静态功耗）**：`serial` 为 `72,466 + 30,600 = 103,066 Eq.LUT`，`snapshot` 为 `91,166 + 30,600 = 121,766 Eq.LUT`（`+18.14%`）。

| KV 精度 | 配置 | 纯核 `Eq.LUT` | 纯核 EDAP ($\text{J}\cdot\text{s}\cdot\text{Eq.LUT}$) | 纯核 $\text{EDAP}/N_{\text{MAC}}^2$ ($\times 10^{-17}\text{ J}\cdot\text{s}\cdot\text{Eq.LUT}/\text{MAC}^2$) | 纯核 $\text{EDAP}/N_{\text{MAC}}^2$ ($/\text{GMAC}^2$) | 全片 EDAP ($\text{J}\cdot\text{s}\cdot\text{Eq.LUT}$) | 全片 $\text{EDAP}/N_{\text{MAC}}^2$ ($/\text{GMAC}^2$) | 相对 KV8 Dense 改善倍数（纯核 / 全片） |
| :---: | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| **INT8** | `dense_l64` | 100,673 | 46.094 | 3.999 | 39.994 | 53.294 | 46.240 | 1.000× / 1.000× |
| **INT8** | `skip_l64` | 100,673 | 18.405 | 1.597 | 15.969 | 20.945 | 18.173 | 2.504× / 2.544× |
| **INT8** | `skip_l64_snapshot_reuse` | 119,373 | **15.192** | **1.318** | **13.181** | **17.006** | **14.756** | **3.034× / 3.134×** |
| **INT4** | `dense_l64` | 100,673 | 32.331 | 2.805 | 28.052 | 37.324 | 32.384 | 1.426× / 1.428× |
| **INT4** | `skip_l64` | 100,673 | 13.218 | 1.147 | 11.469 | 15.013 | 13.026 | 3.487× / 3.550× |
| **INT4** | **`skip_l64_snapshot_reuse`** | 119,373 | **11.634** | **1.009** | **10.094** | **13.018** | **11.295** | **3.962× / 4.094×** |

---

## 7. 已排除的怀疑与关键差异说明

1. **`vcs_rtl/block.csv` 与 `power/block_power.csv` 在 `skip_l64` 上的 60 / 30 拍微小差异（`0.0046%`）已核实**：
   - `vcs_rtl/block.csv` 沿用历史 `phaseq_expert.py` 口径，对 `dense_l64` / `skip_l64` 编译窄 IA 写口（`IA_WINDOW_WRITE=0`），`skip_l64` 周期为 `1,297,450`（KV8）/ `1,086,472`（KV4）；
   - `power/block_power.csv` 运行在已布线收敛的 `registered-serial-10x256-af5acbf` 网表上，该网表综合时启用了 `IA_WINDOW_WRITE=1`（160 B 窗口按 16-row credit 粒度更新），使 `pv` 在 `skip_l64` 下多 `60` 拍（KV8）/ `30` 拍（KV4），总周期为 `1,297,510` / `1,086,502`。
   - `dense_l64`（`2,265,400` / `1,883,000`）与 `skip_l64_snapshot_reuse`（`1,036,983` / `904,527`）在两套流程中 **100% 逐拍一致**。
2. **为何 `skip_l64 → skip_l64_snapshot_reuse` 瞬时核功耗升高（`4.344 → 4.734 W`），但单层总能耗反而下降 `12.90%`**：
   - 一方面，快照重叠排空把计算吞吐密度拉高了 `1.251×`（单位时间内有效翻转更密集），因此能耗随延迟缩短净降；
   - 另一方面，`snapshot` 网表新增的 `40,960` 个 `drain_q` 触发器虽在非 `drain_start` 拍保持 `CE=0`（数据零翻转，`activity_drain.rpt` 实测 `signal_rate ≈ 0.35%–5%`），但全部 `40,960` 个 `.C` 时钟端每拍仍接收 `200 MHz` 时钟翻转，贡献约 `0.25–0.33 W` 静态时钟树负载（后续若采用 `BUFGCE` 脉冲门控时钟可进一步消除该项）。
3. **VCS 原生门级 SAIF 与 XSim SAIF 对比已交叉验证**：
   - XSim `log_saif` 会枚举网表中 `1.25 M` 个空 `NetRegassign*` 作用域，单任务耗时 `>53 min`、SAIF 体积 `5.95 GB`；VCS `$set_gate_level_monitoring("on")` 单任务约 `1 min`、SAIF 体积 `116 MB`（小 `51×`），且 Vivado `read_saif` 匹配率同为 **`97%`（`Confidence = High`）**。

---

## 8. 适用条件与引用限制（引用必标）

1. **物理实现边界**：所有门级仿真与功耗均基于 VC709 板级寄存顶层 `v2_resident_registered` 的 **200 MHz 已布线网表**（含端口 launch/capture 寄存器夹具，不含片外 DDR 控制器 / PCIe / 真实板级 IO pad）；不可与裸核 OOC 资源/功耗混用。
2. **功耗范围标注**：引用功耗与能耗时必须区分 **`u_dut` 纯核动态功耗**（不含器件静态漏电 `~0.44 W` 与夹具寄存器 `~0.02–0.03 W`）与 **`v2_resident_registered` 全片板级总功耗**（含静态 + 夹具）；二者均 **不含片外 DRAM 读写功耗**（片外流量已单独列出：`69.18 MB → 14.19 MB → 13.11 MB`）。
3. **工作负载范围**：输入来自真实推理抓取的 π₀.₅ Action Expert Block 9（`flow_step=0`）；注意力 `qk` / `pv` 采用样本包提供的 `head 0` 真实激活与 KV，沿 `M=400` 复制为 8 个查询头并共享单份 MQA KV（与 π₀.₅ 8:1 GQA/MQA 硬件数据流一致）；18 层 × 10 扩散步（`diffusion_*_energy_mj`）由 Block 9 乘 `180` 线性外推得到，标注为推算值。
4. **严禁跨数据集混图**：本归档为 **真实抓取 π₀.₅ 激活/权重** 结果，不可与合成 `BG50`（`evidence/pi05_bg50_mqa_10x256_af5acbf/`）混在同一张稀疏率趋势曲线上。
5. **精度说明**：Round 2（`kv_int4`）采用按列对称线性量化（Scheme A，`[-8, 7]`）评估硬件周期、带宽、功耗与 EDAP 收益上限，**未跑端到端机器人策略成功率回归**。

---

## 9. 文件清单（共 76 个文件，其中 74 个原始产物 `cmp` `OK=74, BAD=0`）

- `README.md`：本归档说明文档
- `suite_summary.json`、`kv_int8_vs_int4_comparison.csv`：`KV-INT8` 与 `KV-INT4` 顶层汇总与直接对比表
- `edap_summary.csv`、`operators_edap.csv`：整层与逐算子 EDAP 及 $\text{EDAP}/N_{\text{MAC}}^2$ 计算表
- `checkpoints/{serial,snapshot}/{timing.rpt,route_status.rpt}`：所基于的两份 200 MHz 收敛网表时序与布线状态报告（4 个文件）
- `kv_int8/`：
  - `inputs_manifest.json`：真实抓取样本 SHA256 与 P=10 稀疏率清单
  - `vcs_rtl/{block.csv,operators.csv,groups.csv,workload.json}`：VCS RTL 全量回放结果
  - `power/{block_power.csv,operators_power.csv,groups_power.csv,component_power.csv,calibration.csv,rtl_groups.csv,energy_summary.json}`：门级 SAIF 功耗与能耗汇总
  - `raw_gate/qkv_proj/k256/{dense_l64,skip_l64,skip_l64_snapshot_reuse}/full/*`：50-tile 全量校准原始 Vivado 报告（18 个文件）
  - `raw_gate/qk/k256/skip_l64_snapshot_reuse/l160/*`、`raw_gate/pv/k768/skip_l64_snapshot_reuse/full/*`：注意力关键算子原始 Vivado 报告（12 个文件）
- `kv_int4/`：
  - `inputs_manifest.json`：Scheme A 按列对称 `INT4 KV` 派生输入 SHA256 清单
  - `vcs_rtl/{block.csv,operators.csv,groups.csv,workload.json}`：`KV-INT4` VCS RTL 全量回放结果
  - `power/{block_power.csv,operators_power.csv,groups_power.csv,component_power.csv,calibration.csv,rtl_groups.csv,energy_summary.json}`：`KV-INT4` 门级 SAIF 功耗与能耗汇总
  - `raw_gate/qk/k256/skip_l64_snapshot_reuse/l160/*`、`raw_gate/pv/k768/skip_l64_snapshot_reuse/full/*`：`KV-INT4` 注意力关键算子原始 Vivado 报告（12 个文件）
- `logs/{pi05_captured_suite.log,pi05_captured_suite_resume.log}`：完整后台运行与续跑原始日志
