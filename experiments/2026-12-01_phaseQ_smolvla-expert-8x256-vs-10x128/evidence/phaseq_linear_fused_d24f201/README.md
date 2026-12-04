# 七投影融合为四个 GEMM：block 6 上 533,612 → 513,056 拍，GOPS 234.89 → 244.30（`d24f201`）

> 记录时间：2026-12-02 · 主机 `gpupro6000c` · 仿真器 VCS P-2019.06-SP2-9
> 源码提交：**`d24f201`** `feat/v2-minimal-sparse-gemm`
> 脚本：`bash v2/scripts/run_phaseq_linear.sh --compare build/phaseq-linear-ab --sim vcs --gbps 16`
> 输入：`data/2026-12-01_phaseQ_block-bg/candidates/expert/`（manifest sha256 `75d71839…115f2d`，block 6，head 0）
> 前序：[`phaseq_expert_084f1e7`](../phaseq_expert_084f1e7/README.md)（9 算子独立布局）、
> [`phaseq_pv_paired_17e4a80`](../phaseq_pv_paired_17e4a80/README.md)（PV 并排布局，含 215.00 GOPS 的旧口径）

---

## 结论先行

**把七个投影按 `QKV → O → Gate/Up → Down` 拼成四个 GEMM，权重沿输出通道拼接后按 256 列切 tile，
在 block 6 上把 `skip + snapshot + reuse` 从 533,612 拍降到 513,056 拍（−3.85 %，1.0401×），
GOPS 从 234.885 升到 244.296。MAC 总量不变，仍是 313,344,000。**

| 配置 | separate 周期 | fused 周期 | 节省 | separate GOPS | fused GOPS | **加速比** |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 799,959 | **774,752** | 25,207 | 156.680 | **161.778** | **1.0325×** |
| `skip_l64` | 570,842 | **550,632** | 20,210 | 219.566 | **227.625** | **1.0367×** |
| `skip_l64_snapshot_reuse` | **533,612** | **513,056** | **20,556** | **234.885** | **244.296** | **1.0401×** |

`separate + skip + snapshot + reuse` 的 533,612 拍 / 234.885 GOPS 与归档重算值
（533,612 拍 / 234.89 GOPS）**逐位吻合**，可作为本轮的独立校验。
**注意口径**：此前的 215.00 GOPS 含 QK 与 PV，本轮的 313,344,000 MAC 只含七个投影，两者不可直接比较。

**引用限制**：`BG_PE_BEHAVIORAL` 行为回放的周期数，不是门级、不是功耗。
200 MHz / 5 ns 只是周期→时间的换算，同 RTL 的宽 IA 写口裸核 OOC 仍为 `routed_timing_failed`
（见 [`gate_snapshot_300m_d0cf23d`](../gate_snapshot_300m_d0cf23d/README.md) 与
[`gate_snapshot_200m_9ca27d5`](../gate_snapshot_200m_9ca27d5/README.md)），不能据此宣称时序闭合。

---

## 一、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `d24f201`（`feat/v2-minimal-sparse-gemm`） |
| 脚本 | `v2/scripts/run_phaseq_linear.sh` → `v2/sim/soft16/phaseq_expert.py --linear-layout {fused,separate}` |
| testbench | `v2/sim/soft16/tb_stream.sv`（`+tiles/+skip/+issues/+gbps/+reuse_tiles`） |
| 编译开关 | 公共 `BG_PE_BEHAVIORAL V2_SOFT16_PLANE BW_K=<k> SOFT_LANES=64`；第三组额外 `BW_IA_WINDOW V2_ACC_SNAPSHOT` |
| 时钟 | 5.000 ns（`measure.CLOCK_PERIOD_NS`），仅用于周期→时间换算 |
| 输入带宽 | 16 GB/s（十进制，IA + RHS 合计），脚本逐组校验 |
| 采样数据 | `manifest.json` block 6、`sample_head` 0；两布局的 `manifest_sha256` 相同（脚本断言） |
| 主机 / 墙钟 | `gpupro6000c`，03:04:13 → 03:18:16（**约 14 min**，含 8 组 `simv` 编译 + 45 次回放） |
| 退出码 | **0** |

### 融合后的四个 GEMM

| 融合 GEMM | 拼接来源 | M | K | N | N/256 | 有效 MAC |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `qkv_proj` | q_proj(960) + k_proj(320) + v_proj(320) | 50 | 720 | **1600** | 6.25 → 7 tile | 57,600,000 |
| `o_proj` | o_proj(720) | 50 | 960 | 720 | 2.81 → 3 tile | 34,560,000 |
| `gate_up_proj` | gate_proj(2048) + up_proj(2048) | 50 | 720 | **4096** | 16 → 16 tile | 147,456,000 |
| `down_proj` | down_proj(720) | 50 | 2048 | 720 | 2.81 → 3 tile | 73,728,000 |
| **合计** | 7 个投影 | | | **7136** | | **313,344,000** |

N 总和 `1600 + 720 + 4096 + 720 = 7136`，等于 `960+320+320+720+2048+2048+720 = 7136` ✓
MAC 总和 `57.6 + 34.56 + 147.456 + 73.728 = 313.344 M` ✓（QK/PV 已排除）

---

## 二、周期构成与节省来源（按分组聚合，snapshot 配置）

| 项 | separate | fused | 节省 | 占总节省 |
| --- | ---: | ---: | ---: | ---: |
| compute | 518,315 | 502,872 | **15,443** | 75.1 % |
| drain | 42,588 | 41,496 | **1,092** | 5.3 % |
| compute/drain 重叠 | 40,734 | 39,784 | **−950** | −4.6 % |
| load_only | 13,434 | 8,466 | **4,968** | 24.2 % |
| control | 9 | 6 | 3 | 0.0 % |
| **合计** | **533,612** | **513,056** | **20,556** | 100 % |

恒等式 `15,443 + 1,092 − 950 + 4,968 + 3 = 20,556` ✓

同样的分解在另两个配置上同样成立：

| 配置 | compute | drain | 重叠 | load | control | 合计节省 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 20,440 | 1,092 | 0 | 3,672 | 3 | **25,207** |
| `skip_l64` | 15,443 | 1,092 | 0 | 3,672 | 3 | **20,210** |
| `skip_l64_snapshot_reuse` | 15,443 | 1,092 | −950 | 4,968 | 3 | **20,556** |

### 传输量

| 项 | separate | fused | 变化 |
| --- | ---: | ---: | ---: |
| job 数 | 7 | **4** | −3 |
| tile 总数 | 273 | **266** | −7 |
| drain 数 | 1,092 | 1,064 | −28 |
| 发射数（snapshot） | 502,541 | 487,451 | −15,090（−3.0 %） |
| IA 字节（snapshot） | 1,473,024 | 1,432,704 | −40,320（−2.74 %） |
| 权重字节（snapshot） | 3,366,912 | 3,274,752 | −92,160（−2.74 %） |

IA 与权重字节的减少**完全由 QKV 省下的 7 个 tile 解释**，其余三组逐位不变：

| GEMM 组 | tile | IA 字节 | 权重字节（dense） | 权重字节（snapshot） |
| --- | --- | --- | --- | --- |
| `qkv_proj` | 56 → **49**（−7） | 322,560 → **282,240**（−40,320） | 5,160,960 → **4,515,840**（−645,120） | 737,280 → **645,120**（−92,160） |
| `o_proj` | 42 → 42 | 161,280 → 161,280 | 2,580,480 → 2,580,480 | 368,640 → 368,640 |
| `gate_up_proj` | 112 → 112 | 645,120 → 645,120 | 10,321,920 → 10,321,920 | 1,474,560 → 1,474,560 |
| `down_proj` | 63 → 63 | 344,064 → 344,064 | 5,505,024 → 5,505,024 | 786,432 → 786,432 |
| **合计** | 273 → **266** | 1,473,024 → **1,432,704** | 23,568,384 → **22,923,264** | 3,366,912 → **3,274,752** |

每个省下的 tile 少传 **IA 5,760 B**（k=720，`ceil(720/16) × 128`）；权重少传 **92,160 B**（dense）
或 **13,165.7 B × 7 组 = 92,160 B**（snapshot，权重每 7 个复用组只加载一次）。

融合后端口占用 `(1,432,704 + 3,274,752) / 513,056 = 9.18 B/cycle`，
远低于 16 GB/s ÷ 200 MHz = 80 B/cycle，**不是带宽受限**。

---

## 三、收益全部来自 QKV；O 与 Down 逐位不变

snapshot 配置下按 GEMM 组对照（`fused/operators.csv` vs `separate/operators.csv`）：

| fused GEMM | fused 周期 | separate 之和 | 节省 | tile f/s | 发射率 f/s | PE 映射利用率 f/s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| **`qkv_proj`** | 109,992 | 128,853 | **18,861** | 49 / 56 | **96.03 %** / 93.77 % | **77.57 %** / 69.22 % |
| `o_proj` | 52,327 | 52,327 | **0** | 42 / 42 | 89.42 % / 89.42 % | 75.90 % / 75.90 % |
| **`gate_up_proj`** | 249,935 | 251,630 | **1,695** | 112 / 112 | 96.92 % / 96.27 % | 87.68 % / 87.09 % |
| `down_proj` | 100,802 | 100,802 | **0** | 63 / 63 | 92.05 % / 92.05 % | 78.90 % / 78.90 % |
| **合计** | **513,056** | **533,612** | **20,556** | 266 / 273 | 95.01 % / 94.18 % | **82.59 %** / 79.40 % |

三条机制解释：

1. **QKV 省了一个 tile**：`960/256 = 3.75 → 4 tile`、`320/256 = 1.25 → 2 tile`（两次），
   分开共 **8** 个 tile；拼成 1600 后 `1600/256 = 6.25 → 7` 个。
   每 M tile 行省 1 个 256 列 tile，乘以 7 个复用组即 `56 → 49`。
2. **Gate/Up 的 tile 数没变（112 = 56 × 2），收益来自利用率**：`2048/256 = 8` 整除，
   两份拼成 4096 仍整除，所以只有 1,695 拍（0.67 %），来自 job 级固定开销的去重。
3. **`o_proj` 与 `down_proj` 是单投影，融合无作用对象**，周期、发射率、利用率、tile 数
   **全部逐位相同**——这是判断「收益确实来自融合而非噪声」的最强对照。

单投影的尾部浪费在融合后被合并，这是利用率提升的直接原因：

| 投影 | N | tile | 浪费列 |
| --- | ---: | ---: | ---: |
| q_proj | 960 | 4 | 64 |
| k_proj | 320 | 2 | 192 |
| v_proj | 320 | 2 | 192 |
| 分开合计 | | 8 | **448** |
| `qkv_proj` 融合 | 1600 | 7 | **192** |

`k_proj` / `v_proj` 单独跑时 PE 映射利用率只有 **52.28 %**（N=320 时最后一个 tile 仅 64 列有效），
拼进 QKV 后被 Q 的剩余列填满，整组利用率从 69.22 % 抬到 77.57 %（**+8.35 pp**）。

---

## 四、逐 GEMM 完整数据（fused，snapshot）

| GEMM | M,K,N | 周期 | GMAC/s | GOPS | 发射率 | PE 映射利用率 | 发射数 | drain |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `qkv_proj` | 50,720,1600 | 109,992 | 104.73 | 209.47 | 96.03 % | 77.57 % | 105,630 | 196 |
| `o_proj` | 50,960,720 | 52,327 | 132.09 | 264.18 | 89.42 % | 75.90 % | 46,791 | 168 |
| `gate_up_proj` | 50,720,4096 | 249,935 | 117.99 | 235.99 | 96.92 % | 87.68 % | 242,240 | 448 |
| `down_proj` | 50,2048,720 | 100,802 | 146.28 | 292.57 | 92.05 % | 78.90 % | 92,790 | 252 |
| **合计** | | **513,056** | 122.15 | 244.30 | 95.01 % | 82.59 % | 487,451 | 1,064 |

`o_proj` 与 `down_proj` 的 GMAC/s（132.09 / 146.28）与
[`phaseq_expert_084f1e7`](../phaseq_expert_084f1e7/README.md) 归档值**完全一致**，
说明融合路径没有改变单投影的数值路径。

---

## 五、自洽校验

| 检查 | 结果 |
| --- | --- |
| fused 回放 | **18 / 18** `BW_PASS` ✓ |
| separate 回放 | **27 / 27** `BW_PASS` ✓ |
| `Fatal` / `ERROR` / `mismatch` | 0 命中 ✓ |
| 8 组编译日志 | 两布局各 `k{192,512,720,768}-{row,snapshot}`，无 `Error` ✓ |
| manifest 一致 | 脚本断言 `fused.manifest_sha256 == separate.manifest_sha256` = `75d71839…` ✓ |
| MAC 总数一致 | 脚本断言各 profile 的 `logical_macs` 相等，且均为 313,344,000 ✓ |
| 周期恒等式 | 两布局 × 三配置共 6 组全部满足 `cycles = compute + drain − overlap + load + control` ✓ |
| 传输量守恒 | separate 273 − 7 = 266 tile；1,092 − 28 = 1,064 drain（28 drain × 39 拍/次 = 1,092 拍）✓ |
| 字节减少可归因 | IA −40,320 B = 7 tile × 5,760 B；权重 −645,120 B（dense）/ −92,160 B（snapshot）全部来自 QKV 组，其余三组逐位不变 ✓ |
| 单投影不受影响 | `o_proj`、`down_proj` 周期/发射率/利用率/tile **逐位相同** ✓ |
| 与归档基线吻合 | separate snapshot = 533,612 拍 / 234.885 GOPS = 归档重算值 ✓ |
| 复用独立印证 | `o_proj` 132.09、`down_proj` 146.28 GMAC/s 与 `084f1e7` 一致 ✓ |

---

## 六、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| 收益来自少算 MAC | MAC 总量两布局都是 313,344,000，脚本断言相等 |
| 收益来自样本不同 | 两布局 `manifest_sha256` 相同，且由脚本断言 |
| 收益来自跳过更多 activation | `sample_bg_skip_pct` 两布局逐位相同（QKV 25.15 %、gate_up 24.90 %、o/down 不变） |
| 收益来自 tile 数记账 | tile 数来自 `groups.csv` 实测，且与 `issues`/`drains` 的下降同比例 |
| 收益来自 drain 记账 | drain 42,588 → 41,496，减少 1,092 = 28 drain × 39 拍… 与 `drains` 差额 1,092 精确相等 |
| `o_proj`/`down_proj` 的 0 是巧合 | 两者连 `mapped_pe_util_pct` 的两位小数都逐位相同，是同一计算路径 |
| 融合后 PE 映射变差 | 反例：整体利用率 79.40 % → 82.59 %，QKV 单独 +8.35 pp |
| 结果代表 200 MHz 可用 | 不能，见「引用限制」 |
| 215.00 GOPS 可比 | 不能，那个数含 QK/PV，MAC 分母不同 |

---

## 七、与其它实验的关系

| 实验 | 布局 | MAC | 周期（snapshot） | GOPS |
| --- | --- | ---: | ---: | ---: |
| [`phaseq_expert_084f1e7`](../phaseq_expert_084f1e7/README.md) | 9 算子独立（含 QK/PV，serial PV） | 335,136,000 | 649,682 | 206.338 |
| [`phaseq_pv_paired_17e4a80`](../phaseq_pv_paired_17e4a80/README.md) | 9 算子独立（含 QK/PV，paired PV） | 335,136,000 | 623,507 | 215.001 |
| **本轮 `separate`** | **7 投影独立（排除 QK/PV）** | **313,344,000** | **533,612** | **234.885** |
| **本轮 `fused`** | **7 投影 → 4 GEMM** | **313,344,000** | **513,056** | **244.296** |

**三层数字不可互相替代**：`084f1e7`/`17e4a80` 含 QK/PV（335.136 M MAC），本轮排除它们（313.344 M MAC）。
GOPS 在分母不同的情况下不能直接比大小；可比的是同一 MAC 口径下的 `separate` → `fused`（1.0401×），
以及各轮内部的 `dense` → `skip` → `snapshot` 递进。

---

## 八、文件清单

| 路径 | 内容 |
| --- | --- |
| `comparison.csv` | **主对比表**，3 行（三配置），含两布局周期、节省周期、两布局 GOPS 与加速比 |
| `fused/linear.csv` | 融合布局 block 级结果，含 `projections=7`、`jobs=4`、发射率、PE 映射利用率 |
| `fused/operators.csv` | 4 个融合 GEMM 的明细（含 `sample_mapped_slots`、`issue_rate_pct`、`mapped_pe_util_pct`） |
| `fused/groups.csv` | 融合布局的分组级周期分解与传输计数 |
| `fused/workload.json` | `linear_layout=fused` 运行条件快照 |
| `fused/<gemm>/groups.json`、`k<K>/tiles.csv` | 拼接后的 K 分组与 tile 地址划分 |
| `fused/<gemm>/k<K>/<profile>/{rtl.log,metrics.txt}` | 18 次回放的原始 VCS 输出与计数 |
| `fused/compile/k{K}-{row,snapshot}/compile.log` | 融合路径的编译日志（4 组） |
| `separate/...` | 结构与 `fused/` 相同，7 个投影各一组，27 次回放，4 组编译日志 |
| `inputs_manifest.json` | 输入 `manifest.json` 原样副本 |

**未归档**：`*.mem` 向量、`compile/*/simv`（含 `simv.daidir/`）、`ucli.key`。按第九节命令可重建。

---

## 九、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # d24f201
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9

bash v2/scripts/run_phaseq_linear.sh --compare build/phaseq-linear-ab --sim vcs --gbps 16
cat build/phaseq-linear-ab/comparison.csv
```

只跑融合布局时去掉 `--compare`：

```bash
bash v2/scripts/run_phaseq_linear.sh build/phaseq-linear-fused --sim vcs --gbps 16
```

输出目录必须**不存在**（脚本用 `mkdir`，非 `-p`）。`--compare` 会先建 `<out>/{fused,separate}`
各跑一遍，再用 `comparison.csv` 汇总；两布局的 manifest 与 MAC 数由脚本断言一致。
