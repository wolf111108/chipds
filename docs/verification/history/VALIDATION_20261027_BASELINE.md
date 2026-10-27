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

`1b33c01` 时不能关闭的验收项，其状态在 `10ae72a` 后已更新，最新结论见 §9：

1. ~~M00–M10 尚未完成的 RTL 功能与整机动态 UVM~~ → **已关闭**：11 个单元 + 7 个整机 test 全部通过。
2. ~~`tile_issued_valid` 缺失、`reader_empty` 缺端口和 MAC 高位切片~~ → **已关闭**，见 [RTL_GAPS](../INTERFACE_HISTORY.md) G02/G04/G05。
3. UNISIM 厂商模型、综合后/门级仿真、板级时钟与 CDC、静态 lint、原 DSP 可移植回归，仍未执行（缺工具或缺授权）。

生产 RTL 在 `1b33c01` 的两次改动：（a）`bsc_prepare_bank` 的释放事件输入端口由 `\release ` 改名为 `release_i`；（b）`bsc_frontend`（M03）由骨架补全实现，见下节。`10ae72a` 完成 M00–M11 其余部分。

## 4. M03 `bsc_frontend` 实现与实测（本机 VCS）

实现内容按 [03_MODULES M03](../../spec_v2/03_MODULES.md) 与 [04_STATES_TIMING](../../spec_v2/04_STATES_TIMING.md)：

- `START` 锁存 `job_id/m_count/k_count/skip_enable`，派生 `G=act_bits/2`、`S=ceil(K/16)`、`token_mask=(1<<m_count)-1`、计划项数 `G*S`（移位累加，不推断乘法器）；
- 计划游标按 `g=G-1..0`、`seg=0..S-1` 推进，逐 tile 生成 `tile_meta`（`tile_seq/k_base/k_mask/final_tile`）；
- 候选请求寄存器置 `act_req_valid`，阻塞期间 bank_id 与全部 tag 冻结；补位在下一次 fire 之后一拍进行，保证不使用旧 plan/旧 free 集合；
- `act_rsp` 按 `tile_meta.bank_id` 路由到对应 bank，`act_rsp_ready` 取目标 bank 的 FETCH 状态；
- `desc` 只输出 `tile_seq==desc_cursor` 的 READY bank，先就绪的后续 bank 等待，EDN=0 也输出；
- `release` 事件按 `payload[0]=bank_id`、`payload[16:1]=tile_seq`（02 §5 LSB-first）选中 bank，并校验该 bank 的 `tile_seq`（断言）；
- `lookup_bank/lookup_k` 作为输入转发到所选 bank 的组合输出；`frontend_idle = 计划耗尽 && 无候选 && 两 bank 均 FREE`。

实测命令与结果（`gpupro6000a`，VCS P-2019.06-SP2-9，UVM 1.2）：

```bash
module load synopsys/vcs/P-2019.06-SP2-9
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_bsc_frontend_test --seed 1
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_bsc_frontend_test --seed 7
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_bsc_frontend_test --seed 42
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_bsc_frontend_test --p 2 --c 16 --seed 3
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_bsc_frontend_test --p 4 --c 32 --seed 5
```

五次均 `rc=0`、`[SIM_V2_UVM_PASS]`、`[UNIT_PASS]`，默认 profile 下每轮 791 项比较
（含按公共 `lookup_bank/lookup_k` 端口对 ACTIVE bank 逐 K 的 768 项 BG/sign 对拍）。
`v2_bsc_prepare_bank_test` 与 `v2_pot_quantizer_test` 同步回归通过，确认 `release_i` 改名与
`bsc_prepare_bank` 无回退。

仍未覆盖：`act_rsp` 与 desc 的完整随机背压压力测试、`run_enable` 在 tile 展开中途撤销、
多 job 连续（`start` 在上一 job 未 idle 时到达）以及整机级 ILA/UVM（顶层仍是骨架）。

## 5. M02 `operand_store` 修正与实测（本机 VCS）

`v2_operand_store_test` 在本次提交前首次暴露三处实现缺陷，均已按 `02_PROTOCOLS.md` §2.1 修正：

| 问题 | 症状 | 修正 |
| --- | --- | --- |
| `WEIGHT_WORDS`/`QPARAM_WORDS` 按 bit 折算（`/128`），但这两区是 **byte** 计数 | 满尺寸 weight（196608B）与 qparam（2048B）容量只有 1/8，超出部分被判越界；`qtable` 对 `c>=32` 读出数组边界 | 改为 `/16`（每 16 byte 一个装载字），weight 12288 字、qparam 128 字 |
| weight 读出用 `ram_weight[byte/128][byte%128]` | 按 **bit** 索引，取到的是单 bit 而非一字节 | `ram_weight[byte/16][8*(byte%16) +: 8]` |
| ACT 响应只有**一个** payload 寄存器，但 `act_cnt_q` 允许 2 个在途请求 | 第二个 `act_req` fire 覆盖尚未交付的第一项，tag/数据错配 | 改为真正的 2 槽 FIFO（`act_fifo[0:1]` + head 指针），响应仍至少晚于请求一个时钟沿 |

此外 ACT_BG 的 2bit 字段此前把 `{mem[2i], mem[2i+1]}` 拼成 `rd_bg[2i+:2]`，位序反了；现行写法保证
`mem[2i]` 是 LSB、`mem[2i+1]` 是 MSB，与 §2.1 "tile 内 bit=`2*(t*T+k)`" 一致。

实测（`gpupro6000a`，VCS P-2019.06-SP2-9）：

```bash
python3 sim_v2/run.py uvm --sim vcs --target units --test v2_operand_store_test --seed 1
```

`rc=0`、`[SIM_V2_UVM_PASS]`、162 项比较通过（四 region 布局、字节 strobe、越界不写、load 响应保持、
ACT 两槽与 W 四槽预留、两读口独立背压、reset 只清控制）。该节记录的是 `1b33c01` 时的状态；M01/M00 随后在 `10ae72a` 实现，最新总览见 §9。

## 6. 静态 lint（未执行）

`python3 sim_v2/run.py lint --target all` 返回 `TOOL_MISSING: supply --uvm-home or UVM_HOME`。
本机无 uvm-core 2020.3.1 检出，无法完成真实解析与层次展开。

## 7. 原 DSP 可移植回归（未执行）

`python3 sim_v2/run.py dsp` 与 `quant` 均返回 `TOOL_MISSING: iverilog`（rc=2），脚本要求
`iverilog`/`vvp` 在 PATH。

## 8. PoT 专用向量回归（VCS 替代 iverilog）

用同一 testbench 与同一向量生成器在 VCS 上执行，未修改任何源码：

```bash
vcs -sverilog +incdir+. +incdir+sim_v2/uvm/common -top tb_quant_iverilog \
    sim_v2/uvm/common/sim_v2_math_pkg.sv rtl_v2/output/pot_quantizer.v \
    sim_v2/tb/tb_quant_iverilog.sv -o sim_v2/out/cov_quant/qsimv
sim_v2/out/cov_quant/qsimv +VECTORS=q<seed>.mem +SEED=<seed>
```

| seed | 标记 | 计数 |
| --- | --- | --- |
| 1 / 7 / 42 | `SIM_V2_SV_ORACLE_PASS` + `SIM_V2_QUANT_PASS` | accepted=22257 received=22251 reset_cancelled=6 stalls=7372 full=4808 cycles=32662 |

三份向量的 md5 各不相同。`+FAULT_EXPECTED=1` 在 `Mismatch vector=0` 处命中，检查器有效。

两条工具侧观察：

1. 三个 seed 的 `stalls/full/cycles` 完全相同，说明 tb 内 `$urandom(seed)` 播种在 VCS 下未生效，seed 只影响向量内容。
2. VCS 对 `$fatal` 返回退出码 0，而 `run.py` 的 checker 负向判定要求非零退出码；`quant` 切到 VCS 后端时该判定会误报。

## 9. `10ae72a` 全量验证（2026-10-27）

先修复 `tb_units.sv` 的 6 处过期绑定（G07），随后执行：

```bash
python3 sim_v2/run.py models
python3 sim_v2/scripts/regress.py --suite units  --sim vcs --seeds 1 7 42 --jobs 20
python3 sim_v2/scripts/regress.py --suite system --sim vcs --seeds 1 7 42 --jobs 20
```

| 验证层 | 结果 |
| --- | --- |
| Python 参考模型 | **38/38 通过** |
| 逐模块 UVM（11 模块 × 3 seeds） | **33/33 通过** |
| 整机 UVM（7 test × 3 seeds + 模型自检） | **22/22 通过** |

逐模块检查项数（seed 1/7/42，P8/C256；`bsc_prepare_bank` seed 7 因随机向量少访问一条 lookup 路径为 2337，其余 2385）：

| 单元 | checked | 单元 | checked |
| --- | ---: | --- | ---: |
| `bsc_zero_mask` | 3,000 | `sparse_issue` | 384 |
| `dsp_mac_array` | 1,673,983 | `job_controller` | 196 |
| `bsc_prepare_bank` | 2,385 | `operand_join` | 193 |
| `bsc_addr_compact` | 1,024 | `operand_store` | 162 |
| `bsc_frontend` | 791 | `pot_quantizer` | 681 |
| `result_reader` | 50 | | |

整机 21 次 RTL 运行（scoreboard `V2_COUNTS` 求和）：accepted_jobs=219、completed_jobs=210、
cancelled_jobs=9、matched_outputs=275,136、matched_loads=147,555，每次结束 outstanding=0。

### 9.1 代码覆盖率（VCS `-cm line+cond+fsm+tgl+branch`）

整机：编译一次 `tb_system`，21 次运行（7 test × 3 seed）累积到同一 vdb，`urg` 合并：

| 范围 | SCORE | LINE | COND | TOGGLE | FSM | BRANCH | GROUP |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 总计（含 tb） | 84.38 | 93.38 | 80.98 | 87.08 | 68.42 | 79.13 | 97.32 |
| 顶层 `dut` | 81.80 | 93.39 | 80.98 | 87.10 | 68.42 | 79.13 | – |

单元：编译一次 `tb_units`，33 次运行（11 test × 3 seed）累积，33 个 test 过滤后按实例取值：

| 范围 | SCORE | LINE | COND | TOGGLE | FSM | BRANCH | GROUP |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 总计（含 tb） | 80.25 | 93.36 | 73.60 | 76.11 | 60.42 | 78.01 | 100.00 |

| 实例 | SCORE | LINE | COND | TOGGLE | FSM | BRANCH |
| --- | --- | --- | --- | --- | --- | --- |
| `dut_mask`（zero_mask） | 99.23 | 100.00 | 100.00 | 96.92 | – | 100.00 |
| `dut_quant`（pot_quantizer） | 96.12 | 96.15 | 98.28 | 92.43 | – | 97.62 |
| `dut_compact`（addr_compact） | 92.63 | 100.00 | – | 85.27 | – | – |
| `dut_bank`（prepare_bank） | 90.17 | 94.64 | 95.73 | 90.99 | 70.00 | 99.47 |
| `dut_array`（dsp_mac_array） | 84.46 | 93.44 | 76.25 | 90.32 | – | 77.82 |
| `dut_issue`（sparse_issue） | 72.55 | 90.00 | 65.91 | 46.85 | 80.00 | 80.00 |
| `dut_join`（operand_join） | 70.12 | 82.50 | 72.73 | 53.26 | – | 72.00 |
| `dut_reader`（result_reader） | 69.29 | 94.12 | 74.19 | 23.15 | – | 85.71 |
| `dut_store`（operand_store） | 63.14 | 89.58 | 75.00 | 6.51 | – | 81.48 |
| `dut_front`（bsc_frontend） | 54.96 | 91.86 | 43.22 | 18.45 | 60.00 | 61.24 |
| `dut_ctl`（job_controller） | 48.89 | 77.24 | 59.83 | 1.88 | 46.15 | 59.38 |

`dut_front` 的数值明显低于整机下的 87.66，原因是整机有 store 侧真实响应驱动 `act_rsp`，而单元里
`v2_bsc_frontend_test` 用简化激励，`act_rsp_payload` 的大多数数据位不翻转。`dut_ctl`/`dut_store`/
`dut_reader` 的 TOGGLE 极低同理：`status_payload`(280b)、`qtable`(16Kb)、`sum_tile`(64Kb) 这类宽总线
要求每一位双向翻转，单元激励不可能覆盖。

### 9.2 功能覆盖率（SV covergroup）

| 层 | covergroup | SCORE |
| --- | --- | --- |
| 整机 | `jobs` / `completions` / `outputs` | 91.96 / 100.00 / 100.00（合计 97.32） |
| 单元 | `v2_quant_scoreboard::quant_cov` | 100.00 |

整机未覆盖 bin：`jobs.channels` 的 `n_count=15/16/255`、`jobs.depth` 的中间区间（2–14、18–766）。
`jobs` 的 cross `numerical_modes` 40/40 全覆盖。

### 9.3 产物位置

| 路径 | 内容 |
| --- | --- |
| `sim_v2/out/regress_units_fixed/regression.json` | 逐模块回归汇总（33 passed） |
| `sim_v2/out/regress_system_3seed/regression.json` | 整机回归汇总（22 passed） |
| `sim_v2/out/cov_system/urgReport/` | 整机覆盖率报告 |
| `sim_v2/out/cov_units/urgReport/` | 单元合并覆盖率报告（按 `-tests` 列表可取单模块） |
| `sim_v2/out/VERIFY_REPORT_20261027.md` | 包含覆盖率与工具限制的完整记录 |
