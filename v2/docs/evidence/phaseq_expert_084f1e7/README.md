# Phase Q expert 算子回放：三组 L64 packed GEMM 配置（`084f1e7`）

> 记录时间：2026-12-01 · 主机 `gpupro6000c` · 仿真器 VCS P-2019.06-SP2-9
> 源码提交：**`084f1e7`** `feat/v2-minimal-sparse-gemm`
> 脚本：`v2/sim/soft16/phaseq_expert.py --sim vcs --gbps 16`
> 输入：`data/2026-12-01_phaseQ_block-bg/candidates/expert/`（manifest sha256 `75d71839…115f2d`，block 6，head 0）
> 前序：[`gate_snapshot_200m_9ca27d5`](../gate_snapshot_200m_9ca27d5/README.md)（宽 IA 写口 + 双 ACC 快照的 200 MHz 布线，setup 未闭合）、
> [`gate_acc_snapshot_6a37d3b`](../gate_acc_snapshot_6a37d3b/README.md)（快照功能回放）

---

## 结论先行

**在 block 6 / head 0 的实采数据上，9 个 expert 算子、输入带宽统一 16 GB/s、时钟 200 MHz（5 ns 周期假设）：
BG skip 把 block 从 1,134,174 拍降到 737,942 拍（1.5369×）；
再叠加宽 IA 写口、双 ACC 快照与跨 M tile 权重复用降到 649,682 拍（相对 dense 1.7457×，相对 skip 1.1359×）。**

| 指标 | `dense_l64` | `skip_l64` | `skip_l64_snapshot_reuse` |
| --- | ---: | ---: | ---: |
| BG skip | 关 | 开 | 开 |
| 排出 | 串行，snapshot 关 | 串行，snapshot 关 | snapshot 开，compute/drain 重叠 |
| 权重调度 | 每个 M tile 重载 | 每个 M tile 重载 | 宽 IA 写口，跨 M tile 复用（7 tile） |
| block 周期 | 1,134,174 | 737,942 | **649,682** |
| block 延迟 | 5.670870 ms | 3.689710 ms | **3.248410 ms** |
| 有效 GMAC/s | 59.098 | 90.830 | **103.169** |
| GOPS | 118.196 | 181.660 | **206.338** |
| 相对 dense 加速比 | 1.0000 | 1.5369 | **1.7457** |
| 相对 skip 加速比 | 0.6506 | 1.0000 | **1.1359** |
| diffusion 估算（16 层 × 10 步） | 907.34 ms | 590.35 ms | **519.75 ms** |

**引用限制**：本结果是 **RTL 行为回放**（`BG_PE_BEHAVIORAL` DSP 模型）的周期数与功能校验，
`200 MHz / 5 ns` 只是把周期换成时间的换算假设，**不代表时序已闭合**。
截至 `084f1e7`，同一 RTL 的宽 IA 写口裸核 OOC 仍为 `routed_timing_failed`
（setup −0.041 / hold −0.436，见 [`gate_snapshot_200m_9ca27d5`](../gate_snapshot_200m_9ca27d5/README.md)）。
GMAC/s 是按「有效 MKN 计 MAC」算的吞吐上界，不是周期级的 MAC 阵列利用率。

---

## 一、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `084f1e7`（`feat/v2-minimal-sparse-gemm`） |
| 脚本 | `v2/sim/soft16/phaseq_expert.py`，向量由 `v2/sim/soft16/phaseq_vectors.py` 生成 |
| testbench | `v2/sim/soft16/tb_stream.sv`（`+tiles/+skip/+issues/+gbps/+reuse_tiles` plusargs） |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9_Full64 |
| 编译开关 | 公共 `BG_PE_BEHAVIORAL V2_SOFT16_PLANE BW_K=<k> SOFT_LANES=64`；第三组额外 `BW_IA_WINDOW V2_ACC_SNAPSHOT` |
| 时钟 | 5.000 ns（`measure.CLOCK_PERIOD_NS`），仅用于周期 → 时间换算 |
| 输入带宽 | **16 GB/s**（十进制，IA + RHS 合计），脚本对每组校验 `cycles × 5 ns × 16 GB/s ≥ IA + W 字节` |
| 采样数据 | `manifest.json` block 6、`sample_head` 0；9 个 NPZ 的 sha256 见 `inputs_manifest.json` |
| 单核折算 | QK/PV 在 manifest 中有 15 个注意力头实例，脚本按 `matrix_instances` 折算单核串行时间；其字节与周期同乘 15 |
| 主机 / 墙钟 | `gpupro6000c`，18:01:20 → 18:08:45（**约 7 min 25 s**，含 12 次 `simv` 编译 + 33 次回放） |
| 退出码 | **0** |

### 输入维度

| 算子 | M | K | N | W 位宽 | W4 pass | 采样 BG skip |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| q_proj | 50 | 720 | 960 | 4 | 1 | 25.15 % |
| k_proj | 50 | 720 | 320 | 4 | 1 | 25.15 % |
| v_proj | 50 | 720 | 320 | 4 | 1 | 25.15 % |
| qk | 50 | 64 | 227 | 8 | 2 | 29.58 % |
| pv | 50 | 227 | 64 | 8 | 2 | 85.62 % |
| o_proj | 50 | 960 | 720 | 4 | 1 | 41.98 % |
| gate_proj | 50 | 720 | 2048 | 4 | 1 | 24.90 % |
| up_proj | 50 | 720 | 2048 | 4 | 1 | 24.90 % |
| down_proj | 50 | 2048 | 720 | 4 | 1 | 46.06 % |

---

## 二、主结果表（`block.csv`）

| profile | sampled_block | input_gbps | clock_mhz | block_cycles | block_macs | block_latency_ms | gmac_s | gops | estimated_diffusion_gemm_cycles | estimated_diffusion_gemm_ms | speedup_vs_dense | speedup_vs_skip_l64 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 6 | 16 | 200.0 | 1,134,174 | 335,136,000 | 5.670870 | 59.098 | 118.196 | 181,467,840 | 907.3392 | 1.0000 | 0.6506 |
| `skip_l64` | 6 | 16 | 200.0 | 737,942 | 335,136,000 | 3.689710 | 90.830 | 181.660 | 118,070,720 | 590.3536 | 1.5369 | 1.0000 |
| `skip_l64_snapshot_reuse` | 6 | 16 | 200.0 | **649,682** | 335,136,000 | **3.248410** | **103.169** | **206.338** | **103,949,120** | **519.7456** | **1.7457** | **1.1359** |

`block_macs = 335,136,000` 为 9 个算子有效 MKN 之和（QK/PV 的逻辑 MAC 只计一次，
两个 W4 pass 的**延迟**都计入周期，但不重复计 MAC）。diffusion 估算 = `block_latency × 16 × 10`。

---

## 三、算子明细（`operators.csv`）

| 算子 | M,K,N | dense 周期 | skip 周期 | snap 周期 | vs dense | vs skip | BG skip % | snap GMAC/s |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| q_proj | 50,720,960 | 87,353 | 67,365 | 63,579 | 1.3739 | 1.0595 | 25.15 | 108.72 |
| k_proj | 50,720,320 | 44,289 | 34,295 | 32,637 | 1.3570 | 1.0508 | 25.15 | 70.59 |
| v_proj | 50,720,320 | 44,289 | 34,295 | 32,637 | 1.3570 | 1.0508 | 25.15 | 70.59 |
| **qk** | 50,64,227 | 96,570 | 80,940 | **55,155** | 1.7509 | **1.4675** | 29.58 | 39.51 |
| **pv** | 50,227,64 | 237,645 | 86,160 | **60,915** | **3.9013** | 1.4144 | **85.62** | 35.77 |
| o_proj | 50,960,720 | 90,507 | 57,639 | 52,327 | 1.7296 | 1.1015 | 41.98 | 132.09 |
| gate_proj | 50,720,2048 | 173,481 | 133,857 | 125,815 | 1.3789 | 1.0639 | 24.90 | 117.20 |
| up_proj | 50,720,2048 | 173,481 | 133,857 | 125,815 | 1.3789 | 1.0639 | 24.90 | 117.20 |
| down_proj | 50,2048,720 | 186,559 | 109,534 | 100,802 | 1.8507 | 1.0866 | 46.06 | 146.28 |
| **合计** | | **1,134,174** | **737,942** | **649,682** | **1.7457** | **1.1359** | | |

QK/PV 的周期已乘 15（头实例数）；其余 7 个 Linear 按各自有效 MKN 计 MAC。

**收益分层**

1. **BG skip 收益随实测跳过率单调上升**：`pv` 85.6 % 跳过率对应 dense → skip 的 2.758×
   （周期 237,645 → 86,160）；`o_proj` 42.0 % → 1.570×；七个 4-bit Linear 中 `q/k/v/gate/up`
   只有 24.9–25.2 %，收益 1.29–1.30×。
2. **snapshot + 宽写口 + 权重复用的增量集中在权重小、tile 复用高的算子**：
   `qk` 1.4675×、`pv` 1.4144×；`k_proj`/`v_proj` 只有 1.0508×，因为其权重重载成本本来占比就低。
3. **吞吐最高的是 `down_proj`（146.28 GMAC/s）与 `o_proj`（132.09 GMAC/s）**，
   K 长、M tile 内复用充分；`pv` / `qk` 受 K 短 + 双 W4 pass 限制，只有 35–40 GMAC/s。

---

## 四、分组明细（`groups.csv`，per-sample，未乘实例数）

`groups.csv` 是**单实例采样**级数据；乘以 `matrix_instances`（QK/PV=15）后即为 `operators.csv`。
按实例数还原的 block 级周期分解：

| profile | cycles | compute | drain | compute/drain 重叠 | load_only | control | IA 字节 | W 字节 | B/cycle |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 1,134,174 | 1,008,672 | 108,108 | 0 | 17,355 | 39 | 1,961,904 | 31,390,464 | 29.41 |
| `skip_l64` | 737,942 | 607,835 | 108,108 | 0 | 21,960 | 39 | 1,961,904 | 31,390,464 | 45.20 |
| `skip_l64_snapshot_reuse` | 649,682 | 607,835 | 108,108 | **89,934** | 23,634 | 39 | 1,983,744 | **4,484,352** | 9.96 |

- **drain 周期三组完全相同（108,108）**，因为排空总量由输出 beat 数决定，与 skip / 复用无关。
- **快照组把 83.19 % 的 drain 藏进 compute**（89,934 / 108,108），这正是 1.1359× 的主要来源之一。
- **权重字节降到 dense 的 14.29 %**（7 tile 复用 + 宽 IA 写口）：31,390,464 → 4,484,352。
- **IA 字节只增加 1.11 %**：宽口按 16-K 为粒度补齐，`k=227` 这类非 16 倍数会多写尾块；
  `k=720/768/64/512/192` 与窄口完全等价。
- 三组 Δ 的总字节/周期比从 29.41 降到 9.96 B/cycle，远低于 16 GB/s ÷ 200 MHz = **80 B/cycle** 的端口预算，
  说明**本轮不是带宽受限**，而是指令发射/排空周期受限。

---

## 五、自洽校验

| 检查 | 结果 |
| --- | --- |
| 33 次回放全部 `BW_PASS` | 33 / 33 ✓（`grep -c` 逐目录核对） |
| 无 `Fatal` / `ERROR` / `mismatch` | 0 命中 ✓ |
| 12 份 `compile.log` 无 `Error` | 0 ✓ |
| 周期会计恒等式 | 三组均满足 `cycles = compute + drain − overlap + load + control` ✓ |
| 非快照组 overlap 必须为 0 | `dense_l64`、`skip_l64` 均为 0 ✓ |
| 带宽不超预算 | 每组 `cycles × 5 ns × 16 GB/s ≥ ia_bytes + weight_bytes` ✓ |
| 发射数与 mode 一致 | `issues == dense_issues`（skip=0）/ `skip_issues`（skip=1）✓ |
| IA 写次数符合宽度模型 | `ia == tiles × ceil(k/16)`（宽口）/ `tiles × k`（窄口）✓ |
| 权重写次数符合复用模型 | `weight == k × tiles / reuse_tiles` ✓ |
| `block_cycles == Σ operators.op_cycles` | 1,134,174 / 737,942 / 649,682 三组全部相等 ✓ |
| `speedup_vs_dense` 与周期比一致 | 1,134,174 / 649,682 = 1.745737 ✓ |
| diffusion 估算可复算 | `latency × 160` 与 `block.csv` 列一致 ✓ |

---

## 六、已排除的怀疑与引用边界

| 问题 | 结论 / 排除依据 |
| --- | --- |
| 结果是否为带宽饱和假象 | 三组最紧的一组也只有 9.96 B/cycle，端口上限 80 B/cycle，**不是带宽受限** |
| skip 收益是否来自减少 drain | drain 周期三组恒为 108,108，全部收益在 compute 与 load |
| snapshot 收益是否来自记账口径 | 重叠周期直接从 `tb_stream.sv` 的 `OVERLAP compute_drain=` 计数读取，且被计入恒等式 |
| 权重复用是否重复扣减传输 | `weight_writes == k × tiles / reuse` 逐组校验，字节由写次数 × 128 推导 |
| QK/PV 双 pass 是否重复计 MAC | `block_macs` 只计一次逻辑 MAC；两个 pass 只影响延迟（周期） |
| 15 头折算是否手填 | 由 `phaseq_vectors.instances()` 从 manifest 读取，非硬编码 |
| 是否可直接宣称 200 MHz 可用 | **不能**：这是行为回放周期，同 RTL 的 OOC 仍 `routed_timing_failed` |
| 是否代表门级/功耗 | 否。DSP 用 `BG_PE_BEHAVIORAL` 行为模型，未跑门级、未采 SAIF |

---

## 七、与其它实验的关系

| 实验 | 维度 | 关键数字 |
| --- | --- | --- |
| [`soft16_l64_a4d9244`](../soft16_l64_a4d9244/README.md) | 窄口板级寄存顶层，5 ns 实现 | WNS +0.146 / WHS 0.000，加速比 1.85105 |
| [`gate_acc_snapshot_6a37d3b`](../gate_acc_snapshot_6a37d3b/README.md) | 双 ACC 快照的功能回放 | drain 与 compute 重叠 8,474 拍（单算子级） |
| [`gate_snapshot_200m_9ca27d5`](../gate_snapshot_200m_9ca27d5/README.md) | 宽 IA 写口 + 快照的实现代价 | FF +33,120、LUT +13,944；setup −0.041 / hold −0.436 |
| **本轮 `084f1e7`** | 9 个真实 expert 算子的端到端周期收益 | dense 1,134,174 → snap 649,682（1.7457×），W 字节降至 14.29 % |

**这三类数字不能互相替代**：`6a37d3b` 给的是单算子重叠拍数，`9ca27d5` 给的是实现代价与未闭合的时序，
本轮给的是真实算子组合下的周期收益。要说明「这套改动是否值得」，必须同时引用周期收益与本轮的
OOC 时序状态（未闭合）。

---

## 八、文件清单

### 顶层

| 文件 | 内容 |
| --- | --- |
| `block.csv` | **主结果表**，3 行（三组配置），含周期、延迟、GMAC/s、GOPS、两个加速比与 diffusion 估算 |
| `operators.csv` | 27 行（9 算子 × 3 组），含有效 MKN、W 位宽、pass 数、实例数、周期、MAC、吞吐、跳过率 |
| `groups.csv` | 33 行（分组级，per-sample），含发射数、周期分解、compute/drain 重叠、IA 与权重写次数与字节 |
| `workload.json` | 运行条件快照：输入目录、manifest sha256、block、sim、gbps、clock_ns、9 个算子记录 |
| `inputs_manifest.json` | 输入 `manifest.json` 原样副本，用于核对采样来源与 NPZ sha256 |

### 每算子目录（9 个）

| 文件 | 内容 |
| --- | --- |
| `<op>/groups.json` | 该算子的 K 分组、tile 数、复用 tile 数、dense/skip 发射数 |
| `<op>/k<K>/tiles.csv` | tile 地址划分 |
| `<op>/k<K>/<profile>/rtl.log` | **原始 VCS 输出**（`INPUT_WRITES`、`OVERLAP`、`BW_PASS`、`$finish`、CPU 时间） |
| `<op>/k<K>/<profile>/metrics.txt` | 10 个计数的原始行（start/end/issues/comp/drain/load/ctrl/lc/ld/writes） |

### `compile/`（12 个）

`k{64,192,227,512,720,768}-{row,snapshot}/compile.log`：VCS 编译日志，用于确认宏定义与 `simv` 构建无 error。

**未归档**：`*.mem` 向量（单文件最大 10.4 MB，总计 128 MB）、`compile/*/simv`（207 MB）、`ucli.key`。
需要时按第九节命令重新生成。

---

## 九、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 084f1e7
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh   # 仅 npz 之外的流程需要，回放不需要

python3 v2/sim/soft16/phaseq_expert.py --sim vcs --gbps 16 --out build/phaseq-expert-l64
cat build/phaseq-expert-l64/block.csv
```

输出目录必须**不存在**（脚本用 `mkdir(exist_ok=False)` 防止覆盖）。
`--prepare-only` 只生成向量不跑仿真（本机实测 4.7 s）；`--operator <name>` 只跑单个算子且不做 block 外推。
