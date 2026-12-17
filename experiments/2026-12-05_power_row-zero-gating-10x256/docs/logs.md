# 实验日志（Logs）

- **实验名称**：`2026-12-05_power_row-zero-gating-10x256`
- **状态**：`done`
- **最后更新**：2026-12-06

---

## 1. 当前状态

| 阶段 | 状态 | 完成时间 | 备注 |
| :--- | :---: | :--- | :--- |
| 阶段 0：`V2_ROW_ZERO_GATE` RTL 实现与 VCS 等价性门禁 | `PASS` | 2026-12-05 19:38 | 单测 `10 passed / 2 skipped`；`tb_v2_pe` / `tb_resident_slots` / `tb_plane` / `tb_snapshot_reset` 均 `PASS`；三档实采回放 `BW_PASS` 且周期逐字恒等；`512` 拍反压 `PASS` |
| 阶段 1：公共 `synth_design + opt_design`（`V2_ROW_ZERO_GATE`） | `PASS` | 2026-12-05 19:48 | 产出 `common_rzg_opt/v2_resident_registered_opt.dcp` |
| 阶段 2：并行 200 MHz 布局布线（`rzg_unconstrained` / `rzg_pblock_6cr`） | `PASS` | 2026-12-05 20:05 | 两 arm 均 `stage=complete`：`WNS +0.196 / +0.011 ns`，`WHS 0.000`，0 违例、0 路由错误；`CEM` 门控 `425/425` |
| 阶段 3：`3 × 3 = 9` 组全量门级 SAIF + Vivado `report_power` | `PASS` | 2026-12-05 20:22 | `qkv_proj_k256` / `down_proj_k256` / `pv_kv4_k768` × 3 arm，`97%` 匹配率，全部 `BW_PASS` |
| 阶段 4：π₀.₅ Block 9 整块 KV8/KV4 门级 SAIF 复测与归档 | `PASS` | 2026-12-06 14:07 | 2 arm × 2 精度共 `46/46` 门级 SAIF + Vivado 作业全部完成，39 份 CSV/JSON/审计报告归档至 `evidence/full_block/` 并 `cmp -s` 校验通过 |

## 2. 运行日志

| 日期 | 阶段 | 命令 / 配置 | 状态 | 输出 / 证据目录 | 备注 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| 2026-12-05 | 初始化 | `bash experiments/new_experiment.sh 2026-12-05 power row-zero-gating-10x256` | `PASS` | `experiments/2026-12-05_power_row-zero-gating-10x256/` | 创建独立实验骨架与配置 |
| 2026-12-05 19:06 | 全流程 | `setsid nohup bash experiments/2026-12-05_power_row-zero-gating-10x256/scripts/run_all.sh` | `PASS` | `outputs/2026-12-05_power_row-zero-gating-10x256/nohup_run.log` | `gpupro6000a`，PID 3079319，VCS `P-2019.06-SP2-9` + Vivado `2018.3`，总耗时 `1 h 15 min 48 s` |
| 2026-12-05 19:38 | 阶段 0 | `verify_rtl_equivalence.py` | `PASS` | `outputs/.../benchmarks/{rtl_base,rtl_rzg}/` | 含 `[PASS] 10x256 qkv_proj_k256 +stall_first=512 backpressure check` |
| 2026-12-05 20:05 | 阶段 2 | `rzg_impl.tcl place_route {rzg_unconstrained,rzg_pblock_6cr}` | `PASS` | `evidence/*/route/` | 两 arm `0` 路由错误；`u_dut` 活跃时钟区 `10 / 12 / 6` |
| 2026-12-05 20:22 | 阶段 3 | `report_saif` × 9 | `PASS` | `evidence/*/power/` | `u_dut` 降 `1.50% / 3.07% / 14.82%`（纯 RTL）、`4.11% / 5.84% / 22.10%`（+6-CR） |
| 2026-12-06 14:07 | 阶段 4 | `bash experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/scripts/run_gated_block.sh` | `PASS` | `../evidence/full_block/block_comparison.csv` · `../evidence/full_block/full_block_nohup.log` | 完成 46/46 门级 SAIF 整块复测：`KV8/KV4` 纯 RTL 降 `1.58%/1.48%`，叠加 6-CR 降 `4.21%/4.14%`（`KV4 20.657 mJ`, `EDAP/GMAC² 9.683`）；已 `cmp -s` 归档 39 份证据文件 |

## 3. 后台任务

无（全部完成，进程已退出，`/dev/shm` 临时目录已自动清理）。

## 4. 异常与处理

无。

## 5. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-05 | 创建实验日志 | wolf111108 |
| 2026-12-05 | 补录全流程运行结果与阶段状态 | wolf111108 |
| 2026-12-06 | 记录 π₀.₅ Block 9 整块 KV8/KV4 复测完成与 `evidence/full_block/` 归档校验 | wolf111108 |
