# gate_proj 的 BG 稀疏率全扫描：17 档 × 4 调度 × dense/skip = 136 组 RTL 回放（`7ba86eb`）

> 记录时间：2026-12-02 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`7ba86eb`** `feat/v2-minimal-sparse-gemm`
> 脚本：`v2/scripts/run_gate_sparsity_sweep.sh` → `v2/sim/soft16/gate_sparsity_sweep.py`
> 前序：[`gate_snapshot_bg50_35238ba`](../gate_snapshot_bg50_35238ba/README.md)（23.91 % / 50 % / 90.58 % 三个稀疏点）

---

## 结论先行

**136 组全部通过（`Passed 136 RTL runs`，rc=0）。三个开关在 10 %–90 % 全区间上的四条消融曲线清晰分离；
ACC snapshot 的节省量在 `resident` 系 17 档上恒为 8,474 拍，`reload` 系在 ≥ 60 % 被权重带宽压平。**

| 机制 | 观测 | 适用区间 |
| --- | --- | --- |
| BG skip | `skip/dense` 从 1.10× 单调升到 2.51×（`reload`）/ 7.50×（`snapshot_resident`） | 17 档全部 |
| 权重复用（resident） | 60 % 时仍慢 432 拍，65 % 转为快 645 拍 | 拐点在 **60 %–65 %** |
| ACC snapshot | `resident` 系节省 **8,474 拍 × 17/17 档，精确相等** | 全区间 |
| snapshot × reload | ≥ 65 % 时节省塌到 114 拍（`reload` 已被 W 带宽卡死） | 65 %–90 % |

四个关键端点（`skip`，8×256 阵列、56 tile、200 MHz、16 GB/s、单次 gate projection `[50,720]×[720,2048]`）：

| 端点 | cycles | `skip/dense` | 对统一 dense 重载 | GOPS |
| --- | ---: | ---: | ---: | ---: |
| 10 % `snapshot_resident` | 149,311 | 1.1080× | 1.1619× | 197.52 |
| 50 % `snapshot_resident` | 84,799 | 1.9510× | 2.0458× | 347.78 |
| 90 % `reload` | 69,056 | 2.5122× | 2.5122× | 427.06 |
| **90 % `snapshot_resident`** | **22,063** | **7.4985×** | **7.8630×** | **1336.68** |

---

## 一、实验矩阵

- 几何与激励沿用 `gate_proj`：`M=50, K=720, N=2048`，`P=8, C=256`，`LANES=64`，56 个 tile、16 GB/s、200 MHz（5 ns）。
- 17 档横轴：BG **整组为零**的实际比例 10 % → 90 %，步长 5 pp，共 17 点。
- 每档 4 个调度 × 2 个模式（dense / skip）= 8 组，合计 **136 组**。
- 4 个调度：`reload`（每 tile 重装 W）、`resident`（每组 7 个 IA tile 共用一份 W）、
  `snapshot_reload`（snapshot + 每 tile 重装，本轮新增的对照）、`snapshot_resident`。
  加入 `snapshot_reload` 后，snapshot 的收益可以在「不叠加权重复用」的条件下单独读出。
- 17 档共用同一份 `resident_w.mem`（SHA256 `87f9770a8eead287…`）、同一 `seed 20261130`、
  同一 `generate_ia` 生成方法。唯一变量是零组落在哪些 K 位置。

---

## 二、`skip` 周期（136 组中的 68 组 skip）

| BG% | reload | resident | snapshot_reload | snapshot_resident |
|---:|---:|---:|---:|---:|
| 10 | 157,353 | 157,785 | 148,879 | 149,311 |
| 15 | 149,289 | 149,721 | 140,815 | 141,247 |
| 20 | 141,225 | 141,657 | 132,751 | 133,183 |
| 25 | 133,161 | 133,593 | 124,687 | 125,119 |
| 30 | 125,097 | 125,529 | 116,623 | 117,055 |
| 35 | 117,033 | 117,465 | 108,559 | 108,991 |
| 40 | 108,969 | 109,401 | 100,495 | 100,927 |
| 45 | 100,905 | 101,337 | 92,431 | 92,863 |
| 50 | 92,841 | 93,273 | 84,367 | 84,799 |
| 55 | 84,777 | 85,209 | 76,303 | 76,735 |
| 60 | 76,713 | 77,145 | 69,770 | 68,671 |
| 65 | 69,742 | 69,097 | 69,628 | 60,623 |
| 70 | 69,611 | 61,057 | 69,497 | 52,583 |
| 75 | 69,464 | 53,049 | 69,350 | 44,575 |
| 80 | 69,327 | 45,185 | 69,213 | 36,711 |
| 85 | 69,172 | 37,513 | 69,058 | 29,039 |
| 90 | 69,056 | 30,537 | 68,942 | 22,063 |

**dense 周期逐档完全恒定**（这是 17 档可比的前提）：

| schedule | dense cycles（17 档 min = max） |
| --- | ---: |
| `reload` | 173,481 |
| `resident` | 173,913 |
| `snapshot_reload` | 165,007 |
| `snapshot_resident` | 165,439 |

`reload` / `resident` 的 173,481 / 173,913 与 [`AGENTS.md`](../../../AGENTS.md) §4.3 记录的
56-tile 基线**逐位相同**，说明本轮激励与历史实验同源。

---

## 三、`skip / dense`（同配置内自比）

| BG% | reload | resident | snapshot_reload | snapshot_resident |
|---:|---:|---:|---:|---:|
| 10 | 1.1025 | 1.1022 | 1.1083 | 1.1080 |
| 20 | 1.2284 | 1.2277 | 1.2430 | 1.2422 |
| 30 | 1.3868 | 1.3854 | 1.4149 | 1.4133 |
| 40 | 1.5920 | 1.5897 | 1.6419 | 1.6392 |
| 50 | 1.8686 | 1.8646 | 1.9558 | 1.9510 |
| 60 | 2.2614 | 2.2544 | 2.3650 | 2.4092 |
| 70 | 2.4921 | 2.8484 | 2.3743 | 3.1462 |
| 80 | 2.5024 | 3.8489 | 2.3840 | 4.5065 |
| 90 | 2.5122 | 5.6952 | 2.3934 | 7.4985 |

（完整 17 档见 `metrics.csv` 的 `speedup_vs_dense` 列。）

---

## 四、四条消融曲线：对统一 dense 重载基线

`speedup_vs_reload_dense = reload/dense cycles (173,481) ÷ 该配置 cycles`，
分子恒定，四条曲线可直接比较「加了什么机制」。

| BG% | 仅 skip | + W 复用 | + snapshot | + snapshot + W 复用 |
|---:|---:|---:|---:|---:|
| 10 | 1.1025 | 1.0995 | 1.1652 | 1.1619 |
| 20 | 1.2284 | 1.2247 | 1.3068 | 1.3026 |
| 30 | 1.3868 | 1.3820 | 1.4875 | 1.4820 |
| 40 | 1.5920 | 1.5857 | 1.7263 | 1.7189 |
| 50 | 1.8686 | 1.8599 | 2.0563 | 2.0458 |
| 60 | 2.2614 | 2.2488 | 2.4865 | 2.5263 |
| 70 | 2.4921 | 2.8413 | 2.4962 | 3.2992 |
| 80 | 2.5024 | 3.8393 | 2.5065 | 4.7256 |
| 90 | 2.5122 | 5.6810 | 2.5163 | 7.8630 |

三条可直接引用的读图结论：

1. **低稀疏端（10 %–55 %）W 复用无收益**：`resident` 比 `reload` 稳定慢 432 拍
   （首装量 132,480 B vs 97,920 B，差 34,560 B ÷ 80 B/拍 = 432），与
   [`gate_snapshot_bg50_35238ba`](../gate_snapshot_bg50_35238ba/README.md) 的 50 % 结论一致。
2. **`resident` 的拐点被夹窄到 60 %–65 %**：60 % 仍慢 432 拍（77,145 vs 76,713），
   65 % 转为快 645 拍（69,097 vs 69,742）。此前的三档实验只能给出「50 %–90 % 之间」。
3. **两条 `reload` 曲线在 65 % 之后合流并压平在 2.49–2.52×**：说明该区间瓶颈已从计算/排空
   转移到权重写入带宽，snapshot 与 skip 都不再有效。

---

## 五、ACC snapshot 的节省量：常数 8,474 拍

`snapshot − 同调度单寄存器`（单位：拍）：

| BG% | reload 系 | resident 系 | reload 系 `compute_drain_overlap` |
|---:|---:|---:|---:|
| 10–55（10 档） | **8,474** | **8,474** | 8,474 |
| 60 | 6,943 | **8,474** | 7,023 |
| 65–90（6 档） | **114** | **8,474** | 6,384 |

- **`resident` 系 17/17 档精确等于 8,474**，`compute_drain_overlap` 恒为 8,474、
  `exposed_drain` 恒为 262。这是 §4.3「常数节省、非按比例提速」在 17 档上的完整验证。
- **`reload` 系在 ≥ 65 % 只剩 114 拍**：`drain_cycles` 恒为 8,736，但 reload 调度下
  W 重装把 compute 窗口切碎，可被 drain 覆盖的重叠降到 6,384（`exposed_drain` 升到 2,352）。
  这不是回归，而是 `reload` 已被权重带宽压平（见第六节）。

---

## 六、瓶颈切换：权重写入带宽下限

| 调度 | `weight_writes` | 纯 W 传输下限（`writes × 128 B ÷ 16 GB/s ÷ 5 ns`） | 90 % 实测 cycles | 余量 |
| --- | ---: | ---: | ---: | ---: |
| `reload` / `snapshot_reload` | 40,320 | **64,512** | 69,056 / 68,942 | 4,544 / 4,430 |
| `resident` / `snapshot_resident` | 5,760 | 9,216 | 30,537 / 22,063 | 21,321 / 12,847 |

90 % 档 `reload` 的 `load_only_cycles` 达 **40,175**（占总周期 58 %），而 `resident` 恒为 1,656。
**这是 `resident` 在高稀疏端能继续上扬、`reload` 不能的唯一原因。**

一条额外的自洽证据：90 % 档 `resident` 分项为
`compute 20,144 + drain 8,736 − cd 0 + load_only 1,656 + ctrl 1 = 30,537`，
`snapshot_resident` 为 `20,144 + 8,736 − 8,474 + 1,656 + 1 = 22,063`，
两者都精确等于 `cycles`。

---

## 七、有效吞吐

GOPS = `2 × M × K × N ÷ (cycles × 5 ns)`，`M×K×N = 73,728,000` MAC。
**这是「等效 dense 工作量的完成速率」，不是发射率**；发射上限为 `P×C×200 MHz × 2 = 819.2 GOPS`。

| BG% | reload | resident | snapshot_reload | snapshot_resident |
|---:|---:|---:|---:|---:|
| 10 | 187.42 | 186.91 | 198.09 | 197.52 |
| 30 | 235.75 | 234.94 | 252.88 | 251.94 |
| 50 | 317.65 | 316.18 | 349.56 | 347.78 |
| 70 | 423.66 | 483.01 | 424.35 | 560.85 |
| 90 | 427.06 | 965.75 | 427.77 | **1336.68** |

注意 GOPS 可以超过 819.2：该指标按**原始 dense MAC 数**计分子，而稀疏跳过时实际发射的 MAC 更少。
因此它不是硬件发射率，不能与 819.2 直接比较大小。

---

## 八、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `7ba86ebbdd168f4ddc2a375890693b31836bbbd4`（`feat/v2-minimal-sparse-gemm`，本地 = `origin`，落后 0） |
| 脚本 | `v2/scripts/run_gate_sparsity_sweep.sh`（4 行，转发到 `v2/sim/soft16/gate_sparsity_sweep.py`，142 行） |
| 被改动依赖 | `v2/sim/soft16/weight_reuse.py` 新增 `measure(..., snapshot_reload=True)`（+8/−2） |
| 仿真器 | VCS P-2019.06-SP2-9（`Compiler version = VCS P-2019.06-SP2-9`） |
| Python / 库 | CPython 3.12.10 · NumPy 2.3.5 · Matplotlib 3.11.2 |
| 主机 | `gpupro6000c`，RHEL 8.10，kernel 4.18.0-553.54.1.el8_10 |
| 归档基准 | `v2/docs/evidence/gate_snapshot_bg50_35238ba/matched-suite/inputs.json` |
| 时间 | prepare 17:43:23–17:43:39（16 s）· rtl 17:45:17–18:42:11（56 min 54 s）· plot 18:48:49–18:48:51（2 s） |

### 产物校验和

| 文件 | SHA256 |
| --- | --- |
| `metrics.csv` | `59abee3f36ca11aaaa00b53e6983369f57cb9390f4787766d1609f331c474d4e` |
| `speedup_vs_dense.svg` | `3cefb556500422e64626db421260e0bd9c27ffa95148ee9178e9885ef36f4b67` |
| `speedup_vs_reload_dense.svg` | `5221acf7c78ec995ee0e7085a339c0dfabe4a25329e1488b370561abbf1b74c3` |
| `throughput_gops.svg` | `17cf8929e541874c6ae46605ec9029cb48acec2911af479471bff9750f8bd7b0` |
| `speedup_vs_dense.png` | `acbf44cb44d025d227d39eb3592064e68f0a7f5b0e1d0fc1f08441e5752d22d0` |
| `speedup_vs_reload_dense.png` | `3d3e53b290afd5cbb71d2d095f46b975a7f5d8acc43acf7185f21e0049851304` |
| `throughput_gops.png` | `2aab47d785320f01fc211e689fe8027dfaead2981df5dae5a8ada85c71a1a7ce` |

---

## 九、自洽校验（全部通过）

| 校验 | 结果 |
| --- | --- |
| 组数 | 136 / 136（17 档 × 4 调度 × 2 模式），`validate_grid` 严格集合比对 |
| 每档 `bg_percent == target_percent` | **136/136 True** |
| 17 档 `resident_w.mem` digest | 去重后 **1 个**（`87f9770a…`），17 档同权 |
| 17 档 `(groups, zeros)` | 恒为 `20160`，零点数 2016 → 18144 步长 1008 |
| `issues` 与目标一致 | `(20160−zeros)×8`，例如 10 % → `(161280, 145152)`、90 % → `(161280, 16128)` |
| 周期恒等式 `cycles = compute + drain − cd + load_only + ctrl` | **136/136 成立** |
| 50 % 档四个 digest 与历史归档 | `act.mem` `bf3ff339…`、`weight.mem` `0dc38897…`、`resident_w.mem` `87f9770a…`、`plane.mem` `a4e8b66a…`，**与 `inputs.json` 逐字节相同** |
| `aggregate metrics.csv` | 17 个分档 `metrics.csv` 合并后重新落盘，136 行无缺档 |

---

## 十、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| 17 档不是同一工作负载，只有稀疏率不同 | 4 个调度的 dense 周期在 17 档上分别恒为 173,481 / 173,913 / 165,007 / 165,439；dense 不读零掩码，因此恒定性证明激励只在零组位置不同 |
| `resident` 首装开销会随稀疏率变化 | 432 拍差值在 10 %–60 % 共 11 档上精确不变，与首装量差 34,560 B ÷ 80 B/拍 完全吻合 |
| `reload` 系 ≥ 65 % 只剩 114 拍是 bug | 三条独立证据同时成立：① `drain_cycles` 恒为 8,736；② `cd` 由 8,474 降到 6,384，`exposed_drain` 相应升到 2,352；③ 同期 `load_only` 涨到 40,175，`cycles` 逼近 W 带宽下限 64,512 拍。属于瓶颈转移，不是回归 |
| snapshot 的收益应该随稀疏率线性增长 | 不成立：`resident` 系在 17 档上节省量恒为 8,474 拍，相对增益只由基线长度决定 |
| 50 % 档数据与旧实验不可比 | 4 个 SHA256 与 `gate_snapshot_bg50_35238ba/matched-suite/inputs.json` 逐字节一致 |
| 本轮的 `skip/dense` 与历史三个稀疏点冲突 | 与 `35238ba` 的 1.8686×（reload, 50 %）逐位相同 |

---

## 十一、文件清单（28 个文件，2.5 MB）

| 文件 | 内容 |
| --- | --- |
| `README.md` | 本文件 |
| `metrics.csv` | 136 行 × 34 列原始指标 |
| `speedup_vs_dense.{svg,png}` | 同配置 dense 除 skip |
| `speedup_vs_reload_dense.{svg,png}` | 统一 dense 重载基线的四条消融曲线 |
| `throughput_gops.{svg,png}` | 有效 GOPS |
| `inputs/<10..90>.json` | 17 档的 shape / seed / 零组计数 / 4 个 SHA256 |
| `logs/prepare.log` | 准备阶段 stdout（含 17 档 `Prepared …` 与 rc） |
| `logs/rtl.log` | RTL 阶段 stdout（136 行 `<schedule> <mode>: … cycles` + `Passed 136 RTL runs` + rc） |
| `logs/plot.log` | 绘图阶段 stdout |

除 `README.md` 外，27 个文件全部 `cmp` 与 `build/gate-sparsity-sweep/` 及 `/tmp/gss-*` 逐字节一致
（**OK=27，BAD=0**）。

**未提交**：`build/gate-sparsity-sweep/vectors/` 下的 `.mem` 输入（467 MB）与 `compile_*/`、`simv*`。
17 档可由 seed 确定性重建，`inputs/<p>.json` 已记录 4 个 SHA256 作为重建校验依据。

---

## 十二、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 7ba86eb
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9

bash v2/scripts/run_gate_sparsity_sweep.sh --sim vcs --out build/gate-sparsity-sweep
```

分阶段（`--stage prepare|rtl|plot`）可避免重复 56 分钟的 RTL 回放：

```bash
bash v2/scripts/run_gate_sparsity_sweep.sh --stage prepare --out build/gate-sparsity-sweep
bash v2/scripts/run_gate_sparsity_sweep.sh --stage rtl     --out build/gate-sparsity-sweep
bash v2/scripts/run_gate_sparsity_sweep.sh --stage plot    --out build/gate-sparsity-sweep
```

`prepare` 会先在高稀疏端点（`table-extrema` = 90.5804 %）生成一次「legacy_high」锚点，
用它提供的 `resident_w.mem` 作为 17 档的共同权重来源 —— 这是 50 % 档能与历史归档逐字节一致的原因。
`rtl` 阶段构造 `compile_serial` 与 `compile_snapshot` 两套构建，各自的 4 次编译只做一次。

---

## 十三、限制（引用本页任何数字时必须同时标注）

1. **全部为纯 RTL 回放**（VCS 行为仿真），**没有综合、没有布线、没有门级**。
   200 MHz / 5 ns 只是周期→时间的换算系数。
2. `V2_ACC_SNAPSHOT` 从未在 200 MHz 收敛。资源代价为 LUT +13,944（+21.1 %）、
   FF +33,120（+42.5 %）；`--window-snapshot` 裸核 OOC 的 setup/hold 均未闭合
   （见 [`AGENTS.md`](../../../AGENTS.md) §4.2）。本页的 snapshot 收益是**性能上限**，不是可交付配置。
3. `throughput_gops` 的分子恒为 `M×K×N`，是**等效 dense 吞吐**而非发射率，可与 819.2 GOPS 作上限对照但不能等同。
4. 数据源为**合成 BG 注入**（`seed 20261130` + 同一 `generate_ia`）。真实 trace 去噪得到的同稀疏率输入
   会给出不同的 `compute_cycles`（历史实测差 1,216 拍），**不能混图**。
5. 「BG 整组为零的比例」是**共享权重**的零组比例；每个 n block 复用同一份零掩码，与逐 block 独立稀疏不同。
6. 17 档的零组位置由单一 seed 决定，曲线可能含 ±1 档抖动（见 60 %/65 % 处的拐点宽度）；
   若要收紧拐点位置，应在 58 %–66 % 加档而不是重复同一 seed。
