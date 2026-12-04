# 实验日志（Logs）

- **实验名称**：`2026-12-03_pi05_10x256-200mhz-mqa-bg50`
- **状态**：`done`
- **最后更新**：2026-12-04

---

## 1. 当前状态

| 阶段 | 状态 | 完成时间 | 备注 |
| :--- | :---: | :--- | :--- |
| 初始 `10×256` 阵列与 π₀.₅ 模型构建 (`96caf40`) | `done` | 2026-12-03 | 验证 P10/C256 行列分块 |
| 24-bit 解耦半区 8 头 MQA 复用 (`95193bd`) | `done` | 2026-12-03 | KV 权重流量 −87.5%，但 `snapshot` 布线 `WNS −0.391 ns` |
| IA `DOB_REG=1` + 快照二级扇出修复 (`af5acbf`) | `done` | 2026-12-04 | `serial +0.099 ns` / `snapshot +0.166 ns` 一次布线收敛 |
| 修复后 42 组 VCS MQA 回归 (`af5acbf`) | `done` | 2026-12-04 | 全部 `BW_PASS`，周期仅增 `+0.41%` |

## 2. 运行日志

| 日期 | 阶段 | 命令 / 配置 | 状态 | 输出 / 证据目录 | 备注 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| 2026-12-03 | MQA 初测 | `run_experts_10x256.sh --workload pi05` | `PASS` | `../evidence/pi05_bg50_mqa_10x256_95193bd/` | 42/42 `BW_PASS` |
| 2026-12-04 | 10×256 布线 | `run_route.sh --registered-window-serial` | `PASS` | `../evidence/registered_window_10x256_af5acbf/serial/` | `WNS +0.099 ns` |
| 2026-12-04 | 10×256 布线 | `run_route.sh --registered-window-snapshot` | `PASS` | `../evidence/registered_window_10x256_af5acbf/snapshot/` | `WNS +0.166 ns` |
| 2026-12-04 | 终版回归 | `run_experts_10x256.sh --workload pi05` | `PASS` | `../evidence/pi05_bg50_mqa_10x256_af5acbf/` | 42/42 `BW_PASS` |

## 3. 后台任务

无遗留后台任务。

## 4. 异常与处理

- **`95193bd` 初次布线 `snapshot` `WNS = −0.391 ns`（134 个违例端点）**：拆解 `routed_setup_internal.rpt` 定位到 10 条 IA BRAM 无输出寄存归约路径（`−0.391 ns`）与 120 条 `drain_start` 广播扇出路径（`−0.157 ns`）；在 `af5acbf` 中定向切分流水后，`placed` 阶段即达 `+0.503 ns`（0 违例），`routed` 稳定在 `+0.166 ns`。

## 5. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-04 | 归档整理自原始实验记录与证据目录 | wolf111108 |
