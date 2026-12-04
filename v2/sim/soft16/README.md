# Soft16 GEMM 仿真

## 10×256 Expert block 三配置测试

在仓库根目录执行，默认依次测试实采 SmolVLA Expert 和合成 π₀.₅ Expert，各跑三组消融。物理阵列固定 P10/C256，L64 每平面排出 40 拍。安装 Python 3、NumPy 并加载 VCS，或用 `--sim verilator` / `--sim iverilog`。输出目录须为新目录。

```bash
bash v2/scripts/run_experts_10x256.sh build/experts-10x256 --sim vcs
# 单测合成 π₀.₅，自定义实际送入注意力的前缀 KV 长度
bash v2/scripts/run_experts_10x256.sh build/pi05-prefix512 --workload pi05 --prefix-tokens 512
# 单测原始采样目录
bash v2/scripts/run_experts_10x256.sh build/smol-10x256 --workload smolvla --samples /path/to/candidates/expert
```

默认 `--gbps 16`，5 ns/拍。三组按顺序为稠密串行排出 `dense_l64`、BG 跳过串行排出 `skip_l64`、BG 跳过 + ACC snapshot + 宽 IA 写口 + 权重复用 `skip_l64_snapshot_reuse`。各配置读取相同输入，周期覆盖本组首拍装载至末拍排空。两个模型各自输出 `block.csv`（总周期、GOPS、加速比）、`operators.csv` 与 `groups.csv`。加 `--prepare-only` 可只生成输入、核对所有整数结果和逐平面向量。需要板级资源时使用 `bash v2/scripts/run_route.sh --registered-window-snapshot build/route-10x256`。

**SmolVLA** 默认读取 `data/2026-12-01_phaseQ_block-bg/candidates/expert/` 的 manifest 和九份原始 NPZ，逐项校验 SHA256。沿用此前的 Q/K/V 和 Gate/Up 拼接、paired PV，以及 head 0 实测周期乘 15 头的口径。BG 按 10 个 token 重新统计。

**π₀.₅** 采用 OpenPI 的 `pi05=True`、`gemma_300m`，batch=1，取一个 Expert block 和一个去噪步。设前缀槽位数为 F，总 KV 长度 S=F+50。默认 F=968，代表 3 张 224×224 图像、14×14 patch、200 个文本/状态槽位的定长填充场景。`--prefix-tokens` 可改成部署时保留的长度。[Expert 配置与 block](https://github.com/Physical-Intelligence/openpi/blob/215abfb217dbac7d5f1273282331b9b1866c0479/src/openpi/models/gemma.py) · [图像及 prompt 配置](https://github.com/Physical-Intelligence/openpi/blob/215abfb217dbac7d5f1273282331b9b1866c0479/src/openpi/models/pi0_config.py) · [前缀缓存与去噪](https://github.com/Physical-Intelligence/openpi/blob/215abfb217dbac7d5f1273282331b9b1866c0479/src/openpi/models/pi0.py)

| Block 内 GEMM | M | K | N | 调用与映射 |
|---|---:|---:|---:|---|
| Attention / FFN 的 adaRMS 条件投影 | 1 | 1024 | 3072 | 共用时间向量，独立权重，各一次 |
| Q、K、V 投影 | 50 | 1024 | 2048、256、256 | 同一 IA，拼接 N=2560 |
| QK | 50×8 | 256 | S | 8 个 Q 头沿 M 拼接（400 行），跨头复用单份 K；INT8 RHS 双 W4 pass |
| PV | 50×8 | S | 256 | 8 个概率矩阵沿 M 拼接（400 行），跨头复用单份 V；低高半字节并排 |
| O 投影 | 50 | 2048 | 1024 | 一次 |
| Gate、Up 投影 | 50 | 1024 | 4096、4096 | 同一 IA，拼接 N=8192 |
| Down 投影 | 50 | 4096 | 1024 | 一次 |

共 25 个逻辑矩阵乘法，融合后 8 个作业（含解耦 W/IA 读半区下的 8 头 MQA 跨头 KV 复用）。默认合计 **1,079,853,056 MAC**。本项为定点架构实验，线性层及条件投影采用 A8/W4，QK/PV 采用 A8/A8。块外的动作输入/输出投影、共享时间 MLP、最终归一化，以及 softmax 等非 GEMM 运算单独计量。每个算子输入独立合成，刻意保留共享 IA、单头 KV 缓存和两处调制的共享条件；这些数据用于周期测量，与官方权重和真实轨迹有别。

π₀.₅ 默认种子为 `20261203`，可通过 `--seed` 修改。左操作数的一个 BG 为固定 K、连续最多 10 个有效行、一个 2-bit bipolar 平面；右操作数在固定 K 上按连续 10 个输出列同样生成。每个张量对全部有效组/平面合计精确 50% 全零，尾组只在有效 lane 上生成数据；负数最低平面按 RTL 的 +1 修正。右操作数的 50% 用于定义输入分布，跳过逻辑依据左操作数。每头 PV 使用非负合成概率码。原始 A、B、INT32 golden、哈希及逐平面实测率写入 `pi05/inputs/`，无需下载模型权重。

### 10×256 实采 π₀.₅（INT8 KV vs INT4 KV）VCS 回放与 200 MHz 门级 SAIF 能耗套件

当具备两份 200 MHz 收敛的板级寄存检查点（`build/registered-serial-10x256-af5acbf/v2_resident_registered_routed.dcp` 与 `build/registered-snapshot-10x256-af5acbf/v2_resident_registered_routed.dcp`）与实采样本包（`pi05_phaseq_gemm_samples.zip` 或解压后的 `candidates/expert/` 目录）时，使用单条串行命令依次完成原始 `INT8 KV` 与按列对称缩放 `INT4 KV` 的三配置 VCS 周期实测及门级 SAIF + Vivado `report_power` 能耗签核：

```bash
bash v2/scripts/run_pi05_captured_suite.sh \
  pi05_phaseq_gemm_samples.zip build/pi05-captured-suite-10x256
# 合成 π₀.₅ BG50 的独立门级功耗评估入口：
bash v2/scripts/run_pi05_power_10x256.sh --out build/pi05-power-10x256
```

瞬态网表与 `.saif` 默认置于 `/dev/shm` 并在每次报告完成后自动删除；输出含 `kv_int{8,4}/vcs_rtl/{block,operators,groups}.csv`、`kv_int{8,4}/power/{block_power,operators_power,groups_power,component_power,calibration,energy_summary}.*` 及跨精度汇总 `kv_int8_vs_int4_comparison.csv`。

## 历史 8×256 / 10×128 对照

在仓库根目录加载原有 Python/NumPy 与 VCS 环境。脚本默认读取 `data/2026-12-01_phaseQ_block-bg/candidates/expert/` 中的 `manifest.json` 和九份 NPZ。样本放在其他位置时，追加 `--samples DIR`。

```bash
# 两种阵列使用同一份实采输入，比较全部三组配置
bash v2/scripts/run_phaseq_block.sh --compare build/phaseq-array-ab --sim vcs --gbps 16

# 复现单独的 10×128 回放
python3 v2/sim/soft16/phaseq_expert.py --block --array 10x128 --out build/phaseq-10x128 --sim vcs --gbps 16
```

支持 `--prepare-only` 单独核对输入哈希、重新分组的 BG 跳过率、整数矩阵乘法和逐平面向量。每次运行使用新输出目录。仿真器也可选 `--sim iverilog` 或 `--sim verilator`。

| 项目 | 回放设置 |
| --- | --- |
| 阵列 | 10 行 × 128 列，L64 每平面 20 个有效输出拍。8×256 对照为 32 拍 |
| 工作量 | Q/K/V 投影共用 IA，Gate/Up 共用 IA，加上 O 投影、Down 投影、QK、PV，共六个 GEMM 作业 |
| 注意力 | QK 的 INT8 右操作数拆成两次 W4，PV 默认将高低 W4 并排。按捕获的 head 0 实测周期乘以 manifest 的头数估计多头周期 |
| 三组配置 | dense、BG skip、BG skip + ACC snapshot + 宽 IA 写入 + 权重复用。三组均计入装载、计算和排空 |
| 统计范围 | Expert 普通整数 GEMM 路径。Softmax、归一化、FP 旁路及核外归并另计。5 ns 用于周期换算 |

`comparison.csv` 给出每组配置的两套周期、延迟、GOPS 和加速比。加速比为旧阵列周期除以新阵列周期，大于 1 表示 10×128 更快。各阵列子目录的 `block.csv`、`operators.csv` 和 `groups.csv` 分别列出整块、各作业、各 K 分块的结果。`operators.csv` 的 `sample_bg_skip_pct` 按当前阵列的 token 分组重算。

## Phase P 的 8×256 回放与带宽扫描

DUT 为 P8/C256/K_MAX768 的 v2_gemm_core，配置 RESIDENT_TILES=2、默认 64 路排出和 V2_SOFT16_PLANE。A8/W4 的 K 行由 testbench 从文件顺序读取，每个 tile 只装一次，覆盖 4 个平面各自的 compute 与 drain。每个半区在本实验只占用一个 tile，第四个 compute 完成即可重用该半区。两个 bank 在同一条连续时间线上交替，跨 step 持续计时。K=720 时单个活动 tile 占 IA 5,760 B、W 92,160 B，每半区分别有 128 KiB 和 512 KiB。560 个 tile 共传输 54,835,200 B，无需同时驻留。

每路 j 负责通道 4j 至 4j+3，同一通道依次排出 token 7 至 0。每平面 32 个有效拍，560 个 tile 合计 71,680 个有效输出拍。定向回归含逐通道不同指数和输出反压：`python3 v2/sim/soft16/run.py --sim vcs`。32 路对照可在 run.py、measure.py full/sweep 使用 `--lanes 32`，在 run_route.sh 的 soft16 模式追加 `--row32`。单点功耗实验固定使用之前收敛的 64 路实现。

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

## 裸核收敛 DCP 的 16 GB/s 单核功耗

在实验机的仓库根目录加载 Vivado 2018.3 和 VCS 环境。先把 `66a39ff` 的本地 routed DCP 连同 config.txt、summary.csv 冻结到独立目录。freeze-core 比对已发布的布局布线配置与 timing 汇总，为本地复制品记录 SHA256，并以只读权限保存。冻结目录首次创建后可反复用于短测和全量测试。

```bash
source /home/lfwang/tools/Xilinx/Vivado/2018.3/settings64.sh
python3 v2/sim/soft16/measure.py freeze-core \
  build/soft16-core-66a39ff/v2_gemm_core_routed.dcp build/frozen-66a39ff
dcp=build/frozen-66a39ff/v2_gemm_core_routed.dcp
python3 v2/sim/soft16/measure.py power2 build/soft16-l64-bw build/power2-bare-66a39ff --bare-dcp "$dcp" &&
python3 v2/sim/soft16/measure.py power build/soft16-l64-bw --bare-dcp "$dcp"
```

短测取第 0 步的前两个 tile。全量沿用 560 个 tile 的 BG50 输入与 16 GB/s dense/skip RTL 计数。脚本在冻结的 DCP 上验证时钟、setup 和 hold，导出功能网表，沿 `tb_bw/core` 的实际端口驱动与读出。两个模式各用独立 SAIF，从首次输入服务到末次 drain_done 计时。采集、回注均对应裸核根层次，输出端始终 ready，缩放指数为 0。每拍比对 ACC、FP32、坐标和掩码，且门级计数须逐项匹配 RTL。功耗为功能活动驱动的 post-route 估计。用各模式的动态功耗乘以自己的端到端时间计算动态能耗。

短测输出在 `build/power2-bare-66a39ff`，全量在 `build/soft16-l64-bw/power16_bare`。各自的 `power.csv` 汇总 W、ms、mJ，`inputs.json` 记录 DCP 和向量哈希。引用结果前检查每个模式的 `activity_status.tsv` 与 `activity_*.rpt`、`power.rpt` 和 `power_hier.rpt` 的活动回注与层次功耗。

`read_saif` 默认不写未匹配网表清单：该清单只随设计规模增长、与活动无关，在完整核上可达数 GB，并且每跑一次都会重新生成。只有排查回注失败时才需要它，设置 `BW_SAIF_MATCH=saif_match.rpt` 即可恢复原有输出。

## Registered DCP 的 16 GB/s 单核动态功耗

复用原先 `--soft16-plane` 生成的 64 路板级 routed DCP 及同目录的 config.txt、summary.csv。使用 Vivado 2018.3/XSim，先加载 settings64.sh。在仓库根目录运行：

```bash
python3 v2/sim/soft16/measure.py power build/soft16-l64-bw \
    --registered-dcp build/soft16-l64-route/v2_resident_registered_routed.dcp
```

第一项路径指向保留 workload.json、操作数、plane.mem 和 16/{dense,skip} 原始仿真文件的本地结果目录。若只保留了原 Phase P BG50 输入，可先单独重建该点的 RTL 基线，再把上面命令的第一项路径换成 build/soft16-l64-16：

```bash
python3 v2/sim/soft16/measure.py rtl16 build/phasep-full-96l85t12 build/soft16-l64-16
```

脚本对照已发布的 BG50 哈希验证 IA、W 和逐平面参考值，核对 16 GB/s 的原始计数。它从原 DCP 导出完整功能网表，在仿真中驱动封装 launch FF 的 Q 端，从 capture FF 的 D 端观察核输出。两次门级回放沿用同一 scoreboard 并逐项比较 RTL 计数。采集范围为首次装载至最终 drain 完成，只记录 `tb_bw/core/u_dut` 的 SAIF 活动。功耗报告打开同一 DCP 并读取 u_dut 层次的动态功耗，保留 Vivado 对公共时钟等资源的层次归属。该估计基于功能网表，不建模延时毛刺。

结果写入输入结果目录下的 `power16_registered/power.csv`（dense、skip 两行，W、ms、mJ）。`inputs.json` 记录 DCP 与输入哈希。每个模式保留 core.saif、saif_match.rpt、power.rpt 和 gate.log，可核查活动匹配、层次和 scoreboard。重跑时先移走旧的 power16_registered 目录。性能扫描继续输出原三幅 SVG。

### 连续两个 tile 的单核功耗短测

在仓库根目录加载 Vivado 2018.3 和 VCS 环境后运行：

```bash
python3 v2/sim/soft16/measure.py power2 build/soft16-l64-bw build/power2-bg50 \
  --registered-dcp build/soft16-l64-route/v2_resident_registered_routed.dcp
```

第一项是原 64 路 BG50 结果目录（workload.json、act.mem、weight.mem、plane.mem），第二项是新的结果目录。程序验证完整输入哈希，从第 0 步顺序取 tile 0、1，在 16 GB/s 下连续送入 bank 0、1。两种模式使用相同的数据，分别重新测量两个 tile 的 RTL 计数，再以同一 DCP 的功能网表回放，逐拍比对输出及最终计数。两次装载合计 1440 对行、8 次 drain、256 个有效向量拍。inputs.json 记录子集哈希和实际发射数。每个模式单独采集从首块装载至末次排出完成的完整窗口。

用 `tail -f build/power2-bg50/dense/gate.log` 查看 SAIF 打开、逐层对象查询、分批注册、采样和关闭的时间戳及仿真计数。切换到 skip 后查看同目录结构。power.csv 给出两种模式的单核动态功耗与短测能量，各模式保留 core.saif、saif_match.rpt、power.rpt。两块的实际稀疏率可由 1−skip_issues/5760 计算；50% 是完整输入的组稀疏率。

各模式目录还会为找到的 BRAM、DSP 和 drain 探针输出 activity_*.rpt。结合活动来源和 saif_match.rpt 判断回注覆盖。

## 从已有裸核短测恢复并导出功能模块功耗

等待已有门级进程结束，在同一个仓库根目录加载 Vivado 2018.3 环境，再运行：

```bash
python3 v2/sim/soft16/measure.py power2 build/soft16-l64-bw \
  build/power2-bare-66a39ff --bare-dcp build/frozen-66a39ff/v2_gemm_core_routed.dcp --resume
```

每种模式采集一次整核活动。恢复时核验已发布的 DCP、向量哈希、门级 BW_PASS、关闭 SAIF 时的字节数和 RTL 计数，再复用该 SAIF 重做报告。缺少整个模式目录时，使用此前导出的网表启动该模式。保留未完成的目录会触发错误，便于检查现场。恢复入口用于已发布的两个 tile 配置。全量仍使用 `measure.py power`。

`power.csv` 的平均动态功耗和能量覆盖各模式自己的端到端窗口。`component_power.csv` 输出 dense/skip 各模块的 mW、占总动态功耗百分比、µJ，以及 dense 减 skip 的 µJ。PE 含阵列内移位。前端扣除 IA 和 W 缓冲，排出模块扣除反量化器，其余动态功耗作为残差（含未分摊的公共资源）。器件静态功耗单看 `power.rpt`。层次读数受工具输出精度影响。缺失实例、工具给出的上限或无法分解的项留空，原因见 `component_status.txt`。单独重做表格用 `python3 v2/sim/soft16/component_power.py build/power2-bare-66a39ff`。

对每个模式，先检查 `power.rpt` / `vivado.log` 的 SAIF 匹配，再检查 `activity_status.tsv` 和 IA/W BRAM、PE DSP、drain 四份 `activity_*.rpt` 的样本网及活动来源。OK 表示成功生成抽查报告。各模块使用同一次注解；抽查覆盖和层次功耗可分解性分别判断。短测数值只代表两块输入。

## Phase O 稀疏率端点，16 GB/s 连续 32 tile

在仓库根目录加载 VCS、Vivado 2018.3，Python 环境需有 NumPy。以下三步可分开运行。首次 prepare 使用新目录，power 中断后可重跑最后一条。

```bash
exp=build/bg-extremes32
script=v2/sim/soft16/bg_extremes.py
python3 "$script" prepare "$exp" &&
python3 "$script" rtl "$exp" &&
python3 "$script" power "$exp" --bare-dcp build/frozen-66a39ff/v2_gemm_core_routed.dcp
```

默认值取整张表的端点：low 为 Expert q_proj full-pack 23.91%，high 为 Expert pv native 90.58%。若论文要求端点采用同一统计口径，在 prepare 指定 `--profile full-pack`（23.91% / 90.51%）或 `--profile native`（24.32% / 90.58%）。所有硬件工况都用满 8 个 token、K=720、256 列和 4 平面；profile 仅选择目标百分比。每档有 92,160 个 (tile,K,plane) 组。将目标数四舍五入至最近整组，以固定种子随机选择位置，再按实际有符号 A8 digit 编码对每组的 8 个 token 条件采样。低端点的零组位置包含在高端点中。每档保留每 tile、每 plane 的计数和文件哈希。随机 W4 在两档共用；同一档 dense/skip 共用 IA、W 和 golden。该实验隔离总体 BG 稀疏率的影响，算子真实形状、逐平面偏斜和时间相关性需由模型 trace 描述。

每档每模式只启动一次 32 tile 连续回放，原 testbench 交替使用两个 bank，虚拟输入接口每拍提供 80 B 额度（每行耗 136 B），输出始终 ready。检查逐平面 ACC/FP32、坐标、计数、活动 bank 写冲突和实际装载计算重叠。根目录 `metrics.csv` 共四行；吞吐以完整矩阵 MAC 数计，PE 利用率为 issues/端到端周期。比较每档自身 dense 和 skip 的加速比。

power 复用已收敛 DCP 的 post-route 功能网表，用对应输入重放四个工况。每个工况单独采集整个端到端窗口的 SAIF，包含首块装载和最终排空。门级输出、RTL 计数和 SAIF 关闭字节数校验通过后汇总。相同输入已完成的门级采集可复用以重新出报告。保留四份 SAIF 及门级日志，默认关闭大体积未匹配网表清单。输出 `power/power.csv`（W、mJ、动态 GOPS/W，1 MAC=2 OP）和 `power/{low,high}/component_power.csv`；各模式目录下保留原始 Vivado 报告及活动来源抽查。

### high 输入带宽对照（连续 32 tile，RTL）

复用 prepare 已生成的 high 目录（原实验为 table-extrema、90.58%）；每档各跑一次 dense/skip，输入 SHA256 与 golden 均沿用原目录。加载 VCS 环境后在仓库根目录执行：

```bash
python3 v2/sim/soft16/bg_extremes.py high-bandwidth build/bg-extremes32
```

16、20、24、27、28、32、64、128 GB/s 分别运行。配对输入端口每拍最多写一行（8 B A8 + 128 B W4），在 200 MHz 下封顶 27.2 GB/s。28 和 32 两档使用相同服务节奏，程序逐模式核对周期分解相同。结果写入 `high-bandwidth/metrics.csv`，原 16 GB/s 结果和功耗文件保留。每个加速比均相对于同档 dense。比较 `load_only_cycles`、`compute_cycles`、`cycles`、`speedup_vs_dense`，同时查看输入最低服务拍数 `input_floor_cycles`、端到端发射率 `pe_util_pct` 和计算阶段发射率 `compute_issue_pct`。该对照只测性能。饱和档仍有每拍一行的物理接口限制。

### 128 B IA 写口对照

在相同 high 输入目录上运行宽口版本：

```bash
python3 v2/sim/soft16/bg_extremes.py high-bandwidth build/bg-extremes32 --ia-window
```

该选项为裸核设置 `IA_WINDOW_WRITE=1`。每次写入一个 8 token × 16 K 的 A8 窗口，地址以 K 为单位，按 16 对齐。总线从低位开始依次放置每个 K 的 8 个 token，每个 token 占 1 B。W4 端口每次写同一 K 的 256 个通道。两路分别使能，共享每拍的外部字节额度；当额度充足时可以同时写入。每个 bank 填满当前 tile 的操作数后再用于计算。

结果写入 `high-bandwidth-ia128/metrics.csv`。按相同 gbps 和 mode 对比两个 CSV，查看 `ia_writes`、`weight_writes`、装载与计算重叠、端到端周期、PE 利用率和吞吐。32 个 K=720 的 tile 应产生 1,440 次 IA 写入和 23,040 次权重写入。200 MHz 下双口同拍可写 256 B，瞬时峰值 51.2 GB/s；每个窗口对应 16 拍权重写入，按整 tile 折算的持续有效带宽上限为 27.2 GB/s。`input_cap_gbps` 与 `sustained_payload_cap_gbps` 分别给出指定外部带宽下的两项上限。原 DCP 对应窄写口，宽口测试使用 RTL。

### Gate projection 权重驻留对照（16 GB/s，RTL）

在同一个 200 MHz、64 路 drain 的裸核上比较两种装载调度。IA 写口为 128 B，权重写口为 128 B，两者共享每拍 80 B 的输入额度，输出始终 ready。从首块装载计时到最后一次 drain 完成。加载 VCS 和带 NumPy 的 Python 环境后，在仓库根目录执行：

```bash
exp=build/gate-wreuse16
python3 v2/sim/soft16/weight_reuse.py prepare "$exp" &&
python3 v2/sim/soft16/weight_reuse.py rtl "$exp"
```

输入是合成的单次 gate projection，形状为 [50,720] × [720,2048]。8 个输出通道块各有独立的 W4，每个块遍历相同的 7 个 IA 块，共 56 个输出 tile。尾块保留 2 个 token，另 6 行填零并校验输出。默认目标 BG 零组比例 90.58%，在编码后按有效 token 校验；需要另一稀疏度时用新的目录并给 prepare 传入 `--bg-percent 23.91`。四次回放共用矩阵、tile 顺序和逐平面 ACC/FP32 golden。

| 调度 | 半区交替粒度 | IA 写入（128 B） | W 写入（128 B） | 输入字节 |
|---|---|---:|---:|---:|
| reload | 每个输出 tile | 2,520 | 40,320 | 5,483,520 |
| resident | 每个 256 通道块 | 2,520 | 5,760 | 1,059,840 |

resident 在一个半区装入 1 份 W 和 7 份 IA 后开始本组计算。7 份 IA 的起始窗口为 0、45、90、135、180、225、270，W 基址始终为零。计算本组时另一个半区可装载下一组。最后一个 IA 的第四平面完成计算后，该半区可交还给装载任务。两种调度均按通道块重新装载 IA；驻留组的首次装载和最后排空均计入端到端指标。

`metrics.csv` 包含 reload/dense、reload/skip、resident/dense、resident/skip。用 `speedup_vs_reload` 比较同一模式的调度收益，用 `speedup_vs_dense` 比较同一调度的稀疏收益。字节数来自写口使能计数，吞吐按 50 个有效 token 的 MAC 数计算。各运行目录保留 `rtl.log` 和 `metrics.txt`。

### 双寄存器对照实验（16 GB/s，两档 BG 稀疏率）

本实验使用同一套裸核端口、64 路输出、5 ns 仿真时钟和 56 个连续 tile。每个 tile 对应 4 个独立 digit 平面，每次回放共 224 次 compute、224 次 drain、7,168 个输出向量。计时包含首组输入和末次排空。每档的三个配置共享 IA、逻辑 W、tile 顺序和逐平面 ACC/FP32 golden，两档使用同一份 W4。复用模式按每块 W 遍历 7 块 IA。末块的 6 行 padding 参与正确性检查，吞吐只计 50 个有效 token。

| 配置 | PE 寄存器 | W 装载 |
|---|---|---|
| `reload` | 单 ACC，计算与排出串行 | 每个 tile 重载 |
| `resident` | 单 ACC，计算与排出串行 | 每 7 个 tile 装一次 |
| `snapshot_resident` | A 累加，B 保存并逐列组移出上一平面 | 每 7 个 tile 装一次 |

`V2_ACC_SNAPSHOT` 适用于 soft16、向量排出。接受 drain 命令的上升沿把整个平面从 A 复制到 B，下一拍起可以接受新 compute。最后一个输出握手后 B 可再次接收快照。若 A 已算完而 B 仍在输出，命令发送方保持 drain 请求到 `cmd_ready` 握手，A 保留完成值。这一版本为 2,048 个 PE 各增加 16 位快照存储，共 32,768 位。资源和最高频率须以该版本的布局布线为准。

在仓库根目录使用一个新的输出目录执行以下命令。默认使用 VCS，`rtl-suite` 也接受 `--sim iverilog`。

```bash
exp=build/gate-acc-snapshot16
python3 v2/sim/soft16/weight_reuse.py prepare-suite "$exp" &&
python3 v2/sim/soft16/weight_reuse.py rtl-suite "$exp" --sim vcs
```

`prepare-suite` 生成表中 23.91% 和 90.58% 两个端点的合成 gate projection 输入。默认种子 20261130，低、高档的 skip 参考发射数分别为 122,720 和 15,192；dense 均为 161,280。每个用例核对每个输出向量的两个数值字段、行列顺序、发射数、装载次数与周期账。正式测量时输出始终 ready。另有独立的两 tile 全零/非零定向回归，首个可用输出被反压 512 拍，检查输出稳定、A 等待 B 释放和后续所有输出。该回归单独记录在 `backpressure/`。

全部通过后，终端打印四组同模式周期对照，实验根目录的 `metrics.csv` 保存 12 行测量。阅读时可直接看以下列。

| 指标 | 计算口径 |
|---|---|
| `speedup_vs_dense` | 同一稀疏率、同一配置的 dense 周期 / 当前周期 |
| `speedup_vs_reload` | 同一稀疏率、同一模式的单 ACC 重载周期 / 当前周期 |
| `speedup_vs_serial_resident` | 同一稀疏率、同一模式的单 ACC 驻留周期 / 当前周期。在第三组读取双寄存器独立收益 |
| `compute_drain_overlap` | compute 与 drain 命令同处活动状态的周期数 |
| `issues_while_draining`、`beats_while_computing` | 上述并行期间实际发生的 PE 发射和输出握手次数 |
| `load_compute_drain_overlap` | 输入服务、计算、排出三者同时活动的周期数 |
| `exposed_drain_cycles` | drain 活动周期减去 compute/drain 重叠，含与装载重叠的部分 |
| `snapshot_wait_cycles` | 下一平面已算完，drain 请求等待前一快照排完的周期数 |

周期校验为 `cycles = compute_cycles + drain_cycles − compute_drain_overlap + load_only_cycles + control_cycles`。延迟以 5 ns/拍换算，吞吐为有效 MAC 数除以该延迟，PE 利用率沿用发射拍数除以端到端周期。

### 50% BG 输入的六组 ACC 快照对照

在已有 12 组端点之外单独运行 6 组 average。裸核、5 ns 时钟、64 路排出、128 B IA/W 写口、合计 16 GB/s 输入额度、持续 ready 的输出和逐平面 scoreboard 均沿用端点实验。三种配置依次为每 tile 重载 W、每块 W 连用 7 个 IA tile、W 驻留并开启结果寄存器快照。各跑 dense 和 skip。每一组都从首个装载周期持续计到最后一次排空。

默认取已发布的 Phase P BG50 回放第 0 步（56 个 tile），用于和两档端点对照同一矩阵规模。准备程序按已归档 SHA256 核对原始完整 IA/W，从历史顺序（步、M 块、N 块）重排为（步、N 块、M 块），验证每组驻留的 7 份 W 完全相同，并为新顺序生成 golden。各去噪步分别取该步实际的 W。使用已保存的 `build/bg50` 或含有对应 `act.mem` 和 `weight.mem` 的 `build/soft16-l64-bw`。

```bash
exp=build/gate-snapshot-bg50
python3 v2/sim/soft16/average_snapshot.py prepare "$exp" --replay build/bg50 &&
python3 v2/sim/soft16/average_snapshot.py rtl "$exp" --sim vcs
```

- **重放历史十步**：在新的输出目录上给 `prepare` 追加 `--all-steps`。每次仿真连续处理 560 个 tile，一个时钟窗口覆盖十步。脚本将生成的逐平面参考恢复到历史顺序，并与已发布的 64 路 golden 核对 SHA256。单步 dense/skip 的预期发射数为 161,280/80,640，十步为 1,612,800/806,400。
- **按同一随机权重比较低、中、高三档**：在新的输出目录上将 `--replay build/bg50` 换为 `--matched-suite build/gate-acc-snapshot16`。此模式复用端点实验的随机 W4 和种子，生成恰好 50% 的合成 IA。历史 Phase P 模式使用采集后注零的 IA 和真实权重，两种来源分别标记在 CSV 的 `source`。
- 六组通过后，终端列出各配置 dense/skip 的实测周期和加速比。`$exp/metrics.csv` 还包括吞吐、延迟、PE 发射利用率、compute/drain 重叠拍数、同模式相对重载与单 ACC 驻留的加速比。历史十步的吞吐分子为 737,280,000 个有效 MAC，单步为 73,728,000。

## Phase Q · Expert 七个投影的共享 IA 回放

在仓库根目录运行。默认读取 `data/2026-12-01_phaseQ_block-bg/candidates/expert/{manifest.json,*.npz}`。需要 Python 3.8+、NumPy 和 VCS；`--sim iverilog` 可用 Icarus Verilog 与 vvp。仿真固定使用当前 checkout 的 P8/C256/K_MAX768 DSP packing RTL、L64 drain、5 ns 时钟，沿用 `measure.py` 的编译入口和 `tb_stream.sv` 的逐拍 scoreboard。

```bash
bash v2/scripts/run_phaseq_linear.sh build/phaseq-linear-r1 --sim vcs --gbps 16
cat build/phaseq-linear-r1/linear.csv
```

`phaseq_expert.py` 默认将七个 A8×W4 投影编排成四个 GEMM。QK、PV 的文件、发射、排出、MAC 和周期均排除在本轮统计外。每次使用新输出目录。`--samples DIR` 可指定另一份 Expert 捕获；`--prepare-only` 可单独核验向量。

| 执行顺序 | 输入与权重映射（block 6） | 输出列区间，左闭右开 |
| --- | --- | --- |
| `qkv_proj` | [50,720] × [720,1600] | Q [0,960)，K [960,1280)，V [1280,1600) |
| `o_proj` | [50,960] × [960,720] | O [0,720) |
| `gate_up_proj` | [50,720] × [720,4096] | Gate [0,2048)，Up [2048,4096) |
| `down_proj` | [50,2048] × [2048,720] | Down [0,720) |

各组使用捕获到的真实输入。驱动逐元素比对同组量化 IA，先沿输出列拼接 signed W4 矩阵，再按 C=256 分块和补零。不同列块可连续使用原有双缓冲；snapshot 配置沿用同一权重块跨 M tile 的复用策略。回放按原始列区间核对各路带 bias 的 `normal_i32`；各路量化尺度见 `workload.json` 的原始记录，输出区间见 `output_slices`。不同 IA 值或输入尺度会指出具体投影并拒绝共享。

对照运行使用相同的七份投影输入、带宽和三组硬件配置。下列命令分别运行四个合并 GEMM 和七个独立 GEMM，输出可直接对比的实测周期与 GOPS。

```bash
bash v2/scripts/run_phaseq_linear.sh --compare build/phaseq-linear-ab --sim vcs --gbps 16
cat build/phaseq-linear-ab/comparison.csv
```

单独运行未合并对照可用 `phaseq_expert.py --linear-layout separate`。两套布局的 `linear.csv` 均按七个投影的 `Σ M×K×N` 统计。block 6 合计 313,344,000 MAC，GOPS = 2 × logical_macs / (cycles × 5 ns)。`operators.csv` 按实际执行组列出结果，`groups.csv` 按 K 分块列出原始计数。发射率 `issue_rate_pct` 使用实测发射数 / 总周期；`mapped_pe_util_pct` 按每个 tile 的参考发射数 × 有效行 × 有效物理列求和，再除以总周期 × 8 × 256，发射总数经 RTL 校验。有效位置内部的零操作数也计入此映射占用率。

### 硬件消融与旧版九算子回放

| profile | BG skip | 排出与计算 | 输入调度 |
| --- | --- | --- | --- |
| dense_l64 | 关 | 串行，无 snapshot | 原 L64 的 8 B IA 行 + 128 B W 行，各 M tile 重载 W |
| skip_l64 | 开 | 串行，无 snapshot | 同 dense_l64 |
| skip_l64_snapshot_reuse | 开 | ACC snapshot，允许重叠 | 128 B IA 窗口和独立 W 写口，相同 K 块、N 块、W4 pass 的连续 M tile 复用 W |

三组使用相同操作数、tile 顺序与输出参考，IA 与 RHS 共用 16 GB/s 十进制输入预算，200 MHz 对应 80 B/拍。输出恒 ready。前两组之比隔离 BG skip 收益。完整组与 skip_l64 之比包含宽 IA 接口、权重复用和 snapshot 的合计收益。实际输入流量可从 `groups.csv` 的 ia_bytes、weight_bytes 核对。

每个算子从 NPZ 读取原始 M、K、N 和整数操作数。M、N 尾块补零，K 超过 768 时切块，每种有效 K 长度单独冷启动一次，同长度的 tile 连续回放。Linear 使用单个 signed W4 pass。QK/PV 右操作数为 INT8，默认串行回放两次 signed W4。PV 可选用下述并列映射。令 lo=(B & 15)−8，hi=B>>4，则 A@B=A@lo+16·A@hi+8·rowsum(A)。分块重组加 bias 后逐元素核对 normal_i32，发射数再与 manifest 的样本 BG 率核对。RTL 逐拍检查每个平面的 ACC、FP32、坐标及 lane mask。

| 输出 | 读法 |
| --- | --- |
| `groups.csv` | 每个算子、有效 K 长度和配置的实测周期、发射数、计算与排出重叠、输入流量。每行对应一份捕获矩阵。原始日志在 `<算子>/k<K>/<profile>/rtl.log`。 |
| `operators.csv` | sample_rtl_cycles 为该捕获矩阵所有 K 块与 W4 pass 的 RTL 周期和。Linear 的 matrix_instances=1；QK/PV 按 manifest 的原始 lhs_shape 取头数 H，以 head 0 代表各头在同一核串行执行，op_cycles=sample_rtl_cycles×H。logical_macs=M×K×N×matrix_instances。两列 BG 百分比分别是这份样本和该层整条 episode 的四平面均值，可对照代表性。 |
| `block.csv` | 显式使用 `--pv-layout serial` 或 `paired` 运行历史九算子实验时生成。block_cycles、block_macs 分别为九个算子的 op_cycles、logical_macs 之和，另含 16 层×10 步的 GEMM 延迟外推。单独指定 `--operator` 仍支持单算子回放。 |

该估算采用选中 block、首个 action chunk、去噪步 0 的工作负载。跨头稀疏差异、其他层的 self/cross-attention 形状以及去噪步间变化均未逐次回放。周期窗从首次输入服务到最终 drain_done。四平面重组、W8 补偿、跨 K 归并、bias、真实 scale、FP outlier 旁路和其他非 GEMM 算子在计时范围以外。

### PV 的 low/high W4 并列映射

在同一份采样输入和 16 GB/s 下比较两种 PV 映射。以下命令只编译一次各 K 所需的串行核与 snapshot 核，为每种映射分别跑 dense_l64、skip_l64、skip_l64_snapshot_reuse。

```bash
python3 v2/sim/soft16/phaseq_expert.py --pv-layout compare --sim vcs --gbps 16 --out build/phaseq-pv-compare
cat build/phaseq-pv-compare/pv_comparison.csv
```

`pv_comparison.csv` 每行对应同一硬件配置。看 `serial_to_paired_speedup` 衡量列映射带来的收益；`serial_speedup_vs_dense` 和 `paired_speedup_vs_dense` 分别采用各自布局的 dense 基线。`sample_issues`、`sample_drains`、`sample_rtl_cycles` 是单个采样头的计数，`op_cycles`、`latency_ms`、`gmac_s` 按 manifest 的头数折算。`groups.csv` 另列出各布局实际的输入字节、排出周期和重叠周期。原始向量与日志在 `pv/{serial,paired}/k<K>/` 下。

`paired` 把同一头 V 的每个逻辑列块分成两个 signed W4 分量。设当前块有 u 个有效列（u≤128），物理列 [0,u) 存 low，[u,2u) 存 high，其余列填零。一份 P 激活同时驱动两组列，保持原 L64 排出顺序。参考模型按列取回两份部分和，逐 K 块执行 low_sum + 16·high_sum + 8·rowsum(P)，累加后连同 bias 核对原始 `normal_i32`。`tiles.csv` 的 `valid_n` 始终指逻辑列数，`rhs_pass=low_high` 标记并列块。`operators.csv` 的 `w4_passes` 指每个逻辑列块实际串行执行的 W4 pass 数，逻辑 MAC 始终按 M×K×N 计算。

对已归档的 head 0（50×227×64），两种布局预计依次得到 14 / 7 个物理 tile、56 / 28 次 drain，dense 发射 12,712 / 6,356 次，skip 发射 1,828 / 914 次。加速比使用实测端到端周期。运行完整 expert 时传 `--pv-layout paired`，仅 PV 使用新布局，`block.csv` 将包含新的九算子总延迟、吞吐和 16×10 外推。

```bash
python3 v2/sim/soft16/phaseq_expert.py --pv-layout paired --sim vcs --gbps 16 --out build/phaseq-expert-paired
cat build/phaseq-expert-paired/block.csv
```

## 200 MHz 连续 PV 吞吐与短窗功耗

在 VC709 板级寄存 snapshot 实现上连续发射 3 个单头 PV。每组计算 `[50,227] @ [227,64]`，6 个满 M tile 加 1 个 2 行尾块共用一份权重。low/high W4 在 128 个物理列并排。参数为 P8/C256、L64、128 B IA 写口、双 ACC 快照、BG skip 开、16 GB/s 输入，输出 ready 常高。吞吐按有效的 4,358,400 次运算和从首次装载到最后一次排出完成的周期数计算。

在仓库根目录加载 VCS 与 Vivado 2018.3；Python 3.7+ 和 NumPy 需要在同一环境。历史布线目录可直接用于下列命令。若布局结果在其他目录，将 DCP 路径换成对应的 `--registered-window-snapshot` 产物。

```bash
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh
DCP=build/gate-registered-snapshot-a6c094b/v2_resident_registered_routed.dcp
python3 v2/sim/soft16/pv_window_replay.py run --dcp "$DCP" --out build/pv-window-200m
```

默认按已有 Expert block 6 PV 实采的 g0–g3 整包跳过率生成三组代理数据，种子 423–425。要使用实验室捕获的真实 A/W，在命令末尾追加 `--captures data/2026-12-01_phaseQ_block-bg/candidates/expert`，并改用新输出目录。一个目录代表同一 PV 反复运行三次；也可按执行顺序给三个目录，每个目录提供 `manifest.json` 和其中记录的 PV NPZ。回放会核验 NPZ 的 SHA256、矩阵形状和普通整数结果，随后从该批输入的 RTL 计数生成窗口。偏置、W8 补偿等外部运算的执行时间独立于此核的吞吐统计。

| 默认门级窗口 | 代理输入采样时间 | 工作内容 | 门级停止位置 |
|---|---:|---|---|
| `first_load` | 532 拍 | 首组输入装载 | 首次计算前 |
| `early_refill` | 532 拍 | 首组计算，同时预装下一组 | tile 2 完成 |
| `early_resident` | 729 拍 | IA 与权重已驻留，计算与排出重叠 | tile 5 完成 |

参考代理输入应通过 RTL scoreboard，得到 **5,737 拍、2,742 次发射、2,688 个有效输出拍、151.94 GOPS**。三个窗口共享一次导出的网表和一次门级编译。每窗从复位推进至真实起点，按窗口开启 SAIF，到约定终点逐项核对发射、排出、输出拍及 IA/W 写入数。采集使用布线后功能网表和对应 DCP。每个窗仍需容纳完整门级模型以及一份 SAIF。

- `replay.json`、`tile_counters.csv`、`windows.csv` 保存输入来源、长 RTL 吞吐、周期和窗口活动。更换操作数后可以在 `windows.csv` 查看早期窗口中的装载服务与计算、排出比例。
- `power/<窗口>/power.rpt` 保存分层功耗，`device_power.rpt` 保存器件报告，`gate.log` 保存窗口校验。默认在报告成功后释放原始 SAIF，首次采集时添加 `--keep-saif` 可保留。
- `power/energy.json` 的 `sampled_full_trace_estimate` 给出该 21-tile PV 的平均核动态功率、µJ 和 GOPS/W。三种功率按完整轨迹的纯装载、重叠装载服务、其余周期加权。代理输入的权重是 532、1,063、4,142 拍。`long_gops_per_w_at_resident_reference` 单独列出“长吞吐除以驻留窗功率”。这些值只涵盖 `u_dut` 的动态功耗。器件静态功耗、顶层及板级 DDR 能耗需要另外计量。

只验证吞吐可运行 `python3 v2/sim/soft16/pv_window_replay.py rtl --sim iverilog --out build/pv-window-rtl`。若门级阶段中断，用下列命令继续之前的默认实验；指定相同 DCP、回放和功耗目录即可复用已完成的窗口、网表编译及已通过门级校验的 SAIF。

```bash
python3 v2/sim/soft16/pv_window_replay.py power --replay build/pv-window-200m \
  --dcp "$DCP" --out build/pv-window-200m/power
```

如需校准，可在上述命令中添加 `--windows full`，额外采集完整的 21-tile SAIF，再查看 `sampled_energy_error_pct`。也可选择 `refill`（tile 7–9）、`resident`（tile 10–12）和 `middle_group`（tile 8–14）。
