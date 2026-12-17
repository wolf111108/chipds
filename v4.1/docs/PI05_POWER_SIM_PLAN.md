# V4.1 接入 MIG 后的 π0.5 Expert Block 9 片上动态功耗仿真

更新于 2026-12-14 · VC709 J1 · 200 MHz · D3 · KV-INT4 · 无 VIO

**结论**　使用 VCS 采集计算核、DMA 和 FAST MIG/PHY 的门级活动，结合 DDR 引脚四态统计，在同一份布线后 DCP 上用 Vivado 估计 FPGA 动态功耗。6 类算子独立回放 11 组，共 840 个 tile。计入最后一次 DDR 写回后，合计 **4.56249 ms、25.45443 mJ、5.57907 W**。这是功能门级仿真驱动的估计，未做板上实测，也未覆盖完整的算子间连续执行。

[Block 汇总](../build/pi05_block_fast.Td3mohHC/block_summary.json) · [11 组明细](../build/pi05_block_fast.Td3mohHC/metrics.csv) · [算子能耗](../build/pi05_block_fast.Td3mohHC/operator_energy.csv) · [原始报告目录](../build/pi05_block_fast.Td3mohHC/) · [本次使用的脚本包](../build/pi05_block_fast.Td3mohHC/simulation_scripts.tar.gz)

## 1. 采集什么，在哪里计算功耗

| 部分 | 仿真中如何获得活动 | 如何计入动态功耗 |
|---|---|---|
| Core、调度、片上 RAM、Softmax、DMA、板级控制 | 从已布线设计导出功能网表，保留实际计算和 AXI 请求 | 采集 DUT 层次 SAIF，回标至原始整片 DCP |
| MIG 控制器和 PHY | 仿真专用 FAST 门级网表响应实际 AXI 请求，执行命令调度、刷新、读写换向和反压 | 同一窗口、同一份 DUT SAIF。按匹配到的网络回标，单独报告覆盖率 |
| FPGA 侧 DDR I/O | 同时观察引脚电平、FPGA 三态控制和 DDR 模型驱动使能 | 保留直接回标值，对缺失活动的独立端口补标，再运行功耗分析 |
| 外部 DDR3 | 8 颗 x8 行为模型接收命令、存储数据、驱动读总线和验证写回 | 位于 DUT 之外，排除颗粒功耗 |

片上时钟、输入输出电路及控制逻辑在全片动态功耗内。排除器件静态功耗、主机、板级供电损耗、上电校准、DDR 预装、UART 发包和任务间等待。每组按给定地址从 DDR 取权重与 IA，结果经 DMA 写回。PV 使用归档激活，组间没有串接完整 SFU 数据流。

J1 的 AXI4 接口为 512 位、200 MHz，理论合计峰值为 12.8 GB/s。实际读写拍数按握手统计，延迟由仿真产生。无需按带宽查表给 MIG 分配功耗，也无需另加一个固定 PHY 功耗值。

### FAST 网表和硬件 DCP 的分工

原硬件 MIG 使用正常校准配置。原始整网表在该仿真环境下未能完成校准。本次在**仿真副本**中恢复 `SIM_BYPASS_INIT_CAL` 参数向下传递，设置 `SIMULATION="TRUE"` 和 `SIM_BYPASS_INIT_CAL="FAST"`，对 MIG 单独做 OOC 综合并导出[功能网表](../build/pi05_ddr_io.NptUHKKR/inputs/FAST/mig_for_v41.v)。测试台等待校准信号实际置位，未强制拉高。FAST 仅用于产生仿真活动，硬件 DCP 保持原样。

计算侧沿用[仿真适配逻辑](../sim/pi05_power/prepare.py)，恢复 AXI 常量和复制的 WREADY，WLAST 从写 DMA 内真正驱动 FIFO 的 LUT 输出 `system_i.writer.memory_i_9.O` 取得。该层次名与网表版本绑定，更换 DCP 后要重新核对。具体输入见[设计哈希](../build/pi05_block_fast.Td3mohHC/design.sha256)和[最终测试台](../build/pi05_block_fast.Td3mohHC/io_tb.sv)。

## 2. 如何切分时间窗口

每组任务独立启动，校准成功后预装 DDR，发送描述符。VCS 用 `$set_toggle_region(sim_tb_top.dut)` 限定统计范围。测试台同时统计 AXI 握手和物理引脚事件。

| 窗口 | 起点 | 终点 | 本次 11 组合计 |
|---|---|---|---:|
| 主窗口 `job` | UI 下降沿发现下一拍会完成描述符握手 | 首次在 UI 下降沿观察到 `done` | 912,357 拍，25.452737 mJ |
| 写回尾段 `tail` | 主窗口停止，输出该 SAIF，清零计数后在同一仿真时刻重新开始 | 8 颗 DDR 模型均已提交预期数量的输出 BL8 突发，且 FPGA 释放全部监视引脚、DDR 读驱动关闭 | 141 拍，0.001696 mJ |
| 写回核验 | 总线释放后 | 补足自 `done` 起的 1,024 拍等待，再读回 DDR 模型 | 仅校验，排除在功耗和延迟之外 |

`done` 包含 AXI 写响应和相关计算完成。MIG 内部仍可能有待送到引脚的数据，因此尾段要用[DDR 模型的写提交计数](../build/pi05_block_fast.Td3mohHC/ddr_block.sv)与总线状态确定。若在 `done` 时已满足条件，尾段为零。若超过 1,024 拍仍未满足，测试失败。本次每组尾段为 12 或 13 拍，共 705 ns，占动态能耗约 0.0067%。该占比仅适用于本次工作负载。

**示例**　[QKV K=256 日志](../build/pi05_block_fast.Td3mohHC/qkv_proj256/vcs.log)记录了 50 个 tile、7,120 个读拍和 2,000 个写拍。主窗口 35,028 拍，尾段 12 拍。按[主窗口报告](../build/pi05_block_fast.Td3mohHC/qkv_proj256/job/annotated/power.rpt)和[尾段报告](../build/pi05_block_fast.Td3mohHC/qkv_proj256/tail/annotated/power.rpt)分别计能后相加。

```text
T = (35,028 + 12) × 5 ns = 0.175200 ms
E = 5.539 W × 0.175140 ms + 2.453 W × 0.000060 ms
  = 0.97024764 mJ
```

## 3. DDR 引脚活动如何补标

1. **按事件采集。** [引脚连接](../build/pi05_block_fast.Td3mohHC/ddr_taps.svh)覆盖 64 根 DQ、8 对 DQS 和 8 根 DM，共 88 根。VCS 监视器经命名管道把事件传给脚本包中的 `stream.py`。按 100 fs 计时，同一时刻只保留稳定值，避免按 200 MHz 采样漏掉 DDR 边沿。正式运行使用管道统计，未启用试验性的 `ddr_online.svh`。
2. **区分读、写、空闲和异常。** FPGA 驱动时记写，DDR 驱动时记读，双方释放且引脚为 Z 时记空闲。检查双驱动、未知使能、驱动中的 X/Z、无驱动却出现有效电平等情况。DQS 每对必须互补或同时释放，且两端方向一致。异常保留在 `ddr_check.json`，该窗口不能通过。
3. **按位计算。** 仅统计同一读段或写段内有效 0↔1 翻转。信号变化率为 `(读翻转数 + 写翻转数) × 1000 / 窗口时长(ns)`，单位 Mtr/s。高电平概率采用有效驱动期间的 `T1 / (T0 + T1)`。三态使能单独保留。整段无有效电平的引脚无条件概率可用，保留原活动。详见[逐引脚统计](../build/pi05_block_fast.Td3mohHC/qkv_proj256/job/ddr_activity.csv)。
4. **回标和复核。** 对每个窗口分别打开硬件 DCP，执行 `read_saif -strip_path sim_tb_top/dut`，生成 `baseline`。保留来源为 `S` 的直接仿真活动，按每个缺失端口的仿真翻转统计执行 `set_switching_activity -signal_rate ... -static_probability ...`。再次执行 `report_power` 与 `report_switching_activity`，生成 `annotated`，逐一核对[来源及数值](../build/pi05_block_fast.Td3mohHC/qkv_proj256/job/pin_audit.csv)。汇总使用后者。

Vivado 2018.3 对差分端口按 P 端设置和报告。116 根 DDR 顶层网络中，扣除 8 根 DQS_N 和 1 根 CK_N 后，独立检查 107 个端口。监视器仍检查 DQS 正负两端。**80 是可能补标的端口数上限**，由 64 根 DQ、8 根 DQS_P 和 8 根 DM 构成。

| 实际窗口 | 补标端口数 | 原始依据 |
|---|---:|---|
| 10 组主窗口 | 每组 80 | [QKV K=256](../build/pi05_block_fast.Td3mohHC/qkv_proj256/job/comparison.csv) 补标后动态功耗由 5.469 W 变为 5.539 W，Core 保持 3.193 W |
| PV K=768 主窗口 | 8 | [仅 DM 需补标](../build/pi05_block_fast.Td3mohHC/pv768/job/pin_audit.csv)，其余引脚已有 SAIF 活动 |
| 11 组尾段 | 0 | [尾段网络来源](../build/pi05_block_fast.Td3mohHC/qkv_proj256/tail/annotated/coverage.json)显示 116 根 DDR 网络已直接回标 |

## 4. 功耗汇总和证据边界

对每个窗口取整片 `Dynamic (W)`，按实际时长加权。每个任务包含主窗口和有效尾段，各计一次。

```text
T_window (ms) = cycles × 0.000005
E_window (mJ) = Dynamic (W) × T_window (ms)
E_block (mJ)  = Σ任务 (E_job + E_tail)
T_block (ms)  = Σ任务 (T_job + T_tail)
P_block (W)   = E_block / T_block
```

本次 1,073,561,600 个有效 MAC，按每 MAC 两次运算、排除 QK 填充列，得到 **470.60 等效稠密 GOPS、84.35 GOPS/W**。Core 平均 3.222 W，MIG 层次平均 2.267 W，其中 PHY 为 1.830 W。I/O 资源类别为 1.065 W，与模块层次重叠。禁止把 PHY 再加到 MIG，或把 I/O 再加到全片动态功耗。

按[论文面积定义](../../paper/v4_en/sections/04_evaluation.tex)取 `Eq.LUT = LUT + 72 × DSP`。用秒、焦耳和 GMAC 计算 `E × T × Eq.LUT / GMAC²`。按同一 Block 时长和[布线后层次资源](../build/vc709.5tGyMBAK/routed_hierarchy.rpt)，整片 119,277 Eq.LUT 对应归一化 EDAP **12.019**，仅取 Core 动态能耗和 104,369 Eq.LUT 时为 **6.074**，单位 J·s·Eq.LUT/GMAC²。该面积模型未额外折算 BRAM、FF 和专用 PHY。

**可信度和限制。** 22 个补标后窗口的 Vivado 置信度均为 High。主窗口全片网络匹配率为 96.94%–96.96%。按各层次报告的网络统计，Core 直接仿真活动约 99.61%，MIG 约 80.21%–80.77%，PHY 约 74.15%–74.55%。`S` 表示仿真直接回标，`A` 表示显式约束，`P` 表示工具传播。High 无法保证每条内部网络的活动准确。

[回标日志](../build/pi05_block_fast.Td3mohHC/qkv_proj256/job/power.log)仍有 `Power 33-288` 和 `33-334` 警告，涉及未知状态占比及仿真活动与时钟约束的一致性。四态监视器仅验证选定的 DDR 引脚。FAST 仿真网表与硬件 MIG 并非逐网相同，未加 SDF，走线延迟引起的毛刺也可能未被充分捕获。论文可将结果表述为“在布线后整片 DCP 上，基于功能门级 SAIF 和 DDR 引脚活动补标的片上动态功耗估计”。

## 5. 实现和工作负载

| 项目 | 基线与核对方式 |
|---|---|
| 实现 | [v41_vc709 布线 DCP](../build/vc709.5tGyMBAK/routed.dcp)，SHA256 为 `70b4c70a99a48a38ebad23ce7dfcd465d62325a1ffccdab2e76772c1c6373614` |
| 时序 | [布线汇总](../build/vc709.5tGyMBAK/summary.csv) 中 WNS +0.029 ns，WHS +0.028 ns，布线和 DRC 错误均为 0。保留 [I/O 延迟约束警告](../build/vc709.5tGyMBAK/check_timing.rpt) |
| RTL | 用 [prepare_rtl.sh](../impl/prepare_rtl.sh) 生成带局部控制修改的副本，与 [DCP 对应的 18 份源码哈希](../build/vc709.5tGyMBAK/prepared_rtl/prepared.sha256) 一一核对。保留 ACC12、Snapshot12、RZG 和 L64 |
| 数据 | [KV-INT4 向量](../../outputs/2026-12-09_pi05_bw4-bw8-saif-power-10x256/kv_int4_vectors/) 每组取 `resident_w.mem`、`act.mem`、`plane.mem`，共 33 份。按 [旧实验哈希](../../outputs/v4_pi05_bw16_20261213_013337_AgyG/inputs.sha256) 核对 |
| 工具 | Vivado 2018.3、VCS P-2019.06-SP2-9。计算侧使用 DCP 导出的功能网表，不加 SDF。门级活动不完整反映走线延迟引起的毛刺 |

每组使用一个描述符，`chunks=1`、`shift=6`、`skip=1`。仅 QK 启用 Softmax，有效列数 1,018。W、IA、Y 起始地址分别为 `0x00100000`、`0x00500000`、`0x00700000`。生成器用 INT32 重算 8,601,600 个平面参考值，核对 ACC12 范围，再生成量化和 Softmax 参考结果。下表为[任务清单](../build/pi05_block_fast.Td3mohHC/jobs.json)与[仿真握手计数](../build/pi05_block_fast.Td3mohHC/metrics.csv)核对后的结果。

| ID | 算子 | K | groups | reuse | 计算 tile | 读拍 R | 写拍 W |
|---|---|---:|---:|---:|---:|---:|---:|
| 01 | QKV | 768 | 10 | 5 | 50 | 21,360 | 2,000 |
| 02 | QKV | 256 | 10 | 5 | 50 | 7,120 | 2,000 |
| 03 | QK + Softmax | 256 | 1 | 40 | 160 | 3,648 | 6,400 |
| 04 | PV | 768 | 1 | 40 | 40 | 6,336 | 1,600 |
| 05 | PV | 250 | 1 | 40 | 40 | 2,100 | 1,600 |
| 06 | O | 768 | 8 | 5 | 40 | 17,088 | 1,600 |
| 07 | O | 512 | 4 | 5 | 20 | 5,696 | 800 |
| 08 | Gate/Up | 768 | 32 | 5 | 160 | 68,352 | 6,400 |
| 09 | Gate/Up | 256 | 32 | 5 | 160 | 22,784 | 6,400 |
| 10 | Down | 768 | 20 | 5 | 100 | 42,720 | 4,000 |
| 11 | Down | 256 | 4 | 5 | 20 | 2,848 | 800 |
| **合计** | | | | | **840** | **200,052** | **33,600** |

按 [DMA 内存布局](../../v3.1/README.md#任务与内存布局) 生成地址。令 `C=4` 表示 QK，其余 `C=1`，`N=groups × reuse`。每行读权重 `2 × K × C × groups` 拍，读 IA `N × ceil(160 × ceil(K/16) / 64)` 拍，写回 `40 × C × N` 拍。合计 **14,953,728 B**，包含对齐填充。QK 的四个列块共用同一份 IA，按 M 行块优先重排参考结果。PV 的 K=250 需在每块末尾补到 256。

## 6. 复核与复现

**复核已有结果。** 本次 [批处理日志](../build/pi05_block_fast.Td3mohHC/batch.log)显示 QKV K=256 先通过，随后自动启动其余 10 组。每组逐拍检查 AXI 数据、突发边界、LAST、响应、发射数和最终 DDR 写回。11 组全部通过后才生成 Block 汇总。以下命令从仓库根目录执行。

```bash
run=v4.1/build/pi05_block_fast.Td3mohHC
(cd "$run" && sha256sum --quiet -c reports.sha256)
cat "$run"/{stage.txt,exit_code.txt,progress.json,block_summary.json}
```

**复现本次 FAST 实验。** 使用本轮归档的 `launch.sh`、`batch.py`、`fixture.py`、`stream.py` 和 Tcl 脚本。原 `v4.1/sim/pi05_power/run.sh` 启动的是早期 MIG RTL 混合流程，`run_ddr_io.sh` 只用于 K=16 单 tile。原始[启动命令](../build/pi05_block_fast.Td3mohHC/command.txt)引用临时目录，下面从脚本包恢复到新目录。

脚本包只含运行脚本。复现依赖原主机工具链、[环境脚本](../sim/pi05_power/env.sh)、上表的 DCP 与向量、[FAST 网表及测试台](../build/pi05_ddr_io.NptUHKKR/inputs/)、[计算侧网表与 DDR 模型](../build/pi05_wlast.ACafPI8d/)及[向量校验清单](../build/pi05_mix.TOin76b0/vectors.sha256)。检查 `/dev/shm` 和项目配额。脚本校验设计、输入和编译来源，不重新综合或布线。

```bash
root=$PWD
run="$root/v4.1/build/pi05_block_fast.Td3mohHC"
scripts=$(mktemp -d /tmp/v41_fast_replay.XXXXXXXX)
out=$(mktemp -d "$root/v4.1/build/pi05_block_fast.XXXXXXXX")
(cd "$run" && grep '  simulation_scripts.tar.gz$' scripts.sha256 | sha256sum -c -) &&
tar -xzf "$run/simulation_scripts.tar.gz" -C "$scripts" &&
bash -n "$scripts/launch.sh" && {
    echo "$out"
    setsid nohup bash "$scripts/launch.sh" "$out" "$root" > "$out/launcher.log" 2>&1 < /dev/null &
    disown
}
```

一次编译，最多并发 4 个 VCS 和 2 个 Vivado。首组失败则停止批处理。后续单组失败时保留 `failure.log`，其他独立任务继续。查看 `stage.txt`、`batch.log`、`progress.json` 和 `exit_code.txt`。每个任务的 `job/` 和有效的 `tail/` 各自保存 `dut.saif.gz`、引脚统计、补标前后报告和逐端口审计。原始报告校验清单见 [reports.sha256](../build/pi05_block_fast.Td3mohHC/reports.sha256)。
