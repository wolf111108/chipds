# 两 tile BG50 门级功耗回放：首个输出拍低 16 位相差 205（`724f633`）

EN: Raw results for the two-tile BG50 registered power replay. The bounded SAIF
    registration works and the gate-level run completes end to end, but the
    scoreboard stops at the first output beat: the core output port already
    carries -422 while the reference is -627. `power.csv` was not produced. A
    separate netlist defect leaves six accumulator bits of that port undriven.
CN: 两 tile BG50 寄存器夹具功耗回放的原始结果。分块 SAIF 注册已经生效，门级仿真
    可以完整跑完，但 scoreboard 在第一个输出拍就失败：核输出端口本身已经是
    −422，而参考值是 −627。`power.csv` 未生成。另有一处独立的网表缺陷，使该端口
    上 6 个累加器位悬空。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 2 tile RTL 回放（dense / skip） | **双双 PASS**，issues 5,760 / 2,880 |
| 与已发布 BG50 前缀比对 | **一致**（`plane.mem` 前 256 行逐字节相同） |
| 门级网表导出 | **成功**，`core.v` 68,743,520 B，113,385 / 113,385 布通，0 路由错误 |
| 分块 SAIF 注册 | **成功**，1,093,208 scope / 3,189,398 对象，无长尾卡顿 |
| `core.saif` | **5,955,976,571 B**，非空写出 |
| 门级 scoreboard | **失败**：`cycle=2242`，`tile=0 plane=0 beat=0` |
| 首个输出拍 TB 读数 | `out_acc_vec[31:0]` = `0xFFFFFE5A`（**−422**）、`out_fp32_vec[31:0]` = `0xC3D30000`（**−422.0**） |
| 同拍核端口读数 | 低 16 位同为 `0xFE5A`，`out_fp32_vec` 同为 `0xC3D30000`，`[21:16]` 为 `z` |
| 参考值 | `0xFFFFFD8D`（**−627**）、`0xC41CC000`（**−627.0**） |
| 主要偏差 | 低 16 位数值差 **+205**，已出现在核端口之前 |
| 独立缺陷 | 网表使 `out_acc_vec[21:16]` 悬空（`NLW_u_dut_out_acc_vec_UNCONNECTED`） |
| `power.csv` | **未生成** |

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@724f633` |
| 输入回放 | `build/soft16-l64-bw`（`a4d9244` 的 560 tile BG50 扫描目录） |
| 检查点 | `build/soft16-l64-route/v2_resident_registered_routed.dcp` |
| DCP SHA256 | `6fd0915af23a1b0c971dc50fa9c5e87dd498dcf95ec6fc1925e928e89ec17f38` |
| 配置断言 | `top=v2_resident_registered`，`acc_placement=soft16`，`P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64` |
| 派生参数 | BG50、seed 42，`achieved_skip_fraction=0.5`，2 tile，16 GB/s |
| 仿真器 / 工具 | VCS P-2019.06-SP2-9；Vivado v2018.3 (lin64) build 2405991 |
| SAIF 窗口 | `BW_SAIF_START_NS=1400`，`BW_SAIF_DURATION_NS=36885`，scope `u_dut` |
| 主机 | gpupro6000c |

命令：

```bash
source /usr/share/Modules/init/bash && module load synopsys/vcs/P-2019.06-SP2-9
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh
python3 v2/sim/soft16/measure.py power2 \
  build/soft16-l64-bw build/power2-bg50 \
  --registered-dcp build/soft16-l64-route/v2_resident_registered_routed.dcp
```

## 通过的阶段

2 tile 的 RTL 回放两种模式都过，`metrics.txt` 为
`start end issues compute drain load control lc ld writes`：

| 模式 | `metrics.txt` | 窗口周期 | issues | 结论 |
| --- | --- | ---: | ---: | --- |
| dense | `280 7657 5760 5840 312 1224 1 1185 39 1440` | 7,377 | 5,760 | `BW_PASS` |
| skip | `280 4815 2880 2998 312 1224 1 1146 78 1440` | 4,535 | 2,880 | `BW_PASS` |

`writes=1440` 等于 `2 × 720`，`compute+drain+load+control = 7657−280` 对两种模式都成立。
门级侧 `rtl_metrics.txt` 与 dense 逐字段相同，SAIF 窗口
`5 × (7657 − 280) = 36,885 ns` 与之吻合，说明**窗口参数没有错**。

`724f633` 的分块 SAIF 注册把原来"一次 `get_objects -r` 卡死三小时"的问题解掉了：
逐 scope 枚举 1,093,208 个 scope、3,189,398 个对象，每 20,000 个对象 `log_saif`
一次（`saif_summary.txt`），`close_saif` 写出 5.96 GB 后正常返回。

## 失败的阶段

```
REPLAY cycle=512  loaded=0 computed=0 drained=0 issues=0   beats=0
REPLAY cycle=1024 loaded=0 computed=0 drained=0 issues=0   beats=0
REPLAY cycle=1536 loaded=1 computed=0 drained=0 issues=27  beats=0
REPLAY cycle=2048 loaded=1 computed=0 drained=0 issues=539 beats=0
Fatal: mismatch tile=0 plane=0 beat=0
Time: 11207500 ps   File: v2/sim/soft16/tb_stream.sv Line 88
```

`tb_stream.sv:88` 是 `if (out_valid)` 里的比对分支；绝对周期约 2,242，即 `out_valid`
第一次有效的那个拍，`beats=0` 说明此前没有任何输出拍通过。`dense` 失败后
`set -e` 直接终止，`skip` 未开始，所以只有 `dense/` 目录。

### 首个输出拍的取值

三支只读探针复用同一个 `bw_gate` 快照（不重编测试平台、不开 SAIF），都在
`run 11207 ns`（失败边沿前 0.5 ns）停住：

| 探针 | 脚本 | 读出的内容 |
| --- | --- | --- |
| 拍定位 | `probe_first_beat.tcl` | `out_valid=1`、`out_row=7`、`out_col=0`、`beats=0` |
| lane 0 两路 | `probe_lane0_pair.tcl` | ACC `0xFFFFFE5A`，FP32 `0xC3D30000` |
| 核端口对照 | `probe_core_vs_tb.tcl` | 核端口低 16 位 `0xFE5A`、FP32 `0xC3D30000`、`[21:16]` 为 `z` |

`get_value -radix bin` 对 2,048 位对象有 512 字符截断（返回长度 515，末尾追加
`...`），所以探针一律**逐位读取** 32 个单 bit 路径，不用 `string range` 取低位。

`out_row` / `out_col` / `out_lane_mask` / `out_last` 全部与期望一致，偏差只在数据上：

| | 期望（`plane.mem` 第 1 行） | 实测 |
| --- | --- | --- |
| ACC lane 0 | `0xFFFFFD8D` = **−627** | `0xFFFFFE5A` = **−422** |
| FP32 lane 0 | `0xC41CC000` = **−627.0** | `0xC3D30000` = **−422.0** |

`0xC41CC000`：指数 `0x88` = 136 → 2⁸ = 256，尾数 `0x1.1CC000` = 1.224609，
256 × 1.224609 = 627.0。`0xC3D30000`：指数 `0x87` = 135 → 256，
尾数 `0x1.530000` = 1.648437，256 × 1.648437 = 422.0。

核端口与 TB 侧逐位相同，夹具忠实传递了这个值；`fixture.svh` 的 `out_acc_vec` /
`out_fp32_vec` / `flags` 映射也都是完整唯一的（2,048 / 2,048 / 65 行，无重复无缺位）。
因此 **+205 的偏差发生在核输出端口之前**，不在夹具，也不在观测链。

### 第二个、独立的缺陷：端口上 6 个累加器位悬空

解析 `core.v` 里全部 2,048 个 `capture_q_reg[out_acc][N]` 实例
（完整表见 `ff_map_mismatch.tsv`），2,042 个正常、6 个错位：

| FF 实例 | `.D` 实际连接 | `.Q` |
| --- | --- | --- |
| `capture_q_reg[out_acc][16]` | `result[out_acc][22]` | `capture_q[out_acc][16]` |
| `capture_q_reg[out_acc][17]` | `result[out_acc][23]` | `capture_q[out_acc][17]` |
| `capture_q_reg[out_acc][18]` | `result[out_acc][24]` | `capture_q[out_acc][18]` |
| `capture_q_reg[out_acc][19]` | `result[out_acc][25]` | `capture_q[out_acc][19]` |
| `capture_q_reg[out_acc][20]` | `result[out_acc][26]` | `capture_q[out_acc][20]` |
| `capture_q_reg[out_acc][21]` | `result[out_acc][27]` | `capture_q[out_acc][21]` |

六个 `D` 一律 **+6**，`Q` 的索引与实例名一致。网表顶层因此把核端口这 6 位标成未连接：

```
wire [21:16]NLW_u_dut_out_acc_vec_UNCONNECTED;
```

`fixture.py` 按 `.D` 采样（源码注释：*"The D pin exposes the handshake in the same
cycle as the RTL TB"*），对这 6 位取到的是 `result[out_acc][22..27]`，所以 TB 侧不会读到
`z`；直接读核端口时才看到 `zzzzzz`。

这一缺陷只污染 `[21:16]` 的观测。首拍期望 `0xFFFFFD8D` 的 `[23:16]` 本身就是 `0xFF`
（`0xFFFFFD8D` 分段为 `[31:24]=FF`、`[23:16]=FF`、`[15:8]=FD`、`[7:0]=8D`）；镜像后这 6 位
取的是 bit 22..27，全为 `1`，所以仍是 `0xFF`，表面上“对上了”。它**不能**解释低 16 位的
+205，两个缺陷相互独立。

`0xFFFFFD8D` 是 16 位有符号 −627 扩到 32 位的结果，`[31:16]` 两位组都复制 bit 15。
综合后部分内部符号扩展线悬空、下游从其他等价符号位取值，与这种实现相容；因此能确认的
功能偏差只有一条：**核输出低 16 位与 golden 相差 205，FP32 也对应这个错误数值**。

### 已排除的怀疑

| 怀疑 | 结论 |
| --- | --- |
| `fixture.svh` 漏映射 | **否**：`out_acc_vec` 2,048 位、`out_fp32_vec` 2,048 位、`flags` 65 位全部唯一且无缺失（`lines == unique == width`，`dup=0 missing=0`） |
| 夹具传递错 | **否**：核端口与 TB 侧低 16 位同为 `0xFE5A`，FP32 同为 `0xC3D30000` |
| 窗口参数错 | **否**：`duration_ns=36885` 与 RTL `metrics.txt` 的 `5×(7657−280)` 一致 |
| SAIF 注册卡死 | **否**：`724f633` 的分块枚举已生效，5.96 GB SAIF 正常写出 |
| RTL 结果错 | **否**：2 tile dense / skip 的 RTL 回放均 `BW_PASS`，且与发布版前缀一致 |
| 未初始化（GSR） | **否**：`[31:22]`、低 16 位与全部 `out_fp32_vec` 都是确定值，不是全 `x` |
| 高阻导致数值错 | **否**：悬空只在 `[21:16]`，而 +205 落在低 16 位 |

## 更正记录

本次提交前，本文件曾把首拍失败归因于“6 个 FF 的 `.D` 引脚偏移导致读到 `z`”。
该结论**已撤销**，原因是当时那份字段级诊断副本在 `xvlog` 时漏掉了
`-d BW_REGISTERED_FIXTURE`，于是 `tb_stream.sv` 走进了 `else` 分支：

```systemverilog
`ifdef BW_REGISTERED_FIXTURE
    `include "fixture.svh"          // core = v2_resident_registered
`else
    v2_gemm_core core(...);          // 裸门级核，默认参数
`endif
```

即实际例化的是裸 `v2_gemm_core`，绕过了整个夹具。它当时报出的
`exp=...fffffd8d` / `act=...ffZzfd8d`（低 16 位“正确”、`[23:16]` 为 `z`）是
**旁路路径的读数**，不能用来判定夹具链路。同一错误后来在
`xelab` 上暴露过：

```
ERROR: [VRFC 10-2991] 'capture_q_reg[out_acc][16]' is not declared under prefix 'core'
```

那句报错的含义是“层次名不存在”，不是“信号为 z”。补上
`-i <out> -d BW_REGISTERED_FIXTURE` 后重跑，才得到本文上半部分的读数。

需要说明的是，旁路那次跑的是裸 `v2_gemm_core`（不经 `capture_q` 采样点），
与成品夹具不是同一条观测链，因此它的低 16 位读数与本节的 `0xFE5A` 不可直接互证；
**本文一律以补正后的三支探针为准**。

仍成立的部分：`.D` 引脚偏移 +6 是网表事实，并已由
`wire [21:16]NLW_u_dut_out_acc_vec_UNCONNECTED;` 独立佐证；它只影响 `[21:16]`。

## 下一步

下一支探针读 **tile 0、plane 0 compute 完成后、channel 0 第一次 `row_shift` 生效之前**
的 `PE[row 7, channel 0]` 16 位累加值：

| 读数 | 下一步 |
| --- | --- |
| `0xFD8D`（−627） | 查 drain 的选行、选通道与 FIFO |
| `0xFE5A`（−422） | 查该 PE 实际收到的操作数与累加使能，输入侧夹具也入范围 |

注意两个采样时刻不同：读最终输出用 `out_valid` 首拍，读 PE 累加值必须赶在第一次
drain 移位之前；到第 2,242 拍时第 7 行已经开始排出，用它与 −627 比较会引入新误判。

## 已知代价

即使 scoreboard 修好，`read_saif` 解析这份 **5.96 GB** SAIF 仍可能耗时数十分钟到
数小时。若两 tile 的目的只是取一个稳态动态功耗，可把 `BW_SAIF_DURATION_NS`
由整段 7,377 拍缩到数百拍（该值已由 `power.sh` 从环境变量读取，不需改代码）。

## 文件清单

| 文件 | 内容 |
| --- | --- |
| `console_power2.log` | `measure.py power2` 的完整控制台输出（含 traceback） |
| `console_diagnostic.log` | 字段级诊断的 `REPLAY` / `DBG` / `Fatal` 行 |
| `rtl_compile.log` | VCS 编译两 tile 回放 |
| `rtl_dense.log` / `rtl_skip.log` | 两 tile RTL 回放，均以 `BW_PASS` 结束 |
| `rtl_dense_metrics.txt` / `rtl_skip_metrics.txt` | 对应 `metrics.txt` 原文 |
| `gate_dense.log` | 门级 xsim 日志（含分块 SAIF 枚举轨迹） |
| `power_dense.log` | `power.sh` 完整输出（`xvlog` / `xelab` / `xsim`） |
| `activity.tcl` | `724f633` 生成的分块注册脚本 |
| `saif_summary.txt` | SAIF 注册规模与 `close_saif` 字节数 |
| `fixture.svh` | `fixture.py` 生成的端口适配器 |
| `ff_map_mismatch.tsv` | 2,048 个 `capture_q_reg[out_acc]` 实例的 D/Q 索引核对结果 |
| `probe_first_beat.tcl` / `.log` | 在 `run 11207 ns` 定位首个有效输出拍 |
| `probe_lane0_pair.tcl` / `.log` | 同一拍逐位读 lane 0 的 ACC 与 FP32 |
| `probe_core_vs_tb.tcl` / `.log` | 同一拍对照核端口与 TB 侧向量 |
| `probe2.tcl` / `.log` | 边沿前逐位读 FF 的 `.D` / `.Q`（bit 14–24） |
| `export_inputs.json` | DCP 与回放文件的 SHA256 |
| `route_status.rpt` | 布通状态（113,385 / 113,385，0 错误） |
| `export_timing.rpt` | 导出阶段的时序报告 |

未归档：`core.v`（68.7 MB 门级网表）与 `core.saif`（5.96 GB）体积过大，
可由 `measure.py power2` 与上面的 DCP SHA256 重新生成。
