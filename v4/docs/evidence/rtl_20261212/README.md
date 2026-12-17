# V4 定向 RTL 回归与模块综合

2026-12-12，主机 gpupro6000a。仓库基线为 7eb83e1，V3 和 V4 来自工作区，实际输入按 [SHA256 清单](sources.sha256) 标识。可从仓库根目录执行 `sha256sum -c v4/docs/evidence/rtl_20261212/sources.sha256`。复跑命令见 [V4 README](../../../README.md)。

| 检查 | 原始证据与结论 |
|---|---|
| 串行 VCS | [编译](serial_compile.log) · [运行](serial_sim.log) 。2,245 次发射和提交，发射与排空握手重叠 0 拍。 |
| 快照与行级门控 VCS | [编译](snapshot_rzg_compile.log) · [运行](snapshot_rzg_sim.log) 。2,245 次发射和提交，发射与排空握手重叠 1,329 拍。 |
| 单个 128 位 Weight RAM 组 | [综合日志](weight_console.log) · [层次资源](weight_synth_hierarchy.rpt) · [BRAM 端口](weight_bram_ports.tsv) 。4 页各映射为 7 个 RAMB36E1 和 1 个 RAMB18E1，共 30 块 BRAM36 等效资源。不同页使用独立的使能网络。 |
| 64 路 Psum 和再量化 | [综合日志](psum_console.log) · [层次资源](psum_synth_hierarchy.rpt) · [BRAM 端口](psum_bram_ports.tsv) · [网表原文摘录](psum_enable_excerpt.txt) 。21 个 RAMB36E1 和 1 个 RAMB18E1 的 ENARDEN 均连接 rd_psum_q。读使能 LUT5 的 32 个输入组合均符合接受输入且非首次累加的条件。 |

两组 RTL 回归均通过 120 拍普通输出和 1,920 拍 Softmax 输出检查。每组接受 2,720 拍部分和，其中首次贡献 600 拍关闭读端口，剩余 2,120 拍读取旧值。K=768 的定向用例在再量化前逐拍核对 BG0=24,576 和其余三个平面为零。重叠计数仅针对该测试台。

VCS P-2019.06-SP2-9 使用行为乘法器，报告操作系统与内核版本支持警告。Vivado 2018.3 仅独立综合 weight、psum 两个目标，器件为 xc7vx690tffg1761-2。工具回退到安装区 Tcl Store，并提示 OOC 未指定 HD.CLK_SRC。这些结果不覆盖整核布局布线、板级时序或功耗。权重组首次综合后，Tcl 增加了模块功能网表导出步骤，综合参数未变。
