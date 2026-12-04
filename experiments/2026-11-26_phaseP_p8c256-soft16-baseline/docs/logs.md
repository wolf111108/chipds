# 实验日志（Logs）

- **实验名称**：`2026-11-26_phaseP_p8c256-soft16-baseline`
- **状态**：`done`
- **最后更新**：2026-12-04

---

## 1. 当前状态

| 阶段 | 状态 | 完成时间 | 备注 |
| :--- | :---: | :--- | :--- |
| Soft16 L64 定向与 14 点带宽扫描 | `done` | 2026-11-26 | 全部 `BW_PASS`，32/64/128 GB/s 饱和重合 |
| 板级寄存顶层 200 MHz 布线 (`a4d9244`) | `done` | 2026-11-26 | `WNS +0.146 ns / WHS 0.000 ns` |
| 裸核 OOC 200 MHz 收敛 (`66a39ff`) | `done` | 2026-11-28 | `WNS +0.104 ns / WHS +0.049 ns` |
| 裸核 2-tile 门级 SAIF 功耗 (`d843a93`) | `done` | 2026-11-29 | dense `3.331 W` / skip `3.738 W` |

## 2. 运行日志

| 日期 | 阶段 | 命令 / 配置 | 状态 | 输出 / 证据目录 | 备注 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| 2026-11-26 | 带宽扫描 | `measure.py sweep` (`L64`, VCS) | `PASS` | `../evidence/soft16_l64_a4d9244/` | 560 tiles × 7 档带宽 × 2 模式 |
| 2026-11-26 | 板级布线 | `run_route.sh --soft16-plane` | `PASS` | `../evidence/soft16_l64_a4d9244/` | 113,385 nets 全布通 |
| 2026-11-28 | 裸核布线 | `route_standalone_core.sh` (`66a39ff`) | `PASS` | `../evidence/soft16_sync_clear_priority_66a39ff/` | 双向 0 违例 |
| 2026-11-29 | 2-tile 功耗 | `measure.py power2 --bare-dcp` | `PASS` | `../evidence/soft16_power_bare_2tile_d843a93/` | 能耗降 31.01% |

## 3. 后台任务

无遗留后台任务。

## 4. 异常与处理

- **NFS 上 `read_saif -out_file` 写放大卡死（5h25m）**：定位到 `-out_file` 产生 39.2M 次百字节小写入（26.8× NFS 写放大）；去掉 `-out_file` 后降至 `6m47s`（快 48×）。
- **XSim 单次 SAIF 达 5.96 GB**：限制了 XSim 路径下 32-tile 全量门级功耗；已在后续 `10×256` 功耗套件中切换至 VCS 原生 SAIF（仅 ~116 MB）。

## 5. 修订记录

| 日期 | 修改内容 | 修改人 |
| :--- | :--- | :--- |
| 2026-12-04 | 归档整理自原始实验记录与证据目录 | wolf111108 |
