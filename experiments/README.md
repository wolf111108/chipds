# `experiments/` —— 硬件架构与模型映射实验管理规范

本目录是**所有硬件性能、物理实现（STA/布线）、门级功耗与 VLA 工作负载映射实验的唯一入口**，设计思想与目录结构对齐 `VLA_tcs2/experiments/`。

核心解耦原则：
1. **设计底座与实验彻底分离**：可综合 RTL（[`../v2/rtl/`](../v2/rtl/)）、Vivado 物理实现流程（[`../v2/impl/`](../v2/impl/)）与通用流式仿真/门级 SAIF 功耗库（[`../v2/sim/soft16/`](../v2/sim/soft16/)）**绝不包含**特定模型实验逻辑、硬编码样本路径或单次消融脚本。
2. **实验自包含与单向依赖**：每次实验（或一组同主题消融）在本目录下拥有独立的 `configs/`、`scripts/`、`docs/` 与 `evidence/`，单向调用 `v2/` 底座库，**实验子目录之间互不交叉导入**。
3. **大体积产物与小体积证据分离**：运行期生成的大体积文件（`.dcp`、`.saif`、`.mem`、`simv`）统一写入仓库顶层 `outputs/<exp_name>/`（`.gitignore` 忽略，不入库）；小体积原始工具报告（`.rpt`、`.csv`、`summary.json`、`.log`）保留在 `experiments/<exp_name>/evidence/` 入库备查。

---

## 1. 实验子目录固定结构

```text
experiments/
├── README.md                # 本规范与全量实验索引
├── new_experiment.sh        # 快速创建标准实验子目录的脚手架脚本
├── _template/               # 固定章节文档模板
│   └── docs/
│       ├── experiment_setup.md
│       ├── results.md
│       └── logs.md
├── <YYYY-MM-DD>_<phase>_<topic>/   # 里程碑实验（每实验一目录）
│   ├── configs/             # 本实验自包含参数与哈希配置（*.json / *.yaml）
│   ├── scripts/             # 本实验专属启动/分析/汇总脚本与单测（*.sh / *.py）
│   ├── tasks/               # 可选一层子实验嵌套（无子实验时可为空）
│   ├── docs/
│   │   ├── experiment_setup.md   # 实验设置（开跑前填写，8 个固定章节）
│   │   ├── results.md            # 结果记录（结论先行 + 分组表 + 引用限制，6 个固定章节）
│   │   ├── logs.md               # 运行日志与异常处理（过程追踪，5 个固定章节）
│   │   └── figures/              # 图表（*.png / *.svg / *.pdf）
│   └── evidence/            # 入库的小体积原始工具报告（.rpt / .csv / .json / .log，逐字节 cmp 校验）
└── archive/                 # 早期原型、row32 基线、单步 OOC hold 微调与门级 bit0 排查归档
```

---

## 2. 命名与生命周期规范

1. **命名格式**：`<YYYY-MM-DD>_<phase>_<topic>`（例如 `2026-12-04_pi05_captured-kv8-kv4-power-edap`）。同主题多组配置（如 `dense` / `skip` / `snapshot_reuse`，或 `kv_int8` / `kv_int4`）在同一实验内部通过 `configs/` 或命令行参数区分，不拆散成多个顶层目录。
2. **创建新实验**：
   ```bash
   bash experiments/new_experiment.sh 2026-12-05 phaseR my-hardware-topic
   ```
   脚手架会自动创建 `experiments/<exp_name>/{configs,scripts,docs/figures,evidence,tasks}` 及同名运行输出目录 `outputs/<exp_name>/`。
3. **三件套文档职责分工（互补不重复）**：
   - `docs/experiment_setup.md`：**测什么、怎么测**——科学问题、EDA 工具与源码 commit、硬件阵列配置（`P×C×K_MAX`、时钟、带宽）、输入样本与 DCP 的 SHA256、变量分组、可复制复现命令、`outputs/` 与 `evidence/` 路径映射、适用边界与风险。
   - `docs/results.md`：**测出了什么结论**——摘要、结论先行总表、分组对比分析、可执行架构结论、遗留问题与后续计划（**所有指标必须随引用标注物理范围与限制条件**）。
   - `docs/logs.md`：**运行过程发生了什么**——阶段完成状态、运行命令时间线、后台任务记录、运行中遇到的报错定位与修复措施。

---

## 3. 里程碑实验总索引

| 实验目录 | 硬件规模与频率 | 核心主题与关键结论 | 状态 | 文档入口 |
| :--- | :---: | :--- | :---: | :---: |
| [`2026-11-26_phaseP_p8c256-soft16-baseline`](2026-11-26_phaseP_p8c256-soft16-baseline/docs/results.md) | `8×256` @ 200 MHz | Soft16 L32→L64 架构建立：VC709 板级 `WNS +0.146 ns` 与裸核 OOC（`66a39ff` `WNS +0.104 / WHS +0.049`）双收敛；560-tile `gate_proj` 端到端 **1.851×**，14 点带宽扫描验证 27.2 GB/s 端口上限；2-tile 裸核功耗 `3.331 / 3.738 W` | `done` | [Setup](2026-11-26_phaseP_p8c256-soft16-baseline/docs/experiment_setup.md) · [Results](2026-11-26_phaseP_p8c256-soft16-baseline/docs/results.md) · [Logs](2026-11-26_phaseP_p8c256-soft16-baseline/docs/logs.md) |
| [`2026-11-30_snapshot_p8c256-wreuse-sparsity`](2026-11-30_snapshot_p8c256-wreuse-sparsity/docs/results.md) | `8×256` @ 200 MHz | 128 B IA 窗口 + 双 ACC 快照（`V2_ACC_SNAPSHOT`）+ 权重驻留：板级 200 MHz 收敛（`serial +0.130 ns` / `snapshot +0.005 ns`）；受控三档稀疏率（23.9% / 50% / 90.6%）证明快照恒省 **8,474 拍**，高稀疏端再提速 **1.398×**（相对 dense **7.763×**） | `done` | [Setup](2026-11-30_snapshot_p8c256-wreuse-sparsity/docs/experiment_setup.md) · [Results](2026-11-30_snapshot_p8c256-wreuse-sparsity/docs/results.md) · [Logs](2026-11-30_snapshot_p8c256-wreuse-sparsity/docs/logs.md) |
| [`2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128`](2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/docs/results.md) | `8×256` vs `10×128` @ 200 MHz | 真实采样 SmolVLA Action Expert 全块映射：共享 IA 列拼接融合 + PV 高低半字节配对（提速 **2.22×**，`8×256` 整块 `3.015 ms / 222.3 GOPS`）；`10×128` 一次布线收敛（`WNS +0.044 ns`，资源降 ~35%，PV 再快 **1.54×**），同时证明不可牺牲 `C=256` 列宽，导出 `10×256` 终局形态 | `done` | [Setup](2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/docs/experiment_setup.md) · [Results](2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/docs/results.md) · [Logs](2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/docs/logs.md) |
| [`2026-12-03_pi05_10x256-200mhz-mqa-bg50`](2026-12-03_pi05_10x256-200mhz-mqa-bg50/docs/results.md) | `10×256` @ 200 MHz | 24-bit 独立 W/IA 半区 + IA BRAM 硬核寄存 + 快照二级扇出：板级 200 MHz 双收敛（`serial +0.099 ns` / `snapshot +0.166 ns`）；8 头 MQA 跨头共享 KV 削减 **87.5%** KV 权重流量，合成 π₀.₅ BG50 单层 `5.599 ms`（**2.124×**） | `done` | [Setup](2026-12-03_pi05_10x256-200mhz-mqa-bg50/docs/experiment_setup.md) · [Results](2026-12-03_pi05_10x256-200mhz-mqa-bg50/docs/results.md) · [Logs](2026-12-03_pi05_10x256-200mhz-mqa-bg50/docs/logs.md) |
| [`2026-12-04_pi05_captured-kv8-kv4-power-edap`](2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/results.md) | `10×256` @ 200 MHz | 真实采样 π₀.₅ Block 9（`INT8 KV` vs `INT4 KV`）VCS 门级 SAIF（`97%` 匹配）+ Vivado 功耗与 EDAP 签核：KV8 快照驻留达 `5.185 ms / 24.545 mJ`（核 EDAP 优 **3.034×**）；KV4 进一步达 **`4.523 ms / 21.549 mJ / 99.64 GOPS/W`**，归一化 $\text{EDAP}/N_{\text{MAC}}^2$ 达 **`10.094` $/\text{GMAC}^2$**（优 **3.962×**） | `done` | [Setup](2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/experiment_setup.md) · [Results](2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/results.md) · [Logs](2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/logs.md) |
| [`2026-12-05_power_pblock-colocation-10x256`](2026-12-05_power_pblock-colocation-10x256/docs/results.md) | `10×256` @ 200 MHz | 物理布局共置（Pblock）与 `power_opt_design` 对照：6-CR 紧凑共置（`X0Y2:X1Y4`）200 MHz 全收敛（`WNS +0.047 ns`，核活跃时钟区 `10→6`），`Clocks` 恒省 **`0.079–0.080 W`**（高稀疏 `pv` 核动态降 **`5.03%`**）；定量证伪纵向通道跨区连线主导 `Signals`，明确指向 RTL 级操作数隔离 | `done` | [Setup](2026-12-05_power_pblock-colocation-10x256/docs/experiment_setup.md) · [Results](2026-12-05_power_pblock-colocation-10x256/docs/results.md) · [Logs](2026-12-05_power_pblock-colocation-10x256/docs/logs.md) |
| [`2026-12-05_power_row-zero-gating-10x256`](2026-12-05_power_row-zero-gating-10x256/docs/results.md) | `10×256` @ 200 MHz | RTL 行对级（E1–E3）+ 单行级（E4–E6）零值操作数隔离（`V2_ROW_ZERO_GATE`）：`425/425` 颗 `DSP48E1` 的 `CEM` 可门控、`2 组` 200 MHz 路由全收敛（`WNS +0.196 / +0.011 ns`），实采 π₀.₅ 三档全量门级 SAIF 得 `PE array` 省 `0.146–0.310 W`（`4.55%–38.64%`），`u_dut` 核动态降 **`1.50% / 3.07% / 14.82%`**（叠加 6-CR 后 **`4.11% / 5.84% / 22.10%`**），周期逐拍恒等、代价为 `FF +6.0%~+6.7%` 与 `Signals +0.020–0.064 W` | `done` | [Setup](2026-12-05_power_row-zero-gating-10x256/docs/experiment_setup.md) · [Results](2026-12-05_power_row-zero-gating-10x256/docs/results.md) · [Logs](2026-12-05_power_row-zero-gating-10x256/docs/logs.md) |

---

## 4. 历史演进与调试归档

早期架构探索（`row32` DSP48 累加器基线）、裸核 OOC 输入保持时间逐步排查（18 轮中间试错）与 XSim 门级 `initial force` bit 0 探针已分类整理至 [`archive/README.md`](archive/README.md)，完整原始时间线见 [`archive/VERIFICATION_HISTORY.md`](archive/VERIFICATION_HISTORY.md)。
