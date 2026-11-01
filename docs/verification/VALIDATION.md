# v2 验证记录

2026-11-01同步BRAM后端增量的最新证据见 [BRAM_VALIDATION](BRAM_VALIDATION.md)。以下保留2026-10-27基线结果，不作为修改后源码的重新验收。

## 2026-10-27基线

审查基线为 `6a2c3fdfd6d10cb9cafbb1f54096964df181d968`，合同修订为 spec v1.1，外部命令版本仍为1。本页对应同一提交中的源码，不复用历史VCS覆盖率作为当前结果。

## 本次执行结果

| 层级 | 配置/输入 | 实际结果 | 证据边界 |
| --- | --- | --- | --- |
| Python独立模型与runner验收门禁 | 标准库unittest | 38/38通过 | 模型与失败判定，不替代RTL |
| RTL编码自动检查 | 17个设计源文件 | 0违规 | 覆盖手册的可机械检查子集；完整96条见审查矩阵 |
| 生产RTL解析/展开 | P/C=2/16、4/32、2/48、8/256 | 4/4通过；0错误、0新增告警 | 各有2条完整四分支case的受控诊断 |
| SYNTHESIS预处理后的解析 | 同上4配置，行为DSP后端 | 4/4通过 | 另有6条仅用于仿真断言的具名观测线unused诊断；这不是综合 |
| UVM真实源码静态检查 | system与units，2/16、4/32、8/256 | 6/6通过 | 每个编译单元有1条UVM上游字符串转义告警；项目源码无错误 |
| UVM模块回归 | 12类×seed 1/7/42，P2/C16 | **36/36通过**，UVM_ERROR/FATAL均为0 | 包含新增controller completion；真正加载Accellera库并实例化RTL |
| UVM整机回归 | 7类×seed 1/7/42，P2/C16，随机任务数20 | **21/21通过**，UVM_ERROR/FATAL均为0 | smoke/random/backpressure/negative/reset/arbitration/modes |
| 可移植整机RTL | P2/C16，seed 1/7/42 | 每次53完成、3取消、782项匹配；27510/27853/27745周期 | 40种ACT/W/Q/skip组合、K边界、错误命令、三处复位取消 |
| 可移植整机RTL | P8/C256，seed42 | 53完成、3取消、35504项匹配，368337周期 | 覆盖最高物理lane、全阵列与尾tile |
| PoT RTL与独立Fraction oracle | seed7，22257向量 | 22257接受、22251输出、6次在途取消；7603停顿、4754满流水周期 | 同时执行独立SV oracle；输出/meta逐项比较 |
| DSP packing数学 | D0/D1=0..4，W0/W1完整INT8 | 1,638,400组合通过 | 数学穷举与RTL动态测试分别记录 |
| DSP行为后端RTL | backend=0，原标量oracle | 375403周期、372193次packing比较、369359次提交、32个dense job | 未执行厂商UNISIM后端 |
| 检查器负例 | 两种profile整机各翻转首个期望值；PoT翻转首个量化值 | 均非零退出且出现精确mismatch标记 | 证明数值scoreboard会拒绝错误；不声称单独完成所有RV检查器变异测试 |
| 参数负例 | P=6 | runner拒绝；直接RTL仿真在t=0触发参数fatal | 支持集合统一为2/4/8 |

机器可读结果及完整运行日志：

- [results.json](results/results.json)：逐测试命令、种子、配置、退出码、计数与日志摘要。
- [regression.log](results/regression.log)：本次通过记录、静态诊断以及预期失败负例（归档仅去除行尾空格；JSON中的单次log_sha256为原始输出哈希）。
- [source_sha256.json](results/source_sha256.json)：80个相关源码/合同/脚本的SHA256清单。

清单文件SHA256：`1a6a5d51ccc39c39686c05a8bda105c85bcdc9e4b6cf7da9214ae2e126c4516b`。日志中的工作目录为本轮临时环境路径；复现应使用仓库相对入口。未提交仿真二进制、工具安装包或第三方UVM源码。

## 环境和复现

静态工具为pyslang12.1.0。Accellera UVM为2020.3.1，固定提交 `78c06547a2a0a29b3dc9dcafae62b75b2ff61544`，下载的183个源文件/许可证文件逐个核对Git blob SHA。仿真使用PyPI Verilator wheel 5.48.0，其可执行文件报告 `rev vUNKNOWN-built20260516-4e853d8`、运行横幅为5.49；如需逐字节复现，应保留这两个标识。随机约束求解器为Z3 5.3.2.0。

```sh
python -m pip install -r sim_v2/requirements-lint.txt
python scripts/check_rtl_style.py
python scripts/check_rtl_v2.py
python scripts/check_rtl_v2.py --synthesis
python sim_v2/run.py models
python sim_v2/run.py lint --target all --uvm-home /path/to/uvm-core --p 2 --c 16
python sim_v2/run.py core --rtl-sim verilator --p 2 --c 16 --seed 1 --check-checker
python sim_v2/run.py core --rtl-sim verilator --p 8 --c 256 --seed 42 --check-checker
python sim_v2/run.py quant --rtl-sim verilator --seed 7 --check-checker
python sim_v2/run.py dsp --rtl-sim verilator
python sim_v2/run.py uvm --sim verilator --uvm-home /path/to/uvm-core --p 2 --c 16 \
  --target units --test v2_job_controller_completion_test --seed 1
python sim_v2/scripts/regress.py --suite units --sim verilator --uvm-home /path/to/uvm-core --p 2 --c 16
python sim_v2/scripts/regress.py --suite system --sim verilator --uvm-home /path/to/uvm-core --p 2 --c 16 --jobs 20
```

本环境wheel的GCC预编译头配置不完整，使用 `VERILATOR_FLAGS='-MAKEFLAGS VK_PCH_I_FAST= -MAKEFLAGS VK_PCH_I_SLOW='` 禁用该编译辅助参数；标准安装无需此设置。runner已显式加入C++20。`VERILATOR`指定仿真器，`VERILATOR_SOLVER='/path/to/z3 --in'`指定求解器；缺少求解器的随机化失败不能算通过。UVM批量执行复用了同一profile的已编译二进制，每次以独立进程和独立seed启动，具体命令保存在results.json。

## 本轮发现的验证问题

| 发现 | 修正/处理 | 复核 |
| --- | --- | --- |
| completion用例仍固定报告旧端口缺口 | 用公开事件完成非空/全空两种job，纳入默认unit清单 | 三种子UVM通过 |
| UVM报告宏与end紧连 | 分行保证预处理token边界 | slang、Verilator解析及PoT UVM通过 |
| 旧包装层强制1364-2005关键词模式 | 删除限制；仿真检查在SV模式执行 | `$fatal`等检查正常编译 |
| DSP测试的跨job终结计数在当前Verilator优化下被错误常量折叠 | 使用持久scoreboard字段，最终守恒检查归属UVM check_phase | 生成代码保留动态比较；36次unit回归通过，未关闭检查 |
| 缺少Z3使随机化返回失败 | 补齐求解器，保留随机化失败fatal | PoT三个seed通过 |
| 断言文件未被实例化、只观察最终输出 | 接入13条通道和独立信用/所有权/完成计数 | UVM system与portable core均实际执行 |

## 仍未完成的目标验收

本次Verilator按两态运行，不能证明四态X传播与所有未知态行为；VCS/Xcelium/Questa本版动态回归未执行。UVM使用UVM_NO_DPI，库的名称/正则检查有2条预期warning；ERROR/FATAL要求仍为零。未统计本版代码或功能覆盖率，不沿用旧VCS百分比。

Vivado综合、UNISIM后端、RAM推断、器件资源、布局布线、latch/组合环目标报告、STA与时序例外验收均未运行，保持OPEN。`scripts/vivado/implement_rtl_v2.tcl`提供100MHz/10ns参考约束及报告入口，脚本存在不代表达到频率。对应16条OPEN和1条受控例外逐项见 [审查矩阵](../review/RTL_STYLE_AUDIT.md)。

旧环境/旧提交的VCS与覆盖率记录已移到 [history](history/VALIDATION_20261027_BASELINE.md)。

