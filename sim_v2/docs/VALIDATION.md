# sim_v2 实际验证记录

日期：**2026-10-24 UTC**。规范/RTL 基线是
[`172de8156c92b3b72e1dcca518e0ecc76b40d1f3`](https://github.com/wolf111108/chipds/commit/172de8156c92b3b72e1dcca518e0ecc76b40d1f3)，
目标分支为 `docs/bsc-dsp-v2-spec`。

本记录只列实际执行所得结果。**参考模型通过、UVM 静态编译通过、真实 RTL 仿真通过是三个不同结论。**
M00–M10 的 RTL 仍有大量骨架和接口缺口，本次没有获得完整系统或这些模块的 UVM 动态通过结果。

## 1. 环境与复现

| 工具 | 本次版本/来源 | 用途 |
| --- | --- | --- |
| Python | 3.12.14；模型只使用标准库 | 模型自检、精确向量、runner |
| Icarus Verilog / vvp | 12.0 stable | 实际 PoT、原 DSP wrapper 动态仿真 |
| pyslang | 9.1.0，见 `requirements-lint.txt` | 完整 SystemVerilog 解析、类型检查、层次展开 |
| Accellera UVM | [uvm-core 2020.3.1](https://github.com/accellera-official/uvm-core/tree/78c06547a2a0a29b3dc9dcafae62b75b2ff61544)，commit `78c06547a2a0a29b3dc9dcafae62b75b2ff61544` | 编译真实 UVM 库和两个完整环境 |
| VCS / Xcelium / Questa | 本环境未安装 | 已提供后端命令；没有实际执行 UVM 仿真 |
| AMD/Xilinx UNISIM | 本次未提供 | 原 DSP 可选厂商库路径未运行 |

在仓库根目录，将 `python3`、`iverilog`、`vvp` 放入 PATH 后执行：

```bash
python3 sim_v2/scripts/regress.py --suite portable --seeds 1 7 42
python3 sim_v2/run.py models
python3 sim_v2/run.py dsp

python3 -m pip install -r sim_v2/requirements-lint.txt
export UVM_HOME=/path/to/uvm-core
python3 sim_v2/run.py lint --target all --p 8 --c 256
python3 sim_v2/run.py lint --target all --p 2 --c 16
```

`quant` 支持 `IVERILOG`/`VVP` 指定非 PATH 可执行文件；保留的 `tests/dsp/run.sh` 使用 PATH。
首次 portable 配置只设置了前两项，DSP 正确报缺依赖；修正 PATH 后全套五项通过。
runner 另增加 DSP 依赖前置检查，缺失时明确返回 2。

## 2. 实测结果

| 验证对象 | 实际执行范围 | 结果 |
| --- | --- | --- |
| Python M00–M11 模型 | 31 个模型测试 | 通过 |
| 运行器与独立 oracle 验收 | 7 个测试，包括旧 receipt 误用复现 | 通过；合计 **38 tests** |
| SV 整机数学 oracle | seed 1/7/42，各 22,257 项与 Fraction golden 对拍 | 全部通过 |
| 真实 `pot_quantizer.v` | 同三 seed，逐值、sat、82bit meta、握手、3 槽、reset、守恒 | 全部通过 |
| 检查器负向验证 | 每 seed 损坏首条期望 q | 三次均定位 vector 0，非零退出；runner 正确认定检测成功 |
| 原 DSP packing 数学 | 1,638,400 组组合 | 通过 |
| 原 DSP wrapper RTL | 375,398 周期；372,288 次 packed 检查；369,248 次 commit；32 个 dense job | 通过，behavioral backend=0 |
| UVM system / units 静态编译 | 两个完整顶层 × P8/C256、P2/C16 | 四次均 0 errors；每次 1 个外部 UVM 库 warning |
| Python 语法、差异空白 | `compileall`、`git diff --check` | 通过 |
| VCS / xrun / Questa 后端 | 命令生成检查 | `planned`，不算动态通过 |
| 真实 VCS 启动探测 | `run.py uvm` | `TOOL_MISSING`，退出 2，未生成虚假 PASS |

外部 UVM warning 来自 `uvm_config_db_implementation.svh:375` 的字符串 `\.` 转义；
未修改供应方库。项目 UVM、接口、绑定、RTL 和测试的语义编译没有错误。
静态编译不会调用 UVM phase，也不能验证 driver/monitor 的运行期调度。

### PoT 三个 seed 的实际计数

| seed | accepted | matched output | reset cancelled | output stall cycles | full cycles | 仿真周期 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 22,257 | 22,251 | 6 | 7,350 | 4,759 | 32,676 |
| 7 | 22,257 | 22,251 | 6 | 7,408 | 4,838 | 32,795 |
| 42 | 22,257 | 22,251 | 6 | 7,406 | 4,875 | 32,696 |

每轮结束 pending=0，满足 `accepted = matched + reset_cancelled`。
开头无背压流检查精确三周期延迟和 II=1，之后随机停顿；两次同步 reset 各取消在途项。
每个 seed 的 22,257 项由 17 条规范 JSON、18,144 项边界组合和 4,096 项随机输入构成。
三个 seed 共比较 66,771 项 SV oracle、66,753 个真实输出，另正确取消 18 项；没有将取消项计作数值比较。

生成的 `.mem` 文件 SHA256：

| seed | SHA256 |
| --- | --- |
| 1 | `d2add62183ed90e2a11e8b8d08ba47a06c3f430a0de42c253325f374cee9b2fe` |
| 7 | `15be301e0a0aefe49b1b290afb35263963747be4f8cc8cb7e2e4e3f6c5b183c7` |
| 42 | `036e23bf4d3a24426cc5632f45bb561c185991024547e9bedeaf61439492bae7` |

### 模型测试的具体判据

- 读取规范 17 条 PoT 边界与 walkthrough 全部逐包 trace。
- 20,664 次精确 `Fraction` 对拍，覆盖 -31…31 全部指数。
- 65,536 种 keep 掩码；全部 5,456 个合法 activation 单值通过真实 `zero_mask` 重建。
- ACT4/6/8/10/12、W4/W8、跨 segment K、skip 开/关、全零任务和 2048 项结果顺序。
- bank 所有权、tag、信用、重复/乱序响应、join 顺序、MAC E1/E4 退休、qin/meta、三段弹性量化。
- store→frontend→issue→join→array→reader→quantizer→controller 的组合模型，正常/skip-off/全零三条路径与 dense GEMM 比较。
- QPARAM 首错停止、配置错误 schema、状态事件合法性、旧 pending 退休、tile EDN 与接受 issue 总数一致、load 响应消费。

运行器测试还确认：缺 marker/summary、非零 UVM error/fatal、早先错误被后续零汇总掩盖、
MODEL_PASS 冒充 RTL_PASS、失败重跑误用旧 receipt 均不能通过。后一个问题在最终审查中发现并修复；
新增最小复现后，模型与 runner 合计从 37 增至 38 项，最终全部通过。

## 3. 证据、重跑与限制

每次执行在 `sim_v2/out/` 产生逐步日志、`summary.json`、源码 SHA256 清单、命令摘要、seed 和 profile；
量化另记录 fixture SHA256。回归产生 `regression.json`，汇总必须同时满足子进程退出码与本轮 receipt 状态。
这些可再生编译产物不提交；本记录保留结果、工具版本、可复现命令和向量哈希。

测试源码、UVM、模型、spec fixture 和使用的 RTL 由仓库提交保存。安装相同工具后即可从该提交重跑；
使用本地修改时应同时保留 receipt 中的 `source_dirty` 和源码哈希，不只依赖 Git HEAD。

目前不能关闭的验收项：

1. M00–M10 尚未完成的 RTL 功能与整机动态 UVM；需要补齐设计并在真实 UVM 仿真器执行。
2. `tile_issued_valid` 缺失、`lookup_bank` 方向、`reader_empty` 缺端口和 MAC 高位切片问题，见 [RTL_GAPS](RTL_GAPS.md)。
3. `legacy_io_bridge` 只有时钟/复位，尚缺数据接口和转换合同；没有编造其功能模型。
4. UNISIM 厂商模型、综合后/门级仿真、板级时钟与 CDC、实际 covergroup 覆盖率数字，本次未执行。

生产 RTL 本次唯一改动是 `bsc_prepare_bank` 的 `release` 端口标识符转义，修复编译语法且保留逻辑端口名。
其余缺口保持可见，框架会按实际错误、未知值、队列残留或超时失败。
