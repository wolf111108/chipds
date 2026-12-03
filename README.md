# chipds — BSC + DSP packing + PoT

10×256 的 SmolVLA 与 π₀.₅ Expert 三组消融命令见 [Soft16 测试说明](v2/sim/soft16/README.md)。

## VC709 稀疏 GEMM v2

[v2 实现与复现说明](v2/README.md)包含 3 MiB 片上操作数缓冲、按 16 个 K 检测的单平面稀疏计算核、功能仿真和 Vivado OOC 入口。

## VC709 重建交付：UART + 指令 BRAM + GEMM / Softmax

板级 NPU 采用固定 signed INT4 权重、紧凑权重镜像和 DSE 2×3 PE。实验配置、50% BG 跳过、分段延迟与 SAIF 功耗复现见 [W4 NPU 验证记录](docs/experiments/NPU_W4.md)。

新增真实 RTL、独立 Python 参考模型、UART/AXI 行为仿真、板级 UVM 和上位机串口客户端。源码与使用入口见 [第一版上板验证平台](docs/board_v1/README.md)；实际结果与未验收边界见 [验证记录](docs/board_v1/VERIFICATION.md)。

```sh
python sim_board/run.py --suite smoke --check-checker
python sim_board/run.py --suite full --physical --check-checker
```

Python 3.10+、Icarus 12+；默认 P2/C16。这里的功能仿真通过不等同于 UVM/Vivado/实际板卡验收。真实 IP 与板级工程步骤独立记录。

---

当前开发分支：`docs/bsc-dsp-v2-spec`。独立 v2 core 的默认配置使用双 BSC bank、共享 K 精确稀疏跳过、2×2 DSP packing、ACC32 累加和三级 PoT/RNE 量化流水线。一个 job 完成一个输出 tile 的完整 K 归约；较大 M/N 由主机分块。

| 合同 | 当前范围 |
| --- | --- |
| Spec | v1.1；外部命令 wire version 仍为1 |
| Profile | P=2/4/8，C=16..256且为16倍数，K≤768 |
| 数值 | ACT4/6/8/10/12，W4/W8，Q4/Q8，bias32，exponent −31..31 |
| 协议 | 单clk、同步高有效复位；ready/valid、event、static、lookup显式区分 |
| 实现 | M00–M11核心已实现；当前结果与待验收项见 [验证记录](docs/verification/VALIDATION.md) |
| FPGA边界 | 行为存储与DSP后端可选择；综合/资源/布线时序分别验收 |

## 文档

- [BRAM后端与IP替换](docs/rtl_v2/BRAM_BACKEND.md)；[BRAM验证记录](docs/verification/BRAM_VALIDATION.md)。
- [文档导航](docs/INDEX.md)：规范、实现、验证和历史资料的唯一索引。
- [功能与接口合同](docs/spec_v2/INDEX.md)；[RTL设计手册](docs/RTL_Design_Manual_v1.1.md)。
- [96条规则逐项对照](docs/review/RTL_STYLE_AUDIT.md)；[本轮重构结果](docs/review/REFACTOR_SUMMARY.md)。
- [验证使用手册](docs/verification/GUIDE.md)；[测试追踪表](docs/verification/TRACEABILITY.md)。

## 构建与检查

从仓库根目录运行。Python模型只用标准库；静态检查需要锁定的pyslang；可移植RTL回归使用Icarus Verilog；core/quant/dsp/bram也支持 `--rtl-sim verilator`，两者都不可用时可用 `--rtl-sim vcs`。

```sh
python -m pip install -r sim_v2/requirements-lint.txt
python scripts/check_rtl_style.py
python scripts/check_rtl_v2.py
python sim_v2/run.py models
python sim_v2/run.py core --p 2 --c 16 --seed 1 --check-checker
python sim_v2/run.py quant --seed 1 --check-checker
python sim_v2/run.py dsp
python sim_v2/run.py bram --p 8 --c 256 --seed 42 --check-checker
```

有UVM源和支持的模拟器时：

```sh
python sim_v2/run.py lint --target all --uvm-home /path/to/uvm
python sim_v2/scripts/regress.py --suite units --sim vcs --seeds 1 7 42
python sim_v2/scripts/regress.py --suite system --sim vcs --seeds 1 7 42
```

`--dry-run`只生成计划；缺工具返回2；真实回归必须有成功标记及零错误。日志、源码hash和JSON结果保存在`sim_v2/out/`。完整后端选项见验证手册。

Vivado v2独立入口：

```sh
vivado -mode batch -source scripts/vivado/implement_rtl_v2.tcl
```

默认VC709器件，P8/C256，10ns参考预算；参数和组合边界见 [spec §08](docs/spec_v2/08_RTL_CONFORMANCE.md)。脚本存在不代表综合或STA已通过。

## 目录

| 路径 | 用途 |
| --- | --- |
| `rtl_v2/` | 当前M00–M11、profile和生产filelist |
| `rtl/dsp/` | v2复用的DSP算术核心与厂商wrapper |
| `sim_v2/` | 独立参考模型、UVM、协议检查、可移植RTL回归 |
| `scripts/` | 规范检查、展开检查与Vivado入口 |
| `docs/` | 所有详细文档与历史结果 |
| `rtl/`其余、`alg/`、`sim/` | 旧DAA设计/算法/验证基线，保留对照 |
| `syn/`、`PR/`、`PT_Power_sim/`、`Multiplier_area_analysis/` | 原ASIC流程与历史报告，非v2当前测量结果 |

旧流程的依赖、许可证及复现限制见 [历史项目概览](docs/legacy/PROJECT_OVERVIEW.md)。

