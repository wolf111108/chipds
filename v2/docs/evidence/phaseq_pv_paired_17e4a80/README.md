# PV 的 low/high W4 分量并排：单头 drain 56 → 28，整块周期 −4 % ~ −10 %（`17e4a80`）

> 记录时间：2026-12-01 · 主机 `gpupro6000c` · 仿真器 VCS P-2019.06-SP2-9
> 源码提交：**`17e4a80`** `feat/v2-minimal-sparse-gemm`
> 脚本：`v2/sim/soft16/phaseq_expert.py --pv-layout {compare|paired} --sim vcs --gbps 16`
> 输入：`data/2026-12-01_phaseQ_block-bg/candidates/expert/`（manifest sha256 `75d71839…115f2d`，block 6，head 0）
> 对照基线：[`phaseq_expert_084f1e7`](../phaseq_expert_084f1e7/README.md)（同一份样本、serial PV 布局）

---

## 结论先行

**把 PV 的 low 与 high 两个 W4 分量放进并排的 128 列（各占 64 列），两者共享同一次激活发射和同一次 drain。
单头 PV 周期降到原来的 51.2 % ~ 57.0 %（`serial_to_paired_speedup` = 1.95× ~ 1.75×），
整块 expert 周期分别减少 10.22 % / 5.49 % / 4.03 %。**

### PV 单算子（`pv_compare/pv_comparison.csv`）

| 配置 | serial 发射 | paired 发射 | serial drain | paired drain | serial 周期 | paired 周期 | **`serial_to_paired_speedup`** |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 12,712 | **6,356** | 56 | **28** | 15,843 | **8,115** | **1.9523×** |
| `skip_l64` | 1,828 | **914** | 56 | **28** | 5,744 | **3,043** | **1.8876×** |
| `skip_l64_snapshot_reuse` | 1,828 | **914** | 56 | **28** | 4,061 | **2,316** | **1.7535×** |

上表为**单头采样**级数字（未乘 15 个注意力头实例）。

### 整块 expert（`expert_paired/block.csv`）与 serial 基线对照

| 配置 | serial 周期 | paired 周期 | 周期变化 | 延迟 ms（paired） | GMAC/s（paired） | diffusion 16×10（paired） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 1,134,174 | **1,018,254** | **−115,920（−10.22 %）** | 5.091270 | 65.826 | 814.60 ms |
| `skip_l64` | 737,942 | **697,427** | **−40,515（−5.49 %）** | 3.487135 | 96.106 | 557.94 ms |
| `skip_l64_snapshot_reuse` | 649,682 | **623,507** | **−26,175（−4.03 %）** | 3.117535 | 107.500 | 498.81 ms |

paired 组内部的相对加速比：`skip_l64` **1.4600×** vs dense，`skip_l64_snapshot_reuse` **1.6331×** vs dense、
**1.1186×** vs skip。

> ### ⚠️ 口径警告：`speedup_vs_dense` 下降不等于变慢
>
> serial 基线的 `skip_l64_snapshot_reuse` vs dense 是 **1.7457×**，paired 变成 **1.6331×**。
> 这不是性能退化 —— 是**分子分母同时被 paired 拉快**了。正确读法是绝对周期：
> dense −10.22 %、skip −5.49 %、snapshot −4.03 %。
> 加速比下降的原因见第三节「为什么加速比反而变小」。

**引用限制**：`BG_PE_BEHAVIORAL` 行为回放的周期数，不是门级、不是功耗。
200 MHz / 5 ns 只是周期→时间的换算，同 RTL 的宽 IA 写口裸核 OOC 仍为 `routed_timing_failed`
（见 [`gate_snapshot_200m_9ca27d5`](../gate_snapshot_200m_9ca27d5/README.md)）。
并排布局需要 128 列物理通路，本轮**没有**做新布局的综合/布线，其资源与时序代价未知。

---

## 一、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `17e4a80`（`feat/v2-minimal-sparse-gemm`） |
| 脚本 | `v2/sim/soft16/phaseq_expert.py`；向量由 `phaseq_vectors.prepare(..., paired=)` 生成 |
| testbench | `v2/sim/soft16/tb_stream.sv`（`+tiles/+skip/+issues/+gbps/+reuse_tiles`） |
| 布局开关 | `--pv-layout serial`（默认，与 `084f1e7` 结果可比）/ `paired` / `compare`（仅 PV，两布局都跑） |
| 编译开关 | 公共 `BG_PE_BEHAVIORAL V2_SOFT16_PLANE BW_K=<k> SOFT_LANES=64`；第三组额外 `BW_IA_WINDOW V2_ACC_SNAPSHOT` |
| 时钟 | 5.000 ns（`measure.CLOCK_PERIOD_NS`），仅用于周期→时间换算 |
| 输入带宽 | 16 GB/s（十进制，IA + RHS 合计），脚本逐组校验 `cycles × 5 ns × 16 GB/s ≥ IA + W 字节` |
| 采样数据 | `manifest.json` block 6、`sample_head` 0 |
| 主机 / 墙钟 | `gpupro6000c`，18:53 → 19:29（两阶段约 36 min，含编译） |
| 退出码 | 两阶段均 **0** |

### 两种 PV 布局的 tile 划分

| 布局 | tile 数（head-0） | `rhs_pass` 标记 | 每 tile 宽度 | 发射数（skip） | drain 数（skip） |
| --- | ---: | --- | ---: | ---: | ---: |
| `serial` | 14 | `low` / `high` 各 7 | 64 列 | 1,828 | 56 |
| `paired` | 7 | `low_high` | 128 列（64 + 64） | 914 | 28 |

`paired` 的 `tiles.csv` 把 `rhs_pass` 写成 `low_high`，`w4_passes` 在 `operators.csv` 中记为 **1**
（物理上低高分量同时在场，逻辑 MAC 仍只计一次）。

---

## 二、PV 收益归因（`pv_compare`，单头采样级）

| 配置 | 项 | serial | paired | 差值 |
| --- | --- | ---: | ---: | ---: |
| `dense_l64` | 发射数 | 12,712 | 6,356 | −50.0 % |
| | drain 数 | 56 | 28 | −50.0 % |
| | drain 周期 | 2,184 | 1,092 | −50.0 % |
| | compute 周期 | 13,272 | 6,636 | −50.0 % |
| | 总周期 | 15,843 | 8,115 | −48.78 % |
| `skip_l64` | 发射数 | 1,828 | 914 | −50.0 % |
| | drain 周期 | 2,184 | 1,092 | −50.0 % |
| | compute 周期 | 2,866 | 1,433 | −50.0 % |
| | 总周期 | 5,744 | 3,043 | −47.02 % |
| `skip_l64_snapshot_reuse` | 发射数 | 1,828 | 914 | −50.0 % |
| | drain 周期 | 2,184 | 1,092 | −50.0 % |
| | compute 周期 | 2,866 | 1,433 | −50.0 % |
| | 重叠周期 | 1,522 | 742 | −51.2 % |
| | 总周期 | 4,061 | 2,316 | −42.97 % |

**发射、drain、compute 三项同时精确减半**，说明并排不是「省掉一次 drain」这种局部优化，
而是把 PV 的整条数据通路按列折叠了一半：同一次激活扫描服务两个权重分量。
总周期减半略小于 50 %，剩下的是每 tile 的固定开销（load / control 不随列数缩放）。

`w4` 布局的对照：QK 仍按 `serial`/2 pass 计算（脚本只对 PV 应用 `--pv-layout`，
`qk` 在 compare 以外一律 `serial`），因此本轮**没有**改动 QK。

---

## 三、为什么加速比反而变小

| 对比对象 | serial 基线 | paired | 说明 |
| --- | ---: | ---: | --- |
| `snapshot` vs `dense` | 1.7457× | 1.6331× | **两边基线都被 paired 拉快**，比值必然收缩 |
| `snapshot` vs `skip` | 1.1359× | 1.1186× | 同上，且 snapshot 已经吃掉大部分 drain |

机制：PV 在 dense 块中占 `237,645 / 1,134,174 = 20.96 %`，在 skip 块中占 `86,160 / 737,942 = 11.68 %`。
paired 让 PV 周期减半，于是 dense 端分子分母各减 10.2 %、skip 端只减 5.5 %，
两者的**残留比值**自然下降。绝对值没有歧义：三个配置的 block 周期都变少了。

同理，`snapshot` 里 83 % 的 drain 已被 compute 掩盖，paired 再砍 drain 的边际收益就变小
（4.03 % < 5.49 % < 10.22 %，与 PV 在各配置中的占比单调一致）。

---

## 四、整块周期分解（按 15 个注意力头实例折算）

| profile | cycles | compute | drain | compute/drain 重叠 | load_only | control | IA 字节 | W 字节 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| serial `dense_l64` | 1,134,174 | 1,008,672 | 108,108 | 0 | 17,355 | 39 | 1,961,904 | 31,390,464 |
| paired `dense_l64` | **1,018,254** | 909,132 | **91,728** | 0 | 17,355 | 39 | **1,771,224** | **28,339,584** |
| serial `skip_l64` | 737,942 | 607,835 | 108,108 | 0 | 21,960 | 39 | 1,961,904 | 31,390,464 |
| paired `skip_l64` | **697,427** | 586,340 | **91,728** | 0 | 19,320 | 39 | **1,771,224** | **28,339,584** |
| serial `skip_l64_snapshot_reuse` | 649,682 | 607,835 | 108,108 | 89,934 | 23,634 | 39 | 1,983,744 | 4,484,352 |
| paired `skip_l64_snapshot_reuse` | **623,507** | 586,340 | **91,728** | **78,234** | 23,634 | 39 | **1,782,144** | **4,048,512** |

分解与 PV 单算子完全自洽（X = serial − paired，均能被 15 整除）：

| 项 | 差值（block） | ÷15（单头） | 与 `pv_compare` 对照 |
| --- | ---: | ---: | --- |
| compute | 1,008,672 − 909,132 = **99,540** | **6,636** | = 13,272 − 6,636 ✓ |
| drain | 108,108 − 91,728 = **16,380** | **1,092** | = 2,184 − 1,092 ✓ |
| 重叠（snapshot） | 89,934 − 78,234 = **11,700** | **780** | = 1,522 − 742 ✓ |
| IA 字节 | 1,961,904 − 1,771,224 = **190,680** | **12,712** | = (3,178 − 1,589) 次写 × 8 B ✓ |
| W 字节 | 31,390,464 − 28,339,584 = **3,050,880** | **203,392** | = 406,784 − 203,392 ✓ |

PV 的 IA 写次数与权重写次数在两种布局下都相等（3,178 / 3,178 → 1,589 / 1,589），
权重字节恒为 IA 字节 × 16（每写 8 B 激活配 128 B 权重）。
`paired` 把 tile 数从 14 折到 7，激活扫描与权重载荷**同比例**减半。
snapshot 组同理：IA 26,880 → 13,440、权重 58,112 → 29,056，各减半后再 ×15 与 block 差值吻合。

**端口占用**：paired 三组最紧为 `(1,771,224 + 28,339,584) / 1,018,254 = 29.55 B/cycle`，
仍远低于 16 GB/s ÷ 200 MHz = **80 B/cycle** 的预算，**不是带宽受限**。

---

## 五、自洽校验

| 检查 | 结果 |
| --- | --- |
| `pv_compare` 回放 | **6 / 6** `BW_PASS` ✓ |
| `expert_paired` 回放 | **33 / 33** `BW_PASS` ✓ |
| `Fatal` / `ERROR` / `mismatch` | 0 命中 ✓ |
| 编译日志无 `Error` | ✓（`pv_compare/compile/`、`expert_paired/compile/`） |
| 周期会计恒等式 | 六行全部满足 `cycles = compute + drain − overlap + load + control` ✓ |
| 列分块交叉校验 | 脚本断言 `serial_issues × paired_tiles == paired_issues × serial_tiles`（14 / 7）通过 ✓ |
| 非快照组 overlap 必须为 0 | dense、skip 均为 0 ✓ |
| 带宽不超预算 | 每组 `cycles × 5 ns × 16 GB/s ≥ ia + w` ✓ |
| 只有 PV 变化 | 8 个非 PV 算子在两轮中 27 个字段**逐位相同**（0.00 % delta）✓ |
| block 差值可归因到 PV | 三个 Δ 全部 = PV 单算子 Δ（见第四节表）✓ |
| `block_cycles == Σ op_cycles` | 1,018,254 / 697,427 / 623,507 三组均成立 ✓ |
| paired 的 `w4_passes` 记账 | `operators.csv` 记 1；`logical_macs` 未变（335,136,000）✓ |

---

## 六、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| 收益来自少算了 MAC | `block_macs` 与 serial 完全相同（335,136,000），只改周期不改变换数量 |
| 收益来自重复利用 tile 数变化 | 复用参数 `reuse_tiles=7` 两轮相同；`paired` 只是把 14 个 tile 折成 7 个 |
| 收益来自跳过更多 activation | `sample_bg_skip_pct` 两轮逐位相同（PV 85.62 %） |
| 发射数减半是记账口径 | 由 `tb_stream.sv` 的 `INPUT_WRITES ia=` 实测计数，且被 `tiles × ceil(k/16)` 交叉校验 |
| drain 数减半是丢数据 | `sample_drains` 由 `4 × tiles` 推出并被 `BW_PASS`（每 tile 4 次 drain 全部完成）保护 |
| 其它算子被顺带改动 | 27 个非 PV 单元格 delta 全为 0（第五节末行） |
| 加速比下降是性能退化 | 第四节给出绝对周期；分母同步变小，见第三节 |
| 结果可直接用于 200 MHz 宣称 | 不能，见「引用限制」 |

---

## 七、与其它实验的关系

| 实验 | 变的东西 | 关键数字 |
| --- | --- | --- |
| [`phaseq_expert_084f1e7`](../phaseq_expert_084f1e7/README.md) | 9 算子在 serial PV 下跑通 | dense 1,134,174 → snap 649,682（1.7457×） |
| [`gate_acc_snapshot_6a37d3b`](../gate_acc_snapshot_6a37d3b/README.md) | 双 ACC 快照功能回放 | drain 与 compute 重叠 8,474 拍 |
| [`gate_snapshot_200m_9ca27d5`](../gate_snapshot_200m_9ca27d5/README.md) | 快照 + 宽 IA 的实现代价 | FF +33,120、LUT +13,944；setup −0.041 / hold −0.436 |
| **本轮 `17e4a80`** | PV 低/高 W4 分量并排 | 单头 1.75×–1.95×；整块 −4.03 % ~ −10.22 % |

**本轮数字不能与 `9ca11e2` 的加速比直接比较**，因为分母（dense 基线）同时变了；
可比的是绝对周期，以及 `pv_comparison.csv` 里的 `serial_to_paired_speedup`（同一基线下的同核对比）。

---

## 八、文件清单

### `pv_compare/`（PV 单算子，两布局）

| 文件 | 内容 |
| --- | --- |
| `pv_comparison.csv` | **主对比表**，3 行（三配置），每行同时给出两布局的发射/drain/周期/延迟/吞吐与 `serial_to_paired_speedup` |
| `operators.csv`、`groups.csv` | 两布局并列的算子级与分组级记录（`rhs_layout` 列区分） |
| `workload.json` | 运行条件：`pv_layout=compare`、manifest sha256、block、gbps、clock_ns |
| `pv/serial/`、`pv/paired/` | 各自的 `groups.json`、`k227/tiles.csv`、`k227/<profile>/{rtl.log,metrics.txt}` |

### `expert_paired/`（整块，paired PV）

| 文件 | 内容 |
| --- | --- |
| `block.csv` | **主结果表**，3 行，新增 `pv_layout=paired` 列 |
| `operators.csv`、`groups.csv` | 27 / 33 行，PV 行 `rhs_layout=paired`、`w4_passes=1` |
| `workload.json` | `pv_layout=paired` 运行条件快照 |
| `<op>/groups.json`、`<op>/k<K>/tiles.csv`、`<op>/k<K>/<profile>/{rtl.log,metrics.txt}` | 9 个算子的原始 VCS 输出与计数 |

### 顶层

`inputs_manifest.json`：输入 `manifest.json` 原样副本。

**未归档**：`*.mem`（总量 >100 MB）、`compile/*/simv` 与 `simv.daidir/`、`ucli.key`。
按第九节命令可重建。

---

## 九、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 17e4a80
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9

# 1) PV 单算子：serial vs paired
python3 v2/sim/soft16/phaseq_expert.py --pv-layout compare --sim vcs \
  --gbps 16 --out build/phaseq-pv-compare
cat build/phaseq-pv-compare/pv_comparison.csv

# 2) 整块 expert，PV 走 paired
python3 v2/sim/soft16/phaseq_expert.py --pv-layout paired --sim vcs \
  --gbps 16 --out build/phaseq-expert-paired
cat build/phaseq-expert-paired/block.csv
```

输出目录必须**不存在**（脚本用 `mkdir(exist_ok=False)`）。
`--pv-layout paired|compare` 与 `--operator` 只允许组合 `--operator pv`，否则脚本报错退出。
