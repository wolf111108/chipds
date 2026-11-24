# Phase P 真实输入回放

使用 SmolVLA Expert 的 Phase P trace 验证 `v2_gemm_core` 的标量和 32 路两种配置，并测量同一组 A8/W4 在 `skip_enable=0/1` 下的周期。单文件工具随仓库提供，默认读取仓库根目录下的 `data/2026-11-24_phaseP_expert-gate-inputs/trace/`。该目录包含 `manifest.json`、`static.npz` 和清单中列出的各步 NPZ。可以用 `--trace DIR` 改用其他本地目录。

## 运行

从仓库根目录执行。使用 Python 3.8+ 和 NumPy，RTL 阶段还需 VCS、Icarus（含 vvp）或支持 `--binary --timing` 的 Verilator。默认阵列为 P8/C256，K_MAX 为 768，每次命令接受一个 K tile。

```bash
bash v2/scripts/run_phasep.sh survey
bash v2/scripts/run_phasep.sh smoke --architecture row32 --sim vcs
bash v2/scripts/run_phasep.sh full --architecture row32 --sim vcs
```

| 阶段 | 输入与检查 | 输出 |
|---|---|---|
| `survey` | 对所选步复核文件哈希、A8 与整数 GEMM，按 P 个 token 共享 K 的规则预测各平面发射数 | `issue_prediction.csv` |
| `smoke` | 默认选第 0 步，对首个和右下角的输出 tile 分别回放四平面，检查尾部补零 | `rtl_cycles.csv` |
| `full` | 默认回放全部步骤和输出 tile。dense 与 skip 都核对整数点积；原始输入使用采集的 `normal_i32` 交叉验证，派生输入使用重新计算的参考输出 | `rtl_cycles.csv` |

每轮在 `build/` 下创建独立目录，并在通过时写入 `summary.json`。参数 `--steps 0 1` 限定步骤，`--out DIR` 指定新目录。单文件入口为 `python3 v2/sim/phasep/phasep_replay.pyz --help`。在仓库外运行时，使用 `--repo /path/to/chipds` 指定 RTL 所在位置。

## 50% 共享 BG 跳过率的派生输入实验

原始 trace 记录的是 LIBERO Goal task 0、首个 action chunk、Expert 第 0 层 `gate_proj` 的 10 个 denoise step。这份输入在 P8 下实测跳过 **27.02%** 的 PE 发射。要研究同一硬件在约 **50%** 共享 BG 跳过率下的周期，可指定 `--target-bg-sparsity 0.50 --seed 42`，在回放中生成派生 A8。原始 27.02% 是该层的采集值，50% 是本实验指定的 workload 条件。稀疏率口径及实测基线见 [真实输入的 VCS 结果](../../docs/evidence/phasep_row32_d6957a0/full/summary.json)。

这里每个候选发射对应一个 token 组、一个 K 位置和一个 digit 平面。组中所有有效 token 的该平面系数均为零，才计一次跳过。尾部 token 组按实际有效 token 判定。同一步、同一 token 组在不同输出列 tile 上重复使用同一份派生 A8，dense 与 skip 接收相同的操作数。

对每个 `(step, m0)` token 组，四个平面合计有 `4×K` 次候选发射。目标零组数取最接近 `target×4×K` 的整数，半整数向上取整。已有零组全部保留；若本组已达到或超过目标，则直接使用其原始 A8。其余 token 组以 `(seed, step, m0)` 派生 PCG64 随机序列，无放回地选择当前可独立清零的非零共享组。原始 `K=720` 时，50% 对应每个 token 组至少 1,440 个零组。更换 seed 会改变所选位置，固定 seed 可跨 smoke/full 和 dense/skip 复用相同的 `(step,m0)` 输入。

注入按硬件的有符号 digit 编码执行。负 A8 的最低平面带 +1 修正；只要某个负 token 仍有高位 digit，清零该 K 的最低平面就会破坏该编码。算法推迟此类最低平面组，将所选组的 digit 置零，重建合法 INT8，再核对各平面系数。因此即使目标总跳过率相同，各平面的稀疏率和 16-K 全零窗口分布也可不同。

```bash
# 对照组：真实输入
bash v2/scripts/run_phasep.sh full --sim vcs

# 派生输入：先检查发射数，再做两块快速验证与全量验证
bash v2/scripts/run_phasep.sh survey --target-bg-sparsity 0.50 --seed 42
bash v2/scripts/run_phasep.sh smoke --sim vcs --target-bg-sparsity 0.50 --seed 42
bash v2/scripts/run_phasep.sh full --sim vcs --target-bg-sparsity 0.50 --seed 42
```

两组实验共用原始权重、bias、硬件几何和双缓冲调度。工具先按 manifest 校验真实 trace。派生实验再以修改后的 `A8'` 和本步的普通路径权重 `W4` 重新计算整数参考 `A8' @ W4.T`，加 bias 后得到派生的普通路径输出。RTL 对照对应的 ACC32 和零指数 FP32。该实验测量指定稀疏率下的 GEMM 周期；任务成功率需要另做策略推理评估。

验证目标时，对照 `survey` 的 `predicted_skip_fraction` 与相同范围 `full` 的 `measured_skip_fraction`，再比较两次 `full` 各自的 `compute_speedup` 和 `streaming_core_speedup`。对已有的 10 步完整 trace，P8/C256、K=720 共 560 个输出 tile；若每个 token 组恰有 1,440 个全零 BG，dense 应发射 1,612,800 次，skip 应发射 806,400 次。这是运行前的计数期望，周期与加速比由 VCS 实测。

### 输入与跳过率审计

`summary.json` 用 `input_variant=captured` 标记原始输入，用 `synthetic_bg_zeroed` 标记派生输入。配套的 `reference_kind` 分别为 `captured_normal_i32` 和 `derived_a8_w4_plus_bias`。整理实验时可以同时保留这两个字段。

| 派生实验报告 | 读取内容 |
|---|---|
| `summary.json → bg_injection` | `seed`、`target_skip_fraction`、`native_skip_fraction`、`achieved_skip_fraction` 分别给出种子、目标、原始与派生输入的实际零组比例。以本次所选输出 tile 的总发射机会 `issue_opportunities` 为分母，按实际 N 方向复用次数累计；四个平面的零组计数记录于 `native_zero_groups_by_plane` 和 `derived_zero_groups_by_plane`。 |
| `bg_injection_audit.json → by_token_group` | 每个 `(step,m0)` 只记一条，含有效 token 数、K、`n_tiles`、四个平面的 `before_zero_groups_by_plane` / `after_zero_groups_by_plane`、`changed_elements` 和原始/派生 A8 的 SHA256。汇总的 `changed_a8_elements` 按唯一激活坐标计数。 |

## 连续 row32 调度

`smoke` 和 `full` 默认采用 `--architecture row32 --schedule streaming`。一次 dense 仿真处理全部选定步骤及其输出 tile，一次 skip 仿真重复相同的坐标顺序、A8/W4 和调度规则。step 边界延续同一条仿真时钟。真实 trace 中 step 之间的其它算子与等待时间在测量范围之外。

三个连续输出 tile 的 bank 交替使用方式如下。

| 当前计算或排出 | 操作数装载 |
|---|---|
| 首块计算开始前 | 向 bank 0 写入 tile 0 的 A8/W4，首块预装计入总时间 |
| tile 0 用 bank 0 依次计算四个平面 | 空闲的 bank 1 可同时写入 tile 1 |
| tile 0 排空，随后 tile 1 用 bank 1 计算 | bank 0 的 tile 0 操作数释放后可装入 tile 2 |

每个输出 tile 独立清 ACC，四个平面的位权依次为 1、4、16、64，只在第四个平面计算完成后发一次 drain。双 bank 保存操作数，各输出 tile 共用一组 PE 累加器。因此 tile 0 排空完成后才开始 tile 1 的计算。每个 tile 都会实际写入其 A8/W4，即使相邻 tile 具有相同的权重或激活。该实验测量跨块预装，操作数跨块复用可单独建模。

32 路输出按通道优先排出。P8/C256 下每路负责连续 8 个通道，逐通道接收该通道的 8 个 token。回放把每次握手的 lane j 写回 tile 内坐标 `(out_row, 8*j + out_col)`，按掩码取有效 lane，再按实际 M/N 裁剪尾 tile。每个有效结果均与原坐标的整数点积和 FP32 位模式核对。这里各通道配置指数 0，快速回归另覆盖逐通道不同指数。`--lanes L` 可指定其它并行度（L≥2），相邻 lane 的写回列号间距为 `ceil(C/L)`。

## 读取连续回放的计数

`summary.json` 的 `schedule` 标明调度方式。streaming 下 `simulator_runs_per_mode=1`，`totals[mode].end_to_end_cycles` 等于该模式末块 `drain_done` 减首块 `load_start` 再加 1。`streaming_core_speedup` 取 dense 总周期除以 skip 总周期。`stream_timing[mode].cold_tile_cycles` 给出首块冷启动延迟，`mean_cycles_between_completions` 给出首块之后相邻两块完成的平均间隔；单块运行该均值为 null。

| `rtl_cycles.csv` 字段 | 连续调度下的含义 |
|---|---|
| `tile_id, bank, load_start, load_end` | 本模式内的输出块序号、实际写 bank、首次和末次本地 SRAM 写入沿 |
| `compute_start, compute_done, drain_start, last_out, drain_done` | 第一个平面 compute 接收沿、末平面完成沿、drain 接收沿、最后输出握手沿及排空完成沿。`rtl_plane_cycles.csv` 另列每个平面的 compute 起止。 |
| `load_compute_overlap_cycles` | 当前块的装载中，有多少拍与其它输出块某个平面的计算重合 |
| `load_drain_overlap_cycles` | 当前块的装载中，有多少拍与其它输出块的排空重合 |
| `load_unoverlapped_cycles` | 当前块的装载中，同时落在计算和排空窗口以外的拍数，包含首块预装 |
| `end_to_end_cycles` | 首块取“首次写入到首块排空完成”的含两端拍数，后续块取本块与前一块的 `drain_done` 之差。逐块相加得到同一时间线上的总周期。 |

运行期间可查看 `sim/dense/tile_metrics.txt` 或 `sim/skip/tile_metrics.txt`，每完成一个 tile 写入一行。

重叠计数归到**正在装载的块**。每个模式各自记录同一仿真时钟上的事件，装载三项之和等于 `local_load_cycles`。为比较双缓冲调度的收益，可对同一 trace、同一 dense 或 skip 模式分别运行 streaming 和 serialized，再对照两份报告中的总周期。

## 与逐块基线比较

```bash
# 相同的输入与 row32 RTL，每个 tile 独立运行，逐次计入首块装载
bash v2/scripts/run_phasep.sh full --architecture row32 --schedule serialized --sim vcs
# 原标量基线，每个 digit 平面独立运行，核外按位权重建完整点积
bash v2/scripts/run_phasep.sh full --architecture scalar --sim vcs
```

`measured_skip_fraction` 按 dense/skip 的 RTL 发射计数求出，`compute_speedup` 是两者计算周期合计之比。逐块基线的 `serialized_core_speedup` 用各次独立仿真的本地 SRAM 首次写入至 drain 完成的周期之和计算。这两种调度都直连 `v2_gemm_core` 的本地 SRAM 写口，假设 A/W 每拍可同时写一行、`out_ready` 持续有效。若实系统通过 128 位主机写口或共享缓冲装载器供数，仍需单独计入供数时间与带宽。

`rtl_cycles.csv` 在 row32 下每个 tile、每种模式各记一行，`rtl_plane_cycles.csv` 单列四个平面的发射数和计算周期。`pe_group_shifts`、`scale_loads` 和 `pe_stall_cycles` 分别统计 PE 向反量化器传递的向量数、锁存指数的通道组数、PE 等待反量化器接受的拍数。

## 更新工具

编辑同目录的回放、操作数或稀疏注入源码后，在仓库根目录运行下列命令。回归使用临时合成数据；安装 Icarus 及 vvp 后会执行完整的小阵列 RTL 检查。

```bash
python3 v2/sim/phasep/build.py
python3 v2/sim/phasep/build.py --check
python3 v2/sim/phasep/test_phasep_replay.py -v
```
