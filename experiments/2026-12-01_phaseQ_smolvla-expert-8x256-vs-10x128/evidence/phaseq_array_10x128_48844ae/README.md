# 10×128 与 8×256 阵列在完整 Expert block 上的对比：10×128 慢 22 %–28 %，只有 PV 变快（`48844ae`）

> 记录时间：2026-12-02 · 主机 `gpupro6000d` · 仿真器 VCS P-2019.06-SP2-9
> 源码提交：**`48844ae`** `feat/v2-sparse-gemm-10x128`（"Retile soft16 to 10x128 and replay matched SmolVLA Expert blocks"）
> 脚本：`v2/scripts/run_phaseq_block.sh --compare` → `v2/sim/soft16/phaseq_expert.py --block`
> 输入：`data/2026-12-01_phaseQ_block-bg/candidates/expert/`（manifest sha256 `75d71839…115f2d`，block 6，batch 0 / head 0）
> 前序：[`phaseq_expert_084f1e7`](../phaseq_expert_084f1e7/README.md)（8×256 + serial PV）、
> [`phaseq_pv_paired_17e4a80`](../phaseq_pv_paired_17e4a80/README.md)（paired PV）

---

## 结论先行

**在同一个 Expert block 6、同一 `seed`、同一 16 GB/s 输入预算、同一 200 MHz 换算下，
10×128 的 block 周期在三个配置上都比 8×256 多 22 %–28 %，`speedup_10x128_vs_8x256` 全部 < 1。**

| 配置 | cycles 8×256 | cycles 10×128 | 变化 | latency 8×256 → 10×128 | GOPS 8×256 → 10×128 | **`speedup_10x128_vs_8x256`** |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 993,047 | 1,272,941 | **+28.19 %** | 4.965 ms → 6.365 ms | 134.99 → 105.31 | **0.7801** |
| `skip_l64` | 677,217 | 902,330 | **+33.24 %** | 3.386 ms → 4.512 ms | 197.95 → 148.56 | **0.7505** |
| `skip_l64_snapshot_reuse` | 602,951 | 833,252 | **+38.19 %** | 3.015 ms → 4.166 ms | 222.33 → 160.88 | **0.7236** |

两种阵列内部的稀疏收益方向一致（`skip_l64_snapshot_reuse` vs dense：8×256 **1.6470×**，10×128 **1.5277×**），
但 10×128 的绝对周期在每个配置上都更长。

**唯一变快的算子是 PV**（`N=64 ≤ 128`，列方向无需切 tile）：单头采样级
`dense_l64` 121,725 → 82,620 拍（**1.473×**），`skip_l64` 45,645 → 27,570 拍（**1.656×**），
`skip_l64_snapshot_reuse` 34,740 → 22,500 拍（**1.544×**）。

**引用限制**：本结果是 **RTL 行为回放**（`BG_PE_BEHAVIORAL` DSP 模型）的周期数与功能记分板校验，
不是门级、不是功耗。`200 MHz / 5 ns` 只是周期 → 时间的换算假设；
本次**没有**对 10×128 做综合或 OOC 布线，**不能据此声称任何阵列的时序已闭合**。
GMAC/s 与 GOPS 是按有效 `M×K×N` 计的等效吞吐，不是周期级的 MAC 阵列利用率。

---

## 一、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `48844ae`（`feat/v2-sparse-gemm-10x128`，父提交 `715af6f`） |
| 仓库路径 | `/home/lfwang/lrn/chipds_new` |
| 命令 | `bash v2/scripts/run_phaseq_block.sh --compare build/phaseq-array-ab --sim vcs --gbps 16 --samples <expert 目录>` |
| 采样数据 | `data/2026-12-01_phaseQ_block-bg/candidates/expert/`（本仓库未跟踪该目录，运行时用 `--samples` 指向本地副本） |
| 输入清单 | [`inputs_manifest.json`](inputs_manifest.json)：`manifest.json` + 9 个 NPZ 的 SHA256 与字节数 |
| testbench | `v2/sim/soft16/tb_stream.sv`（`+tiles/+skip/+issues/+gbps/+reuse_tiles` plusargs） |
| RTL 文件 | `v2/rtl/files.f`（13 个文件，含 `v2_shared_stripe_ram.sv` / `v2_shared_tile_loader.sv`） |
| 编译开关 | 公共 `BG_PE_BEHAVIORAL V2_SOFT16_PLANE BW_K=<k> SOFT_LANES=64 BW_P=<P> BW_C=<C>`；<br>`skip_l64_snapshot_reuse` 额外 `BW_IA_WINDOW V2_ACC_SNAPSHOT` |
| 物理阵列 | 8×256：`BW_P=8 BW_C=256`；10×128：`BW_P=10 BW_C=128`（`soft16` 默认参数即 10×128） |
| 时钟 | 5.000 ns（`measure.CLOCK_PERIOD_NS`），仅用于周期 → 时间换算 |
| 输入带宽 | 16 GB/s（十进制，IA + RHS 合计）；脚本逐组断言 `cycles × 5 ns × 16 GB/s ≥ IA + W 字节` |
| 采样点 | `manifest.json` block **6**、`sample_batch=0`、`sample_head=0`、`flow_step=0` |
| QK / PV 折算 | 按「head 0 实测周期 × manifest 头数 15」的统计口径（`attention_method=head0_rtl_times_manifest_heads`） |
| 算子组合 | 融合 Q/K/V、融合 Gate/Up、O、Down、QK、paired PV（共 6 个 job） |
| 主机 / 墙钟 | `gpupro6000d`，`16:50:41 → 17:03:xx`（**约 12 min 20 s**，含 4 次 `simv` 编译 + 96 次回放） |
| 退出码 | **0**（无 `Fatal` / `mismatch` / `ValueError`，所有回放均有 `BW_PASS`） |

### 输入维度（manifest 记录）

| 算子 | M | K | N | W 位宽 | 采样 BG skip（8×256 / 10×128） |
| --- | ---: | ---: | ---: | ---: | ---: |
| `qkv_proj`（融合 q+k+v） | 50 | 720 | 1600 | 4 | 25.149 % / 23.215 % |
| `o_proj` | 50 | 960 | 720 | 4 | 41.975 % / 39.885 % |
| `gate_up_proj`（融合 gate+up） | 50 | 720 | 4096 | 4 | 24.901 % / 23.042 % |
| `down_proj` | 50 | 2048 | 720 | 4 | 46.062 % / 42.786 % |
| `qk` | 50 | 64 | 227 | 8 | 29.576 % / 27.109 % |
| `pv` | 50 | 227 | 64 | 8 | 85.620 % / 84.537 % |

两列 BG skip 率不同是预期的：脚本按各自的行宽（P=8 / P=10）重新打包 LHS 并统计物理零组，
不是同一个数字的直接复用。

---

## 二、逐算子周期（`operators.csv`，已按头数折算）

table 中 `ratio = 8×256 周期 / 10×128 周期`，**`ratio > 1` 表示 10×128 更快**。

### `dense_l64`

| 算子 | M,K,N | 8×256 | 10×128 | ratio |
| --- | --- | ---: | ---: | ---: |
| `qkv_proj` | 50,720,1600 | 151,949 | 197,541 | 0.769 |
| `gate_up_proj` | 50,720,4096 | 345,737 | 485,201 | 0.713 |
| `down_proj` | 50,2048,720 | 186,559 | 260,362 | 0.717 |
| `o_proj` | 50,960,720 | 90,507 | 125,042 | 0.724 |
| `qk` | 50,64,227 | 96,570 | 122,175 | 0.790 |
| **`pv`** | 50,227,64 | 121,725 | **82,620** | **1.473** |
| 合计（block） | — | **993,047** | **1,272,941** | **0.780** |

### `skip_l64`

| 算子 | 8×256 | 10×128 | ratio |
| --- | ---: | ---: | ---: |
| `qkv_proj` | 116,970 | 154,498 | 0.757 |
| `gate_up_proj` | 266,489 | 379,921 | 0.701 |
| `down_proj` | 109,534 | 158,206 | 0.692 |
| `o_proj` | 57,639 | 80,480 | 0.716 |
| `qk` | 80,940 | 101,655 | 0.796 |
| **`pv`** | 45,645 | **27,570** | **1.656** |
| 合计（block） | **677,217** | **902,330** | **0.751** |

### `skip_l64_snapshot_reuse`

| 算子 | 8×256 | 10×128 | ratio |
| --- | ---: | ---: | ---: |
| `qkv_proj` | 109,992 | 148,070 | 0.743 |
| `gate_up_proj` | 249,935 | 363,613 | 0.687 |
| `down_proj` | 100,802 | 149,443 | 0.675 |
| `o_proj` | 52,327 | 74,941 | 0.698 |
| `qk` | 55,155 | 74,685 | 0.739 |
| **`pv`** | 34,740 | **22,500** | **1.544** |
| 合计（block） | **602,951** | **833,252** | **0.724** |

---

## 三、机制：为什么 10×128 变慢

### 3.1 每 tile 的计算代价只由 K 决定，与 P、C 无关

`soft16` 每个 tile 要跑 4 个 digit 平面 × K 步，所以 `cycles_per_tile ≈ 4k` + 固定开销。
实测（`groups.csv`，dense）：

| k | `4k` | 8×256 周期/tile | 10×128 周期/tile |
| ---: | ---: | ---: | ---: |
| 768 | 3072 | 3,330 / 3,299 | 3,246 / 3,233 |
| 720 | 2880 | 3,101 / 3,087 | 3,039 / 3,033 |
| 512 | 2048 | 2,286 | 2,213 |
| 227 | 908 | 1,159 | 1,102 |
| 192 | 768 | 980 | 922 |

两列几乎相同（10×128 略低，因为 drain/load 的固定开销随 C 变小）。
**结论：把 C 从 256 减到 128 不会减少每 tile 的发射步数**，
而发射步数是周期的主要成分。

### 3.2 但 10×128 的 tile 数多了 39 %

`tiles = ceil(M/P) × ceil(N/C) × w4_passes × K 切分`：

| 算子 | 8×256 tiles | 10×128 tiles | 说明 |
| --- | ---: | ---: | --- |
| `qkv_proj`（N=1600） | 49 = 7×7 | 65 = 5×13 | M tile 7→5 省 28.6 %，N tile 7→13 翻倍 |
| `gate_up_proj`（N=4096） | 112 = 7×16 | 160 = 5×32 | N tile 16→32，正好翻倍 |
| `o_proj`（N=720，K=960→768+192） | 42 = 2×(7×3) | 60 = 2×(5×6) | 同上 |
| `down_proj`（N=720，K=2048→768+512） | 63 = 2×(7×3)+21 | 90 = 2×(5×6)+30 | 同上 |
| `qk`（N=227，8 bit → 2 pass） | 14 = 7×1×2 | 20 = 5×2×2 | N=227 > 128，多一个尾 tile |
| `pv`（N=64，paired） | 7 = 7×1 | 5 = 5×1 | **N=64 ≤ 128，两边都只 1 个列 tile** |
| **合计** | **287** | **400（+39.4 %）** | |

净效果：总槽位（`tiles × P × C`）从 0.588 G 降到 0.512 G（只省 12.9 % 的 M 方向 padding），
但每 tile 的并行宽度从 2,048 MAC 掉到 1,280 MAC（−37.5 %），
于是周期 = tile 数 × 每 tile 周期 反而上升：

| 配置 | tiles | 组内周期和（单实例采样） | 周期比 10×128 / 8×256 |
| --- | ---: | ---: | ---: |
| `dense_l64` | 287 → 400 | 789,305 → 1,081,799 | **1.371** |
| `skip_l64` | 287 → 400 | 559,071 → 781,720 | **1.398** |
| `skip_l64_snapshot_reuse` | 287 → 400 | 519,049 → 742,546 | **1.431** |

（block 级比值 1.282 / 1.333 / 1.382 略低，是因为 block 还要加 14 份 QK/PV 单头周期，
而 PV 是唯一变快的算子，起了稀释作用。）

### 3.3 PV 是唯一受益者

`pv` 的 `N = 64`，在 128 和 256 两种列宽下都只占 1 个列 tile，
所以只有 M 方向的 `ceil(50/P)` 起作用：`7 → 5`（**−28.6 %**）。
实测周期降幅 32 %–39 %，超出部分来自：
- drain 数随 tile 数下降（`34,740 → 22,500`，代价部分被 snapshot 掩盖）；
- 权重字节 `tiles × C/2`：每 tile 的 W4 载荷从 128 B 降到 64 B，总 W 字节也更省。

### 3.4 带宽不是瓶颈

| 配置 | 8×256 平均输入 | 10×128 平均输入 | 预算 |
| --- | ---: | ---: | ---: |
| `dense_l64` | 6.26 GB/s | 3.48 GB/s | 16 GB/s |
| `skip_l64` | 8.83 GB/s | 4.82 GB/s | 16 GB/s |
| `skip_l64_snapshot_reuse` | 1.84 GB/s（权重跨 tile 复用） | 1.56 GB/s | 16 GB/s |

两种阵列都远未触到带宽上限，10×128 的总输入字节还更少（dense 24.69 MB → 18.84 MB）。
**因此变慢的原因只能是计算节拍（tile 数 × 4k），不是访存。**

### 3.5 利用率更高 ≠ 更快

`10×128` 的 `issue_rate_pct`（87.2 % → 90.6 % dense）和 `mapped_pe_util_pct`（70.2 % → 87.6 %）
都更高，但那是相对更小的阵列（`P×C` 1,280 vs 2,048）算的，
**绝对周期仍然更多**。这正是「利用率不能跨阵列比较」的一个实例。

---

## 四、校验

两条独立恒等式在两组阵列、三个配置上全部成立（已用 Python 逐行验证，`id=True`）：

1. **组级账目**：`cycles = compute + drain − compute_drain_overlap + load_only + control`
   - 8×256 dense：`737,772 + 44,772 − 0 + 6,753 + 8 = 789,305` ✓
   - 10×128 snapshot：`734,541 + 43,200 − 40,873 + 5,670 + 8 = 742,546` ✓
2. **block 级折算**：`block_cycles = Σ groups.cycles + 14 × (qk + pv 单头周期)`
   - 8×256 dense：`789,305 + 14 × (6,438 + 8,115) = 993,047` ✓
   - 10×128 dense：`1,081,799 + 14 × (8,145 + 5,508) = 1,272,941` ✓

另外脚本对每次回放都断言：
`issues == 预期发射数`、`ia_writes == 预期 IA 字数`、`weight_writes == writes == k × (tiles/reuse)`、
`BW_PASS`（tb 断言每 tile 恰好 4 次 drain 完成）、以及带宽下界 `cycles × 5 ns × rate ≥ IA + W 字节`。

---

## 五、已排除的怀疑

| 怀疑 | 结论 |
| --- | --- |
| 两种阵列的 MAC 总量不同 → 不可比 | **排除**。`block_macs` 两边都是 **335,136,000**，脚本对 `compare_arrays` 显式断言相等 |
| 输入数据 / block 不同 | **排除**。`workload.json` 的 `manifest_sha256` 两边相同（`75d71839…115f2d`），`sample_dir` 相同，`captured_block=6`，`input_gbps=16`，`clock_ns=5` |
| 10×128 因带宽不足而变慢 | **排除**。平均输入 3.48 GB/s（dense）远低于 16 GB/s 预算，且总字节比 8×256 少 24 % |
| 10×128 因发射效率低而变慢 | **排除**。10×128 的 `issue_rate_pct` 反而更高（90.6 % vs 87.2 %）；变慢来自 tile 数增加 |
| 10×128 的 RTL 功能有误 | **排除**（在回放范围内）。96 次回放全部通过 `BW_PASS` 记分板与账目断言，退出码 0 |
| BG skip 率两边理应相同，差异是脚本各自重算 → 不公平 | **不是缺陷**。稀疏率是**物理零组**占比，随行宽 P 改变；脚本按各自行宽重新打包并断言 `1 − skip/dense == mean(pack_skip_rates(a, P))` |
| 10×128 在时序上可行 | **未验证**。本次未综合、未布线，不能对任何阵列的 Fmax 作结论 |

---

## 六、文件清单

| 路径 | 内容 |
| --- | --- |
| [`comparison.csv`](comparison.csv) | 三配置 × 两阵列的周期、延迟、GOPS、`speedup_10x128_vs_8x256` |
| `8x256/block.csv`、`10x128/block.csv` | 各阵列 block 级指标（含 issue 率、PE 映射利用率、diffusion 估算） |
| `8x256/operators.csv`、`10x128/operators.csv` | 逐算子周期 / GOPS / 利用率 / 采样 BG skip 率 |
| `8x256/groups.csv`、`10x128/groups.csv` | 逐 K 组账目（tile、issue、drain、重叠、IA/W 字节） |
| `8x256/<op>/groups.json` | 每组的 K 切分、tile 数、dense/skip 发射数（用于复现） |
| `8x256/<op>/k<K>/tiles.csv` | 每个 K 组的 tile 明细 |
| `8x256/<op>/k<K>/<profile>/{rtl.log,metrics.txt}` | 原始 RTL 回放日志与 10 项计数器 |
| `8x256/compile/<row|snapshot>/compile.log` | 4 次 `simv` 编译日志（`8x256-row`、`8x256-snapshot`、`10x128-row`、`10x128-snapshot`） |
| [`inputs_manifest.json`](inputs_manifest.json) | 输入 `manifest.json` + 9 个 NPZ 的 SHA256 与字节数 |
| `8x256/workload.json`、`10x128/workload.json` | 运行参数快照（阵列几何、带宽、时钟、manifest hash、算子清单） |

**未提交**（按仓库约定）：`simv`、`simv.daidir`、`csrc/`、`*.mem`、`*.dcp`、`ucli.key`、`*.db`、`*.sdb`、`*.o`。
它们全部可由本 README 的命令 + `inputs_manifest.json` 重新生成。

### 复现命令

```bash
cd /home/lfwang/lrn/chipds_new
git switch feat/v2-sparse-gemm-10x128
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
bash v2/scripts/run_phaseq_block.sh --compare build/phaseq-array-ab --sim vcs --gbps 16 \
     --samples /home/lfwang/lrn/chipds/data/2026-12-01_phaseQ_block-bg/candidates/expert
cat build/phaseq-array-ab/comparison.csv
```

只跑 10×128（无对照）：去掉 `--compare`，输出目录换新，例如
`bash v2/scripts/run_phaseq_block.sh build/phaseq-block-10x128 --sim vcs --gbps 16 --samples <同上>`。

---

## 七、字节级校验

整理进本目录的文件均从 `build/phaseq-array-ab/` **原样复制**，未做任何改写。
复制后逐文件执行 `cmp` ：

```
OK=137  BAD=0   （137 个文件全部逐字节一致）
```

`.csv` / `.json` / `.log` / `.txt` 均未重新格式化，因此可以直接与 `build/` 下的对应文件对照。
