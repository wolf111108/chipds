# VC709 P8/C256/K768 5 ns 布局布线（`v2_buffered_registered`，`fb080fe`）

EN: Raw Vivado reports for the on-chip registered timing fixture. Every core port
    bit has a launch or capture flip-flop, so the run measures the core as it
    would be integrated on the board rather than against an OOC port budget.
CN: 片内寄存器接口夹具的原始报告。每个核心端口位都有发射或捕获触发器，因此测的是
    真实集成条件下的时序，而非 OOC 端口预算。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@fb080fe` |
| 顶层 | `v2_buffered_registered`（`v2/impl/v2_buffered_registered.sv`） |
| 参数 | `P=8 C=256 K_MAX=768 SHARED_WORDS=183552` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `sys_clk_p/n` 经 IBUFDS + BUFG，`create_clock` 5.000 ns（`vc709_registered.xdc`） |
| 引脚 | `H19`/`G18` 差分 DIFF_SSTL15；`led_observe` = `AN39`，设 `set_false_path` |
| 时钟不确定性 | 0.200 ns |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-24 03:25–03:44（1154 s） |
| 命令 | `bash v2/scripts/run_route.sh --buffered-registered build/v2f-tests/route-registered 8 256 768 5.0` |

该模式下 `route.tcl` 不做 `-mode out_of_context` 综合，并用 `registered_path_reports`
按 `u_dut` / `launch_q*reg*` / `capture_q*reg*` 分 internal、input、output、through
四组输出报告。DCP（约 66 MiB）未提交。

## 原始文件

文件集合与 `../vivado_p8_c256_k768_5ns_buffered_fb080fe/` 相同，另有两项：

| 文件 | 内容 |
| --- | --- |
| `vc709_registered.xdc` | 本次解析出的板级约束原文（引脚、差分标准、时钟、false path） |
| `routed_setup_through.rpt`、`routed_hold_through.rpt` | 输入捕获 FF → 输出发射 FF 的组合穿透路径 |

## 原文摘要（不作为结论替代）

```
8,256,768,5.000,2388,151652,0,-0.004,-0.004,1,0.0,0.0,0,1.732,0
```

- `route_status.rpt`：151,652 个可布网络全部布通，0 错误；时序分析覆盖 195,269 个端点。
- setup WNS **−0.004 ns**、TNS −0.004 ns、**1 个失败端点**。
- hold WHS **0.000 ns**、THS 0.000 ns、**0 个失败端点**（OOC 版本为 1,024 个）。
- pulse width WPWS +1.732 ns、0 失败。
- 各组违例计数（`grep -c 'Slack (VIOLATED)'`）：

| 报告 | VIOLATED 条数 |
| --- | --- |
| `routed_setup_internal.rpt` | 1 |
| `routed_setup_input.rpt` | 0 |
| `routed_setup_output.rpt` | 0 |
| `routed_setup_through.rpt` | 0 |
| `routed_hold_internal.rpt` | 0 |
| `routed_hold_input.rpt` | 0 |
| `routed_hold_output.rpt` | 0 |
| `routed_hold_through.rpt` | 0 |

- 唯一违例来自 `routed_setup_internal.rpt`：
  `u_dut/u_core/u_mm_tile_frontend/remaining_q_reg[1]/C` →
  `u_dut/u_core/u_mm_tile_frontend/g_lane[1].g_present.u_mm_tile_ram_act/memory_reg/ENARDEN`，
  数据路径 4.543 ns（逻辑 1.032 ns / 8 级，布线 3.511 ns / 77%）。
  次差路径为 MET +0.009 ns、+0.044 ns、+0.050 ns。
- `routed_util.rpt`：Slice LUT 37,442（8.64%）、Slice Register 45,728（5.28%）、
  Block RAM Tile 749.5（50.99%）、DSP48E1 2,388（66.33%）。
- `routed_bram.csv`：整核 705 RAMB36E1 + 89 RAMB18E1，`u_shared_loader` 632 + 88。

## 与 OOC 版本的差异

相对同源码的 `v2_buffered_gemm`（`../vivado_p8_c256_k768_5ns_buffered_fb080fe/`），
夹具增加 110 个 LUT、244 个触发器；hold 违例从 1,024 归零，setup 失败端点从 0 变为 1。
