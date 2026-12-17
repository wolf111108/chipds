# chipds —— 面向 VLA 模型的位切片稀疏（BSC）+ DSP 打包 GEMM 加速器

本项目包含 **VC709（`xc7vx690tffg1761-2`）200 MHz 位切片稀疏 GEMM 硬件核设计与通用验证/功耗底座（[`v2/`](v2/)）**，以及与之完全解耦的 **硬件消融与真实 VLA 工作负载（SmolVLA / π₀.₅）映射实验管理体系（[`experiments/`](experiments/)）**。

> 本 README 仅介绍项目架构、目录分工与实验总索引；各实验的设置、脚本、运行日志与原始工具输出均自包含在 [`experiments/<exp_name>/`](experiments/README.md) 与 `outputs/<exp_name>/` 下，不在此重复堆砌。

---

## 1. 顶层目录架构（设计代码与实验解耦）

参考 `VLA_tcs2` 规范，仓库按「**可复用硬件/仿真底座** → **自包含实验与文档** → **运行期大产物**」三层严格解耦：

```text
chipds_new/
├── README.md                  # 本文件（架构总览、快速开始与实验导航索引）
│
├── v2/                        # ★ 当前主线硬件设计与通用验证/功耗底座（不含特定实验逻辑）
│   ├── rtl/                   # 可综合 RTL（v2_gemm_core：16-K 稀疏前端、DSP 2×3 打包、Soft16 累加、双 ACC 快照、24-bit 解耦半区）
│   ├── impl/                  # VC709 板级寄存顶层、OOC 约束与 Vivado 200 MHz 自动布局布线 Tcl
│   ├── sim/                   # 通用验证底座（unit / quick / uvm / bandwidth / soft16 流式 TB 与 VCS SAIF 差分功耗库）
│   ├── model/                 # 解析带宽模型
│   ├── scripts/               # 通用硬件编译、UVM 与 Vivado 实现入口（run_quick / run_uvm / run_route）
│   └── docs/                  # 硬件接口合同（INTERFACE.md）与签核矩阵（VERIFICATION.md）
│
├── experiments/               # ★ 一切性能、时序、功耗与 VLA 映射实验的唯一入口（见 experiments/README.md）
│   ├── README.md              # 实验管理规范与全量索引
│   ├── new_experiment.sh      # 新实验标准脚手架生成脚本
│   ├── _template/docs/        # 固定三件套模板：experiment_setup.md / results.md / logs.md
│   ├── <YYYY-MM-DD>_<phase>_<topic>/  # 里程碑实验（含 configs/ · scripts/ · docs/ · evidence/）
│   └── archive/               # 早期原型、row32 基线、OOC hold 试错与调试探针分类归档
│
├── outputs/                   # ★ 实验运行期大体积产物（.dcp / .saif / .mem / simv，与实验同名，.gitignore 不入库）
│
└── rtl/, rtl_v2/, rtl_board/, rtl_npu/, sim_v2/, sim_board/, docs/, syn/, PR/, ...
                               # 历史 v1 / 板级 UART 原型 / 早期 ASIC 流程基线（冻结保留对照）
```

---

## 2. 快速开始

### 2.1 加载 EDA 环境（`gpupro6000a` / `gpupro6000c`）

```bash
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh
```

### 2.2 运行硬件底座自检与物理实现

```bash
# 1. 通用仿真与门级功耗底座 Python 单元测试（无需 EDA 许可证）
python3 -m unittest \
  v2/sim/soft16/test_window_fixture.py \
  v2/sim/soft16/test_vectors_geometry.py \
  v2/sim/soft16/test_saif_power_lib.py -v

# 2. Soft16 单核定向功能回归
python3 v2/sim/soft16/run.py --sim vcs

# 3. VC709 10×256 @ 200 MHz 板级布局布线
bash v2/scripts/run_route.sh --registered-window-snapshot outputs/route-10x256-snapshot 10 256 768 5.0
```

### 2.3 创建或复现实验

```bash
# 新建标准实验骨架（自动创建 configs / scripts / docs / evidence 与 outputs/<exp_name>）
bash experiments/new_experiment.sh 2026-12-05 phaseR my-topic

# 复现真实采样 pi0.5 (INT8 KV & INT4 KV) 10x256 门级 SAIF 功耗与 EDAP 套件
bash experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/scripts/run_pi05_captured_suite.sh \
  pi05_phaseq_gemm_samples.zip \
  outputs/2026-12-04_pi05_captured-kv8-kv4-power-edap/suite
```

---

## 3. 实验总索引（`experiments/`）

每个实验均配备固定结构的三件套文档（`experiment_setup.md` / `results.md` / `logs.md`）与 `cmp` 校验的原始工具输出（`evidence/`）：

| 实验 | 阵列与频率 | 主题与核心实测结论 | 状态 |
| :--- | :---: | :--- | :---: |
| [`2026-11-26_phaseP_p8c256-soft16-baseline`](experiments/2026-11-26_phaseP_p8c256-soft16-baseline/docs/results.md) | `8×256` @ 200 MHz | Soft16 L64 基线（340 DSP）、板级 `+0.146 ns` 与裸核 OOC `+0.104/+0.049 ns` 收敛、14 点带宽扫描（**1.851×**）与 2-tile 裸核功耗 | `done` |
| [`2026-11-30_snapshot_p8c256-wreuse-sparsity`](experiments/2026-11-30_snapshot_p8c256-wreuse-sparsity/docs/results.md) | `8×256` @ 200 MHz | 128 B IA 窗口 + 双 ACC 快照 + 权重驻留：板级 200 MHz 收敛，受控三档稀疏率证明快照恒省 **8,474 拍**（高稀疏端达 **7.763×**） | `done` |
| [`2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128`](experiments/2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/docs/results.md) | `8×256` vs `10×128` @ 200 MHz | 真实采样 SmolVLA Expert 线性融合 + PV 配对（`2.22×`）；`10×128` 200 MHz 收敛（`+0.044 ns`）并论证保留满 `C=256` 列宽的必要性 | `done` |
| [`2026-12-03_pi05_10x256-200mhz-mqa-bg50`](experiments/2026-12-03_pi05_10x256-200mhz-mqa-bg50/docs/results.md) | `10×256` @ 200 MHz | 24-bit 独立 W/IA 半区 + IA `DOB_REG=1` + 快照二级扇出：板级 200 MHz 双收敛（`+0.099 / +0.166 ns`），8 头 MQA 省 **87.5%** KV 权重流量 | `done` |
| [`2026-12-04_pi05_captured-kv8-kv4-power-edap`](experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/results.md) | `10×256` @ 200 MHz | 真实采样 π₀.₅（`INT8 KV` vs `INT4 KV`）VCS 门级 SAIF 功耗与 EDAP 签核：达 **`4.523 ms / 21.549 mJ / 99.64 GOPS/W`**，纯核 $\text{EDAP}/N_{\text{MAC}}^2$ 优 **`3.962×`**（全片优 **`4.094×`**） | `done` |
| [`2026-12-05_power_pblock-colocation-10x256`](experiments/2026-12-05_power_pblock-colocation-10x256/docs/results.md) | `10×256` @ 200 MHz | Pblock 布局共置消融：6-CR 紧凑共置 200 MHz 收敛（`WNS +0.047 ns`），关停 4 个时钟区恒省 `Clocks` **`~0.080 W`**（`pv` 省 `5.03%`），定位 `Signals` 源于横向广播与簇内高频短线负载 | `done` |
| [`2026-12-05_power_row-zero-gating-10x256`](experiments/2026-12-05_power_row-zero-gating-10x256/docs/results.md) | `10×256` @ 200 MHz | 行对级 + 单行级零值操作数隔离（`V2_ROW_ZERO_GATE`）：`DSP48E1` `CEM` `425/425` 门控、单算子降 `1.50%–22.10%`，π₀.₅ Block 9 整块 KV8/KV4 分别降 **`1.58%/1.48%`**（纯 RTL）与 **`4.21%/4.14%`**（+6-CR），`KV4` 达 **`20.657 mJ / 103.94 GOPS/W / 核 EDAP 9.683`** | `done` |
| [`experiments/archive/`](experiments/archive/README.md) | 历史演进 | 早期 `row32` 基线、裸核 OOC 18 轮 hold 微调与 XSim 门级 bit0 探针分类归档 | `archived` |

---

## 4. 历史版本文档入口（冻结保留）

- `v1` 上板验证平台（UART + 指令 BRAM + DSE 2×3 PE）：[平台说明](docs/board_v1/README.md) · [验证记录](docs/board_v1/VERIFICATION.md) · [W4 NPU 记录](docs/experiments/NPU_W4.md)
- `rtl_v2` M00–M11 规范实现与早期 ASIC 资料：[文档总导航](docs/INDEX.md) · [历史项目概览](docs/legacy/PROJECT_OVERVIEW.md)
