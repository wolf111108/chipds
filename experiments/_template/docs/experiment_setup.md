# 实验设置（Experiment Setup）

> 本文档在实验开跑**前**填写。章节为固定结构，不可删除；无内容写「无」。

- **实验名称**：<exp_name>
- **状态**：draft（draft / running / done / aborted）
- **负责人**：wolf111108
- **创建日期**：YYYY-MM-DD
- **相关前序实验**：无

---

## 1. 实验目的

-

## 2. 环境与版本

| 项目 | 值 |
| :--- | :--- |
| 主机与环境 | `gpupro6000a` / `gpupro6000c` · Python 3.12 + NumPy |
| 仓库分支与提交 | `git rev-parse HEAD` |
| RTL / 门级仿真器 | Synopsys VCS `P-2019.06-SP2-9` |
| 综合 / 布线 / 功耗工具 | Xilinx Vivado `2018.3`（`xc7vx690tffg1761-2`） |

## 3. 硬件配置与输入数据源

| 项目 | 值 |
| :--- | :--- |
| 物理阵列与排空通道 | `P × C × K_MAX` · `ROW_DRAIN_LANES` |
| 时钟周期与片外带宽 | `5.000 ns`（`200.0 MHz`） · 输入带宽 `GB/s` |
| 路由检查点（DCP）与 SHA256 | （若涉及门级/功耗，列出 DCP 路径与 SHA256；纯 RTL 写「无」） |
| 工作负载样本与 SHA256 | （列出真实抓取包 / 合成种子及 `manifest.json` SHA256） |

## 4. 评测协议

| 项目 | 值 |
| :--- | :--- |
| 计时边界 | 首次输入 SRAM 写入至末次 `drain_done` 采样沿 |
| 正确性校验 | 逐拍比对全部有效 lane 的 ACC32、FP32、坐标与掩码（`BW_PASS`） |
| 核心指标 | 周期、延迟 (ms)、等效 dense GOPS、片外字节、核动态功耗 `u_dut` (W)、能耗 (mJ)、EDAP |

## 5. 实验变量与分组

| 组名 | 配置文件（`configs/`） | 自变量取值 | 固定控制项 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| baseline | | | | |

## 6. 运行命令

```bash
# 从仓库根目录执行
bash experiments/<exp_name>/scripts/run_all.sh
```

## 7. 输出与证据目录映射

| 类别 | 路径 | 入库策略 | 状态 |
| :--- | :--- | :---: | :---: |
| 大体积运行产物（`.dcp` / `.saif` / `.mem` / `simv`） | `outputs/<exp_name>/` | 不入库（`.gitignore`） | pending |
| 小体积原始工具报告（`.rpt` / `.csv` / `.json` / `.log`） | `experiments/<exp_name>/evidence/` | 入库（`cmp` 校验） | pending |

## 8. 风险与引用限制

- 引用任何性能、时序或功耗数字时，必须同时注明：物理阵列规模、是否完成布线时序闭合、功耗边界（纯核 `u_dut` vs 全片顶层，是否含片外 DRAM）及数据来源（真实推理抓取 vs 合成稀疏不可混图）。
