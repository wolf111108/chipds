# chipds 中文 TCAS-II 稿证据审计

审计基线：`wolf111108/chipds@a0301a517b99ab7554dd82f0411bb9b2f0946da0`。本笔记依据仓内原始 JSON/CSV、RTL、实现报告，并交叉核对 `SmolVLA_qtrsc@e6a45135` 的 Phase P 采集说明。审计于 2026-11-29 完成。下面的路径均相对 chipds 根目录，除另有说明。

## 1. 适合摘要的主张及证据等级

| 主张 | 数值与等级 | 原始证据 | 适用范围 |
|---|---|---|---|
| 原生量化输入存在共享 BG 跳过机会 | 27.0238095%；轨迹统计，并与 RTL 发射数吻合 | `v2/docs/evidence/phasep_full_817e6f6/issue_prediction.csv`；`phasep_row32_d6957a0/full/summary.json` → `measured_skip_fraction` | LIBERO Goal task 0，首 action chunk，Expert layer 0 gate_proj，10 去噪步；给定 A8W4O8 + 1% outlier 的 normal 分支 |
| 历史 row32 上原生回放得到核级收益 | 1.340983×；RTL 行为仿真 | `phasep_row32_d6957a0/full/summary.json` → `streaming_core_speedup` | ACC32、32 路、每 tile 一次 drain、输出持续 ready、local SRAM 边界；不可给当前 ACC16/L64 挂此实测数字 |
| 当前 ACC16/L64 原生收益的参考预测 | 1.3277605×；6.491325 ms；解析预测 | 见本笔记第 4 节 | 前端扫描行为与校准开销保持，16 GB/s 输入服务，输出持续 ready；未执行该 560 tile 原生回放 |
| BG50 受控输入上当前核收益 | 1.8505853×；8.618925 → 4.657405 ms；RTL 行为仿真 | `soft16_l64_a4d9244/metrics_sweep.csv`，`gbps=16` 的两行 | BG50 人工派生输入，560 tile；输入预算条件明确；未含核外平面归并、FP outliers 和完整策略 |
| 当前裸核 200 MHz 实现 | 340 DSP、65,636 LUT、77,875 FF、320 RAMB36、21,957 occupied Slice；布线后 EDA | `soft16_sync_clear_priority_66a39ff/routed_util.rpt`；`summary.csv` | 裸 `v2_gemm_core`，P8/C256/K768/L64；5 ns setup/hold 收敛，WNS +0.104 ns / WHS +0.049 ns |
| 打包减少乘法 DSP 计数 | 512 → 340，减少 33.59375%；结构计数 | `v2/rtl/v2_pe_cluster.sv`、`v2_pe_array.sv`；`docs/experiments/BG_PE_DSE.md` | 相对 2A×2W，保持 2,048 digit products/cycle；2A×3W 另需 8 个尾列 fabric 乘法；LUT/Slice 净收益待同合同 DSE |
| BG50 两 tile 动态能量下降 | 122.863935 → 84.759150 µJ，下降 31.0138%；SAIF 驱动布线后 EDA 估计 | `soft16_power_bare_2tile_d843a93/power.csv` | 同一冻结 DCP，16 GB/s，2 tile；该窗口速度比 1.626681×，不同于 560 tile 的 1.850585× |

所有目录缩写 `phasep_*`、`soft16_*` 均位于 `v2/docs/evidence/`。时钟频率、重规划更新频率、按动作块平摊的动作吞吐必须各自命名。

## 2. 原生数据的数值链

### 2.1 输入与计算范围

`phasep_row32_d6957a0/full/summary.json` 给出：

- `shape_M_K_N = [50,720,2048]`，`p=8`，`c=256`，`output_tiles=560`，10 步；
- `plane_commands_per_mode=2240`，`unique_outputs_checked_per_mode=1024000`；
- `manifest_sha256=88c22affdab034869a9bdd2d81ca272720b31559f361121007fafe715f2890ab`；
- `simulator=vcs`，`dsp_model=behavioral`，`output_backpressure=false`，`status=PASS`。

每步 7 个行块 × 8 个列块；其中最后一个行块仅 2 个有效 token。有效工作量为 `10*50*720*2048=737,280,000` 个完整 A8×W4 MAC。物理 padding 工作量不得进入有效吞吐分子。

上游 `SmolVLA_qtrsc/experiments/2026-11-24_phaseP_expert-gate-inputs/README.md` 指明 checkpoint `lerobot/smolvla_libero@31d453f7edd78c839a8bbc39744a292686daf0de`、LIBERO Goal task 0、episode seed 1000、batch=1、A8W4O8 + 1% outlier。A8 的 protected K 通道清零，静态 W4 protected 元素及每步 protected 列也清零。参考 normal 分支为 `A8 @ W4.T + bias_i32`，bias 只加入一次；完整模型还执行 FP outliers、合并、再量化。27.02% 是这套配置下的采集统计，具有量化及离群值路由的影响。

当前 `v2_gemm_core` 没有 bias 输入。核外先按位权和 K 块重建整数 GEMM，再按配置加入一次 bias，才能与含 bias 的 normal 分支参考对应。正文可将精确性限定为“给定量化输入上的整数 GEMM 等价”。

### 2.2 平面稀疏统计

分母每平面均为 403,200 个候选发射。

| 平面 g | 零组数 | 发射数 | 跳过率 |
|---:|---:|---:|---:|
| 0 | 5,336 | 397,864 | 1.3234127% |
| 1 | 9,408 | 393,792 | 2.3333333% |
| 2 | 42,864 | 360,336 | 10.6309524% |
| 3 | 378,232 | 24,968 | 93.8075397% |
| 合计 | 435,840 | 1,176,960 | 27.0238095% |

最高平面贡献 `378232/435840=86.7823%` 的省略发射。两个独立来源可核对：`phasep_full_817e6f6/issue_prediction.csv` 按 plane 汇总；`soft16_l64_a4d9244/workload.json` → `bg_injection.native_zero_groups_by_plane`。

### 2.3 历史原生回放周期

| 计数 | dense | skip |
|---|---:|---:|
| `issued_groups` | 1,612,800 | 1,176,960 |
| `compute_cycles` | 1,632,960 | 1,207,440 |
| `drain_cycles` | 39,760 | 39,760 |
| `load_unoverlapped_cycles` | 720 | 720 |
| `end_to_end_cycles` | 1,673,441 | 1,247,921 |

计算窗口 1.352415×；连续核级 1.340983×。每个结果来自旧 row32/ACC32。相同输入在更早标量逐平面排出配置上的 1.057286× 使用不同调度，适合说明排出边界的重要性，正文可省略。

## 3. 数学与电路可写到什么程度

### 3.1 精确 digit 分解与共享判零

令 signed A8 的符号为 `s ∈ {0,1}`，补码字段 `b_g=(uint8(A) >> 2g)&3`，定义

`u_g=(b_g XOR (3s)) + s*[g=0]`，`d_g=(-1)^s*u_g`。

则 `A=sum_{g=0}^3 4^g*d_g`。负数补码的逐位取反给出 `-A-1`，最低组加一恢复 `-A`，施加负号重建 A。`A=-4` 时 `d=(-4,0,0,0)`；只检查原始低二位会漏掉这一项。

给定 `(g,k)`，若所有有效 token 的 `d_g(A[p,k])=0`，则该次 `P×C` 外积为零，跳过保持给定整数输入的结果。这个激活条件是零外积的充分条件；全零权重行也能产生零外积，当前前端没有把该额外机会纳入跳过判据。

### 3.2 2A×3W packing 的可复核证明

当前 `v2/rtl/v2_pe_cluster.sv` 的数值域是完整 signed W4 的幅值 `v_j=|W_j|∈[0,8]`，激活 digit 幅值 `u_i∈[0,4]`。

`A_pack = u_0 + 2^18*u_1`；`B_pack = v_0 + 2^6*v_1 + 2^12*v_2`。

两者乘积为 `sum_{i=0}^1 sum_{j=0}^2 u_i*v_j*2^(18i+6j)`。六个起点为 0、6、12、18、24、30；每项最大 32，严格小于 64，六位槽互不串扰。切出六个槽后，以 activation sign XOR weight sign 恢复完整 signed 乘积。操作数分别占 21 位和 16 位，送入 DSP 前零扩展，正数范围满足 DSP48E1 的 signed25×signed18 输入约束。

`P=8,C=256` 时共有 `(8/2)*floor(256/3)=340` 个 DSP；第 256 列由 8 个 fabric shift/add 乘法通道实现。无填充伪吞吐：`340*6+8=2048`。

同一矩形规模、同一数值域下 2A×2W 需要 `(8/2)*(256/2)=512` 个乘法 DSP。因此乘法 DSP 实例计数减少 `(512-340)/512=33.59375%`。此结论包含 tail 需要额外 fabric 逻辑这一条件。它不证明最优 packing，也不给出 LUT、FF、Slice 净降幅。

`docs/experiments/BG_PE_DSE.md` 的通用 W4 BG 对象覆盖 unsigned low nibble 0…15，该域与当前完整 signed W4 的幅值 0…8 有区别。当前六位槽也容纳 4×15=60，但跨模块引用仍应保留数据路径、符号合同及是否含 weight 重建的信息。旧 `dse/dsp_packing/` 为 signed W8，不能把其 Slice 结果作为本核 W4 资源实测。

### 3.3 ACC16 与排出代价

对任意归约前缀，`|sum d_g*W| ≤ 4*8*Ktile ≤ 24,576 < 32,768`（`Ktile≤768`）。更细分的四平面上界为 24,576、18,432、18,432、6,144；统一 24,576 最清楚。

`V2_SOFT16_PLANE` 下每个 compute 都清零局部 ACC16；`first_tile` 与 `weight_code` 不改变这一数值行为。每个平面、每个 K 块都要 drain，再在核外以足够整数位宽求 `sum_t sum_g 4^g*S[t,g]`。需要 INT32 数学结果时，归并后的总界也须满足 INT32；单块 K=768 下完整点积绝对值至多 786,432。

给定 2,048 个物理输出，L64 每平面有 32 个有效向量拍，包含控制/流水为 39 拍；每 tile 四次，共 156 拍。L32 对应 64 个有效拍、71 拍/平面、284 拍/tile。K768 的 ACC16 界不能直接用于不清零的跨 K 块续加。

若先将四个平面各自转换 FP32 再加，存在与完整整数点积后一次反量化不同的舍入边界。稿件应选择整数重建再统一反量化的精确合同。

560 tile 的四平面 ACC32 原始排出总量（含 padding）为 `560*4*8*256*4 = 18,350,080 B`；同时传 ACC32/FP32 两组为 36,700,160 B。输出持续 ready 的当前周期数据没有设置实际外部输出服务上限。核外归并、有限输出带宽、跨 K 合并需纳入系统级扩展评估。

## 4. 当前 ACC16/L64 原生回放的透明解析预测

这一小节严格属于**解析预测**。它提供可复算参考值，正式实测仍需补齐当前核的原生 560 tile 回放。

### 4.1 前端周期形式

`mm_tile_frontend.sv` 的窗口处理约定为：每个保留 K 占一拍；一个完全为空的 16-K 窗口占一拍，权重读关闭；下一窗口预取与当前窗口发射重叠。因此对至少含一个有效发射的命令，可写

`C_compute = I + Z0 + h*Ncmd`，

其中 I 为总发射数，Z0 为等效全空窗口扫描开销，h 为每命令固定流水开销。Z0 在此由已有旧版本数据和窗口语义反推，尚无当前原生轨迹的独立窗口计数文件。

### 4.2 旧版 9 拍与新版 10 拍的证据

旧原生 `phasep_row32_d6957a0/full/rtl_plane_cycles.csv` 共 4,480 行，其中 dense 的 2,240 命令全部是 720 issues / 729 compute cycles；所以 `h_old=9` 有逐命令证据。skip 每命令最少 15 issues，没有全空命令的早退特例。由 `summary.json` 汇总：

`Z0_native = 1,207,440 - 1,176,960 - 2,240*9 = 10,320`。

当前 ACC16/L64 的 `soft16_l64_a4d9244/metrics_sweep.csv` 每档 dense 均 `compute_cycles=1,635,200`、`issues=1,612,800`；`Ncmd=560*4=2240`，故 `h_new=(1,635,200-1,612,800)/2240=10`。冻结裸核两 tile 的门级/RTL 对拍也给 dense compute=5,840、issues=5,760、8 次命令，即 10 拍/命令，见 `soft16_power_bare_2tile_d843a93/README.md` 的门级 metrics。

### 4.3 计算与完整核时间预测

保留原生 I 和 Z0，把 h 换成当前核的 10 拍：

`C_compute,native,pred = 1,176,960 + 10,320 + 2,240*10 = 1,209,680`。

固定 L64 drain=2,240*39=87,360。16 GB/s 下 dense 和 BG50 的未隐藏装载均为首块 1,224 拍，控制=1。BG50 构造保留已有零组并额外清零，故原生每个 tile 的发射集合包含 BG50 的发射集合。保持同样 tile 顺序、缓存调度、窗口语义和输出 ready 时，原生更长的计算窗口为预装提供至少同等重叠机会；采用未隐藏装载 1,224 拍是明确的模型假设。

`C_native,pred = 1,209,680 + 87,360 + 1,224 + 1 = 1,298,265`。

在 200 MHz：`T_native,pred=6.491325 ms`。当前 dense 基线为 `1,723,785` 拍、`8.618925 ms`，得到

`S_native,pred=1,723,785/1,298,265=1.327760511`。

建议正文最弱可支持语言：**“在相同 16 GB/s 输入预算与持续就绪输出条件下，按已核对的发射数、窗口开销及当前流水开销推算，ACC16/L64 对该原生轨迹的核级加速为 1.328×；该值属于解析预测，待当前架构的完整原生回放复核。”**

不把 1.328× 与历史 1.341× 的差值归结为单项 ACC 变化；历史存储、流水、排出合同同时变化。也不把 1.328× 与 BG50 1.851× 的差值描述为优化收益。

## 5. BG50 的可引用结果

`soft16_l64_a4d9244/workload.json`：`input_variant=synthetic_bg_zeroed`，`seed=42`，`numpy.PCG64`，`achieved_skip_fraction=0.5`，`changed_a8_elements=178285`。dense 与 skip 共用派生 A8/W4，参考按派生输入重算；该实验检验控制条件下的硬件收益。

| 输入预算 GB/s | dense 周期 | skip 周期 | 核级比 | skip 未隐藏装载 |
|---:|---:|---:|---:|---:|
| 2 | 5,486,597 | 5,485,187 | 1.000257× | 4,554,930 |
| 4 | 2,744,837 | 2,743,427 | 1.000514× | 1,813,170 |
| 8 | 1,725,009 | 1,372,547 | 1.256794× | 442,290 |
| 16 | 1,723,785 | 931,481 | 1.850585× | 1,224 |
| 32/64/128 | 1,723,281 | 930,977 | 1.851046× | 720 |

每种模式装载 `403,200*136=54,835,200 B`。BG 跳过减少本地权重读与阵列发射，原始 A/W 的输入装载字节数在这组回放中保持一致。136 B/cycle @ 200 MHz 的物理入口上限为 27.2 GB/s，标称 32 GB/s 以上点属于不节流条件。

16 GB/s 下的互斥四段：dense `1,635,200+87,360+1,224+1=1,723,785`；skip `842,896+87,360+1,224+1=931,481`。重叠的 load 时间不能再次累加。

有效吞吐 `2*737280000/T` 得 dense 171.083981 GOPS、skip 316.605492 GOPS；后者是稠密等效吞吐。2,048 digit products/cycle、A8 四平面、200 MHz 给出理想稠密上限 `2*2048/4*200MHz = 204.8 GOPS`。两者分子含义不同。

L32→L64 同一 BG50：饱和供数时两模式各少 71,680 拍；1.790204×→1.851046×。8 GB/s 下 skip 未隐藏装载增加 71,552 拍，几乎吃掉排出节省。该对照很适合说明“提高排出并行度仅在供数足够时兑现”。

## 6. 功率、能量和实现

### 6.1 裸核资源

`soft16_sync_clear_priority_66a39ff/routed_util.rpt` 的确切行：Slice LUTs 65,636/433,200；Slice Registers 77,875/866,400；occupied Slice 21,957/108,300；Block RAM Tile 320/1470；DSPs 340/3600。占比分别 15.15%、8.99%、20.27%、21.77%、9.44%。

`summary.csv`：period 5.000 ns、route errors=0、WNS=0.104、TNS=0、setup failing=0、WHS=0.049、THS=0、hold failing=0、WPWS=1.732、pulse failing=0。这支持裸核在所列约束下 200 MHz 收敛。它没有给出更高频率扫描或板级完整路径验证。

`soft16_l64_a4d9244` 内 59,860 LUT、83,193 FF、WNS +0.146 ns 属 registered fixture，不能与裸核资源拼成同一行。

### 6.2 两 tile SAIF 估计

冻结 DCP 为 `66a39ff`，SHA256 `a7db1f1f921857d55310e8eab7badaed57d4365f04dfe56b25b913bc9edee920`。功耗运行证据版本 `d843a93`。SAIF matched 242,546/244,528；Vivado 2018.3 以门级功能仿真活动做布线后功耗估计。README 中局部“实测功耗”的措辞应在论文中改为“SAIF 活动驱动 EDA 估计”。

| 指标 | dense | skip |
|---|---:|---:|
| 周期 | 7,377 | 4,535 |
| 延迟 µs | 36.885 | 22.675 |
| 动态功率 W | 3.331 | 3.738 |
| 动态能量 µJ | 122.863935 | 84.759150 |

动态功率升 12.2186%，延迟降 38.5251%，动态能量降 31.0138%。结论为该窗口动态能量降低。整板功耗、560 tile 平均功率及完整策略能量需要独立测量。

分模块能量从 `component_power.csv` 读取，建议图用绝对能量而非仅百分比：PE 72.07329→52.74205 µJ；Weight buffer 38.913675→23.9448；IA buffer 0.66393→0.77095；frontend/control 3.356535→2.4489；dequant 4.64751→2.85705；output 3.208995→1.972725。PE+W贡献约90%的总节能，平均功率构成仍应分别用两模式自身分母。

## 7. 公平资源基线与系统频率

### 7.1 参数选择的证据强弱

目前存在成熟的实现候选及测试基础设施，仓内 `BG_PE_DSE.md` 明确写“未包含本轮三位宽统一批次的 Vivado 实测报告”。可写 2×3 无残差、相比 2×2 少乘法 DSP；更激进 4×2 需残差及符号修正。尚无充分数据称 2×3 是总 LUT/Slice/能量最优。

需补的公平 DSE：同一 P/C、A8/W4、输入寄存/流水/输出合同、累加宽度、频率/约束、gate模式、存储和排出边界，比较 soft、2×2、2×3、4×2；报告 routed Slice、DSP、LUT、FF、setup/hold、动态能量。资源 Pareto 选择应同时考虑 DSP 和 fabric，单看“Slice per DSP”会奖励资源转移。

历史 ACC32 版本 2,388 DSP 含 2,048 ACC DSP 与 340 乘法 DSP；当前 340 DSP 对比它体现累加实现及其他系统变化。把该差异全部归功 DSP packing 会重复计算。

### 7.2 系统重规划频率的可支持模型

同步依赖下 `T_update=T_VLM+T_transfer+T_Expert+T_other`，`f_update=1/T_update`。若仅 normal GEMM 占 Expert 延迟比例 q，并有核级 speedup S，则理想替换后 `T_Expert'=T_Expert[(1-q)+q/S]+T_reconstruct+T_additional_transfer`。FP outlier、非GEMM、量化/反量化、bias和调度落入实际相应项。

若模型以 action chunk H 给控制器，`H/T_update` 是摊销动作供给吞吐，不能直接作为每个动作都看到新观察的闭环更新频率。异步流水下稳定吞吐由瓶颈阶段约束，单样本反馈延迟仍依赖完整路径。没有GPU VLM/Expert实测或核外部署数据时，所有具体毫秒数和频率数都应放入“假设参数情景”，附可替换参数表。

当前 737.28M MAC 是一层投影跨10次去噪的累积工作量，严禁写成完整 Expert 的 MAC 或延迟。整体速度不能直接采用316.61GOPS或者1.851×。

## 8. 本稿最高优先级错误修复清单

1. 用当前数据已经证实的“精确BG跳过 + 有界局部累加 + packing/排出协同”形成一致主线；给定2×3结构计数支撑资源动机。
2. 引言可引用异构部署作为目标方案；未有GPU/NPU实测时，具体时延与控制频率明确作为理论情景。
3. 原生27.02%注明normal分支/量化/outlier配置；BG50注明派生输入及178,285个激活元素改变。
4. 旧原生1.341×、新原生解析1.328×、BG50仿真1.851×、两tile能量31.0%分别标注架构/输入/范围。
5. 论证精确性时保留−4补偿例子，跳过必须依据补偿后digit。
6. 200MHz为EDA收敛；频率提升若指控制更新频率，应与系统模型相连。
7. 功率上升与能量下降同时展示，避免写成“功耗降低31%”。
8. 当前核四平面输出及核外归并不可从系统边界消失；OUT ready=1写入每张性能图注或实验设置。
9. 33.6%明确是相对2×2的乘法DSP结构计数下降；待DSE可补净Slice/LUT变化。
10. bias只核外加一次，FP outlier和重新量化需要独立质量与系统验证。

## 9. 可复算数字文件

审计时已生成 `/workspace/scratch/10a469e6a8c5/evidence_audit_numbers.json`，含解析预测、逐平面百分比、DSP计数比例、两tile能量比例和流量。所有原始依赖的SHA均由根代理固定的源仓库快照约束。该JSON作为编稿辅助，正式论文包应保存相应来源路径和计算脚本。
