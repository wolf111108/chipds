# VC709 核心布局布线

从仓库根目录运行。脚本调用环境中的 `vivado`，也可用 `VIVADO=/path/to/vivado` 指定程序。以下两次运行分别测量小阵列与目标阵列。

```bash
bash v2/scripts/run_route.sh build/v2_route_small 2 16 64 5.0
bash v2/scripts/run_route.sh build/v2_route_full  8 256 768 5.0
```

顶层为 `v2_gemm_core`，目标器件为 `xc7vx690tffg1761-2`。参数依次为输出目录、P、C、K_MAX、时钟周期（ns）。省略参数时使用 P2/C16/K64 和 5 ns。每个输出目录保留一组实验。

| 报告 | 可回答的问题 |
|---|---|
| `config.txt`、`core_ooc.xdc` | 实际工具版本、芯片、参数、源码和约束是什么？ |
| `stage.txt`、`route_status.rpt`、`vivado.log` | 流程停在哪一步？所有网络是否布通？ |
| `placed_congestion.rpt`、`routed_fanout.rpt` | 拥塞集中在哪一块？哪些网络需要局部分发？ |
| `routed_util.rpt`、`routed_hierarchy.rpt` | 整核与子模块各占多少 LUT、FF、BRAM、DSP？ |
| `routed_timing.rpt`、`routed_{setup,hold}_{internal,input,output}.rpt` | 最差端点位于核心内部，还是位于 OOC 边界？ |
| `summary.csv`、`v2_gemm_core_routed.dcp` | 完整布线后的全局 setup、hold、pulse width 与可重开的物理设计。 |

每次运行先执行 OOC 综合，随后执行 opt、place、phys_opt、route。约束与原项目 `dse/result_reader/clock.xdc` 使用相同的预算，时钟不确定度为 0.2 ns，接口 max/min delay 为 1.0/0.0 ns。OOC 端口代表片内集成边界，时序分析覆盖同步复位和普通 I/O。报告只衡量核心与该接口预算；VC709 板级 I/O、真实 DDR 速率和外部控制器时序另行建模。

脚本在布线失败时保留已完成阶段的报告并返回非零；完整布线后，即便时序违例也先保存报告、CSV 和 DCP。仅当所有网络布通且 setup、hold、pulse-width 违例端点均为零时写入 `stage.txt=complete`。判断 200 MHz 是否达标时应查看完整布线结果。区分内部与边界违例时可对照单独的 `internal/input/output` 报告。
