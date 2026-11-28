# 16 GB/s 裸核功耗回放：`report_switching_activity` 阻断流程（`e90e26b`）

> 记录时间：2026-11-28 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`
> 触发提交：**`e90e26b`**（新增 `--bare-dcp` 与 `freeze-core`）
> 结论：**本轮未取得 W / mJ 实测值**。SAIF 采集与注解均成功，流程在随后的可选诊断命令处中断。

---

## 结论先行

| 项 | 结果 |
| --- | --- |
| `freeze-core` | ✅ 成功，SHA256 `a7db1f1f…9edee920`，4 文件 0444 |
| 导出 + 时序门禁 | ✅ WNS +0.104 / WHS +0.049，0 失败；114,309 网络 0 错误 |
| dense RTL 回放 | ✅ `BW_PASS`，7,657 拍 / 5,760 issues / 8 drain |
| dense 门级回放 | ✅ `BW_PASS`，计数与 RTL 逐项一致 |
| dense SAIF 采集 | ✅ `core.saif` 5,858,131,366 B |
| dense SAIF 注解 | ✅ **匹配 242,546 / 244,528（99.19 %）** |
| **dense 功耗报告** | ❌ **被 `report_switching_activity` 中断，两次** |
| skip 门级回放 | 进行中（本文记录时 1,536 / 4,815 拍） |
| **W / mJ 实测值** | **无** |

---

## 一、阻断点：一行既有代码

`v2/sim/bandwidth/power.tcl`（`report` 分支）：

```tcl
    if {[llength [info commands report_switching_activity]]} {report_switching_activity -file switching.rpt}
```

运行时报错：

```
ERROR: [Vivado 12-1004] Please provide a list of objects.
ERROR: [Common 17-39] 'report_switching_activity' failed due to earlier errors.

    while executing
"report_switching_activity -file switching.rpt"
```

`help report_switching_activity` 的语法要求位置参数 `<objects>...`：

```
Syntax: report_switching_activity [-static_probability] [-signal_rate] [-toggle_rate]
                                 [-default_static_probability] [-default_toggle_rate]
                                 [-file <arg>] [-return_string] [-append] [-hier]
                                 [-all] [-type <args>] [-quiet] [-verbose]
                                 [<objects>...]
```

此处没有给对象列表，因此必然失败。

### 这是潜伏缺陷，不是 `e90e26b` 引入的

| 证据 | 结果 |
| --- | --- |
| `git log -S'report_switching_activity' -- v2/sim/bandwidth/power.tcl` | 来自 **`df301c8`** |
| `git show 66a39ff:v2/sim/bandwidth/power.tcl` | 第 16 行已存在该调用 |
| `v2/sim/soft16/registered_power.tcl` 同命令 | 正确传入 `[lsort -unique $probes]` |

`e90e26b` 之前，`measure.py` 的 `power` / `power2` 一律使用 `registered_power.tcl`，
`bandwidth/power.tcl` 从未走过 `report` 分支，所以该缺陷一直没有暴露。
`--bare-dcp` 第一次启用这条路径即撞上。

---

## 二、附带发现：`read_saif` 的 `-out_file` 是性能黑洞

两次运行在同一份 SAIF 上对比，唯一差异是是否写未匹配网表清单。

| 指标 | 第一次（含 `-out_file`） | 第二次（省略 `-out_file`） | 变化 |
| --- | ---: | ---: | --- |
| `read_saif` CPU | 8 min 28 s | 6 min 50 s | −18 % |
| **`read_saif` 墙钟** | **5 h 25 min 16 s** | **6 min 47 s** | **48 ×** |
| 等待占比 | 97.4 % | ≈0 % | — |
| SAIF 匹配率 | 242,546 / 244,528 | 242,546 / 244,528 | 相同 |
| `saif_match.rpt` | 7,030,975,477 B | 不生成 | −6.55 GiB |
| NAS 落盘量 | ≈185 GB（含 4 KB 放大） | 0 | — |

### 根因：NFS 上 6,400 万次小写

第一次运行的进程 I/O 计数器（`/proc/<pid>/io`）：

```
wchar        4,297,664,989     逻辑写入 4.30 GB
syscw           39,231,782     写系统调用 3,923 万次
write_bytes  115,336,081,408   落盘 115.3 GB
```

| 推算 | 值 |
| --- | --- |
| 平均每次 `write()` | 4,297,664,989 ÷ 39,231,782 = **109.5 B** |
| 写放大 | 115,336,081,408 ÷ 4,297,664,989 = **26.8 ×** |
| 稳态小写速率 | 2,921 次/秒 |
| 按 4 KB 块折算 | 2,921 × 4 KB = 11.7 MB/s（实测 10.0 MB/s） |

`read_saif -out_file` 逐行无缓冲写出，NFS 的最小分配块 4 KB，因此每个 110 字节的写
占满一个块。瓶颈是**每秒约 2,900 次的往返延迟**，不是 CPU（占用 3.6 %）、不是 NAS 带宽、
也不是内存（RSS 2.8 GB 稳定）。

`read_saif` 的帮助文字确认省略该选项时信息不落盘：

```
-out_file <arg> - (Optional) The name of an output file where unmatched nets and
other messages are reported. ... If the -out_file option is not specified, the
information is not saved to a file.
```

### 已落地的改动（本目录对应的提交）

`read_saif` 的 `-out_file` 改为按需启用：

```tcl
    set saif_args [list -strip_path tb_bw/core]
    if {[info exists ::env(BW_SAIF_MATCH)] && $::env(BW_SAIF_MATCH) ne ""} {
        lappend saif_args -out_file $::env(BW_SAIF_MATCH)
    }
    eval read_saif $saif_args core.saif
```

`power.tcl` 的检查条件：Tcl `info complete` = 1；三种环境变量状态下构造出的命令均已验证：

| `BW_SAIF_MATCH` | 生成的命令 |
| --- | --- |
| 未设置 | `read_saif -strip_path tb_bw/core core.saif` |
| `saif_match.rpt` | `read_saif -strip_path tb_bw/core -out_file saif_match.rpt core.saif` |
| 空字符串 | `read_saif -strip_path tb_bw/core core.saif` |

---

## 三、`-all` 不能绕过阻断点

尝试过的替代写法（已回退，未提交）：

```tcl
report_switching_activity -all -file switching.rpt
```

日志确认该行确实被执行，但 2018.3 仍报同一错误：

```
#     if {[llength [info commands report_switching_activity]]} {report_switching_activity -all -file switching.rpt}
INFO: [Power 33-26] Design nets matched = 242546 of 244528
ERROR: [Vivado 12-1004] Please provide a list of objects.
ERROR: [Common 17-39] 'report_switching_activity' failed due to earlier errors.
```

`help` 把 `-all` 描述为 "Report switching activities for all nets for the design"，
但 2018.3 的实现似乎仍要求 `-type` 或显式对象列表。

---

## 四、该命令是否必需

| 判据 | 是否已由其它产物覆盖 |
| --- | --- |
| 活动回注是否生效 | ✅ `power.log` 的 `Design nets matched = 242546 of 244528` |
| 层次功耗分解 | ✅ `power_hier.rpt`（紧随其后生成） |
| 总动态功耗 | ✅ `power.rpt` 的 `Dynamic (W)` |
| 逐网络活动率明细 | ❌ 仅 `switching.rpt` 提供 |

论文取数只依赖前三项，`switching.rpt` 属于人工排查用的明细。

---

## 五、待决方案（均未落地）

| 方案 | 改动 | 影响 |
| --- | --- | --- |
| **B** | 删除该行 | 最简；失去逐网络活动明细 |
| **C** | `catch {report_switching_activity -all -file switching.rpt}` | 保留尝试但失败不中断；会掩盖真实错误 |
| **D** | 传显式对象，如 `report_switching_activity -file switching.rpt [get_nets]` | 保留原意图；输出量约 20 MB，需实测 |

当前仓库内该行**保持原样**，并在上方加了注释指向本文件，使缺陷可见而非被静默吞掉。

---

## 六、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `e90e26b`（工作区另有 `power.tcl` / `README.md` 未提交改动） |
| 冻结 DCP | `build/frozen-66a39ff/v2_gemm_core_routed.dcp`，SHA256 `a7db1f1f921857d55310e8eab7badaed57d4365f04dfe56b25b913bc9edee920` |
| `route_revision` | `66a39ff` |
| 顶点 / 配置 | `v2_gemm_core`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2`，5.000 ns |
| 工作负载 | 2 tile，16 GB/s，dense issues 5,760 / skip issues 2,880，k=720 |
| 工具 | Vivado/XSim 2018.3 build 2405991；VCS `P-2019.06-SP2-9` |
| 主机 | `gpupro6000c`，`/home/lfwang` 为 isilon NFS，300 G 配额 |

dense 两 tile 计数（RTL 与门级逐项一致）：

```
280 7657 5760 5840 312 1224 1 1185 39 1440
```

---

## 七、文件清单

| 文件 | 内容 |
| --- | --- |
| `run1_failure.log` | 第一次运行失败现场（含 5 h 25 min 的 `read_saif` 计时） |
| `run2_failure.log` | 第二次运行失败现场（含 6 min 47 s 的 `read_saif` 计时） |
| `dense_gate.log` | dense 门级回放完整日志，末行 `BW_PASS` |
| `dense_metrics.txt` | dense 两 tile 计数 |
| `inputs.json` | 冻结 DCP 与向量哈希、tiles/issues/gbps、作用域 |
| `freeze.json` | `freeze-core` 清单，含三文件 SHA256 |

---

## 八、复现命令

```bash
cd /home/lfwang/lrn/chipds
source /home/lfwang/tools/Xilinx/Vivado/2018.3/settings64.sh

python3 v2/sim/soft16/measure.py freeze-core \
  build/soft16-core-66a39ff/v2_gemm_core_routed.dcp build/frozen-66a39ff

python3 v2/sim/soft16/measure.py power2 \
  build/soft16-l64-bw build/power2-bare-66a39ff \
  --bare-dcp build/frozen-66a39ff/v2_gemm_core_routed.dcp
```

`power2` 会在 `dense` 阶段的门级回放通过、SAIF 注解成功后，
在 `report_switching_activity` 处抛出 `RuntimeError: command failed (1)`。

### 绕过阻断点以取得功耗值（手工，未纳入脚本）

复用已生成的 `core.saif` 与 `gate.log`，跳出门级仿真：

```bash
cd build/power2-bare-66a39ff/dense
source /home/lfwang/tools/Xilinx/Vivado/2018.3/settings64.sh
# 临时脚本：去掉 report_switching_activity 一行后执行 report 分支
vivado -mode batch -source <power.tcl 副本> \
  -tclargs report ../../frozen-66a39ff/v2_gemm_core_routed.dcp
```

预计 7–12 分钟（`read_saif` 6 min 50 s + `report_power` 与层次报告）。
