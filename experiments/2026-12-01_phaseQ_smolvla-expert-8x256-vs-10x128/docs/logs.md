# 实验日志（Logs）

- **实验名称**：`2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128`
- **状态**：`done`
- **最后更新**：2026-12-04

---

## 1. 当前状态

| 阶段 | 状态 | 完成时间 | 备注 |
| :--- | :---: | :--- | :--- |
| 共享 IA 线性融合与 PV 配对验证 | `done` | 2026-12-01 | `d24f201` / `17e4a80` / `084f1e7` |
| PV 稳态窗口门级功耗探索 (`5d7b2f6`) | `done` | 2026-12-02 | 验证高稀疏窗口功耗特性 |
| 8×256 vs 10×128 整块回放 (`48844ae`) | `done` | 2026-12-02 | 96 次回放全 `BW_PASS` |
| 10×128 板级 200 MHz 布线 (`48844ae`) | `done` | 2026-12-02 | `WNS +0.044 ns / WHS 0.000 ns` |

## 2. 运行日志

| 日期 | 阶段 | 命令 / 配置 | 状态 | 输出 / 证据目录 | 备注 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| 2026-12-01 | 线性融合 | `run_phaseq_linear.sh --compare` | `PASS` | `../evidence/phaseq_linear_fused_d24f201/` | 7 投影 → 4 作业 |
| 2026-12-01 | PV 配对 | `phaseq_expert.py --pv-layout compare` | `PASS` | `../evidence/phaseq_pv_paired_17e4a80/` | paired 加速 2.22× |
| 2026-12-02 | 阵列对比 | `run_phaseq_block.sh --compare` | `PASS` | `../evidence/phaseq_array_10x128_48844ae/` | 12m20s 跑完 96 次回放 |
| 2026-12-02 | 10×128 布线 | `run_route.sh --registered-window-snapshot` | `PASS` | `../evidence/registered_snapshot_10x128_48844ae/` | 100,617 nets 全布通 |

## 3. 后台任务

无遗留后台任务。

## 4. 异常与处理

- `10×128` 布局后 `phys_opt` 对内部 hold 无效（保持 27,334 条），进入 `route_design` 后由布线器自动全部修清（hold 失败降至 0，setup 保持 `+0.044 ns`）。

## 5. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-04 | 归档整理自原始实验记录与证据目录 | wolf111108 |
