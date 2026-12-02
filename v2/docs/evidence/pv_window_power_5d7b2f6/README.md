# PV 窗口回放首测：RTL 通过、`first_load` 1.102 W，`early_refill` 首拍 mismatch 中断（`5d7b2f6`，负结果）

> 记录时间：2026-12-02 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`5d7b2f6`** `feat/v2-minimal-sparse-gemm`（`job.json` 的 flow 哈希与之对应）
> 脚本：`v2/sim/soft16/pv_window_replay.py run`，DCP 为 `build/gate-registered-snapshot-a6c094b/v2_resident_registered_routed.dcp`
> 前序：[`registered_window_200m_a6c094b`](../registered_window_200m_a6c094b/README.md)（该 DCP 的 200 MHz 板级收敛）

---

## 结论先行

**RTL 吞吐阶段完整通过并复现已发布数字；门级功耗阶段在第二个窗口 `early_refill` 于首个输出拍命中 golden 记分板 mismatch，流程中断，`energy.json` 未生成。**

| 阶段 | 结果 |
| --- | --- |
| RTL 21 tile 回放（VCS） | **PASS：5,737 拍 / 151.94 GOPS**，与脚本参考值逐位一致 |
| 门级网表导出（Vivado） | 完成：`open_checkpoint` 46 s，`core.v` 84 MB（未入库） |
| **`first_load` 窗口** | **通过：1.102 W 核动态功率**（SAIF 注解 97 % 网络） |
| **`early_refill` 窗口** | **失败：`Fatal: mismatch tile=0 plane=0 beat=0`**（t = 4,747.5 ns，cycle ≈ 950） |
| 其余 5 个窗口 | **未运行**（`early_resident` / `refill` / `resident` / `middle_group` / `full`） |
| `power/energy.json` | **未生成**——`sampled_full_trace_estimate` 与 `long_gops_per_w_at_resident_reference` 均不可用 |
| 脚本退出码 | **1**（03:34:21） |

**引用限制（必须随数字标注）**：
- `1.102 W` 是**单个 532 拍纯装载窗**的 `u_dut` 动态功率，无计算、无排出活动，**不能外推**到整条轨迹；
  整窗加权的 `sampled_full_trace_estimate` 本轮不存在。
- 功率报告基于布线后功能网表 + SAIF 注解（`Design Nets Matched 97 %`，266,272/274,581），
  仅含 `u_dut` 动态项；器件静态 0.355 W、顶层与板级 DDR 不在内。
- 5 ns 仅为周期换算；该 DCP 的时序结论见前序目录，本目录不含新时序数据。

---

## 一、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `5d7b2f6`（`job.json` 记录 checkpoint / replay / 5 个流程文件的 SHA256） |
| DCP | `build/gate-registered-snapshot-a6c094b/v2_resident_registered_routed.dcp`（`d31b972b…`，即板级收敛那一份） |
| 输入 | `profile_proxy`：seed 423/424/425，逐平面 `pack_zero_rate` = 0.4802 / 0.9446 / 1.0 / 1.0 |
| 工作负载 | 3 个单头 PV，21 tile，`ops = 4,358,400` |
| 时钟 / 带宽 | 5 ns；16 GB/s |
| 工具 | VCS P-2019.06-SP2-9（RTL）；Vivado 2018.3 + XSim（门级） |
| 墙钟 | 01:26:02 → 03:34:21（**2 h 08 min**）：RTL 8 s、网表导出 ~1 min、`first_load` 门级 ~60 min + 功耗报告 ~9 min、`early_refill` 门级 58 min 后失败 |
| 磁盘副产品 | 失败窗遗留 `core.saif` **5.88 GB**、`pv_gate.wdb` 227 MB（均在 `build/`，未入库） |

RTL 输入指纹（`replay.json`）：`act.mem d2dc43c9…`、`resident.mem 861cd506…`、`plane.mem c0e68514…`。

---

## 二、RTL 阶段：通过

`rtl/rtl.log` 结尾：

```
OVERLAP compute_drain=2220 load_both=438 blocked_snapshot=934 stalled=0
BW_PASS
$finish at simulation time 30100000
```

| 项 | 值 |
| --- | ---: |
| cycles | **5,737** |
| GOPS | **151.94** |
| issues / beats | 2,742 / 2,688 |
| compute / drain / 重叠 | 4,148 / 3,276 / 2,220 |
| load_only / control | 532 / 1 |
| IA / W 写入 | 848 / 653 |

七个窗口按 `windows.csv` 切分（`first_load` 532 拍、`early_refill` 532、`early_resident` 729、
`refill` 755、`resident` 734、`middle_group` 1,722、`full` 5,737），
每窗带 start/end 计数器快照供门级逐项核对。RTL 侧自洽：`cycles = compute + drain − 重叠 + load + control`
= 4,148 + 3,276 − 2,220 + 532 + 1 = 5,737 ✓。

---

## 三、`first_load` 窗口：通过，1.102 W

`power/first_load/`：门级回放打出 `WINDOW_PASS`（0 issues、0 beats 的纯装载窗，SAIF 532 拍），
Vivado `report_power` 后脚本断言 `Design Nets Matched 97 % (266,272/274,581)` 通过。

| 项 | 值 | 来源 |
| --- | ---: | --- |
| **`u_dut` 动态功率** | **1.102 W** | `dynamic_w.txt` / `done.json`（`power.rpt` 分层 `u_dut` 行） |
| 器件 Total On-Chip | 1.518 W | `power.rpt` |
| 器件 Dynamic / Static | 1.163 W / 0.355 W | `power.rpt` |
| 分项 | Clocks 0.536、Signals 0.050、LUT as Logic 0.003、DSP 0.000 | `power.rpt` |

时钟主导（0.536 / 1.163 ≈ 46 % 器件动态），符合纯装载窗几乎没有数据翻转的预期。
`activity_{bram,drain,pe}.rpt` 三份翻转率报告齐全。

**这是本轮唯一有效的功耗数字，且只能代表「装载期」**。

---

## 四、`early_refill` 窗口：首拍 mismatch（失败根因）

`power/early_refill/gate.log`（第 5905–5909 行）：

```
SAIF … run begin duration_ns=2660 scopes=1253131 objects=3747467
## run $duration ns
Fatal: mismatch tile=0 plane=0 beat=0
Time: 4747500 ps  Iteration: 0  Process: /tb_bw/Always86_498127
$finish called at time : 4747500 ps : File "tb_stream.sv" Line 146
```

事实链：

| 结论 | 证据 |
| --- | --- |
| 失败点是 **golden 记分板在首个输出拍的比对**，不是 SAIF 或功耗报告 | `$fatal(1,"mismatch tile=%0d plane=%0d beat=%0d")`（`tb_stream.sv` 143–146 行）在 `out_valid && sink_ready` 分支内 |
| 仿真在 **t = 4,747.5 ns（cycle ≈ 950）** 终止，早于窗口终点 6,720 ns（= cycle 1,344） | `$finish` 时刻；SAIF 已正常 `close_saif`（5.88 GB） |
| 报错 `Gate/RTL divergence at cycle: expected 1344, got 950` 只是**下游后果** | `activity.tcl` 的 `check_window_counters` 在仿真结束后读 `/tb_bw/cycle` |
| `first_load` 通过**不是因为门级正确，而是因为它没有输出** | 该窗 `issues=0`、`beats=0`，记分板从不触发 |
| 首个输出拍发生在 `early_refill` 窗口内（窗口起点 cycle 812） | RTL 侧首拍之前的计数与门级计数在前 138 拍一致（950 − 812 = 138，无更早的 divergence 报告） |

**与已知缺陷的关系（推断，未证实）**：该签名——门级回放在 tile 0 / plane 0 / **beat 0** 首拍
mismatch——与 AGENTS.md §5 / `soft16_power2_bg50_724f633` 记录的旧功耗夹具缺陷**同签名**
（旧缺陷最终定位为端口适配器绑定问题，当时 lane 0 ACC 差 +205）。`5d7b2f6` 重写了
`fixture.py` 与 `tb_stream.sv` 的绑定路径，本轮**未做位级审计**，不能断定同一根因；
但「`first_load` 无输出即可通过、一有输出即首拍失败」的模式与旧缺陷一致。

---

## 五、失败的影响

| 项 | 状态 |
| --- | --- |
| `early_resident` / `refill` / `resident` / `middle_group` / `full` | **未运行** |
| `energy.json`（含 `sampled_full_trace_estimate`、`long_gops_per_w_at_resident_reference`） | **未生成** |
| 「长程吞吐 ÷ 驻窗功耗」指标 | **不可用** |
| RTL 吞吐数字（5,737 拍 / 151.94 GOPS） | **不受影响**（VCS 记分板全轨迹通过） |

---

## 六、自洽校验

| 检查 | 结果 |
| --- | --- |
| RTL 周期恒等式 | 4,148 + 3,276 − 2,220 + 532 + 1 = **5,737** ✓ |
| RTL 与参考值 | 5,737 拍 / 151.94 GOPS / 2,742 issues / 2,688 beats 逐位一致 ✓ |
| `windows.csv` 覆盖 | 7 窗周期合计覆盖全轨迹（full = 5,737）✓ |
| `first_load` 门级计数核对 | `WINDOW_PASS`（0/0/0 与 RTL 端计数一致）✓ |
| SAIF 注解完整性 | `Design Nets Matched 97 %`，脚本断言通过 ✓ |
| `job.json` 流程指纹 | checkpoint / replay / 5 个流程文件 SHA256 齐全 ✓ |
| 失败非 SAIF 截断 | `close_saif` 正常结束（5.88 GB），mismatch 在 `run` 期间触发 ✓ |
| 失败非计数器核对自身 | `check_window_counters` 在 `$finish` 之后执行，950 是结果不是原因 ✓ |
| 证据副本 | 23 个文件 `cmp` 逐字节与 `build/` 一致（BAD=0）✓ |

---

## 七、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| RTL 模型本身错 | VCS 全轨迹记分板 `BW_PASS`，数字与发布值逐位一致 |
| DCP 或网表导出错 | 同一 DCP 三天前在板级实现收敛；`open_checkpoint` 后断言 `u_dut` 存在；`first_load` 用同一网表通过 |
| SAIF 采集截断导致 | mismatch 发生在 `run` 期间，SAIF 正常关闭；`first_load` 的 SAIF 注解 97 % |
| 窗口计数核对逻辑误报 | 950 vs 1,344 是 `$finish` 提前的后果；真正报错是记分板 `$fatal` |
| `first_load` 证明门级正确 | 不能——纯装载窗无输出，记分板不参与；它只证明装载通路与功耗流程可用 |
| 功耗报告管线有问题 | `report_power` / 分层 / `activity_*.rpt` 全部产出且断言通过 |

---

## 八、下一步候选（均未执行）

1. **位级定位**：比对门级 `u_dut` 输出端口与 `plane.mem` 第一行，确认失败 lane 与差异值——
   直接对齐旧缺陷的审计方法（当时用 `audit_pe7_terms.py`）。只读探针，不改仓库。
2. 若确认为绑定类根因，修 `v2/sim/soft16/fixture.py` / `tb_stream.sv`（属仓库修改，需批准）。
3. 修复后用 README 的续跑命令复用已完成的 `first_load`（`done.json` 缓存生效）：
   `pv_window_replay.py power --replay build/pv-window-200m --dcp … --out build/pv-window-200m/power`。
4. 顺手清理 `build/` 的 5.88 GB `core.saif`（复跑会重建）。

---

## 九、文件清单（23 个，3.8 MB）

| 路径 | 内容 |
| --- | --- |
| `replay.json` | 输入来源、SHA256、5737 拍轨迹与 7 窗定义（含每窗 start/end 计数器） |
| `windows.csv`、`tile_counters.csv` | 窗口表与逐 tile 计数 |
| `compile.log` | RTL 编译日志 |
| `rtl/rtl.log`、`rtl/metrics.txt` | RTL 回放原始输出（`BW_PASS`、OVERLAP 行）与 10 个计数 |
| `power/job.json` | checkpoint / replay / 流程 SHA256 指纹 |
| `power/export.log`、`power/vivado.log` | 网表导出会话（`open_checkpoint` 46 s 等） |
| `power/timing.rpt`、`power/route_status.rpt`、`power/tb.log` | 导出时的时序/布线校验与 elaborate 日志 |
| `power/first_load/*`（10 文件） | `WINDOW_PASS` 的 `gate.log`、`power.rpt`（u_dut 1.102 W）、`device_power.rpt`、`dynamic_w.txt`、`done.json`、三份 `activity_*.rpt`、`report.log`、`vivado.log` |
| `power/early_refill/gate.log` | **失败原始日志**：`Fatal: mismatch tile=0 plane=0 beat=0` @ 4,747.5 ns 与后续 divergence |

**未入库**：`core.saif`（5.88 GB）、`pv_gate.wdb`（227 MB）、`core.v`（84 MB）、`fixture.svh`、
三个 `.mem`、`simv`/`csrc`（可由 `replay.json` 的 SHA256 与第九节命令重建）。

---

## 十、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 5d7b2f6
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh

DCP=build/gate-registered-snapshot-a6c094b/v2_resident_registered_routed.dcp
python3 v2/sim/soft16/pv_window_replay.py run --dcp "$DCP" --out build/pv-window-200m
```

失败会在 `early_refill` 复现（`RUN_EXIT=1`）。RTL-only 可用
`pv_window_replay.py rtl --out <dir>`（约 10 s）。修复后从中断处续跑：

```bash
python3 v2/sim/soft16/pv_window_replay.py power --replay build/pv-window-200m \
  --dcp "$DCP" --out build/pv-window-200m/power
```
