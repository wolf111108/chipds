# sim_v2：按模块运行的 BSC v2 验证环境

本目录实现 `docs/spec_v2` 对应的 **M00 整机 + M01–M11 模块级 UVM 验证**，并提供不依赖商业仿真器的 Python 参考模型、真实 PoT RTL 回归、原 DSP 回归入口。旧 `sim/` 保留为 legacy，v2 不依赖旧工艺 SRAM、固定文件 DPI 或旧 DUT 层级路径。

**验收口径：参考模型通过、UVM 静态编译通过、RTL 动态仿真通过分别记录。** 基线 `172de8156c92b3b72e1dcca518e0ecc76b40d1f3` 的 `rtl_v2` 大部分仍是骨架；当前真实 PoT 与原 DSP 可运行，整机与其余模块需要补齐 RTL 后运行 UVM。没有 dummy DUT 或把 skeleton timeout 转成 PASS 的开关。详见 [本次验证记录](docs/VALIDATION.md) 与 [接口缺口](docs/RTL_GAPS.md)。

## 本机环境说明（gpupro6000a，2026-10-26 确认）

| 项 | 状态 |
| --- | --- |
| 主机 | `gpupro6000a`（澳门大学集群节点，用户 `lfwang`，无 sudo）；注意与 `gpupro6000e` 是**不同机器、不同 module 清单** |
| shell | 交互 shell 中 `module` 命令可直接使用；脚本/非交互调用前需 `source /usr/share/Modules/init/bash` |
| VCS（主力） | `module load synopsys/vcs/P-2019.06-SP2-9`；UVM 用 VCS 自带 1.2（`-ntb_opts uvm-1.2`），无需 UVM_HOME |
| 备选仿真器 | `cadence/xcelium/2203_01`（`--sim xrun`，默认 `-uvm`）、`mentor/modelsim/SE10_3c`（`--sim questa`，需 UVM_HOME 指向 UVM 源码检出） |
| Python | 仓库级命令用系统 `python3`；lint 专用 pyslang 9.1.0 在 conda env `chipds`（`/home/lfwang/.conda/envs/chipds/bin/python3`） |
| pyslang lint 前提 | 本机**尚无** uvm-core 2020.3.1 检出（`~/lrn/uvml/` 仅有 uvm-1.1d tar 包，版本过旧不可用）；lint 需先获取 uvm-core 并设置 `UVM_HOME` |
| iverilog/vvp | 本机不可用 → `run.py quant`/`dsp` 将报 `TOOL_MISSING`（退出码 2，不算失败项）；PoT/DSP 行为已由 VCS 侧 UVM 覆盖 |
| 网络代理 | 出网走 `proxy.amsv.um:8080`（慢 ~50 kB/s）；直连（`--noproxy '*'`、pip `--proxy ""` + `env -u` 清变量）可达 ~700 kB/s，下载 uvm-core 等大文件用直连 |

典型 UVM 回归流程（仓库根目录）：

```bash
module load synopsys/vcs/P-2019.06-SP2-9
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_bsc_prepare_bank_test --seed 1
python3 sim_v2/scripts/regress.py --suite units --sim vcs --seeds 1 7 42
```

## 最快开始

在仓库根目录执行，Python 参考模型仅使用标准库：

```bash
python3 sim_v2/run.py list
python3 sim_v2/run.py models

# 已实现的真实 PoT RTL：精确整数 golden、背压、复位、错误注入。
# 需要 iverilog/vvp；非 PATH 安装可设置 IVERILOG 与 VVP 的可执行文件路径。
python3 sim_v2/run.py quant --seed 7 --check-checker

# 复用 tests/dsp 原回归：数学穷举 + 真实 DSP wrapper RTL。
# 原脚本要求 python3、iverilog、vvp 在 PATH 中。
python3 sim_v2/run.py dsp

# 有商业仿真器时，每个模块只需切换 UVM_TESTNAME。
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_pot_quantizer_test --seed 7
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_operand_join_test --seed 7
python3 sim_v2/run.py uvm --sim vcs --target system --test v2_system_smoke_test
```

`--sim` 支持 `vcs`、`xrun`、`questa`。VCS 默认用自带 UVM 1.2，Xcelium 默认用 `-uvm`；传入 `--uvm-home /path/to/uvm` 时编译该目录的 `src/uvm_pkg.sv`，以 `UVM_NO_DPI` 避免未链接的 UVM C 辅助依赖。Questa 的源代码编译入口要求提供 `UVM_HOME`。这些商业后端命令已生成检查；本机 VCS 可用性见上方环境说明。

```bash
# 真正解析、类型检查和层次展开；这条命令不执行 UVM 仿真。
python3 -m pip install -r sim_v2/requirements-lint.txt
export UVM_HOME=/path/to/uvm-core
python3 sim_v2/run.py lint --target all

# 小 profile：只覆盖测试编译单元的宏，不修改生产 config_v2.vh。
python3 sim_v2/run.py lint --target all --p 2 --c 16
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_dsp_mac_array_test --p 2 --c 16

# 三个种子的可移植回归；UVM 单元/系统回归各自独立。
python3 sim_v2/scripts/regress.py --suite portable --seeds 1 7 42
python3 sim_v2/scripts/regress.py --suite units --sim vcs --seeds 1 7 42
python3 sim_v2/scripts/regress.py --suite system --sim vcs --seeds 1 7 42 --jobs 20
```

也可用 `make -C sim_v2 models`、`quant`、`lint`、`uvm TEST=v2_operand_join_test SIM=vcs`。`--dry-run` 仅生成命令，receipt 状态为 `planned`。

## 模块与测试入口

| 规范 | DUT | UVM_TESTNAME | 核心检查 |
| --- | --- | --- | --- |
| M00 | `bsc_accel_v2` | `v2_system_smoke_test` 等 | 图像装载→命令→dense oracle→逐项结果→状态 |
| M01 | `job_controller` | `v2_job_controller_test` | 仲裁、配置错误优先级、上下文冻结、START/RUN、reset |
| M02 | `operand_store` | `v2_operand_store_test` | 四 region、字节 strobe、边界、ACT/W 独立响应、信用 |
| M03 | `bsc_frontend` | `v2_bsc_frontend_test` | BG/segment 计划、双 bank 所有权、desc 顺序、尾块 |
| M04 | `bsc_prepare_bank` | `v2_bsc_prepare_bank_test` | reserve→tile→desc→lookup→release、空段、背压 |
| M05 | `bsc_zero_mask` | `v2_bsc_zero_mask_test` | 负数最低组补偿、BG/sign 双屏蔽、keep/rank/EDN |
| M06 | `bsc_addr_compact` | `v2_bsc_addr_compact_test` | 可穷举 65,536 种 keep；地址 0、升序、尾槽清零 |
| M07 | `sparse_issue` | `v2_sparse_issue_test` | 空/非空 desc、逐地址 fire、release/close 恰一次 |
| M08 | `operand_join` | `v2_operand_join_test` | 四槽预留、原子 issue/request、逆序响应、按序 MAC |
| M09 | `dsp_mac_array` | `v2_dsp_mac_array_test` | 全 P×C 标量和、屏蔽、E1/E4 退休标签、排空 |
| M10 | `result_reader` | `v2_result_reader_test` | token-major 索引、acc/qparam/meta 同项、背压 |
| M11 | `pot_quantizer` | `v2_pot_quantizer_test` | 独立 RNE/sat、meta、三槽容量、随机背压、reset |

M01 的完整成功结束链另有 `v2_job_controller_completion_test`，当前主动报 `SPEC_PORT_GAP`，原因是 RTL 缺少 `tile_issued_valid`，见接口缺口文档。M03 的 lookup bank 输入、M10 的 `reader_empty` 也无法按当前端口完整验证；实际可检查项与待闭合项见 [测试计划](docs/TESTPLAN.md)。

整机测试另外包括：`v2_system_random_test`、`v2_system_backpressure_test`、`v2_system_negative_test`、`v2_system_reset_test`、`v2_system_arbitration_test`、`v2_system_modes_test`。`v2_system_model_selftest` 只检查 SV oracle，日志标记为 `SIM_V2_MODEL_PASS`，不能替代 DUT 测试。

## 目录与结果

| 路径 | 用途 |
| --- | --- |
| `models/` | 全设计及逐模块 Python 参考模型 |
| `tests/` | 模型正确性、独立路径交叉校验、runner 失败判定 |
| `uvm/common/` | SV 独立整数数学 oracle |
| `uvm/system/` | 整机 driver、monitor、scoreboard、coverage、sequences/tests |
| `uvm/units/` | 11 模块公共端口适配、独立参考函数与 UVM 单测 |
| `tb/`、`filelists/` | 明确的 DUT 绑定、关键词兼容编译单元与源文件顺序 |
| `assertions/` | 可复用 ready/valid 停顿、X、reset 断言 |
| `scripts/` | 精确向量生成、真实 UVM 静态编译、批量回归 |
| `docs/` | 验证架构、测试点、模型边界、RTL 缺口、实测记录 |
| `out/` | 忽略提交的日志、波形、仿真产物、seed 与 SHA256 receipt |

每轮记录 `summary.json`、执行命令、seed、profile、源码哈希清单和日志。UVM 成功必须同时满足工具退出成功、对应 PASS marker、零 UVM_ERROR/FATAL；模型自检采用不同 marker。Python 要求实际发现测试且退出成功，静态编译要求真实解析与展开成功，PoT/DSP 要求独立检查及 RTL 的 PASS 标识。缺工具返回 2，失败返回 1，正常通过返回 0。任何测试的预期队列未清空、无有效比较、超时或重复输出均导致失败；重用输出目录时，旧 receipt 不参与本轮通过判定。

本目录不包含外部 UVM 库或商业工具安装包。静态验证固定使用 Accellera UVM 2020.3.1（`78c06547a2a0a29b3dc9dcafae62b75b2ff61544`）和 pyslang 9.1.0；下载源与边界见验证记录。

