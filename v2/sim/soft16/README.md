# Soft16 Phase P 回放与带宽扫描

DUT 为 P8/C256/K_MAX768 的 v2_gemm_core，配置 RESIDENT_TILES=2、默认 64 路排出和 V2_SOFT16_PLANE。A8/W4 的 K 行由 testbench 从文件顺序读取，每个 tile 只装一次，覆盖 4 个平面各自的 compute 与 drain。每个半区在本实验只占用一个 tile，第四个 compute 完成即可重用该半区。两个 bank 在同一条连续时间线上交替，跨 step 持续计时。K=720 时单个活动 tile 占 IA 5,760 B、W 92,160 B，每半区分别有 128 KiB 和 512 KiB。560 个 tile 共传输 54,835,200 B，无需同时驻留。

每路 j 负责通道 4j 至 4j+3，同一通道依次排出 token 7 至 0。每平面 32 个有效拍，560 个 tile 合计 71,680 个有效输出拍。定向回归含逐通道不同指数和输出反压：`python3 v2/sim/soft16/run.py --sim vcs`。32 路对照可在 run.py、measure.py full/sweep 使用 `--lanes 32`，在 run_route.sh 的 soft16 模式追加 `--row32`。power 自动读取扫点宽度并核对 DCP 配置。

## 输入与运行

在仓库根目录使用 Python、NumPy、matplotlib、VCS。沿用产生原 BG50 结果的本地目录（含 summary.json、sim/act.mem、sim/weight.mem）。若只有原始 trace，先生成该输入包：

```bash
bash v2/scripts/run_phasep.sh full --sim vcs --target-bg-sparsity 0.50 --seed 42 --out build/bg50
```

输入生成会运行原 row32 参考回放。以下两项各运行新版 RTL，各自使用新的输出目录：

```bash
python3 v2/sim/soft16/measure.py full build/bg50 build/soft16-l64-full
python3 v2/sim/soft16/measure.py sweep build/bg50 build/soft16-l64-bw
```

full 默认检查 gate_proj 的 10 步、560 个 tile、1,024,000 个有效输出，用不限速的输入做 dense/skip 两次连续仿真。sweep 在 2、4、8、16、32、64、128 GB/s 各做相同的两次仿真。调试较短的已验证输入可传 --allow-subset。每个点验证每一拍的全部 ACC、FP32、坐标和 lane mask，核对发射数、排出数和装载行数。Python 按 signed A8/W4 独立生成各平面参考值，并检查按 1、4、16、64 加权后等于完整点积。反量化指数为 0。workload.json 保存输入变体和文件哈希。

## 读数

metrics.csv 与控制台报告同一带宽下的端到端加速比（dense 周期 / skip 周期）。计时从首次输入服务周期到最终 drain_done 采样沿，包含首块加载等待和最后一拍，排除 reset、scale 配置及核外四平面重组。输入模型为 A/W 共享一个字节预算，每拍最多写一对 136 B 操作数行（8 B IA + 128 B W）。有空闲半区时按带宽累计服务额度，等待 bank 时清空额度；输出 ready 恒为 1，每次握手为 64 对 ACC32/FP32（512 B）。200 MHz 下物理输入上限为 27.2 GB/s，32/64/128 三点应完全重合，脚本逐模式核对。

| 指标 | 定义 |
|---|---|
| latency_ms | 端到端周期 × 5 ns |
| compute_cycles、drain_cycles | 从命令接收到完成的半开区间，覆盖前端与 PE 流水尾部、排出及反量化 |
| load_only_cycles | 未与 compute 或 drain 重叠的输入服务周期，包括等额度的拍 |
| control_cycles | 上述三类之外的命令衔接和完成采样拍。四类相加等于端到端周期 |
| load_compute_overlap、load_drain_overlap | 输入服务与计算、排出的交集，在对应活动窗口中已计入 |
| pe_util_pct | 100 × 发射组数 / 端到端周期，每拍一次发射代表阵列收到一个 digit 平面的 K 位置；含组内的零乘法及 padding |
| throughput_gmac_s | 有效输出数 × K / 端到端纳秒，按原始 A8×W4 MAC 计数 |
| core_dynamic_w | routed core 功能网表 SAIF 驱动的 Vivado 动态功耗估计，包含核内 BRAM |
| energy_mj | core_dynamic_w × latency_ms |

## 功耗与四幅图

从同一 checkout 为功耗导出 core-only OOC 布线网表，保存同目录的 config.txt、summary.csv 和 DCP。板级寄存器夹具用于时序验证，本实验的功耗边界是裸 core。OOC 为独立布局，需单独检查本次 5 ns 路由和时序。

```bash
bash v2/scripts/run_route.sh --soft16-core build/soft16-l64-ooc
python3 v2/sim/soft16/measure.py power build/soft16-l64-bw --core-dcp build/soft16-l64-ooc/v2_gemm_core_routed.dcp
```

sweep 输出 latency_ms.svg、pe_util_pct.svg、throughput_gmac_s.svg；power 增加 core_dynamic_w.svg 和 power.csv。每幅图含 dense 与 skip 两根线。功耗步骤使用 Vivado/XSim、XILINX_VIVADO 和完整扫点目录。逐点执行相同 TB 和输入，通过输出 scoreboard 并比对 RTL 的所有计数，SAIF 只覆盖同一计时窗口。各点 power/<GBps>/<mode>/ 保留 core.saif、saif_match.rpt 和 power.rpt。检查匹配覆盖率后使用结果；功能网表估计忽略延时毛刺，器件静态功耗及外部供数均在测量边界外。14 次完整网表仿真需要额外时间和磁盘空间。

若输入目录保留 sim/dense/rtl_outputs.mem，工具还会逐坐标与旧版已验证的最终 ACC32/FP32 交叉校验。workload.json 中的 checked_previous_outputs 记录是否执行该项。
