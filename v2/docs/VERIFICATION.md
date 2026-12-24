# `v2` 硬件验证与签核索引（Verification Matrix）

本文档聚焦 `v2` 矩阵核（`v2_gemm_core` 及板级寄存封装 `v2_resident_registered`）的**功能验证矩阵、RTL 规范符合性与物理实现签核基线**。

> 设计代码与实验数据已解耦：所有面向具体模型工作负载的性能消融、200 MHz 布局布线演进、门级 SAIF 功耗与 EDAP 实验均独立归档于 [`../../experiments/`](../../experiments/README.md)；早期逐轮调试历史全文保留于 [`../../experiments/archive/VERIFICATION_HISTORY.md`](../../experiments/archive/VERIFICATION_HISTORY.md)。

---

## 1. 模块级与通用功能回归矩阵

在仓库根目录执行，均不依赖任何外部模型样本包：

| 验证层级 | 覆盖模块 / 特性 | 入口命令 | 通过判据 |
| :--- | :--- | :--- | :--- |
| Python 底座单元测试 | 门级网表端口绑定（`fixture.py`）、位切片分块与配对几何（`vectors.py`）、两前缀精确差分 SAIF 能量与层次功耗解析（`saif_power_lib.py`）、带宽模型 | `python3 -m unittest v2/sim/soft16/test_window_fixture.py v2/sim/soft16/test_vectors_geometry.py v2/sim/soft16/test_saif_power_lib.py` | 全部 `OK` |
| 模块定向测试 | `mm_tile_frontend`（16-K 共享有效掩码与跳零）、`v2_pe_cluster` + Xilinx `DSP48E1` 原语、`v2_dequant`、`v2_shared_stripe_ram` | `bash v2/sim/unit/run_frontend.sh`<br>`python3 v2/sim/unit/run_pe.py --unisim-src "$XILINX_VIVADO/data/verilog/src"` | 0 mismatch |
| 整核快速回归 | 小阵列端到端四平面重建、32/64 路排出、输出反压、快照期间同步复位安全性（`tb_snapshot_reset.sv`） | `bash v2/scripts/run_quick.sh --p 2 --c 7 --k 17 --last-k 3 --check-all-planes --out outputs/quick`<br>`python3 v2/sim/soft16/run.py --sim vcs` | `PASS` |
| UVM 随机回归 | 随机稀疏率、边界 `K`、命令握手与输出背压（UVM 1.2 + VCS） | `bash v2/scripts/run_uvm.sh 101 202 303` | `UVM_ERROR=0, UVM_FATAL=0` |

---

## 2. VC709（`xc7vx690tffg1761-2`）200 MHz 物理实现签核基线

所有已签核检查点均满足：`5.000 ns` 时钟（`uncertainty 0.200 ns`）、`100%` 网络布通、`0` 路由错误、`0` DRC 错误、setup / hold / pulse-width 失败端点数全为 `0`。

| 阵列规模 | 顶层与配置 | 提交 | WNS / WHS (ns) | LUT / FF / BRAM / DSP | 适用范围与归档链接 |
| :---: | :--- | :---: | ---: | ---: | :--- |
| `8×256` | `v2_gemm_core`（窄口裸核 OOC） | `66a39ff` | `+0.104 / +0.049` | 59,810 / 83,193 / 320 / 340 | 仅限窄 IA 写口单 ACC；[实验 1](../../experiments/2026-11-26_phaseP_p8c256-soft16-baseline/docs/results.md) |
| `8×256` | `v2_resident_registered`（板级 `serial` / `snapshot`） | `a6c094b` | `+0.162 / 0.000`<br>`+0.005 / 0.000` | 60,682 / 84,246 / 320 / 340<br>74,627 / 117,277 / 320 / 340 | 板级寄存顶层；[实验 2](../../experiments/2026-11-30_snapshot_p8c256-wreuse-sparsity/docs/results.md) |
| `10×128` | `v2_resident_registered`（板级 `snapshot`） | `48844ae` | `+0.044 / 0.000` | 51,907 / 79,631 / 200 / 215 | 板级寄存顶层；[实验 3](../../experiments/2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/docs/results.md) |
| **`10×256`** | **`v2_resident_registered`（板级 `serial` / `snapshot`，24-bit 解耦半区）** | **`af5acbf`** | **`+0.099 / 0.000`**<br>**`+0.166 / 0.000`** | **72,466 / 100,425 / 328 / 425**<br>**91,166 / 141,506 / 328 / 425** | **当前主线签核基线**（含门级 SAIF 功耗与 EDAP）；[实验 4](../../experiments/2026-12-03_pi05_10x256-200mhz-mqa-bg50/docs/results.md) · [实验 5](../../experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/results.md) |

---

## 3. 对照仓库 RTL 规范

设计采用单时钟、同步高复位、单模块文件、具名参数与端口、双语文件头及 `Author: wolf111108`。SRAM、乘积载荷和指数表由所有权及有效位限定访问。DSP48E1 wrapper 隔离器件原语和行为仿真模型。可综合核心中不含参数扫描、指令译码或异常状态机；有效配置、命令互斥与 bank 归属由外围调度器遵守，验证环境逐拍检查这些前提。

端口位序、复位边界、组合状态输出和 OOC 预算详见 [接口合同](INTERFACE.md)。

## 2026-12-24 · V5 Snapshot 与行级零门控消融

[原始报告、逐算子数据与绘图复核](../../experiments/2026-12-24_v5_snapshot_rzg/README.md)。VC709 200 MHz，D1/D2 新网表时序收敛，18 项 Block 9 RTL 与门级周期逐项一致。D3 沿用此前 Warm 结果。全片动态功耗取自布线后功能仿真 SAIF，不含片外 DRAM 和静态功耗。
