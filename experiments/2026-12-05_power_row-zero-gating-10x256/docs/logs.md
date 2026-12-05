# 实验日志（Logs）

- **实验名称**：`2026-12-05_power_row-zero-gating-10x256`
- **状态**：`running`
- **最后更新**：2026-12-05

---

## 1. 当前状态

| 阶段 | 状态 | 完成时间 | 备注 |
| :--- | :---: | :--- | :--- |
| 阶段 0：`V2_ROW_ZERO_GATE` RTL 实现与 VCS 等价性门禁 | `in_progress` | — | 验证单测、复位、反压与实采 π₀.₅ 逐拍恒等 |
| 阶段 1：公共 `synth_design + opt_design`（`V2_ROW_ZERO_GATE`） | `pending` | — | 产出 `common_rzg_opt/v2_resident_registered_opt.dcp` |
| 阶段 2：并行 200 MHz 布局布线（`rzg_unconstrained` / `rzg_pblock_6cr`） | `pending` | — | 检验 200 MHz `WNS/WHS` 与 `DSP48` 门控覆盖率 |
| 阶段 3：`3 × 3 = 9` 组全量门级 SAIF + Vivado `report_power` | `pending` | — | `qkv_proj_k256` / `down_proj_k256` / `pv_kv4_k768` |

## 2. 运行日志

| 日期 | 阶段 | 命令 / 配置 | 状态 | 输出 / 证据目录 | 备注 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| 2026-12-05 | 初始化 | `bash experiments/new_experiment.sh 2026-12-05 power row-zero-gating-10x256` | `PASS` | `experiments/2026-12-05_power_row-zero-gating-10x256/` | 创建独立实验骨架与配置 |

## 3. 后台任务

准备运行前置 RTL 等价性门禁并启动完整流水线。

## 4. 异常与处理

无。

## 5. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-05 | 创建实验日志 | wolf111108 |
