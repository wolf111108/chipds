# `experiments/archive/` —— 早期原型、时序微调与门级调试归档索引

本目录归拢在演进至当前主线（见 [`../README.md`](../README.md) 五大里程碑实验）过程中产生的**早期架构探索、单步时序收敛试错与门级仿真器探针**，全部原始工具输出（`.rpt` / `.csv` / `.json`）与单次诊断脚本均原样保留以备溯源。

完整的逐轮开发验证流水账全文保留于 [`VERIFICATION_HISTORY.md`](VERIFICATION_HISTORY.md)。

---

## 1. `early_core_and_row32/` —— 早期 `v2` 原型与 `row32`（DSP48 累加）基线

| 子目录 / 文件 | 阶段与内容 | 结论与后续演进 |
| :--- | :--- | :--- |
| `small_metrics.json`、`full_metrics.json`、`vcs_sim*` | 初版直连写口单平面功能与 2-tile 计数 | 验证 BSC 位切片跳过基本功能 |
| `vivado_p2_c16_k64_5ns/`、`vivado_p8_c256_k768_5ns*`、`buffered_xc7_*.json` | 3 MiB 共享缓冲顶层与早期 OOC 综合布局探索 | 749.5 BRAM，识别出 fabric ACC 读出拥塞 |
| `vivado_p8_c256_k768_5ns_row32_*` (`ed08666` / `33a986b` / `1722bbf` / `874716a` / `908528d`) | `row32`（2,388 颗 DSP48E1 累加器）同列相邻布局与蛇形排布优化 | 收敛至 `WNS +0.005 ns`，但 DSP 占用高达 66% |
| `phasep_full_817e6f6/`、`phasep_row32_*` (`d6957a0` / `874716a` / `33a986b` / `1722bbf`) | Phase P `gate_proj` 在 `row32` 上的连续回放（加速比 `1.8992×`） | 随后被低资源 `V2_SOFT16_PLANE`（仅 340 DSP）替代 |
| `vivado_p8_c256_k768_5ns_soft16_*` (`151e9e9` / `817a8c7`) | Soft16 早期 L32 实现试验 | 升级至 L64 后归入里程碑实验 1 |

---

## 2. `ooc_hold_and_timing_trials/` —— 裸核 OOC 输入 Hold 与宽窗口时序试错

| 子目录 / 文件 | 阶段与内容 | 结论与后续演进 |
| :--- | :--- | :--- |
| `soft16_l64_ooc_a4d9244/` → `soft16_*_hold_*` / `soft16_*_reset_*`（共 17 个子目录） | 针对 `core_ooc.xdc` `-min 0.000` 假设下裸核输入边界 `7,719 → 0` 条 hold 违例的逐步收敛过程 | 最终在 `66a39ff` 实现窄口裸核 200 MHz 双向 0 违例（归入里程碑实验 1） |
| `gate_snapshot_200m_9ca27d5/`、`gate_snapshot_200m_3f25e4e/`、`gate_snapshot_300m_d0cf23d/` | 128 B 宽 IA 窗口与双 ACC 快照在裸核 OOC 下的负结果记录 | 证明 `HD.CLK_SRC` 虚拟时钟 DCD 失真导致绕线塌陷；切回真实板级 `vc709_registered.xdc` 后一次布线收敛（归入里程碑实验 2 与 4） |
| `scripts/` (`audit_bare_inputs.tcl`, `audit_cfg_timing.tcl`, `audit_weight_we.tcl`, `try_*_hold.py`) | 裸核输入扇出与 LUT1 保持缓冲试探脚本 | 仅用于 OOC hold 诊断，不参与标准实现流程 |

---

## 3. `xsim_gate_bit0_debug/` —— XSim 门级夹具 `initial force` bit 0 排查记录

| 子目录 / 文件 | 阶段与内容 | 结论与后续演进 |
| :--- | :--- | :--- |
| `soft16_power2_bg50_724f633/`、`soft16_power_activity_dump_e90e26b/` | 早期基于 XSim `initial force` 驱动 `v2_resident_registered` 门级网表时发现 `weight_data[0]` 不跟随动态输入 | 定位到 SystemVerilog `initial force PIN = expr` 在 `t=0` 仅求值一次 |
| `scripts/` (`check_fixture_bit0.py`, `check_pe7.py`, `check_channels.py`, `audit_pe7_terms.py`, `verify_w32.py`, `probe_weight_write.tcl`) | 逐拍 PE7 累加器与写端口定位探针 | 主线已在 [`v2/sim/soft16/fixture.py`](../../v2/sim/soft16/fixture.py) 改用 `wire_registered_netlist()` 连续 `assign` 接线 + VCS 原生门级 SAIF，118 个门级任务 100% `BW_PASS` |
