# `v2/sim/soft16/` —— Soft16 通用流式仿真与门级 SAIF 功耗底座库

本目录仅存放**与具体模型/实验解耦的通用硬件仿真基础设施**（SystemVerilog testbench、Vivado 功耗提取 Tcl、门级网表绑定器、流式向量生成库与两前缀差分 SAIF 能耗引擎）。

> 所有面向具体工作负载（Phase P `gate_proj`、SmolVLA Phase Q、π₀.₅ 合成/真实抓取 `INT8/INT4 KV` 等）的实验配置、驱动脚本、文档与原始报告已统一迁移至仓库顶层 [`../../../experiments/`](../../../experiments/README.md)。

---

## 1. 模块职责清单

| 文件 | 类别 | 职责 |
| :--- | :---: | :--- |
| `tb_plane.sv` | SV TB | 单平面 `V2_SOFT16_PLANE` 定向功能回归与反压记分板 |
| `tb_snapshot_reset.sv` | SV TB | `V2_ACC_SNAPSHOT` 重叠排空期间同步复位安全性定向测试 |
| `tb_stream.sv` | SV TB | 通用多 tile 双缓冲 / 24-bit 解耦半区流式记分板（同时支持行为级 RTL 与 `BW_REGISTERED_FIXTURE` 门级网表） |
| `vcs_saif_mon.sv` | SV TB | VCS 原生门级 `$set_gate_level_monitoring("on")` + `$toggle_report` 精确区间采集模块 |
| `registered_power.tcl` | Vivado Tcl | 从任意 `v2_resident_registered` 布线 DCP 导出 `funcsim` 网表，或回注 `.saif` 输出 `power.rpt` / `device_power.rpt` / `summary.json` |
| `run.py` | Python 库/CLI | Soft16 四平面位切片参考值生成（`make_reference`、`matrix`）及单核定向冒烟回归入口 |
| `replay_lib.py` | Python 库 | 流式仿真编译与运行封装（`compile_replay`、`compile_rtl_pair`、`run_rtl_trace`、`digest`、`save_csv`） |
| `vectors.py` | Python 库 | 通用矩阵乘输入打包（支持 W4 直通、W8 串行双趟、PV 高低半字节配对、跨列 IA 拼接与 MQA 跨头行拼接） |
| `block_runner.py` | Python 库 | 多算子 GEMM Block 流式回放编排、跨阵列对比与 CSV 指标汇总 |
| `fixture.py` | Python 库 | 布线后 `funcsim` 网表端口 launch/capture 寄存器适配器生成与连续赋值接线修补 |
| `component_power.py` | Python 库 | Vivado `u_dut` 层次化功耗表（PE / IA RAM / W RAM / Frontend / Dequant / Drain）拆解工具 |
| `saif_power_lib.py` | Python 库 | 门级 VCS SAIF 并行采集 + Vivado 功耗签核 + 两前缀精确差分（Head/Interior/Tail）能量重建引擎 |

---

## 2. 底座自检与定向回归

在仓库根目录执行：

```bash
# 1. Python 底座库单元测试（无需 EDA 许可证，秒级完成）
python3 -m unittest discover -s v2/sim/soft16 -p "test_*.py" -v

# 2. Soft16 单核定向 RTL 回归（需 VCS / Verilator / Icarus）
python3 v2/sim/soft16/run.py --sim vcs
```

---

## 3. 在 `experiments/` 中调用本底座的约定

各实验脚本（位于 `experiments/<exp_name>/scripts/`）通过标准相对路径将本目录加入 `sys.path`，**单向依赖**本底座，不在本目录内添加特定实验逻辑或硬编码数据路径：

```python
from pathlib import Path
import sys

REPO_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO_ROOT / "v2/sim/soft16"))

from replay_lib import CLOCK_PERIOD_NS, compile_replay, digest, save_csv
from vectors import fused_entry, prepare
from block_runner import PROFILES, report_block, run_operator
from saif_power_lib import compile_gate_pair, reconstruct_differential, run_single_gate_power
```
