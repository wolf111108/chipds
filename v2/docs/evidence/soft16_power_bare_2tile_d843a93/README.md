# 裸核 16 GB/s 两 tile 功耗：dense 3.331 W / skip 3.738 W（`d843a93`）

> 记录时间：2026-11-28 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`d843a93`** `feat/v2-minimal-sparse-gemm`
> 前序：`e90e26b`（新增 `--bare-dcp` / `freeze-core`）、`5fef85d`（记录阻断项并停用未匹配清单）
> 同一份已收敛 DCP：`build/frozen-66a39ff/`，SHA256 `a7db1f1f…9edee920`

---

## 结论先行

**两 tile 回放取得实测功耗。** dense **3.331 W / 0.122864 mJ**，skip **3.738 W / 0.084759 mJ**。
skip 功耗高 12.2 %、延迟短 38.5 %，**净能耗低 31.0 %**。

| 项 | dense | skip |
| --- | ---: | ---: |
| **核心动态功耗** | **3.331 W** | **3.738 W** |
| 总片上功耗（含静态 0.381 / 0.386 W） | 3.712 W | 4.124 W |
| 拍数（`end−start`） | 7,377 | 4,535 |
| **端到端延迟** | **0.036885 ms** | **0.022675 ms** |
| **动态能耗** | **0.122864 mJ** | **0.084759 mJ** |
| SAIF 匹配 | 99 %（242,546 / 244,528） | 99 %（242,546 / 244,528） |
| 功耗置信度 | High | High |

`component_status.txt`：**`All requested hierarchy rows resolved.`**
—— 组件拆分的每一个层次行都在报告中找到，无缺失、无精度不足。

> **适用范围**：本结果是**连续 2 个 tile**。论文中须与完整 **560 tile** 回放区分。
> 完整回放受 SAIF 体积（约 1.29 TB）与门级仿真（约 125–155 h）限制，本机无法执行，
> 见 [`soft16_power_activity_dump_e90e26b`](../soft16_power_activity_dump_e90e26b/README.md)。

---

## 组件分解（`component_power.csv`）

| 组件 | dense mW | dense % | dense µJ | skip mW | skip % | skip µJ | 节省 µJ |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **PE array** | 1954.0 | **58.66** | 72.073 | 2326.0 | **62.23** | 52.742 | **+19.331** |
| IA buffer | 18.0 | 0.54 | 0.664 | 34.0 | 0.91 | 0.771 | −0.107 |
| **Weight buffer** | 1055.0 | **31.67** | 38.914 | 1056.0 | 28.25 | 23.945 | **+14.969** |
| Sparse frontend and operand control | 91.0 | 2.73 | 3.357 | 108.0 | 2.89 | 2.449 | +0.908 |
| Dequantizers | 126.0 | 3.78 | 4.648 | 126.0 | 3.37 | 2.857 | +1.790 |
| Output drain and FIFO | 87.0 | 2.61 | 3.209 | 87.0 | 2.33 | 1.973 | +1.236 |
| Control, clocks and other residual | 0 | 0.00 | 0.000 | 1.0 | 0.03 | 0.023 | −0.023 |
| **Core dynamic total** | **3331.0** | 100 % | **122.863935** | **3738.0** | 100 % | **84.75915** | **+38.105** |

三个观察：

1. **PE 阵列与权重缓冲合计 90.3 %（dense）/ 90.5 %（skip）**，与设计预期一致：
   340 颗 DSP48E1 的乘法阵列和 320 块 BRAM 的权重存储是功耗主体。
2. **skip 的 PE 与 IA 功耗上升，权重缓冲几乎不变。** PE 从 58.66 % 升到 62.23 %，
   IA 从 18 mW 升到 34 mW（+89 %），而权重缓冲只从 1055 变 1056 mW。
   原因：稀疏跳过使剩余 tile 的计算更密集（PE 利用率 93.56 % → 86.57 % 但周期大幅缩短，
   单位时间内翻转率上升），而权重通道内的读带宽近似不变。
3. **节省主要来自时间而非功率。** 合计节省 38.105 µJ 中，PE 19.331 µJ、权重 14.969 µJ，
   但两个模式的**功率**分别是 3331 mW 和 3738 mW——skip 更耗电，省的是周期。

### 器件级交叉验证

`power.rpt` 的 On-Chip Components 与组件拆分相互独立，可用于交叉核对：

| 类别 | dense W | skip W |
| --- | ---: | ---: |
| Clocks | 0.918 | 未单列（含于 Signals） |
| Slice Logic | 0.610 | 0.792 |
| &nbsp;&nbsp;LUT as Logic | 0.520 | 0.660 |
| &nbsp;&nbsp;CARRY4 | 0.053 | 0.079 |
| &nbsp;&nbsp;Register | 0.035 | 0.050 |
| Signals | 0.631 | 未单列 |
| Block RAM（320 块） | 1.036 | 1.053 |
| DSPs（340 颗） | 0.137 | 0.204 |
| Static Power | 0.381 | 0.386 |
| **Total** | **3.712** | **4.124** |

模块级层次行（`power.rpt` 第 3.1 节）：

| 实例 | dense W |
| --- | ---: |
| `v2_gemm_core` | **3.331** |
| &nbsp;&nbsp;`u_v2_pe_array` | 1.954 |
| &nbsp;&nbsp;`u_mm_tile_frontend` | 1.164 |
| &nbsp;&nbsp;`g_row_drain.u_row_drain` | 0.213 |

`u_v2_pe_array` 的 1.954 W 与 `component_power.csv` 的 1954.0 mW 精确相等，
`g_row_drain` 的 0.213 W 与「Output drain and FIFO」87 mW + 部分 dequant 相符，
说明组件拆分确实读自同一份注解的层次报告，不是独立估算。

---

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `d843a93`（`origin/feat/v2-minimal-sparse-gemm` 同步） |
| 冻结 DCP | `build/frozen-66a39ff/v2_gemm_core_routed.dcp` |
| DCP SHA256 | `a7db1f1f921857d55310e8eab7badaed57d4365f04dfe56b25b913bc9edee920` |
| `route_revision` | `66a39ff`（全核 setup +0.104 / hold +0.049，0 失败） |
| 顶层 / 作用域 | `v2_gemm_core`；SAIF 采集与注解作用域 **`tb_bw/core`** |
| 配置 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2`，5.000 ns |
| 工作负载 | BG50（seed 42，注零后 50.00 %），2 tile，16 GB/s，k=720 |
| issues | dense 5,760 / skip 2,880 |
| 工具 | Vivado/XSim 2018.3 build 2405991；VCS `P-2019.06-SP2-9` |
| 主机 | `gpupro6000c`，`/home/lfwang` 为 isilon NFS |

两模式**共用同一份 DCP**，各自生成 SAIF：
dense `5,858,131,366 B`、skip `5,857,301,387 B`。

### 门级采集的有效性（`--resume` 复用的前提）

| 检查 | dense | skip |
| --- | --- | --- |
| `gate.log` 含 `BW_PASS` | ✅ | ✅ |
| `SAIF … close_saif end bytes=` 与 `core.saif` 实际大小相等 | ✅ 5,858,131,366 | ✅ 5,857,301,387 |
| 门级 `metrics.txt` == RTL `metrics.txt` | ✅ `cmp` 通过 | ✅ `cmp` 通过 |
| 两 tile 向量哈希 == 已发布 `inputs.json` | ✅ | ✅ |
| DCP 哈希 == 冻结清单 | ✅ | ✅ |

门级计数（与 RTL 逐项一致）：

```
dense: 280 7657 5760 5840 312 1224 1 1185 39 1440
skip : 280 4815 2880 2998 312 1224 1 1146 78 1440
```

---

## 本轮修复：`report_switching_activity` 不再阻断

`power.tcl` 的改动（`d843a93`）：

```tcl
    eval read_saif $saif_args core.saif
    # One annotated design serves both the summary and the hierarchy.
    set options [list -hier power -return_string]
    if {![catch {help -args report_power} usage] && [string first "-hierarchical_depth" $usage] >= 0} {
        lappend options -hierarchical_depth 8
    }
    set report [report_power {*}$options]
```

| 变化 | 旧（`e90e26b`） | 新（`d843a93`） |
| --- | --- | --- |
| `report_switching_activity` | 无对象 → **必崩** | 传显式探针列表 |
| 层次功耗 | 第 2 次 `report_power -hier -file` | 合并进一次调用 |
| 匹配数校验 | 仅 `power.rpt` | 回退到 `vivado.log` 的 `Power 33-26` 行 |
| 探针审计 | 无 | `activity_status.tsv`（4 组） |

一次 SAIF 注解同时产出摘要、层次、功耗值与探针报告，无需重新注解。

---

## ⚠️ 一处未解决问题：`pe_dsp` 探针为 0

`activity_status.tsv` 两种模式完全相同：

```
group        probes  status
ia_bram      8       OK
weight_bram  2       OK
pe_dsp       0       NO_PROBES
drain        16      OK
```

### 根因已完全定位（两层原因叠加，非网表扁平化）

`power.tcl` 的探针定义：

```tcl
pe_dsp {REF_NAME =~ DSP48* && NAME =~ *u_v2_pe_array*} P*
...
foreach cell [lrange [get_cells -quiet -hier -filter $filter] 0 15] {
    set pins [get_pins -quiet -of_objects $cell -filter "DIRECTION != INOUT && REF_PIN_NAME =~ $pin"]
    foreach signal [lrange $pins 0 1] {          # ← 只取前两根
        foreach net [get_nets -quiet -of_objects $signal] {lappend probes $net}
    }
}
```

在冻结 DCP 上逐层实测（首个单元
`u_v2_pe_array/g_pair[0].g_pack[0].u_cluster/g_packed.u_product/u_mul_dsp`）：

| 查询 | 结果 |
| --- | --- |
| `get_cells -filter {REF_NAME =~ DSP48* && NAME =~ *u_v2_pe_array*}` | **340**（单元过滤正确） |
| 该单元 `get_pins` 总数 | 417 |
| `REF_PIN_NAME =~ P*` 过滤后 | **146**，前两根是 `PATTERNBDETECT`、`PATTERNDETECT` |
| `PATTERNBDETECT` / `PATTERNDETECT` 的 `get_nets` | **0**（本设计未连接） |
| `get_pins $c/P`（精确名） | 展开为 **48 根位引脚 `P[47]…P[0]`**，按**降序**排列 |
| 该 48 根位引脚的 `get_nets` 合计 | **36**（即 `P[35:0]` 已接，`P[47:36]` 未接） |
| `P[47]` / `P[46]` 单根 `get_nets` | **0 / 0**（正是 `lrange 0 1` 取到的两根） |
| `P[20]` 单根 `get_nets` | **1** |

**两层原因叠加：**

1. **`P*` 是前缀 glob**，同时命中 `P[*]`、`PCOUT[*]`、`PATTERNBDETECT`、`PATTERNDETECT`。
   字母序最前的是两个 detect 引脚，本设计未连接。
2. **即使改成精确的 `P`，仍会失败。** `get_pins $c/P` 返回的是位引脚列表，且按
   `P[47] → P[0]` **降序**排列；而本设计只接了低 36 位（`.P({NLW_..._P_UNCONNECTED[47:36], …})`），
   `lrange 0 1` 取到的 `P[47]`、`P[46]` 恰好都是未连接的。

所以真正的问题不是引脚名，而是**「取前两根引脚」这个启发式对总线引脚无效**：
对 `ia_bram`/`weight_bram`（`EN*`）、`drain`（`D`）这类单比特引脚它碰巧能用，
对 DSP 的 48 位 `P` 就必然取到死引脚。

### 影响范围

| 项 | 是否受影响 |
| --- | --- |
| `power.csv` 的 W / mJ | ❌ 不受影响 |
| `component_power.csv` 的 PE array 1954 / 2326 mW | ❌ 不受影响（读自层次报告，`u_v2_pe_array` 行存在） |
| 活动回注覆盖 99.19 % | ❌ 不受影响 |
| `component_status.txt` 的「全部层次行已解析」 | ❌ 不受影响 |
| **仅** `activity_pe_dsp.rpt` 这份人工抽查明细 | ✅ 缺失 |

即：**论文所需的功耗与能耗数值完整可用**，缺的只是一份 PE DSP 的活动率抽查表。

### 建议修法（未实施，待批准）

把「取前两根引脚」改为「取前两根**有连接**的引脚」：

```tcl
set picked {}
foreach signal $pins {
    foreach net [get_nets -quiet -of_objects $signal] {lappend picked $net}
    if {[llength $picked] >= 2} {break}
}
foreach net $picked {lappend probes $net}
```

依据上面实测：`P[20]` 等 36 根位引脚各有 1 个网络，跳过空连接即可取到有效探针。
此改动同时让三个已工作的组更稳健（若某块 BRAM 的 `EN` 未连接，也不会白白占用名额）。

---

## 已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| `--resume` 复用了不完整或错配的 SAIF | 四项前置校验（`BW_PASS`、SAIF 字节数与 `close_saif` 记录相等、门级 metrics == RTL metrics、向量与 DCP 哈希）全部通过 |
| skip 复用了 dense 的 SAIF | 两份文件大小不同（5,858,131,366 vs 5,857,301,387），且各自 `gate.log` 记录了自己的 `close_saif` 字节数 |
| 功耗是估算而非活动驱动 | `power.rpt` 记 `Simulation Activity File = core.saif`，`Design Nets Matched 99% (242546/244528)`，`Confidence Level = High` |
| 组件功耗与总量不自洽 | `u_v2_pe_array` 层次 1.954 W == 组件表 1954.0 mW；组件表合计 == `Dynamic (W)` 3.331 / 3.738 W |
| 层次行缺失导致数值留空 | `component_status.txt` == `All requested hierarchy rows resolved.` |
| skip 功耗高是算错了 | skip 与 dense 的 `Dynamic (W)` 与层次行、器件级 On-Chip Components 三处一致；且功率升、周期降、能耗降的三角关系自洽 |

---

## 文件清单

### 顶层

| 文件 | 内容 |
| --- | --- |
| `power.csv` | dense/skip 的 `core_dynamic_w`、`latency_ms`、`energy_mj`、`cycles`、`issues` |
| `component_power.csv` | 7 个组件的 mW / 占比 / µJ / 节省 µJ，含 `Core dynamic total` 行 |
| `component_status.txt` | `All requested hierarchy rows resolved.` |
| `inputs.json` | 冻结 DCP 路径与 SHA256、向量哈希、tiles/issues/gbps、`scope=tb_bw/core` |
| `resume_run.log` | `--resume` 完整运行输出（含两模式 W 与 mJ） |

### `dense/`、`skip/`（各 10 文件）

| 文件 | 内容 |
| --- | --- |
| `power.rpt` | 完整 Design Power Report（摘要、器件组件、层次表、电压轨） |
| `dynamic_w.txt` | 单值：`3.331` / `3.738` |
| `activity_status.tsv` | 4 组探针的 `probes` 数与状态 |
| `activity_ia_bram.rpt` | IA BRAM 的 `EN*` 引脚活动率抽查 |
| `activity_weight_bram.rpt` | 权重 BRAM 的 `EN*` 引脚活动率抽查 |
| `activity_drain.rpt` | drain 寄存器 `D` 引脚活动率抽查 |
| `gate.log` | 门级回放完整日志，末行 `BW_PASS`，含 `SAIF … close_saif end bytes=` |
| `report_resume.log` | `--resume` 下该模式的完整 Vivado 报告日志 |
| `metrics.txt` | 门级计数（与 `rtl/*_metrics.txt` 逐字节相同） |
| `activity.tcl` | 实际执行的 SAIF 采集脚本 |

`power_hier.rpt` 与 `power.rpt` 内容相同（`d843a93` 用同一次 `report_power -hier` 产出两份），为省体积未重复收录。

### 其它

| 文件 | 内容 |
| --- | --- |
| `export.log` | 导出阶段日志（时序门禁、`report_route_status`、`report_timing_summary`、`write_verilog`） |
| `vivado.log` | 导出阶段 Vivado 完整日志 |
| `timing.rpt` | 导出时复算的时序摘要（WNS +0.104 / WHS +0.049 / 0 失败 / 199,210 端点） |
| `route_status.rpt` | 114,309 可布网络全通、0 路由错误 |
| `rtl/dense_metrics.txt`、`rtl/skip_metrics.txt` | RTL 回放计数，用于与门级 `metrics.txt` 比对 |
| `rtl/compile.log` | VCS 编译日志 |

**未提交**：`core.saif`（5.86 GB × 2）、`frozen-66a39ff/*.dcp`（62 MB）、`bw_gate.wdb`（193 MB × 2）、`core.v`（69 MB）。
这些均可由上方复现命令重新生成，且体积不适合入库。

---

## 复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # d843a93
source /home/lfwang/tools/Xilinx/Vivado/2018.3/settings64.sh

# 首次需冻结（已完成，SHA256 a7db1f1f…）
python3 v2/sim/soft16/measure.py freeze-core \
  build/soft16-core-66a39ff/v2_gemm_core_routed.dcp build/frozen-66a39ff

# 首次全跑（约 1.5 h，含两次门级仿真与 SAIF 采集）
python3 v2/sim/soft16/measure.py power2 build/soft16-l64-bw \
  build/power2-bare-66a39ff \
  --bare-dcp build/frozen-66a39ff/v2_gemm_core_routed.dcp

# 已有通过校验的采集时复用（约 15 min，本轮即用此路径）
python3 v2/sim/soft16/measure.py power2 build/soft16-l64-bw \
  build/power2-bare-66a39ff \
  --bare-dcp build/frozen-66a39ff/v2_gemm_core_routed.dcp \
  --resume
```

本轮 `--resume` 墙钟 **15 分 25 秒**（19:47:31 → 20:02:56），
其中 `read_saif` 每模式约 6 分 50 秒，全部为 CPU 时间、无 NFS 等待。

---

## 与完整 560 tile 的区别

| 量 | 两 tile（本记录，实测） | 完整 560 tile |
| --- | ---: | ---: |
| dense 拍数 | 7,377 | 1,723,785 |
| skip 拍数 | 4,535 | 931,481 |
| dense 延迟 | 0.036885 ms | 8.618925 ms |
| skip 延迟 | 0.022675 ms | 4.657405 ms |
| 端到端加速比 | — | **1.850585** |

若以本记录的**稳态功率**乘以完整回放的端到端延迟做外推：

$$E_{\text{dense}} \approx 3.331\ \text{W} \times 8.618925\ \text{ms} = 28.71\ \text{mJ}$$
$$E_{\text{skip}} \approx 3.738\ \text{W} \times 4.657405\ \text{ms} = 17.41\ \text{mJ}$$

**这是外推，不是实测。** 两 tile 含启动与收尾开销（7,377 拍里前 280 拍在采样窗口之前），
且完整回放的装载等待、drain 尾巴与稳态段的功率特征不同。若需论文级 560 tile 数值，
应取中间稳态窗口单独测量功率再按上式计算，而非直接使用两 tile 的功率值。

注意区分两个数：`1,723,785` 是完整回放的**周期数**，`8.618925` 才是它的**毫秒延迟**
（1,723,785 × 5 ns）。把周期数当毫秒用会低估 5 个数量级。
