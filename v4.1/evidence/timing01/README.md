# V4.1 无 VIO 整板时序修复，第 1 轮

| 阶段 | 结果 | 原始证据 |
|---|---|---|
| 修改前，VC709 J1 整板，200 MHz | WNS −0.946 ns，TNS −1004.957 ns，5,447 个 setup 失败端点。WHS +0.022 ns，hold 和脉宽均无失败。176,580 条网络全部布通 | [汇总](summary.csv)、[时序](routed_timing.rpt)、[布线](routed_status.rpt) |
| 修改后，VCS 系统 RTL | 6 组任务通过，481,280 个 ACC12 结果逐项一致。权重跨页、重启、加载中复位、W/IA/Y 越界、IA 尾部重叠和读写响应错误均通过 | [编译](compile.log)、[仿真](run.log)、[对比](comparison.csv) |
| 修改后，VCS 板级行为仿真 | UART 校验、校准门控、DMA 读 35 拍写 40 拍、2,560 B 写回通过 | [编译](board_compile.log)、[仿真](board.log) |

本目录的布线报告全部来自修改前的 vc709.c5Odj4Xb。新 RTL 的时序须以新建的 vc709 目录中的报告为准。VCS 使用行为 DSP 和 AXI DDR 模型，未验证真实 DDR3 PHY、板上带宽或功耗。VCS 提示主机 Linux 版本和内核不在其支持范围内。

## 诊断和改动

[原始端点](paths.tsv) 每行依次为裕量、起点、终点，5,447 个终点互异。[起点统计](by_startpoint.csv) 合并索引和复制后缀，逐条裕量仅保留三位小数，合计值有舍入误差，TNS 使用 Vivado 全局值。[最差十条路径](worst.rpt) 和 [导出日志](probe.log) 保留原样。

- 最差路径从 awindows 到 aend，涉及 28 个端点。将拍数取整、乘法、地址加法分拍，扩展 IA 末地址检查。每个描述符增加两拍，不在 tile 循环内。读 DMA 复用 V3.1 已寄存的 FIFO 输出。
- row_v_t3、row_v_t4、pair_ce_q 和 snapshot_q 合计 3,575 个端点。每对行从每 24 列分发改为每 3 列分发，保留 ACC12、Snapshot12、RZG 和排空时序。权重读写行地址涉及 510 个端点，改为每 16 列一组。为排空 FIFO 写指针设置扇出上限提示。顶层用户复位同步寄存，复位断言相对原组合路径延后一拍。
- [约束检查](check_timing.rpt) 显示内部未约束端点为零。原有 8 个 DQS 正端、sys_rst 未指定输入延迟，ddr3_reset_n 未指定输出延迟。保留 MIG 预设和 XDC，未增加时序例外。
- 对照采用 V3.1 timing01 的回归日志。六组读写拍数一致，V4.1 都少计一拍，来自控制应答计时差异。与 V4.1 无 VIO 初版相比，任务 3 和 5 分别多 2 和 3 拍，其余四组相同。总周期还受模型反压影响。

## 复现条件

2026-12-13，gpupro6000a，Vivado 2018.3 build 2405991，VCS P-2019.06-SP2-9。仓库 HEAD 7eb83e1，版本目录含未提交源码，具体内容以 [输入哈希](sources.sha256) 和 [生成后 RTL 哈希](prepared.sha256) 为准。旧 DCP 哈希在 sources.sha256 首行。两套仿真的 prepared.sha256 一致，归档的 14 份源文件、报告、清单和日志逐一 cmp 通过。六组输入由 v3.1/sim/run.py 生成，对照 v3.1/evidence/vectors.sha256 核验。

从项目根目录复现，仿真使用新的空目录。原系统测试目录为 sim_timing.dXWFiLJB，板级目录为 board_timing.4vRwrfMK。

```bash
root=$PWD
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh
probe=$(mktemp -d /tmp/v41_setup.XXXXXXXX)
cp v4.1/evidence/timing01/paths.tcl "$probe/"
(cd "$probe" && vivado -mode batch -source paths.tcl -tclargs "$root/v4.1/build/vc709.c5Odj4Xb/routed.dcp" > probe.log 2>&1)
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
python3 v4.1/sim/run.py "$(mktemp -d "$root/v4.1/build/sim_timing.XXXXXXXX")"
bash v4.1/sim/check_board.sh v4.1/build/ip_novio.OS2ROrn4/probe.srcs/sources_1/ip "$(mktemp -d "$root/v4.1/build/board_timing.XXXXXXXX")"
```

新整板实现通过 [run.sh](../../impl/run.sh) 启动，过程见 [复现步骤](../../README.md#复现)。需要同时检查新目录的 summary.csv、routed_timing.rpt、check_timing.rpt、routed_status.rpt 和 drc.rpt。
