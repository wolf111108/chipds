# VC709 核心布局布线

从仓库根目录运行。脚本调用环境中的 `vivado`，也可用 `VIVADO=/path/to/vivado` 指定程序。

```bash
bash v2/scripts/run_route.sh build/v2_route_small 2 16 64 5.0
bash v2/scripts/run_route.sh build/v2_route_full  8 256 768 5.0
bash v2/scripts/run_route.sh --buffered build/v2_route_3mib
```

目标器件为 `xc7vx690tffg1761-2`。默认顶层 `v2_gemm_core` 使用 P2/C16/K64。添加 `--buffered` 后顶层为 `v2_buffered_gemm`，默认 P8/C256/K768。两种模式的位置参数依次为输出目录、P、C、K_MAX、时钟周期（默认 5 ns）。每个输出目录保留一组实验。

`--buffered` 配置包含 183,552 个 128-bit 共享存储字（2,868 KiB）。目标配置的双 bank IA/W 有效容量合计 204 KiB，系统共 3 MiB。修改阵列或 K 深度会改变本地 bank 容量。

| 报告 | 可回答的问题 |
|---|---|
| `config.txt`、`core_ooc.xdc` | 实际工具版本、芯片、参数、源码和约束是什么？ |
| `stage.txt`、`route_status.rpt`、`vivado.log` | 流程停在哪一步？所有网络是否布通？ |
| `placed_congestion.rpt`、`routed_fanout.rpt` | 拥塞集中在哪一块？哪些网络需要局部分发？ |
| `routed_util.rpt`、`routed_hierarchy.rpt` | 整核与子模块各占多少 LUT、FF、BRAM、DSP？ |
| `synth_bram.csv`、`routed_bram.csv`（`--buffered`） | 整核以及实例名归属共享 loader 的 RAMB36E1、RAMB18E1 实际数量和等效 36 Kb 块数。 |
| `routed_timing.rpt`、`routed_{setup,hold}_{internal,input,output}.rpt` | 最差端点位于核心内部，还是位于 OOC 边界？ |
| `summary.csv`、`<top>_routed.dcp` | 完整布线后的全局 setup、hold、pulse width 与可重开的物理设计。 |

每次运行先执行 OOC 综合，随后执行 opt、place、phys_opt、route。约束与原项目 `dse/result_reader/clock.xdc` 使用相同的预算，时钟不确定度为 0.2 ns，接口 max/min delay 为 1.0/0.0 ns。OOC 端口代表片内集成边界，时序分析覆盖同步复位和普通 I/O。报告只衡量核心与该接口预算；VC709 板级 I/O、真实 DDR 速率和外部控制器时序另行建模。

共享存储的综合与布线阶段均检查推断出的 BRAM。若整核全部 BRAM 的原始 bit 数尚低于共享存储容量，流程报错。若工具重建层级后只有部分实例名能归属到 `u_shared_loader`，脚本保留整核计数并提示查看层级报告。CSV 的等效块数按 `RAMB36E1 + RAMB18E1/2` 计算，实际占用的物理 tile 还可对照 `routed_util.rpt`。

脚本在布线失败时保留已完成阶段的报告并返回非零。所有网络布通后，脚本先保存报告、CSV 和 DCP。若时序违例，`stage.txt` 记为 `routed_timing_failed` 并返回非零；setup、hold、pulse-width 均达标时记为 `complete`。分组的 `internal/input/output` 报告分别给出寄存器之间、输入边界及输出边界的最差路径。
