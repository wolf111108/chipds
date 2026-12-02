# 10×128 + 128 B IA 窗口 + 双 ACC 快照的板级 200 MHz 实现：一次布线收敛（`48844ae`）

> 记录时间：2026-12-02 · 主机 `gpupro6000d` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`48844ae`** `feat/v2-sparse-gemm-10x128`（运行启动时 HEAD，见第一节）
> 脚本：`v2/scripts/run_route.sh --registered-window-snapshot build/registered-snapshot-10x128`
> 前序：[`registered_window_200m_a6c094b`](../registered_window_200m_a6c094b/README.md)（同一板级夹具、8×256 的 serial 与 snapshot 两组）

---

## 结论先行

**10×128 的板级寄存顶层（`v2_resident_registered`）在 5 ns 下一次布线即收敛：setup / hold / 脉宽失败端点全 0，100 % 布通，0 路由错误，未触发 `--postroute-opt`。**

| 指标 | 10×128 snapshot（本轮） | 8×256 snapshot（`a6c094b`） |
| --- | ---: | ---: |
| `stage.txt` | **`complete`** | `complete` |
| 脚本退出码 | **0** | 0 |
| WNS | **+0.044** | +0.005 |
| TNS / setup 失败 | 0.000 / **0** | 0.000 / 0 |
| WHS | **0.000** | 0.000 |
| THS / hold 失败 | 0.000 / **0** | 0.000 / 0 |
| WPWS / 脉宽失败 | 1.732 / **0** | 1.732 / 0 |
| 可布 / 已布通 / 路由错误 | 100,617 / 100,617 / **0** | 147,095 / 147,095 / 0 |
| DRC error | **0** | 0 |
| Slice LUTs | **51,907**（11.98 %） | 74,627（17.23 %） |
| Slice Registers | **79,631**（9.19 %） | 117,277（13.54 %） |
| Block RAM Tile | **200**（13.61 %） | 320（21.77 %） |
| DSP48E1 | **215**（5.97 %） | 340（9.44 %） |
| `drain_q` 快照寄存器 | **20,480** | 32,768 |

四条可直接引用的结论：

1. **资源 −30 % ~ −37 %，WNS 反而更宽裕**。相对 8×256 快照，LUT −22,720（−30.4 %）、
   FF −37,646（−32.1 %）、BRAM −120（−37.5 %）、DSP −125（−36.8 %）、可布网络 −46,478（−31.6 %），
   WNS 从 **+0.005 → +0.044 ns**。8×256 的 +0.005 属脆弱通过，10×128 的 +0.044 相对宽裕。
2. **快照寄存器银行本身不在关键路径上**。`matched_drain_registers = 20480`（= `P×C×16 = 10×128×16`），
   四份专项报告全 0 违例：setup 到银行 +0.279 / 从银行 +1.838，hold 到银行 +0.048 / 从银行 +0.049。
   快照的代价是**资源 + 控制分发**，不是时序。
3. **布线阶段把 hold 从 27,334 条清零**（与裸核 OOC 相反）。`place` 时 hold 失败 27,334，`phys_opt` 一轮
   **完全无效**（仍 27,334），`route` 后归 0 —— 板级真实收发寄存器让 hold 全在核内，布线器正常消化。
4. **瓶颈从「权重 BRAM 读出」移到「PE 阵列内部操作数分发」**。最差 setup 路径是
   `g_pair[2].g_pack[117].u_cluster/digit_e1_reg[2]/C → g_pair[2].g_pack[120].u_cluster/g_packed.u_product/u_mul_dsp/A[2]`，
   数据通路 3.657 ns（逻辑 0.223 / 走线 3.434，**0 逻辑级**）。而 8×256 的最差路径是权重 RAM 的
   `CLKBWRCLK → magnitude_e1_reg[8]/D`（4.377 ns）。TDM 折半后跨 pack 的 digit 分发成了新的关键路径。

**引用限制**：这是**板级寄存顶层**（`v2_resident_registered` + `vc709_registered.xdc`，真实差分时钟 H19/G18、
`u_bufg`、每端口位一对 launch/capture FF）的结果，**含夹具自身的 1,880 LUT / 6,057 FF**；与裸核 OOC 结果
**不可互换引用**。8×256 的 LUT/FF/WNS 来自 `a6c094b` 的同类板级夹具；BRAM/DSP 取自 soft16 8×256 基线
（快照不增加这两类，可直接比，但严格说不是同一次布线）。WHS 恰为 0.000 ns，属边界通过，未做重跑重复性验证。
外部 DDR 与真实 IO 时序不在本实验范围内。

---

## 一、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `48844ae`（`feat/v2-sparse-gemm-10x128`；HEAD 在运行启动时即为此提交，本轮之后追加的 `a297adc` 只加了证据目录、未改 RTL） |
| 顶层 | `v2_resident_registered` |
| generics | `P=10 C=128 K_MAX=768 ROW_DRAIN_LANES=64 IA_WINDOW_WRITE=1` |
| 宏定义 | `V2_SOFT16_PLANE V2_ACC_SNAPSHOT` |
| 约束 | `vc709_registered.xdc`（`sys_clk_p/n` H19/G18，`create_clock` 5.000 ns，uncertainty 0.200） |
| 器件 / 速度档 | `xc7vx690tffg1761-2` / -2 PRODUCTION 1.11 |
| 工具 | Vivado v2018.3（lin64）Build 2405991 |
| 主机 / 墙钟 | `gpupro6000d`，`17:21:59 → 17:35:40`（**约 13 min 41 s**，含 synth → place → phys_opt → route） |
| 退出码 | **0** |

### 资源利用（`routed_util.rpt`，Routed）

| 资源 | 用量 | 可用 | 占用率 |
| --- | ---: | ---: | ---: |
| Slice LUTs | 51,907 | 433,200 | 11.98 % |
| └ LUT as Logic | 48,259 | 433,200 | 11.14 % |
| └ LUT as Memory | 3,648 | 174,200 | 2.09 %（Dist RAM 3,072 + SRL 576） |
| Slice Registers | 79,631 | 866,400 | 9.19 % |
| Block RAM Tile | 200 | 1,470 | 13.61 %（RAMB36×192 + RAMB18×16） |
| DSP48E1 | 215 | 3,600 | 5.97 % |
| F7 / F8 Muxes | 86 / 40 | 216,600 / 108,300 | 0.04 % |

### 分层资源（`routed_hierarchy.rpt`）

| 实例 | LUT | FF | RAMB36/18 | DSP |
| --- | ---: | ---: | ---: | ---: |
| `v2_resident_registered`（顶层） | 51,907 | 79,631 | 192 / 16 | 215 |
| └ 夹具自身（顶层 − `u_dut`） | 1,880 | 6,057 | 0 | 0 |
| └ `u_dut`（`v2_gemm_core`） | 50,027 | 73,574 | 192 / 16 | 215 |
| 　 ├ `u_v2_pe_array` | 37,524 | 60,588 | 0 | 215 |
| 　 ├ `g_row_drain.u_row_drain` | 11,110 | 11,557 | 0 | 0 |
| 　 └ `u_mm_tile_frontend` | 1,393 | 1,422 | 192 / 16 | 0 |

---

## 二、时序演进（各阶段 WNS / hold 失败端点）

| 阶段 | WNS | hold 失败端点 |
| --- | ---: | ---: |
| `opt_design` | +0.741 | 149,491 |
| `place_design` | +0.044 | 27,334 |
| `phys_opt_design` | +0.044 | 27,334（**未改善**） |
| **`route_design`** | **+0.044** | **0** |

`phys_opt_design` 这一轮对 hold 完全无效（27,334 → 27,334），与 AGENTS.md §7.7 记录的
「`ExploreWithHoldFix` 只处理内部 hold、对输入 hold 无效」的经验一致；真正把 hold 清零的是布线器。

### 最差 setup 路径

```
Slack (MET) : 0.044 ns
  Source:      u_dut/u_v2_pe_array/g_pair[2].g_pack[117].u_cluster/digit_e1_reg[2]/C
  Destination: u_dut/u_v2_pe_array/g_pair[2].g_pack[120].u_cluster/g_packed.u_product/u_mul_dsp/A[2]
  Path Group:  core_clk
  Requirement: 5.000 ns
  Data Path:   3.657 ns (logic 0.223 ns 6.098%  route 3.434 ns 93.902%)
  Logic Levels: 0
  Skew:        0.310 ns (DCD 5.004 - SCD 4.999 + CPR 0.305)
```

0 逻辑级、93.9 % 走线，是典型的**布局决定的信号分发**问题，不是逻辑深度问题。

### 快照寄存器银行（`snapshot_*_bank.rpt` + `snapshot_bank.txt`）

| 报告 | 最差 slack | 违例 |
| --- | ---: | ---: |
| `snapshot_setup_to_bank` | +0.279 ns | 0 |
| `snapshot_setup_from_bank` | +1.838 ns | 0 |
| `snapshot_hold_to_bank` | +0.048 ns | 0 |
| `snapshot_hold_from_bank` | +0.049 ns | 0 |
| `matched_drain_registers` | 20,480（= P×C×16） | — |

### DRC（`routed_drc.rpt`）

| 规则 | 级别 | 条数 |
| --- | --- | ---: |
| CFGBVS-1 | Warning | 1（缺 CFGBVS/CONFIG_VOLTAGE 属性，板级常态） |
| DPIP-1 | Warning | 430（DSP 输入流水建议） |
| AVAL-4 | Advisory | 215（DSP DREG/ADREG 连接建议） |
| **error** | — | **0** |

---

## 三、与 8×256 快照基线的对照

| 项 | 8×256 快照（`a6c094b`） | 10×128 快照（本轮） | 变化 |
| --- | ---: | ---: | ---: |
| Slice LUT | 74,627 | 51,907 | **−22,720（−30.4 %）** |
| Slice FF | 117,277 | 79,631 | **−37,646（−32.1 %）** |
| `drain_q` 寄存器 | 32,768 | 20,480 | **−12,288（−37.5 %）** |
| Block RAM Tile | 320 | 200 | **−120（−37.5 %）** |
| DSP48E1 | 340 | 215 | **−125（−36.8 %）** |
| 可布网络 | 147,095 | 100,617 | **−46,478（−31.6 %）** |
| WNS | +0.005 | **+0.044** | **+0.039 ns** |

下降比例与 PE 数 `2048 → 1280`（−37.5 %）一致：DSP 打包乘法、权重 RAM、快照 `drain_q`
都随 P×C 线性缩放。器件占用率极低（LUT 12 % / FF 9 % / DSP 6 %），**资源不是限制**；
要提速应针对第二节那条 3.657 ns 的 PE 内部分发通路（例如调整 pack 间布局或加流水级）。

---

## 四、已排除的怀疑

| 怀疑 | 结论 |
| --- | --- |
| 时序未收敛 / 布线失败 | **排除**。`stage.txt=complete`，退出码 0，100,617/100,617 布通，0 路由错误 |
| 快照寄存器银行拖垮时序 | **排除**。四份快照银行报告全 0 违例，`matched_drain_registers=20480` 匹配 |
| `phys_opt` 能修 hold | **排除**。27,334 条 hold 一轮后仍是 27,334，真正清零靠布线器 |
| DRC 有 error | **排除**。仅 1 Warning + 430 DPIP + 215 Advisory，0 error |
| 与 8×256 不可比（不同夹具/器件） | **不成立**。同一 `v2_resident_registered` 顶层、同一器件、同一约束文件，仅 generics 的 P/C 不同 |

---

## 五、文件清单

| 路径 | 内容 |
| --- | --- |
| [`summary.csv`](summary.csv) | `p,c,k_max,period_ns,dsp48e1_synth,full_nets,route_errors,wns,tns,setup_failing,whs,ths,hold_failing,wpws,pulse_failing` |
| [`config.txt`](config.txt) | 运行参数快照（generics / 宏 / 文件清单） |
| [`stage.txt`](stage.txt) | 最终阶段 `complete` |
| [`routed_util.rpt`](routed_util.rpt) | 资源利用（LUT/FF/BRAM/DSP） |
| [`routed_hierarchy.rpt`](routed_hierarchy.rpt) | 分层资源 |
| [`routed_timing.rpt`](routed_timing.rpt) | 时序汇总（WNS/WHS/WPWS） |
| [`opt_timing.rpt`](opt_timing.rpt)、[`placed_timing.rpt`](placed_timing.rpt)、[`physopt_timing.rpt`](physopt_timing.rpt) | 各阶段时序演进 |
| [`routed_{setup,hold}_{input,internal,output,through}.rpt`](routed_setup_internal.rpt) | 八份分方向时序报告，全 0 违例 |
| [`routed_setup_endpoints.tsv`](routed_setup_endpoints.tsv) | 失败 setup 端点（仅表头） |
| [`snapshot_{setup,hold}_{to,from}_bank.rpt`](snapshot_setup_to_bank.rpt) | 快照银行四向报告 |
| [`snapshot_bank.txt`](snapshot_bank.txt) | `matched_drain_registers=20480` |
| [`route_status.rpt`](route_status.rpt) | 布线状态（100,617/100,617） |
| [`routed_drc.rpt`](routed_drc.rpt)、[`routed_fanout.rpt`](routed_fanout.rpt)、[`placed_congestion.rpt`](placed_congestion.rpt) | DRC / 高扇出 / 拥塞 |
| [`vc709_registered.xdc`](vc709_registered.xdc) | 板级约束（真实差分时钟） |

**未提交**（按仓库约定）：`v2_resident_registered_physopt.dcp`（40 MB）、
`v2_resident_registered_routed.dcp`（50 MB）、`vivado.log`、`vivado.jou`、`.Xil/`。
它们全部可由 `config.txt` + 本节命令重新生成。

### 复现命令

```bash
cd /home/lfwang/lrn/chipds_new
git switch feat/v2-sparse-gemm-10x128
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh
bash v2/scripts/run_route.sh --registered-window-snapshot build/registered-snapshot-10x128
```

---

## 六、字节级校验

整理进本目录的报告均从 `build/registered-snapshot-10x128/` **原样复制**，未改写。
复制后逐文件 `cmp`：

```
OK=31  BAD=0
```

`.rpt` / `.csv` / `.txt` / `.xdc` 均未重新格式化，可直接与 `build/` 下的对应文件对照。
