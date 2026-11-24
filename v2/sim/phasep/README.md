# Phase P 真实输入回放

使用 SmolVLA Expert 的 Phase P trace 验证 `v2_gemm_core` 的标量和 32 路两种配置，并测量同一组 A8/W4 在 `skip_enable=0/1` 下的周期。单文件工具随仓库提供，默认读取仓库根目录下的 `data/2026-11-24_phaseP_expert-gate-inputs/trace/`。该目录包含 `manifest.json`、`static.npz` 和清单中列出的各步 NPZ。可以用 `--trace DIR` 改用其他本地目录。

## 运行

从仓库根目录执行。使用 Python 3.8+ 和 NumPy，RTL 阶段还需 VCS、Icarus（含 vvp）或支持 `--binary --timing` 的 Verilator。默认阵列为 P8/C256，K_MAX 为 768，每次命令接受一个 K tile。

```bash
bash v2/scripts/run_phasep.sh survey &&
bash v2/scripts/run_phasep.sh smoke --sim vcs &&
bash v2/scripts/run_phasep.sh full --sim vcs
```

| 阶段 | 输入与检查 | 输出 |
|---|---|---|
| `survey` | 对所选步复核文件哈希、A8 与整数 GEMM，按 P 个 token 共享 K 的规则预测各平面发射数 | `issue_prediction.csv` |
| `smoke` | 默认选第 0 步，对首个和右下角的输出 tile 分别回放四平面，检查尾部补零 | `rtl_cycles.csv` |
| `full` | 默认回放全部步骤和全部输出 tile。dense 与 skip 逐个比对 RTL 的平面部分和，分别按 1/4/16/64 合并并加一次整数 bias，再与采集到的 `normal_i32` 比对 | `rtl_cycles.csv` |

每轮在 `build/` 下创建独立目录，并在通过时写入 `summary.json`。参数 `--steps 0 1` 限定步骤，`--out DIR` 指定新目录。单文件入口为 `python3 v2/sim/phasep/phasep_replay.pyz --help`。在仓库外运行时，使用 `--repo /path/to/chipds` 指定 RTL 所在位置。

`measured_skip_fraction` 取自配对的 RTL 发射计数。`compute_speedup` 是 dense 与 skip 总计算周期之比。`serialized_core_speedup` 是两种模式下各 tile、各平面从本地 SRAM 首次写入到排出结束的周期总和之比。仿真使用行为级 DSP 和持续就绪的输出端，计时边界为计算核直连 SRAM 接口。DDR 传输与 3 MiB 共享缓冲装载器在该边界之外。

## 核内合并四个平面的回放

`--architecture row32` 在每个输出 tile、每个 dense/skip 模式中实际写入一次本地 A8/W4，连续发四个 compute 命令并执行一次并行 drain。32 路按通道优先顺序输出，每路连续处理同一通道的 8 个 token。回放按每次输出握手携带的行列坐标重组，以核内产生的完整 ACC32 与 A8×W4 整数点积比对；加一次 trace 的整数 bias 后与 `normal_i32` 比对。回放把指数设为零以验证整数通路与 FP32 转换，逐通道非零指数另由快速回归覆盖。默认 `--architecture scalar` 可复现已提交的单平面实验。

```bash
bash v2/scripts/run_phasep.sh smoke --architecture row32 --sim vcs
bash v2/scripts/run_phasep.sh full --architecture row32 --sim vcs
```

`rtl_cycles.csv` 在 row32 下每个 tile、每种模式记一行，包含一次装载、四次计算的合计、一次 drain 与总周期。`rtl_plane_cycles.csv` 每平面给出发射数和计算周期，可与标量结果逐平面对齐。`pe_group_shifts`、`scale_loads` 和 `pe_stall_cycles` 分别记录有多少组向量进入反量化器、多少批通道锁存了指数，以及 PE 输入因反压等待的周期。默认 32 路，`--lanes L` 可指定其他并行度（L≥2）。计时采用同一个直连核边界。

## 更新工具

编辑同目录的 `__main__.py`、`operands.py`、`rtl_replay.py` 后，在仓库根目录运行下列命令。回归使用临时合成数据；安装 Icarus 及 vvp 后会执行完整的小阵列 RTL 检查。

```bash
python3 v2/sim/phasep/build.py
python3 v2/sim/phasep/build.py --check
python3 v2/sim/phasep/test_phasep_replay.py -v
```
