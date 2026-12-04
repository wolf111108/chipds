# 实验日志（Logs）

- **实验名称**：`2026-11-30_snapshot_p8c256-wreuse-sparsity`
- **状态**：`done`
- **最后更新**：2026-12-04

---

## 1. 当前状态

| 阶段 | 状态 | 完成时间 | 备注 |
| :--- | :---: | :--- | :--- |
| 高稀疏端带宽与宽 IA 窗口分析 (`0252bae`) | `done` | 2026-11-30 | 定位 `weight_writes` 与 `drain` 双重下限 |
| 权重驻留 + 双 ACC 快照套件 (`6a37d3b`) | `done` | 2026-11-30 | 12 组 + 512 拍反压回归全过 |
| 受控 50% 中间点补齐 (`35238ba`) | `done` | 2026-12-01 | 三档 dense 严格一致，趋势可比 |
| 板级寄存顶层 200 MHz 布线 (`a6c094b`) | `done` | 2026-12-01 | `serial +0.162 ns` / `snapshot +0.005 ns` |

## 2. 运行日志

| 日期 | 阶段 | 命令 / 配置 | 状态 | 输出 / 证据目录 | 备注 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| 2026-11-30 | 高稀疏带宽 | `bg_extremes.py high-bandwidth` | `PASS` | `../evidence/soft16_bg_bandwidth_0252bae/` | 16–32 GB/s 扫描 |
| 2026-11-30 | 驻留基线 | `weight_reuse.py rtl` | `PASS` | `../evidence/gate_wreuse_22b173a/` | reload vs resident |
| 2026-11-30 | 快照套件 | `weight_reuse.py rtl-suite` | `PASS` | `../evidence/gate_acc_snapshot_6a37d3b/` | 含反压测试 |
| 2026-12-01 | 50% 中间点 | `average_snapshot.py --matched-suite` | `PASS` | `../evidence/gate_snapshot_bg50_35238ba/` | 恒省 8,474 拍 |
| 2026-12-01 | 板级布线 | `run_route.sh --registered-window-*` | `PASS` | `../evidence/registered_window_200m_a6c094b/` | 15m20s / 23m45s 一次收敛 |

## 3. 后台任务

无遗留后台任务。

## 4. 异常与处理

- **裸核 OOC `HD.CLK_SRC` 导致布线器绕线毁掉 setup（`3f25e4e` WNS −2.430 ns）**：定位到 OOC 虚拟时钟源引入 `1.57–1.90 ns` 失真 DCD（历史证据留存于 `../../archive/ooc_hold_and_timing_trials/`）；切回真实板级 `IBUFDS + BUFG` 寄存顶层（`a6c094b`）后一次布线即双向闭合。

## 5. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-04 | 归档整理自原始实验记录与证据目录 | wolf111108 |
