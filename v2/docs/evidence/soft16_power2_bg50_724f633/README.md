# 两 tile BG50 门级功耗回放：适配器读到 6 个错位的 D 引脚（`724f633`）

EN: Raw results for the two-tile BG50 registered power replay. The bounded SAIF
    registration works and the gate-level run completes end to end, but the
    scoreboard stops at the first output beat because six
    `capture_q_reg[out_acc]` flip-flops in the exported netlist drive their `D`
    pin from the wrong bit. `power.csv` was not produced.
CN: 两 tile BG50 寄存器夹具功耗回放的原始结果。分块 SAIF 注册已经生效，门级仿真
    可以完整跑完，但 scoreboard 在第一个输出拍就失败：导出网表里有 6 个
    `capture_q_reg[out_acc]` 触发器的 `D` 引脚接到了错误的位。`power.csv` 未生成。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 2 tile RTL 回放（dense / skip） | **双双 PASS**，issues 5,760 / 2,880 |
| 与已发布 BG50 前缀比对 | **一致**（`plane.mem` 前 256 行逐字节相同） |
| 门级网表导出 | **成功**，`core.v` 68,743,520 B，113,385 / 113,385 布通，0 路由错误 |
| 分块 SAIF 注册 | **成功**，1,093,208 scope / 3,189,398 对象，无长尾卡顿 |
| `core.saif` | **5,955,976,571 B**，非空写出 |
| 门级 scoreboard | **失败**：`cycle=2242`，`tile=0 plane=0 beat=0` |
| 失败字段 | **仅 `out_acc_vec[23:16]`**，其余 2,032 位与 `out_fp32_vec` 2,048 位全部正确 |
| 触发原因 | 网表中 6 个 FF 的 `D` 引脚偏移 +6 |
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

### 字段级定位

在 `/tmp` 里做了一份 `tb_stream.sv` 副本（模块改名、mismatch 时打印各字段实际值），
复用已编译库只重编测试平台，得到：

| 字段 | 结果 |
| --- | --- |
| `out_row` | 相同（`exp=-1` 只是 `3'(7-beats%8)` 按 signed 打印的副作用，位模式同为 `3'b111`） |
| `out_col` | 相同 |
| `out_lane_mask` | 相同，`ffffffffffffffff` |
| `out_last` | 相同 |
| `out_fp32_vec` | **2,048 位逐位相同** |
| `out_acc_vec` | **仅 bits 23:16 不同**，其余 2,032 位逐位相同 |

2048 位里只有两个十六进制位不同：

```
exp ...0000007e ffff fd8d
act ...0000007e ffZz fd8d
```

`Z` / `z` 是高阻态，说明这些位读到的 `D` 引脚所在的 net 没有有效驱动。

### 根因：网表中 6 个 FF 的 D 引脚偏移 +6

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

六个 `D` 一律 **+6**，`Q` 的索引则与实例名一致。`fixture.py` 按 `.D` 采样
（源码注释：*"The D pin exposes the handshake in the same cycle as the RTL TB"*），
对 2,042 位成立，对这 6 位不成立，于是 23:16 整段读到 `z`。
`result[out_acc][16..21]` 因此没有消费者，被综合删掉，位宽虽然还在，
但 `D` 端被改指到相邻寄存器——这是寄存器合并/重命名改写端口的典型形态。

### 已排除的怀疑

| 怀疑 | 结论 |
| --- | --- |
| `fixture.svh` 漏映射 | **否**：`out_acc_vec` 2,048 位、`out_fp32_vec` 2,048 位、`flags` 65 位全部唯一且无缺失（`lines == unique == width`，`dup=0 missing=0`） |
| 窗口参数错 | **否**：`duration_ns=36885` 与 RTL `metrics.txt` 的 `5×(7657−280)` 一致 |
| SAIF 注册卡死 | **否**：`724f633` 的分块枚举已生效，5.96 GB SAIF 正常写出 |
| RTL 结果错 | **否**：2 tile dense / skip 的 RTL 回放均 `BW_PASS`，且与发布版前缀一致 |
| 未初始化（GSR） | **否**：其余 2,032 位与全部 `out_fp32_vec` 都是确定值，不是全 `x` |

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
| `export_inputs.json` | DCP 与回放文件的 SHA256 |
| `route_status.rpt` | 布通状态（113,385 / 113,385，0 错误） |
| `export_timing.rpt` | 导出阶段的时序报告 |

未归档：`core.v`（68.7 MB 门级网表）与 `core.saif`（5.96 GB）体积过大，
可由 `measure.py power2` 与上面的 DCP SHA256 重新生成。
