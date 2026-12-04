# 实验日志（Logs）

- **实验名称**：`2026-12-04_pi05_captured-kv8-kv4-power-edap`
- **状态**：`done`
- **最后更新**：2026-12-04

---

## 1. 当前状态

| 阶段 | 状态 | 完成时间 | 备注 |
| :--- | :---: | :--- | :--- |
| VCS 原生门级 SAIF + Vivado `read_saif` 流程探针 | `done` | 2026-12-04 | 97% 网表匹配，比 XSim 快 ~48×、SAIF 小 51× |
| Round 1 (`kv_int8`) VCS RTL + 60 个门级功耗任务 | `done` | 2026-12-04 | 60/60 `BW_PASS`，校准误差 `0.004%–0.105%` |
| Round 2 (`kv_int4`) VCS RTL + 13 个新增注意力门级任务 | `done` | 2026-12-04 | 全部 `BW_PASS`，复用 4 个不变 W4 线性层 |
| EDAP / $\text{EDAP}/N_{\text{MAC}}^2$ 汇总与 `cmp` 审计 | `done` | 2026-12-04 | `OK=74, BAD=0`，`/tmp` 与 `/dev/shm` 零残留 |

## 2. 运行日志

| 日期 | 阶段 | 命令 / 配置 | 状态 | 输出 / 证据目录 | 备注 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| 2026-12-04 | 初次全套运行 | `run_pi05_captured_suite.sh` | `60/60 仿真完成` | `../evidence/pi05_captured_power_10x256_fb22ccb/logs/pi05_captured_suite.log` | 汇总时遇 `pv` 63/64 `dequant` 行省略 |
| 2026-12-04 | 修复后续跑 | `run_pi05_captured_suite.sh` (resume) | `PASS` (`rc=0`) | `../evidence/pi05_captured_power_10x256_fb22ccb/logs/pi05_captured_suite_resume.log` | 秒级汇总 `kv_int8` 并跑完 `kv_int4` |
| 2026-12-04 | EDAP 复算 | `compute_edap.py` | `PASS` | `../evidence/pi05_captured_power_10x256_fb22ccb/edap_summary.csv` | 生成纯核与全片双口径表 |

## 3. 后台任务

无遗留后台任务（`/tmp` 与 `/dev/shm` 所有瞬态网表与 `.saif` 均已自动清理）。

## 4. 异常与处理

1. **首次上传 `pi05_phaseq_gemm_samples.zip` 截断（96.75 MiB）**：通过 ZIP 本地文件头扫描确认缺尾部中央目录，重新上传完整 228 MB 压缩包后 `testzip()` 校验通过。
2. **`pv (skip_l64_snapshot_reuse)` 中 `ValueError: hierarchy dequant: matched 63/64 rows`**：因 `pv` 跳零率达 `98.48%`，1 路反量化器功率 `< 0.001 W` 被 Vivado `By Hierarchy` 省略；更新 `parse_components()` 允许叶级数组 `0 <= len <= expected` 后无损续跑完成（`fb22ccb`）。

## 5. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-04 | 创建并完成实验全过程记录与归档 | wolf111108 |
