# RTL-STYLE 落实、接口时序与验收边界

版本：spec v1.1；审查基线：`6a2c3fd`。规则来源：[RTL 设计手册 v1.1](../RTL_Design_Manual_v1.1.md)。规则符合性、功能、综合结构、时序四项分别验收。

## 1. 规格需要修订的内容

| 发现 | 修订决定 | 对功能/周期的影响 | 对应验证 |
| --- | --- | --- | --- |
| contracts 仍写 RTL 未实现，与源码/验证报告矛盾 | 更新状态、审查基线和验收链接 | 无；历史报告仍保留版本标签 | 文档/合同一致性检查 |
| RTL 接受 P=6，模型/runner 只支持2/4/8 | 统一合法集合2/4/8；拒绝6 | 收紧未承诺配置；默认8不变 | 参数负例、三代表配置及非二次幂C展开 |
| 部分 UVM 仍把已存在的 tile_issued_valid 视为缺口 | 明确事件沿前采样及连续事件，重写完成测试 | 不增减一拍 | completion：同拍 issue/retire、空尾tile、DRAIN、last停顿、status停顿 |
| 风格要求输出寄存化，而存在协议必需组合接口 | 列出每类组合路径、有效窗口、参考预算与未验收项 | 保留 ready/lookup/event 合同 | 通道保持、信用守恒；目标STA待验证 |
| 纯组合完整枚举含多余default；检查优先级用else-if | 完整二态枚举使用块前默认值；优先判断用显式嵌套 | X/Z回退、错误优先级保持 | 非法命令、多错误优先级、静态语法检查 |
| 源码实例端口直接比较/$signed；FSM/实例名不一致 | 运算先命名；FSM cs/ns；实例u_模块名 | 无接口变更 | 全量展开、DSP/模块/整机回归 |
| 基础检查按文件族忽略DSP类型告警 | 明确扩展和符号，移除整类告警豁免 | 数学/周期不变 | DSP边界穷举、RTL回归、零告警展开 |
| 时序/综合目标缺少独立入口 | 提供v2专用脚本及可配置预算 | 参考目标不构成Fmax承诺 | SYN/STA未运行时标OPEN |

## 2. 语言、命名和维护范围

维护范围：`rtl_v2/*.v`及子目录、`config_v2.vh`、生产filelist引用的4个`rtl/dsp/*.sv`。旧`rtl/`其余设计/工艺库不进入本次RTL验收。测试平台支持SV/UVM，其延时、动态队列与class不受可综合RTL限制。

扁平端口保留。纯Verilog使用`always @(*)`和边沿always，SV DSP沿用可移植语法；不强制重写为interface/package。所有信号显式声明。FSM采用`job_cs/job_ns`、`bank_cs/bank_ns`、`issue_cs/issue_ns`；普通寄存器`_q/_d`；`_fire`为本沿接受，mask有效=1；`bg`=2bit group，`edn`=effective digit number，`qin`=quantizer input，`rsp`=response。

宏`V2_*`由一个带guard的头文件持久定义，作用域为当前编译单元，固定几何参数禁止外部覆写；仅P/C/USE_DSP48E1可配置。build必须把同一profile传给DUT、reference与TB。锁存器语法依手册允许，本架构没有透明存储需求。

## 3. 组合路径登记与预算

全部核心模块只有外部`clk`，上升沿，单域，参考周期10ns（100MHz），无内部相位关系。`rst`同步高有效，至少覆盖一个上升沿；断言/释放均须满足clk的setup/hold。外部异步reset、DDR/PCIe时钟由wrapper负责同步，不属于本次核心。

参考实现预算：input max/min=2/0ns，output max/min=2/0ns，clock uncertainty=0.2ns。名义输入到寄存器及寄存器到输出可用时间约7.8ns，输入到输出约5.8ns；实际还须扣除工具计入的setup、clock-to-Q、skew等。可由综合脚本参数覆盖；预算变化须重新跑STA，不能写成实测频率。

| 模块/接口 | 实际驱动与路径 | 数据有效/保持窗口 | 规范处置与证据 |
| --- | --- | --- | --- |
| M00外部out/status/load_rsp payload | 来自量化/状态/响应寄存器，固定拼接 | valid至fire，含背压 | 寄存payload；valid含reset门控 |
| M01 cmd_ready | load_valid/load_idle → IDLE仲裁 → ready | 沿前判定load优先；无队列旁路 | INT-05组合例外候选；外部input→output预算 |
| M01 start/run/mac/emit/busy/load_enable | 当前状态寄存器译码与reset门控 | 相应状态期间；start一拍 | 不延后事件；寄存器→输出预算 |
| M02 load_ready | load_rsp_ready → 单槽可消费/替换判断 | 响应无消费则禁止覆盖 | 单槽弹性协议；input→output预算 |
| M02 act/w请求ready | reserved寄存器 → 容量比较 | 2/4信用用尽拒收；下一沿释放恢复 | 无response-ready贯穿；守恒检查 |
| M02读响应 | 保存的数据寄存器 → head选择 | 有效至消费；tag与payload同槽 | 不可停返回先预留；保持检查 |
| M02 qtable | 参数存储 → 固定字段连接 | cmd fire至status fire活动字段保持 | 无计算期写入；static检查 |
| M03 descriptor及response ready | bank状态/序号 → 有序仲裁；response bank tag → ready | descriptor阻塞时选择不变 | 仲裁/所有权检查；STA待执行 |
| M04 lookup，经M03至M07 issue | lookup_k/bank → ACTIVE数据选择 → issue payload | cursor仅issue fire变化；释放前已复制进join | 同周期lookup合同；input→output预算 |
| M05/M06 | mask/prefix/compact纯组合，分属C2/C3 | 由M04前后寄存器截断 | 纯组合职责保留；综合路径待验证 |
| M07 release/tile_issued | CLOSE状态与已保存descriptor译码 | 同一上升沿恰一次；空tile亦关闭 | 无ready事件；事件记账 |
| M08 issue_ready/w_req_valid | store ready+slot容量/issue valid → 原子握手 | w_req fire=issue fire；请求阻塞保持 | 容量4；无环；事务守恒 |
| M08 w_rsp_ready/mac payload | tag匹配/slot状态，head选择 | 接受返回只更新对应槽；MAC按序 | 无head旁路；乱序返回测试 |
| M09 retire/pipe_empty/sum_tile | shadow valid译码、累加寄存器 | E1接受E4退休；EMIT冻结sum | 禁止追加一拍retire；边沿对齐检查 |
| M10 qin | 单输出寄存器；qin_ready→下一项选择 | 空槽预填/消费补位；阻塞保持 | valid/payload寄存；寄存器输入路径STA |
| M11 in_ready | out_ready→三级弹性ready→in_ready | 容量3；连续吞吐1/clk | input→output预算；禁止仅打一拍ready |

INT-05/INT-06 当前有明确路径和预算；未取得本版目标综合/STA报告的边界保持 **OPEN**，不登记为“已完成EXC”。负责人Codex，复核日期2026-10-27；失效条件：P/C、器件、工具、预算或协议变化。组合例外的最终接受依赖对应路径报告。

## 4. 验收顺序

1. spec/JSON/测试清单一致，96条手册规则有独立行与状态。
2. UVM先补完成事件、内部保持/信用检查、profile覆盖与结果记录，再修改RTL。
3. RTL全生产filelist解析/展开与规则检查；参数负例明确拒绝。
4. 独立dense/PoT模型、DSP、量化、单元及整机真实DUT回归；checker负例必须检出错误。
5. 综合、RAM/DSP映射、组合环/latch、未约束路径和STA另列；缺工具时OPEN。Python或lint通过不得替代此步骤。
