# `v2/` —— VC709 位切片稀疏 GEMM 硬件设计与验证底座

本目录包含 **独立稀疏矩阵核心（`v2_gemm_core`）的可综合 RTL、VC709 物理实现流程与通用验证/功耗基础设施**。

> **解耦约定**：本目录只保留与特定 VLA 模型实验无关的硬件设计与通用验证工具；所有面向具体模型工作负载（Phase P、SmolVLA Phase Q、π₀.₅ `INT8/INT4 KV` 等）的实验配置、脚本、三件套文档与原始证据统一存放在 [`../experiments/`](../experiments/README.md)。

---

## 1. 目录结构

| 子目录 | 职责 |
| :--- | :--- |
| [`rtl/`](rtl/) | 可综合 SystemVerilog 核心源码与 `files.f`（16-K 共享有效掩码稀疏前端、2×3 DSP48E1 打包乘法、Soft16 单平面累加器、可选 `drain_q` 双 ACC 快照、24-bit 独立 W/IA 半区、64 路 PoT 反量化排空） |
| [`impl/`](impl/README.md) | VC709（`xc7vx690tffg1761-2`）板级寄存顶层 `v2_resident_registered`、OOC 约束模板、Vivado 自动布局布线与快照路径静态时序检查 Tcl |
| [`sim/`](sim/soft16/README.md) | 通用验证底座：`unit/`（前端与 DSP 原语单测）、`quick/`（定向回归）、`uvm/`（UVM 1.2 随机回归）、`bandwidth/`（通用带宽模型回放）、`soft16/`（流式 TB、网表绑定器、VCS SAIF 监视器与两前缀精确差分功耗引擎） |
| [`model/`](model/bandwidth.md) | 独立解析带宽调度模型与单元测试 |
| [`scripts/`](scripts/) | 通用硬件回归与综合布线入口：`run_quick.sh`、`run_uvm.sh`、`run_route.sh`、`route_standalone_core.sh` |
| [`docs/`](docs/VERIFICATION.md) | 硬件规范文档：[接口合同](docs/INTERFACE.md)、[架构方案](docs/PLAN.md)、[验证与签核矩阵](docs/VERIFICATION.md) |

---

## 2. 硬件设计快速自检（不依赖外部模型数据）

在仓库根目录执行：

```bash
# 1. Python 仿真/网表绑定/SAIF 功耗底座单元测试（秒级，无需许可证）
python3 -m unittest \
  v2/sim/soft16/test_window_fixture.py \
  v2/sim/soft16/test_vectors_geometry.py \
  v2/sim/soft16/test_saif_power_lib.py -v

# 2. 小阵列端到端四平面与 Soft16 定向回归
bash v2/scripts/run_quick.sh --p 2 --c 7 --k 17 --last-k 3 --check-all-planes --out outputs/v2-small
python3 v2/sim/soft16/run.py --sim vcs

# 3. UVM 随机种子回归（VCS）
bash v2/scripts/run_uvm.sh 101 202 303

# 4. VC709 200 MHz（5.000 ns）10×256 板级寄存顶层布局布线
bash v2/scripts/run_route.sh --registered-window-serial   outputs/route-10x256-serial   10 256 768 5.0
bash v2/scripts/run_route.sh --registered-window-snapshot outputs/route-10x256-snapshot 10 256 768 5.0
```
