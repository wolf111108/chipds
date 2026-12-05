# 实验日志（Logs）

- **实验名称**：`2026-12-05_power_pblock-colocation-10x256`
- **状态**：`done`
- **最后更新**：2026-12-05

---

## 1. 当前状态

| 阶段 | 状态 | 完成时间 | 备注 |
| :--- | :---: | :--- | :--- |
| 阶段 0：`xc7vx690t` 物理网格与 `af5acbf` 跨度审计 | `done` | 2026-12-05 00:36 | 产出 `evidence/baseline_af5acbf_grid_audit.txt` |
| 阶段 1：公共 `synth_design + opt_design` | `done` | 2026-12-05 00:46 | 产出共享逻辑网表 `common_opt/v2_resident_registered_opt.dcp` |
| 阶段 2a：三分支布局布线（`arm1` / `arm2` / `arm3`） | `done` | 2026-12-05 01:08 | `arm2` 200 MHz 收敛（`WNS +0.047 ns`）；`arm1`/`arm3` 诊断态缓存 |
| 阶段 2b：新增 `arm4_pblock_6cr_compact_pwropt` 布局布线 | `done` | 2026-12-05 04:31 | `WNS -0.236 ns`（1 条违例），生成 `pwropt.rpt` 与 `grid_audit.txt` |
| 阶段 3：全量门级 SAIF + Vivado `report_power` 与归档 | `done` | 2026-12-05 17:55 | `baseline`/`arm1`/`arm2` 共 6 组 `BW_PASS` + `97%` SAIF 匹配，产出 `ab_comparison.csv` |

## 2. 运行日志

| 日期 | 阶段 | 命令 / 配置 | 状态 | 输出 / 证据目录 | 备注 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| 2026-12-05 | 网格审计 | `vivado -mode batch -source query_fpga_grid.tcl` | `PASS` | `../evidence/baseline_af5acbf_grid_audit.txt` | 确认 `g=0..7` 每组 32 `RAMB36` + 50/55 `DSP48` |
| 2026-12-05 | 全量运行 | `setsid nohup bash .../scripts/run_all.sh` | `PASS` | `outputs/2026-12-05_power_pblock-colocation-10x256/` | 完成 5 组布线编译与 6 组 `BW_PASS` 全量 SAIF |
| 2026-12-05 | 证据归档 | `python3 .../scripts/run_experiment.py --postprocess-only` | `PASS` | `../evidence/ab_comparison.csv` | 归档各组紧凑 `.rpt` 与对比总表，清理 `/dev/shm` |

## 3. 后台任务

无运行中后台任务（PID `2547199` 已结束并自动清理 `/dev/shm` 临时目录）。

## 4. 异常与处理

1. `query_fpga_grid.tcl` 初版标签 `"Weight_BRAM[g]..."` 触发 Tcl `[g]` 命令替换，已改为花括号字面量并精确匹配 `sum_q_reg[10] -> acc_q_reg[2][10]_srl3`。
2. `v2/sim/soft16/replay_lib.py` 中 `plusargs()` 在 `9b8350e` 抽离时误写 `+expect_issues=`/`+rate=`，经确认后修正为 `+issues=`/`+gbps=` 并补充单测 `test_plusargs_matches_tb_stream`。
3. `arm3`/`arm4` 在闭环移位夹具 `v2_resident_registered` 上执行 `power_opt_design` 时，`cooolgate` 将 `launch_q <= launch_q << 1` 序列关系编码进 `u_dut` 内部 `CE` 锥，导致切开 `launch_q` 注入外部测试向量时在 `beat=0` 失配；同时 `pwropt.rpt` 证明全片 BRAM 已 100% 用户门控、全部 Slice FF 功耗仅 `0.084 W`（理论上限 `< 0.015 W` 且使 `WNS` 退化至 `-0.236 ns`），已作为明确负结果记录在 `results.md`。
4. `run_experiment.py` 的 `parse_device_components()` 初版匹配到 `device_power.rpt` 目录行提前退出，已修正为精确匹配正文表格段并通过 `--postprocess-only` 完成归档。

## 5. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-05 | 创建实验日志并记录基线网格审计结果 | wolf111108 |
| 2026-12-05 | 记录 `nohup` 全流程运行与证据归档完成状态 | wolf111108 |
