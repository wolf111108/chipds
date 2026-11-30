# 权重驻留 vs 逐 tile 重装：完整 gate projection 上的四组对照（`22b173a`）

> 记录时间：2026-11-30 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`22b173a`** `feat/v2-minimal-sparse-gemm`
> 冻结 DCP：`build/frozen-66a39ff/`，SHA256 `a7db1f1f…9edee920`（`66a39ff`，WNS +0.104 / WHS +0.049）
> 脚本：`v2/sim/soft16/weight_reuse.py`

---

## 结论先行

**四组使用同一个 `v2_gemm_core`，只改 testbench 的装载调度。驻留把输入字节减少 80.68 %，
端到端 skip 加速比从 2.5126× 提到 5.8389×。**

| 调度 | 模式 | cycles | 延迟 | W 写入 | 输入字节 | `load_only` | PE 利用率 | vs dense | vs reload |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `reload` | dense | 173,481 | 0.867405 ms | 40,320 | 5,483,520 | 1,224 | 92.97 % | 1.0000× | 1.0000× |
| `reload` | skip | 69,045 | 0.345225 ms | 40,320 | 5,483,520 | **40,916** | 22.00 % | **2.5126×** | 1.0000× |
| `resident` | dense | 173,913 | 0.869565 ms | 5,760 | 1,059,840 | 1,656 | 92.74 % | 1.0000× | 0.9975× |
| `resident` | skip | **29,785** | **0.148925 ms** | 5,760 | 1,059,840 | **1,656** | 51.01 % | **5.8389×** | **2.3181×** |

两个可引用的结论：

- **`speedup_vs_reload` = 2.3181×** —— 固定权重后，skip 本身快了多少（同稀疏率、同带宽上限、同计算顺序）。
- **`speedup_vs_dense` = 5.8389×** —— 双方都复用权重后，稀疏跳过还能加速多少。

---

## 一、输入带宽：配置 16 GB/s，但只有一组真正打满

`+gbps=16` → `service = 5 × 16 = 80` B/拍 × 200 MHz = **16 GB/s 准入上限**
（`IA_WINDOW=1` 时上限 256 B/拍，未触及）。这是**端口准入率**，不等于实测速率：

| 调度 | 模式 | cycles | 输入字节 | 实际 B/拍 | **实际 GB/s** | 占 16 GB/s |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `reload` | dense | 173,481 | 5,483,520 | 31.61 | 6.32 | 39.5 % |
| `reload` | skip | 69,045 | 5,483,520 | **79.42** | **15.88** | **99.3 %** |
| `resident` | dense | 173,913 | 1,059,840 | 6.09 | 1.22 | 7.6 % |
| `resident` | skip | 29,785 | 1,059,840 | 35.58 | 7.12 | 44.5 % |

### 装载端口利用率

四组均满足 `load_compute_overlap + load_drain_overlap + load_only = input_bytes / 80`：

| 调度 | 模式 | 端口占用拍 | 总周期 | **端口利用率** | 瓶颈 |
| --- | --- | ---: | ---: | ---: | --- |
| `reload` | dense | 68,544 | 173,481 | 39.5 % | 计算 |
| `reload` | skip | **68,544** | **69,045** | **99.3 %** | **输入带宽** |
| `resident` | dense | 13,248 | 173,913 | 7.6 % | 计算 |
| `resident` | skip | 13,248 | 29,785 | 44.5 % | 计算 + 排空 |

`reload skip` 的 68,544 拍端口占用**连续不断**，总周期只多 501 拍 —— 这一组是真正被
16 GB/s 卡死的。因此 2.3181× 混合了两个效应，不是纯带宽改善：

| 效应 | 证据 |
| --- | --- |
| 输入量减少 80.68 % | 5,483,520 → 1,059,840 B |
| 瓶颈从带宽移到计算 | 端口利用率 99.3 % → 44.5 % |

反证在 dense 侧：带宽本来就不是 dense 的瓶颈（6.32 GB/s 已低于 16 GB/s 上限），
所以驻留对 dense **略有损失**（173,481 → 173,913，+432 拍）。

---

## 二、周期拆解

四组均满足 `cycles = compute + drain + load_only + control`：

| 调度 | 模式 | compute | drain | `load_only` | control | 合计 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `reload` | dense | 163,520 | 8,736 | 1,224 | 1 | 173,481 |
| `reload` | skip | 19,392 | 8,736 | **40,916** | 1 | 69,045 |
| `resident` | dense | 163,520 | 8,736 | 1,656 | 1 | 173,913 |
| `resident` | skip | 19,392 | 8,736 | **1,656** | 1 | 29,785 |

**skip 侧的关键差别全在 `load_only`：40,916 → 1,656（降 95.9 %）。**
`compute`（19,392）与 `drain`（8,736）两组完全相同，证明驻留没有改变计算路径。

`reload skip` 的 40,916 拍暴露装载占其总周期的 **59.3 %**；驻留下降到 5.6 %。

### `resident dense` 的 +432 拍

`compute_cycles` 与 `reload dense` 完全相同（163,520，dense 是纯计算瓶颈），
差异全在 `load_only` 1,224 → 1,656（+432）。这是**调度粒度**造成的，不是 RTL 成本：
驻留按 7 个 IA tile 一组，组边界要等满一组 `released`，8 组 × 54 拍 ≈ 432 拍。
`speedup_vs_reload` 因此是 0.9975 而非 1.0。

---

## 三、两种调度做了什么

实验固定 **16 GB/s、200 MHz**，一次完整 gate projection：`[50,720] × [720,2048]`，
56 个输出 tile（`M_BLOCKS = ceil(50/8) = 7`，`N_BLOCKS = 2048/256 = 8`，7 × 8 = 56）。

| 调度 | 权重装载方式 | IA 写入 | W 写入 | 总输入量 |
| --- | --- | ---: | ---: | ---: |
| `reload` | 每处理一个 IA tile，重装对应的 W | 2,520 | **40,320** | 5,483,520 B |
| `resident` | 一份 W 留在半区，连续处理 7 个 IA tile；另一半区预装下一组 | 2,520 | **5,760** | 1,059,840 B |

- `ia_writes = 2,520 = 56 × 45`（`IA_WINDOWS = ceil(720/16) = 45`），两种调度相同。
- `weight_writes`：`reload = 56 × 720 = 40,320`；`resident = 8 × 720 = 5,760`（56 / 7 = 8 组）。
- 输入字节 = `128 × (ia_writes + weight_writes)`：5,483,520 → 1,059,840，**减少 80.68 %**。

testbench 的 `reuse_tiles` plusarg 控制分组（`resident` 用 7），寄存器地址由
`{1'(t/reuse_tiles)%2, 12'd0, 10'((t%reuse_tiles)*IA_WINDOWS)}` 组成，
即 `{ping/pong 半区, W 基址, IA 窗口基址}`。合法性检查：`tiles % reuse_tiles = 56 % 7 = 0`，
`reuse_tiles × IA_WINDOWS = 7 × 45 = 315 ≤ 1024`。

---

## 四、吞吐列的口径警告

`throughput_gmac_s` 的分子恒为 `M*K*N = 50×720×2048 = 73,728,000`（完整 dense 工作量）：

| 调度 | 模式 | `throughput_gmac_s` | 阵列物理峰值 |
| --- | --- | ---: | ---: |
| `reload` | skip | 213.57 | 409.6 |
| `resident` | skip | **495.07** | **409.6** ✗ |

`resident skip` 的 495.07 超过 `P×C × 200 MHz = 2048 × 0.2 = 409.6 GMAC/s` 硬上限，
说明这一列是**等效 dense 吞吐**（equivalent throughput），不是实际 MAC 发射率。

论文引用时二选一：
- 改称 *effective throughput*，并说明分子是 dense 工作量；
- 或直接报真实发射率：`resident skip` = 15,192 / 29,785 = **0.510 MAC/拍/集群**，与 `pe_util_pct` 51.01 % 一致。

---

## 五、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `22b173a` |
| 输入形状 | `[50, 720] × [720, 2048]`，56 tile（7 M-block × 8 N-block） |
| tile 形状 | `P=8 × C=256`，`K=720` |
| BG 稀疏率 | **90.58035714 %**（20,160 唯一组中 18,261 零组，seed 20261130） |
| `issues` | dense **161,280**（= 4×720×56）/ skip **15,192** |
| 带宽上限 | 16 GB/s（`+gbps=16`，`service = 80` B/拍） |
| 时钟 | 200 MHz（5.000 ns） |
| 编译开关 | `+define+BG_PE_BEHAVIORAL +define+V2_SOFT16_PLANE +define+BW_K=720 +define+SOFT_LANES=64 +define+BW_IA_WINDOW` |
| plusargs | `+tiles=56 +skip=<0\|1> +issues=<target> +gbps=16 +reuse_tiles=<1\|7>` |
| 参考 DCP | `frozen-66a39ff`，`66a39ff`，SHA256 `a7db1f1f…9edee920` |
| 工具 | VCS `P-2019.06-SP2-9`；numpy 2.3.5 |
| 主机 | `gpupro6000c` |
| 墙钟 | 首次编译 + 4 组回放共 **55 秒**（`real 0m55.083s`） |

---

## 六、自洽校验

| 检查 | 结果 |
| --- | --- |
| `BW_PASS` | **4/4** |
| `issues` | dense 161,280 / skip 15,192，四组全部匹配 |
| `INPUT_WRITES` | `ia=2520` 四组一致；`weight` = 40,320 / 5,760 |
| `weight_writes == TILES/reuse_tiles × K` | 40,320 = 56×720；5,760 = 8×720 |
| `cycles == compute + drain + load_only + control` | 四组全部成立 |
| `cycles × RATE × 5 ns ≥ input_bytes` | 四组全部通过 |
| 端口占用 `= input_bytes / 80` | 四组精确成立 |
| `plane.mem` golden | `make_reference` 与 BG 掩码一致（`skip == (groups-count)×N_BLOCKS`） |
| 输入摘要 | `inputs.json` 记录 4 个 `.mem` 的 SHA256，`measure()` 逐文件复核 |

---

## 七、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| 两种调度计算量不同 | `compute_cycles` dense 均 163,520、skip 均 19,392，`issues` 均相同 |
| 驻留改变了 RTL | 同一份 `v2_gemm_core`、同一 DCP；`22b173a` 只改 `tb_stream.sv` 与脚本 |
| 驻留改变了 golden | 两种调度共用同一 `plane.mem` 与 `inputs.json` 摘要 |
| `reload` 有多算 W | `weight_writes = 40,320 = 56 × 720`，每 tile 一行不少也不多 |
| 5.8389× 是带宽效应 | `resident skip` 端口利用率仅 44.5 %，瓶颈在计算 + 排空 |
| 2.3181× 是纯带宽效应 | `reload skip` 端口 99.3 % 满载，加速比混合了「量减」与「瓶颈迁移」 |
| 495.07 GMAC/s 是真实发射率 | 超过 409.6 硬上限，证明该列是等效 dense 吞吐 |

---

## 八、文件清单

| 文件 | 内容 |
| --- | --- |
| `metrics.csv` | 4 行（2 调度 × 2 模式），含 `input_bytes`、`speedup_vs_dense`、`speedup_vs_reload` |
| `inputs.json` | 形状、seed、`bg_percent`、`issues`、4 个 `.mem` 的 SHA256 |
| `<schedule>/<mode>/rtl.log` | 该点 VCS 回放输出，含 `INPUT_WRITES` 与末行 `BW_PASS` |
| `<schedule>/<mode>/metrics.txt` | 十个整数：`start end issues compute drain loadonly control lc ld writes` |

10 个文件全部 `cmp` 逐字节校验与 `build/` 一致（OK=10，BAD=0）。

**未提交**：`act.mem`（685 KB）、`weight.mem`（10.3 MB）、`resident_w.mem`（1.4 MB）、
`plane.mem`（7.3 MB）——可由 `prepare --seed 20261130` 确定性重建，`inputs.json` 已记录其 SHA256。
另不含 `compile/`（VCS 中间产物）、`ucli.key`。

---

## 九、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 22b173a
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9

exp=build/gate-wreuse16
python3 v2/sim/soft16/weight_reuse.py prepare "$exp"   # 1.2 秒
python3 v2/sim/soft16/weight_reuse.py rtl "$exp"       # 55 秒（含一次编译）
```

---

## 十、与其它实验的关系

| 实验 | 稀疏率 | tile | 带宽 | 用途 |
| --- | --- | ---: | --- | --- |
| [`soft16_bg_bandwidth_0252bae`](../soft16_bg_bandwidth_0252bae/README.md) | 90.58 % | 32 | 16–128 GB/s 扫描 | 定位 27.2 GB/s 有效载荷上限，证明 W 写入是硬下限 |
| **本轮** | 90.58 % | 56 | 固定 16 GB/s | **验证「W 常驻」能突破那个下限** |

上一轮结论是「每拍必须写 128 B W4 一行，因此 23,040 拍不可压缩」。本轮直接回答：
**把 W 常驻后，W 写入从 40,320 降到 5,760，skip 端到端快 2.3181×**。
这印证了上一轮的判断——突破带宽上限的路径就是权重不再逐行流式传输。
