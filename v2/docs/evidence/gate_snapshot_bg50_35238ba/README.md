# 50 % BG 档：权重驻留与 ACC 快照的六组对照（`35238ba`）

> 记录时间：2026-12-01 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`35238ba`** `feat/v2-minimal-sparse-gemm`
> 脚本：`v2/sim/soft16/average_snapshot.py`（`prepare` / `rtl`）
> 前序：[`gate_acc_snapshot_6a37d3b`](../gate_acc_snapshot_6a37d3b/README.md)（23.91 % / 90.58 % 两档）

---

## 结论先行

**50 % BG 档六组全部通过。双寄存器在此档的增益为 1.0999×，节省量仍是恒定的 8,474 拍。**

| 配置 | dense | skip | skip/dense | vs 单寄存器驻留 |
| --- | ---: | ---: | ---: | ---: |
| `reload` | 173,481 | 92,841 | 1.8686× | 1.0047× |
| `resident` | 173,913 | 93,273 | 1.8646× | 1.0000× |
| **`snapshot_resident`** | **165,439** | **84,799** | **1.9510×** | **1.0999×** |

（上表为 **matched-suite** 版，与 23.91 % / 90.58 % 两档共用同一份 W4 与同一 IA 生成方法，
是三档同图的推荐数据。归档 Phase P 版见第五节。）

**`compute_drain_overlap` 第 6 次给出一致的 8,474 拍**：

| 模式 | `resident` | `snapshot` | 差 | `cd` | 暴露 drain |
| --- | ---: | ---: | ---: | ---: | ---: |
| dense | 173,913 | 165,439 | **8,474** | 8,474 | 262 |
| skip | 93,273 | 84,799 | **8,474** | 8,474 | 262 |

至此已在 **6 组独立输入**（23.91 % / 50 % / 90.58 % × 2 套数据源）上验证该常数。

---

## 一、三档同图（matched-suite，推荐用于论文）

三档共享：同一份 `resident_w.mem`（SHA256 `87f9770a…`）、同一 `seed 20261130`、
同一 `generate_ia` 生成方法、同为 56 tile、同为 16 GB/s。唯一变量是 BG 零组占比。

### `skip` 周期

| BG 零组占比 | `reload` | `resident` | **`snapshot_resident`** | 双寄存器增益 |
| ---: | ---: | ---: | ---: | ---: |
| 23.9087 % | 134,921 | 135,353 | **126,879** | 1.0668× |
| **50.0000 %** | 92,841 | 93,273 | **84,799** | **1.0999×** |
| 90.5804 % | 69,045 | 29,785 | **21,311** | 1.3976× |

### `skip / dense` 加速比

| BG 零组占比 | `reload` | `resident` | **`snapshot_resident`** |
| ---: | ---: | ---: | ---: |
| 23.9087 % | 1.2858× | 1.2849× | **1.3039×** |
| 50.0000 % | 1.8686× | 1.8646× | **1.9510×** |
| 90.5804 % | 2.5126× | 5.8389× | **7.7631×** |

### dense 三档完全相同

| 配置 | 23.91 % | 50 % | 90.58 % |
| --- | ---: | ---: | ---: |
| `reload` | 173,481 | 173,481 | 173,481 |
| `resident` | 173,913 | 173,913 | 173,913 |
| `snapshot_resident` | 165,439 | 165,439 | 165,439 |

dense 不跳过任何组，与稀疏率无关。三档 dense 逐拍相同，**验证了三档输入只在零掩码上不同**，
这是同图可比的前提条件。

---

## 二、中间点定位了 `resident` 的拐点

`reload` 的 skip 周期随稀疏率单调下降，但 `resident` 不是：

| BG 零组占比 | `reload skip` | `resident skip` | 差 | `resident` 相对 `reload` |
| ---: | ---: | ---: | ---: | --- |
| 23.91 % | 134,921 | 135,353 | **+432** | 更慢 |
| 50.00 % | 92,841 | 93,273 | **+432** | 更慢 |
| 90.58 % | 69,045 | 29,785 | **−39,260** | 快得多 |

50 % 档 `resident` 仍**比 `reload` 慢 432 拍**，与 23.91 % 档完全一样。原因仍是首装量：

| 调度 | 首个装载单元 | 输入字节 | ÷ 80 B/拍 |
| --- | --- | ---: | ---: |
| `reload` | 1 个 tile（720 W 行 + 45 IA 窗） | 97,920 | 1,224 |
| `resident` | 1 组（720 W 行 + 315 IA 窗） | 132,480 | 1,656 |

差 **34,560 B ÷ 80 = 432 拍**，与实测精确相等。

**只有高稀疏端计算短到让装载无法隐藏时，权重驻留才转为正收益。**
两个端点各自都不足以定位这个拐点——50 % 中间点是必需的。

---

## 三、`triple` 重叠随稀疏率单调上升

`load_compute_drain_overlap`（装载、计算、排空三段同时进行的拍数）：

| BG 零组占比 | `snapshot skip` 的 `triple` | `load_only` |
| ---: | ---: | ---: |
| 23.91 % | 760 | 1,656 |
| **50.00 %** | **1,292** | 1,656 |
| 90.58 % | 5,016 | 1,656 |

装载量相同（`load_only` 恒为 1,656），但计算越短，三段越容易重叠。
`compute_drain_overlap` 恒为 8,474、`exposed_drain` 恒为 262，不随稀疏率变化。

---

## 四、50 % 档的完整指标

### matched-suite

| 配置 | 模式 | cycles | issues | compute | drain | `cd` | 暴露 drain | `load_only` | `triple` | PE |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `reload` | dense | 173,481 | 161,280 | 163,520 | 8,736 | 0 | 8,736 | 1,224 | 0 | 92.97 % |
| `reload` | skip | 92,841 | 80,640 | 82,880 | 8,736 | 0 | 8,736 | 1,224 | 0 | 86.86 % |
| `resident` | dense | 173,913 | 161,280 | 163,520 | 8,736 | 0 | 8,736 | 1,656 | 0 | 92.74 % |
| `resident` | skip | 93,273 | 80,640 | 82,880 | 8,736 | 0 | 8,736 | 1,656 | 0 | 86.46 % |
| `snapshot_resident` | dense | 165,439 | 161,280 | 163,520 | 8,736 | 8,474 | 262 | 1,656 | 760 | 97.49 % |
| `snapshot_resident` | skip | 84,799 | 80,640 | 82,880 | 8,736 | 8,474 | 262 | 1,656 | 1,292 | 95.10 % |

### Phase P 归档

| 配置 | 模式 | cycles | issues | compute | drain | `cd` | 暴露 drain | `load_only` | `triple` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `reload` | dense | 173,481 | 161,280 | 163,520 | 8,736 | 0 | 8,736 | 1,224 | 0 |
| `reload` | skip | 94,057 | 80,640 | 84,096 | 8,736 | 0 | 8,736 | 1,224 | 0 |
| `resident` | dense | 173,913 | 161,280 | 163,520 | 8,736 | 0 | 8,736 | 1,656 | 0 |
| `resident` | skip | 94,489 | 80,640 | 84,096 | 8,736 | 0 | 8,736 | 1,656 | 0 |
| `snapshot_resident` | dense | 165,439 | 161,280 | 163,520 | 8,736 | 8,474 | 262 | 1,656 | 760 |
| `snapshot_resident` | skip | 86,015 | 80,640 | 84,096 | 8,736 | 8,474 | 262 | 1,656 | 1,292 |

---

## 五、两套 50 % 数据的差异

两套都是精确 50 % 零组、`issues` 均为 [161,280, 80,640]、同为 56 tile：

| 来源 | `reload skip` | `compute` | `resident skip` | `snapshot skip` |
| --- | ---: | ---: | ---: | ---: |
| 归档 Phase P（去噪步 0） | 94,057 | 84,096 | 94,489 | 86,015 |
| **matched-suite（合成 BG）** | **92,841** | **82,880** | **93,273** | **84,799** |
| 差 | 1,216 | 1,216 | 1,216 | 1,216 |

`skip` 发射数碰巧相同（80,640），但 **IA 数值分布不同**：真实 Phase P 去噪步的零组分布
与合成 BG 注入不等价，即使零组总数相同，零组落在哪些 K 位置也不同，
导致窗口填充效率差 1,216 拍。

**论文用 matched-suite 做三档趋势图**（唯一变量是稀疏率）；
**Phase P 归档版单独说明"真实工作负载"场景**。两者不应混入同一张对照图。

---

## 六、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `35238ba` |
| 输入形状 | `[50, 720] × [720, 2048]`，56 tile（7 M-block × 8 N-block） |
| tile 形状 | `P=8 × C=256`，`K=720` |
| 稀疏率 | **50.0000 %**（20,160 组中 10,080 零组，精确对半） |
| `issues` | dense 161,280 / skip 80,640（恰好 2:1） |
| 带宽上限 | 16 GB/s（`+gbps=16`，`service = 80` B/拍） |
| 时钟 | 200 MHz（5.000 ns） |
| plusargs | `+tiles=56 +skip=<0\|1> +issues=<target> +gbps=16 +reuse_tiles=<1\|7>` |
| 编译开关 | 串行版：`BG_PE_BEHAVIORAL V2_SOFT16_PLANE BW_K=720 SOFT_LANES=64 BW_IA_WINDOW`<br>快照版：同上 **+ `V2_ACC_SNAPSHOT`** |
| 工具 | VCS `P-2019.06-SP2-9`；numpy 2.3.5 |
| 主机 | `gpupro6000c` |
| 墙钟 | matched-suite **2 分 41 秒**（含两次编译） |

### 权重与 IA 的一致性凭据

| 项 | matched-suite | Phase P 归档 | 23.91 % / 90.58 % |
| --- | --- | --- | --- |
| `resident_w.mem` SHA256 | `87f9770a…d0017eb` | 同 | **同** |
| seed | 20261130 | 42（BG 注入） | 20261130 |
| IA 生成 | `generate_ia` 合成 | Phase P 真实 trace 去噪 | `generate_ia` 合成 |
| `unique_zero_groups` | 10,080 | 10,080 | 4,820 / 18,261 |

matched-suite 的 `prepare` 用 `digest` 断言 `resident_w.mem` 与
`build/gate-acc-snapshot16/high` 清单一致，因此三档权重逐字节相同。

---

## 七、自洽校验

| 检查 | 结果 |
| --- | --- |
| `BW_PASS` | **6/6**（matched） + **6/6**（Phase P） |
| `cycles == compute + drain − cd + load + ctrl` | **12/12 成立** |
| `cd > 0` 当且仅当 `schedule == snapshot_resident` | ✓ |
| `cd ≤ min(compute, drain)` | 8,474 ≤ 8,736 ✓ |
| `triple ≤ min(cd, lc, ld)` | 760 / 1,292 ≤ 1,656 ✓ |
| `snapshot_wait == 0` | ✓ 无输出反压 |
| `INPUT_WRITES ia=2520 weight=5760` | `resident` / `snapshot` 一致 |
| `weight_writes == TILES/reuse_tiles × K` | 40,320 = 56×720；5,760 = 8×720 |
| `issues` | 161,280 / 80,640 |
| `unique_zero_groups == round(20160 × 0.5)` | 10,080 ✓ |
| dense 三档逐拍相同 | 173,481 / 173,913 / 165,439 ✓ |
| 输入摘要 | 4 个 `.mem` 的 SHA256 逐文件复核 |

---

## 八、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| 三档输入不一致导致 dense 可比性存疑 | dense 三档逐拍完全相同；三档共用同一 `resident_w.mem` SHA256 |
| 50 % 档的 8,474 是巧合 | 6 组独立输入（3 档 × 2 数据源）全部给出 8,474，`exposed` 全为 262 |
| `resident` 在 50 % 档已转为正收益 | 仍慢 432 拍，与 23.91 % 档精确相同 |
| 两套 50 % 数据可以互换使用 | `compute` 相差 1,216 拍，IA 分布不同，不可混图 |
| 50 % 档不是真的一半 | `unique_zero_groups` = 10,080 = 20,160/2，`issues` 精确 2:1 |
| 加速比来自计算量变化 | `compute_cycles` 在 `reload`/`resident`/`snapshot` 三配置间相同（82,880） |

---

## 九、文件清单

### `matched-suite/`（14 文件）

| 文件 | 内容 |
| --- | --- |
| `metrics.csv` | 6 行（3 配置 × 2 模式），含 `compute_drain_overlap`、`speedup_vs_serial_resident` |
| `inputs.json` | `source: matched_synthetic`、`steps: 1`、`bg_percent: 50.0`、`issues`、4 个 SHA256 |
| `<schedule>/<mode>/rtl.log` | 含 `INPUT_WRITES`、`CONCURRENT`、`OVERLAP`、`BW_PASS` |
| `<schedule>/<mode>/metrics.txt` | 十个整数 |

### `phasep-archive/`（14 文件）

同上结构，`inputs.json` 为 `source: phasep_bg50`、`seed` 来自归档 `workload.json`、
`source_sha256` 记录归档操作数。

28 个文件全部 `cmp` 逐字节校验与 `build/` 一致（OK=28，BAD=0），共 1.4 MB。

**未提交**：两套的 `.mem` 输入（各约 19.7 MB）。matched-suite 可由
`prepare --matched-suite build/gate-acc-snapshot16` 重建；Phase P 版需要
`build/phasep-full-96l85t12`（归档不在仓库内）。

---

## 十、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 35238ba
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9

# 三档同图版（推荐）
python3 v2/sim/soft16/average_snapshot.py prepare \
    build/gate-matched-bg50 --matched-suite build/gate-acc-snapshot16
python3 v2/sim/soft16/average_snapshot.py rtl build/gate-matched-bg50 --sim vcs

# 归档 Phase P 版
python3 v2/sim/soft16/average_snapshot.py prepare \
    build/gate-snapshot-bg50 --replay build/phasep-full-96l85t12
python3 v2/sim/soft16/average_snapshot.py rtl build/gate-snapshot-bg50 --sim vcs
```

### 路径说明

脚本的 `--replay` 默认值是 `Path('build/bg50')`，本机不存在该目录。
归档回放在 `build/phasep-full-96l85t12`（`workload.json` 的 `replay` 字段指向它），
运行前已核对其 `act.mem`（`9d6b097f…`）与 `weight.mem`（`ce747e99…`）
与 `workload.json` 的 `sha256` 逐字节一致。

---

## 十一、与其它实验的关系

| 实验 | 变更 | 稀疏率 | 关键结论 |
| --- | --- | --- | --- |
| [`soft16_bg_bandwidth_0252bae`](../soft16_bg_bandwidth_0252bae/README.md) | 无 | 90.58 % | W 写入是硬下限，27.2 GB/s 载荷上限 |
| [`gate_wreuse_22b173a`](../gate_wreuse_22b173a/README.md) | 无 | 90.58 % | W 常驻减少输入 80.68 % |
| [`gate_acc_snapshot_6a37d3b`](../gate_acc_snapshot_6a37d3b/README.md) | RTL：16 位 B 寄存器 | 23.91 % / 90.58 % | drain 重叠 8,474 拍 |
| **本轮 `35238ba`** | 无（仅新增 50 % 输入） | **50 %** | **中间点定位 `resident` 拐点；三档同图** |

三轮的加速比不可连乘。若需端到端叙述，应给出 `reload dense` → `snapshot_resident skip`
的比值（90.58 % 档 173,481 / 21,311 = **8.14×**），并说明该比值同时包含
稀疏跳过、W 驻留、ACC 双缓冲三种机制。

**5 ns 仅为仿真时钟设定。** `V2_ACC_SNAPSHOT` 从未综合布线，
`66a39ff` 的收敛结论（WNS +0.104 / WHS +0.049）**不覆盖**带快照寄存器的版本。
