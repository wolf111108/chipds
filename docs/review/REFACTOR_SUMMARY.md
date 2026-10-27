# Spec → UVM → RTL v2 重构结果

基于分支`docs/bsc-dsp-v2-spec`的`6a2c3fdfd6d10cb9cafbb1f54096964df181d968`进行审查。新手册改变的是设计表达、接口证据和验收方法，不要求重写数值架构。保留双bank、四槽join、DSP E1/E4退休关系、ACC32与三级PoT；按以下顺序完成合同、验证框架和RTL修订。

| 层次 | 原问题 | 本轮结果 | 依据/验收 |
| --- | --- | --- | --- |
| spec | 实现状态过期，P范围与模型不一致，组合边界/时序预算缺失 | 修订为v1.1；P=2/4/8；补充事件、信用、reset取消、非法FSM处理与时序预算 | [spec08](../spec_v2/08_RTL_CONFORMANCE.md)；外部wire version仍为1 |
| spec | 编码建议未区分周期合同与综合证据 | 明确命名/类型规则，逐模块登记组合路径；目标证据未取得前保持OPEN | 不盲目插入寄存器改变ready/lookup/event周期 |
| UVM | 旧缺口fatal、断言未接入、覆盖bins写死 | 完整completion测试，12类unit；13通道检查、独立事件/容量守恒；profile相关覆盖bins | 36次unit与21次system实际通过 |
| UVM/runner | 工具API不一致，跨工具预处理问题，随机化依赖不透明 | 固定pyslang12.1，移除旧关键词域，报告宏分行；DSP累计核对放check_phase；增加Verilator入口 | 保留错误/超时/零比较失败门禁及独立seed |
| 独立验证 | 缺少无需商业工具的整机入口 | Python dense/PoT产生输入及预期，实例化完整RTL，逐项比对输出与全部status字段 | P2/C16三seed、P8/C256；故障注入被检出 |
| RTL控制 | 组合else-if、FSM命名和非法状态处理与手册不符 | 显式优先嵌套；job/bank/issue_cs/ns；仿真诊断要求reset重装 | 条件优先级、状态编码和周期保持 |
| RTL互连 | 端口连接含运算/cast、实例名不统一 | 运算先形成具名wire，再用显式named-port连接；实例保留模块名 | AST自动检查 |
| RTL数值 | DSP类型告警整目录放行 | 显式符号扩展/cast与索引宽度；删除17条DSP告警整体豁免 | 数学1638400组合；DSP/PoT/完整系统独立oracle通过 |
| RTL边界 | P=6意外被接受；无效ACT返回tag可影响ready | 合法profile集合统一；无效tag不参与ready译码 | 参数运行负例；通道检查与回归 |
| RTL交付 | 文件头、端口语义、综合隔离不统一 | 17源文件有界头/语义引用；统一SYNTHESIS guard；专用Vivado入口 | 源码检查与两种预处理模式展开 |
| 文档 | 多个README、历史与当前验收混用 | 仅根README；详细规范/实现/验证/审查/历史归docs | [迁移表](DOCUMENT_MIGRATION.md)，相对链接校验 |

## 逐项规则确认

[RTL_STYLE_AUDIT.md](RTL_STYLE_AUDIT.md)完整列出96条规则，保留原等级、原要求、基线发现、处理、证据与结论。规则编号集合与手册逐项一致，无遗漏或重复。

| PASS | FAIL | OPEN | EXC | NA | ALT |
| --- | --- | --- | --- | --- | --- |
| 60 | 0 | 16 | 1 | 10 | 9 |

OPEN主要涉及实际目标综合/STA证据；不将未执行标成PASS。M1没有例外豁免。保留完整Verilog case的M2受控例外与两处精确lint诊断登记；综合预处理仅排除6条明确用于仿真观测的unused诊断，不再对DSP目录整体屏蔽告警。

## 当前验证与交付边界

当前执行：38项Python测试；4配置生产RTL及SYNTHESIS预处理解析；3配置×2目标UVM静态展开；36次模块UVM、21次整机UVM；小/完整profile整机RTL；DSP穷举与真实RTL；22257项PoT向量及错误注入。详细计数、工具版本、源码清单与日志均见 [当前验证记录](../verification/VALIDATION.md)。

四态仿真、商业工具本版覆盖率、厂商DSP库、Vivado综合与STA仍需目标环境验收。历史ASIC和旧RTL数据保留原路径作为对照，不能解释为v2本次的面积、功耗或频率结果。原始RTL设计手册正文未改动。
