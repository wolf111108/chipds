# 高稀疏端带宽扫描与 IA 宽口对照：W 写入是硬下限（`0252bae`）

> 记录时间：2026-11-30 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`0252bae`** `feat/v2-minimal-sparse-gemm`
> 前序：`43da994`（六档窄口扫描）、`6b84926`（BG 端点实验）
> 冻结 DCP：`build/frozen-66a39ff/`，SHA256 `a7db1f1f…9edee920`（`66a39ff`）

---

## 结论先行

**IA 写口从 8 B 扩到 128 B，端到端延迟没有任何改善。**

`ia_writes` 从 23,040 降到 1,440（**降 16 倍**，符合设计），但 `weight_writes` 恒为 23,040，
而输入下限 `input_floor_cycles = max(TILES×K, …) = 23,040` **由权重写入次数决定**。
宽口与窄口在收敛档的 `cycles` 完全相同（23,561），`cycles − floor` 恒为 **521**。

| 项 | 窄口（8 B IA 写口） | 宽口（128 B IA 写口） |
| --- | ---: | ---: |
| `ia_writes`（32 tile） | 23,040 | **1,440**（÷16） |
| `weight_writes` | 23,040 | **23,040**（不变） |
| 端口每拍上限 | 136 B | **256 B**（= 51.2 GB/s） |
| 有效载荷上限 | 27.2 GB/s | **27.2 GB/s**（不变，被 136 B 有效字节钳住） |
| 16 GB/s `skip` cycles | 39,689 | **39,689**（相同） |
| 收敛档 `skip` cycles | **23,561**（32 GB/s） | **23,561**（64/128 GB/s） |
| 收敛档 `skip` 加速比 | 4.2084× | **4.2084×** |

结论：**只扩宽 IA 写口不能提速**，因为每拍必须写入 128 B 权重的约束没有被放宽。
要突破 27.2 GB/s 的有效载荷上限，必须让权重也不必逐行传输（权重常驻、或 W4 打包成更宽突发）。

---

## 一、高稀疏端带宽扫描（窄口，6 档）

输入固定 high 档（BG 零组 90.5805 %），32 tile 连续回放，16 GB/s 起逐档提高：

| GB/s | dense 周期 | skip 周期 | skip 未隐藏装载 | 加速比 | 输入下限 | 超下限 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **16** | 99,657 | **39,689** | **23,552** | **2.5109×** | 39,168 | **+521** |
| 20 | 99,413 | 31,856 | 15,719 | 3.1207× | 31,335 | **+521** |
| 24 | 99,249 | 26,633 | 10,496 | 3.7265× | 26,112 | **+521** |
| 27 | 99,159 | 23,732 | 7,595 | 4.1783× | 23,211 | **+521** |
| **28** | 99,153 | **23,561** | 7,424 | **4.2084×** | 23,040 | **+521** |
| **32** | 99,153 | **23,561** | 7,424 | **4.2084×** | 23,040 | **+521** |

### 「超出下限」恒等于 521 拍

$$\text{cycles} = \left\lceil \frac{3{,}133{,}440\ \text{B}}{\text{service}} \right\rceil + 521$$

其中 $3{,}133{,}440 = 32 \times 720 \times (8 + 128)$ B 是必须传输的总字节数，
`service = min(rate × 5 ns, 136)` B/拍。六档的 `cycles − input_floor_cycles` **全部精确为 521**，
说明这个核在 high-skip 下完全由输入服务速率决定，521 是与带宽无关的固定开销
（首块装载的管道填充 + 末次排空的非重叠部分）。

### 28 与 32 GB/s 完全相同

请求档位 `gbps` 为 28 与 32，但实际 `input_cap_gbps` **两档均为 27.2**。
136 B/拍 ÷ 5 ns = **27.2 GB/s** 是窄口的真实上限；28 GB/s 起两档都被钳到同一服务率，
脚本的 `saturated` 自动核验通过（九项计数器逐项相同：`cycles=23,561`、`load_only=7,424`、
`throughput=400.54259157081617`）。

---

## 二、IA 宽口扫描（128 B，8 档）

`--ia-window` 使每个 `act_we` 写入对齐的 16 个 K 位置（8 token × 16 K = 1024 bit）：

```systemverilog
parameter bit IA_WINDOW_WRITE = 0, // One aligned 16-K word per IA write when enabled.
input wire [(IA_WINDOW_WRITE ? 16 : 1)*8*P-1:0] act_data, // K-major, token 0 in low byte.
```

写入使能由「低 4 位地址选择 stripe」改为「全 stripe 同时写」：

```systemverilog
.wr_en(act_we && (IA_WINDOW_WRITE || (4'(act_addr) == 4'(lane)))),
.wr_data(ia_write_data[lane/4][DATA_BIT +: 8*P]),   // DATA_BIT = (lane%4)*8*P
```

### 逐档对照（skip）

| GB/s | 窄口 cycles | 宽口 cycles | Δ | 窄口 load | 宽口 load | Δ | 宽口加速比 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 16 | 39,689 | 39,689 | **0** | 23,552 | 23,552 | 0 | 2.5109× |
| 20 | 31,856 | 31,856 | **0** | 15,719 | 15,719 | 0 | 3.1207× |
| 24 | 26,633 | 26,633 | **0** | 10,496 | 10,496 | 0 | 3.7265× |
| 27 | 23,732 | 23,758 | **+26** | 7,595 | 7,621 | +26 | 4.1738× |
| 28 | 23,561 | 23,591 | **+30** | 7,424 | 7,454 | +30 | 4.2030× |
| 32 | 23,561 | 23,564 | **+3** | 7,424 | 7,427 | +3 | 4.2079× |
| 64 | — | **23,561** | — | — | 7,424 | — | 4.2084× |
| 128 | — | **23,561** | — | — | 7,424 | — | 4.2084× |

### dense 对照

| GB/s | 窄口 | 宽口 | Δ |
| ---: | ---: | ---: | ---: |
| 16 / 20 / 24 | 99,657 / 99,413 / 99,249 | 99,657 / 99,413 / 99,249 | **0 / 0 / 0** |
| 27 / 28 / 32 | 99,159 / 99,153 / 99,153 | 99,160 / 99,154 / 99,154 | **+1 / +1 / +1** |

### 三个观察

1. **16/20/24 三档必然相同**：这些档下 `service = 80/100/120 B/拍`，都小于窄口的 136 B，
   两种配置算出同一个 service，与 IA 宽度无关。
2. **27/28/32 宽口小幅倒退 26/30/3 拍**：27 GB/s 时 `service = 135 B/拍`，略低于 136。
   窄口下每拍可塞 135 B（8 IA + 127 W）；宽口下 IA 必须整 128 B 对齐写入，
   **对齐约束让 135 B 的档位无法整除利用**。到 28 GB/s（service = 140 ≥ 136）损失收窄为 30→3→0。
3. **64/128 收敛到与窄口 32 完全相同**（23,561），说明宽口没有突破任何真实上限。

---

## 三、为什么没有收益：W 写入是硬下限

宽口 `metrics.csv` 新增四列直接给出证据：

| 列 | 16 GB/s dense | 16 GB/s skip | 128 GB/s skip |
| --- | ---: | ---: | ---: |
| `ia_write_bytes` | 128 | 128 | 128 |
| `ia_writes` | 1,440 | 1,440 | 1,440 |
| `weight_writes` | 23,040 | 23,040 | 23,040 |
| `input_cap_gbps` | 16.0 | 16.0 | **51.2** |
| `sustained_payload_cap_gbps` | 16.0 | 16.0 | **27.2** |

`input_floor_cycles = max(TILES*K, ceil(TILES*K*row_bytes / service))`，其中第一项
`TILES*K = 23,040` 就是权重写入次数。即使把端口扩到 256 B/拍（51.2 GB/s），
每拍仍必须写入 128 B 权重（一行 W4），因此 23,040 拍不可压缩。

**有效载荷**（真实操作数字节）每拍恒为 8 + 128 = 136 B，故
`sustained_payload_cap_gbps` 在所有宽口档位都被钳在 27.2 GB/s。

饱和档的完整拆解（128 GB/s skip）：

```
cycles    = 23,561
  compute = 11,144
  drain   =  4,992
  load_only = 7,424
  control =      1
  合计    = 23,561  ✓
```

计算只需 11,144 拍，而送完全部输入至少要 23,040 拍，所以理想下限是
$\max(11{,}144 + 4{,}992,\ 23{,}040) = 23{,}040$。实测 23,561 = 23,040 + 521，
那 7,424 拍 `load_only` 是**结构必然**（计算太短装不满装载窗口），不是可以消掉的浪费。

---

## 四、这条负结果本身的价值

| 命题 | 本实验给出的证据 |
| --- | --- |
| 16 GB/s 是高稀疏端的主要瓶颈 | 六档「超下限」恒为 521；16 GB/s 下限 39,168 vs 实测 39,689 |
| 瓶颈是外部带宽而非 IA 接口宽度 | 宽口把 `ia_writes` 降 16 倍，延迟不变 |
| 真正的下限来自权重逐行写入 | `weight_writes` = 23,040 = `input_floor_cycles` 的第一项 |
| 有效载荷上限是 27.2 GB/s | 宽口 `input_cap_gbps` 达 51.2，`sustained_payload_cap_gbps` 仍为 27.2 |
| 扩宽 IA 只在非对齐档位有小损失 | 27/28/32 档 +26/+30/+3 拍 |

宽口可能的真实价值不在此实验可测范围内：IA 写路径从 16 个 stripe 共用变窄、
写使能翻转减少带来的功耗收益、或其与 W 也宽口化后的组合效果。

---

## 五、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `0252bae`（`origin/feat/v2-minimal-sparse-gemm` 同步） |
| 输入 | high 档，BG 零组 **83,479 / 92,160 = 90.5805 %**，seed 20261130 |
| tiles / K | **32 / 720**，tile 形状 `8×720 @ 720×256` |
| 模式 | dense（`skip=0`，92,160 发射）/ skip（`skip=1`，**8,681 发射**） |
| 带宽 | 窄口 16/20/24/27/28/32；宽口 16/20/24/27/28/32/64/128 GB/s |
| 时钟 | 200 MHz（5.000 ns） |
| 参考 DCP | `frozen-66a39ff`，`66a39ff`，SHA256 `a7db1f1f…9edee920` |
| 工具 | VCS `P-2019.06-SP2-9`；numpy 2.3.5 |
| 主机 | `gpupro6000c` |

### 门级有效性与自洽校验

| 检查 | 结果 |
| --- | --- |
| `BW_PASS` | **28/28**（窄口 12 + 宽口 16） |
| 向量哈希 | `inputs.json` 校验 `act.mem` / `weight.mem` / `plane.mem` |
| `issues` 恒定 | 窄口六档与宽口八档 skip 均 **8,681**，dense 均 **92,160** |
| `writes == TILES*K` | 全部 **23,040** |
| `cycles == compute + drain + load_only + control` | 全部成立 |
| 饱和档九项计数器一致 | 窄口 28 vs 32；宽口 64 vs 128——均逐项相同 |
| `INPUT_WRITES` 行 | 宽口全部为 `ia=1440 weight=23040` |

---

## 六、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| 宽口没生效（参数未传递） | `input_cap_gbps` 从 27.2 升到 51.2，`ia_writes` 从 23,040 降到 1,440，均取自日志 |
| 宽口改变了计算量 | `issues` 恒为 8,681 / 92,160，`compute_cycles` 恒为 11,144 / 93,440 |
| 宽口破坏了功能 | 28/28 `BW_PASS`，向量哈希校验通过 |
| 饱和档核验是假的 | 脚本断言 `saturated` 九项计数器一致，不一致会抛异常 |
| 宽口变小是噪声 | 26/30/3 拍的变化可由 135 B 对齐损失解释，且随 service 增大单调收敛到 0 |
| 16/20/24 档相同是 bug | `service = min(rate×5, port_bytes)`，这三档 service 均 < 136，与 IA 宽度无关 |
| 下限恒为 23,040 是算错 | 该下限由 `max(TILES*K, …)` 明确给出，`TILES*K = 32×720 = 23,040` 就是 W 写入次数 |

---

## 七、文件清单

### `narrow/`（13 文件）

| 文件 | 内容 |
| --- | --- |
| `metrics.csv` | 12 行（6 档 × 2 模式），含 `input_cap_gbps`、`input_floor_cycles` |
| `<gbps>/<mode>/rtl.log` | 该点 VCS 回放输出，末行 `BW_PASS` |
| `<gbps>/<mode>/metrics.txt` | 十个整数：`start end issues compute drain loadonly control lc ld writes` |

### `wide-ia128/`（17 文件）

| 文件 | 内容 |
| --- | --- |
| `metrics.csv` | **16 行**（8 档 × 2 模式），额外含 `sustained_payload_cap_gbps`、`ia_write_bytes`、`ia_writes`、`weight_writes`、`compute_issue_pct` |
| `<gbps>/<mode>/rtl.log` | 含 `INPUT_WRITES ia=1440 weight=23040` 与 `BW_PASS` |
| `<gbps>/<mode>/metrics.txt` | 同上十字段 |

### 顶层

| 文件 | 内容 |
| --- | --- |
| `bg_extremes_metrics.csv` | 上一轮 `6b84926` 的四行结果（low/high × dense/skip，16 GB/s），本轮的对照基准 |
| `high_inputs.json` | high 档输入清单：`issues=[92160,8681]`、向量哈希、`zero_by_tile_plane` |

全部 60 个文件已 `cmp` 逐字节校验与 `build/` 一致（56 个数据文件全部 OK，0 差异）。

**未提交**：`compile/`（VCS 编译中间产物）、`csrc/`、`simv.daidir`。

---

## 八、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 0252bae
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9

# 首次需生成向量（1.2 秒）
python3 v2/sim/soft16/bg_extremes.py prepare build/bg-extremes32

# 窄口六档（1 分 35 秒）
python3 v2/sim/soft16/bg_extremes.py high-bandwidth build/bg-extremes32

# 宽口八档（2 分 07 秒）
python3 v2/sim/soft16/bg_extremes.py high-bandwidth build/bg-extremes32 --ia-window
```

两轮均为纯 RTL 回放，不产生 SAIF，磁盘占用可忽略。

---

## 九、与 16 GB/s 主实验的关系

本轮结果补充而非替代 [`soft16_power_bare_2tile_d843a93`](../soft16_power_bare_2tile_d843a93/README.md)
与 `6b84926` 的 32 tile 结果：

| 实验 | 稀疏率 | tile | 用途 |
| --- | --- | ---: | --- |
| `6b84926` 四工况 | 23.91 % / 90.58 % | 32 | 稀疏率端点对照（16 GB/s 固定） |
| **本轮窄口** | 90.58 % | 32 | **带宽扫描，定位 27.2 GB/s 上限** |
| **本轮宽口** | 90.58 % | 32 | **排除 IA 接口宽度，确认 W 写入是下限** |

论文若要论证「高稀疏端的加速比受外部带宽限制」，应当使用本轮的
16 GB/s `2.5109×` 与收敛档 `4.2084×` 这一对，并说明 4.2084× 已经是端口上限而非架构上限。
