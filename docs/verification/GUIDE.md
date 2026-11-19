# sim_v2 验证使用手册

当前spec v1.1入口：`sim_v2/run.py`。默认unit清单为12类（11模块+controller completion）；system保留7类UVM测试。13个ready/valid通道和核心信用/事件守恒检查同时接入UVM system和portable core。

新增无需UVM的整机入口：

```sh
python sim_v2/run.py core --p 2 --c 16 --seed 1 --check-checker
```

该入口由独立Python dense/PoT模型生成图像及期望结果，实际实例化完整bsc_accel_v2；覆盖40种数值/skip组合、K=1/15/16/17/767/768、全零/稀疏尾、输出/status背压、三处reset取消及错误命令。它补充UVM验证，执行结果分别记录，不能代称UVM通过。

静态环境锁定pyslang12.1.0。`lint --target all --uvm-home ...`解析真实Accellera UVM源码。`quant`使用独立确定性PRNG驱动背压，不依赖各模拟器的线程播种差异。所有输出含源码hash和seed；checker故障注入必须被检出。

当前验收见 [VALIDATION](VALIDATION.md)，要求映射见 [TRACEABILITY](TRACEABILITY.md)。以下是详细接口与既有后端使用方式；历史版本结果已归档。


本目录实现 `docs/spec_v2` 对应的 **M00 整机 + M01–M11 模块级 UVM 验证**，并提供不依赖商业仿真器的 Python 参考模型、真实 PoT RTL 回归、原 DSP 回归入口。旧 `sim/` 保留为 legacy，v2 不依赖旧工艺 SRAM、固定文件 DPI 或旧 DUT 层级路径。

**验收口径：模型单测、UVM静态编译、portable RTL仿真和UVM动态回归分别记录。** 当前RTL已实现；旧骨架和接口缺口结论仅保留在历史记录中。当前环境与执行结果统一见 [VALIDATION](VALIDATION.md)。

`quant`/`core`/`dsp`/`bram`默认使用Icarus；可用 `--rtl-sim verilator` 切换。`VERILATOR`可指定可执行文件，`VERILATOR_FLAGS`可追加工具安装所需的编译参数。二者都不可用时，`--rtl-sim vcs` 用同一份便携TB在VCS上编译运行（`VCS`可指定可执行文件）。VCS只接受 `+incdir+`/`+define+`，`-I`/`-D` 会被静默当作VPI属性，脚本已代换。VCS在 `$fatal` 后仍返回0，负向检查以日志中的 `Fatal:` 行识别失败。Verilator使用两态执行，不能替代四态X传播验证。Verilator的DSP入口只验证backend=0；厂商库回归由Icarus/Vivado单列。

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

`--sim` 支持 `vcs`、`xrun`、`questa`、`verilator`。Verilator须提供UVM_HOME及可用Z3求解器（PATH中的z3或VERILATOR_SOLVER），按两态执行结果记录，不能替代四态X传播或商业工具覆盖率验收。VCS 默认用自带 UVM 1.2，Xcelium 默认用 `-uvm`；传入 `--uvm-home /path/to/uvm` 时编译该目录的 `src/uvm_pkg.sv`，以 `UVM_NO_DPI` 避免未链接的 UVM C 辅助依赖。Questa 的源代码编译入口要求提供 `UVM_HOME`。这些商业后端保留原有入口；本次是否执行以验证记录为准。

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

M01 完整成功结束链由 `v2_job_controller_completion_test` 验证，已加入默认unit回归；包括空末tile、连续完成事件、同拍issue/retire、DRAIN等待、末输出反压和status冻结。旧接口缺口已闭合。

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
| `docs/verification/`（仓库根下） | 验证架构、测试点、模型边界和实测记录 |
| `out/` | 忽略提交的日志、波形、仿真产物、seed 与 SHA256 receipt |

每轮记录 `summary.json`、执行命令、seed、profile、源码哈希清单和日志。UVM 成功必须同时满足工具退出成功、对应 PASS marker、零 UVM_ERROR/FATAL；模型自检采用不同 marker。Python 要求实际发现测试且退出成功，静态编译要求真实解析与展开成功，PoT/DSP 要求独立检查及 RTL 的 PASS 标识。缺工具返回 2，失败返回 1，正常通过返回 0。任何测试的预期队列未清空、无有效比较、超时或重复输出均导致失败；重用输出目录时，旧 receipt 不参与本轮通过判定。

本目录不包含外部 UVM 库或商业工具安装包。静态验证固定使用 Accellera UVM 2020.3.1（`78c06547a2a0a29b3dc9dcafae62b75b2ff61544`）和 pyslang 12.1.0；下载源与边界见验证记录。



## BRAM行为回归

`python sim_v2/run.py bram --p 8 --c 256 --seed 42 --check-checker` 执行wrapper与operand_store公开接口测试，无需UVM或Vivado。支持 `--rtl-sim iverilog/verilator/vcs`；portable批量回归已纳入bram。真实BMG对照入口为 `scripts/vivado/sim_bram.tcl`。配置与边界见 [BRAM_BACKEND](../rtl_v2/BRAM_BACKEND.md)。
