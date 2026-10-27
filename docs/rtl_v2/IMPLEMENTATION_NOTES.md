# RTL v2 实现与优化记录

> 历史实现记录（2026-10-26）。当前修订以 [OVERVIEW](OVERVIEW.md)、[重构总结](../review/REFACTOR_SUMMARY.md) 为准；下文“原样保留DSP/告警”等属于旧版本描述。

日期：2026-10-26。目标分支：`docs/bsc-dsp-v2-spec`。实现起点：`1b33c01c0dc523f7b3e5db202db936485a2df53e`。

## 1. 依据、范围与交付状态

行为依据为 `docs/spec_v2/00–05`、`07_WALKTHROUGH.md` 和 `contracts.json`：一个 job 完成单个输出 tile 的完整 K 归约，保留精确共享 K 跳过、双 BSC bank、output-stationary 累加、W4/W8 和 PoT/RNE 量化。

本轮完成 **M00–M11 的全部核心实现与互连**。已有 RTL 被作为待审查实现，正确性判断以 spec 为准；未读取 `alg/`、`sim/`、`sim_v2/`、`tests/` 的参考模型或测试实现，也未根据测试的期望值调整算术。spec 明确指定的 `rtl/dsp/` 四个生产源用于复用接口与时序核对，原样保留。

本轮没有改变数值定义、外部 payload、存储格式、错误码或完成条件。内部命名变化与具体微架构选择见下文。基本检查通过表示源码可解析、可展开且本轮 RTL 无新增静态告警；**不等同于功能验证或 FPGA 时序验收**。

## 2. 新增的完整实现

### 2.1 job_controller：由骨架补齐任务生命周期

实现 IDLE → CHECK → START → RUN → DRAIN → EMIT → STATUS。装载优先于命令；只有写入已提交且 load_rsp 已消费才允许 cmd。context 从 cmd fire 锁定到 status fire，执行期间禁止新装载或命令。

CHECK 按版本/reserved → shape/坐标 → 模式 → 活动 QPARAM 顺序选择首个错误。坐标使用 33 位加法检查 `base + count - 1` 溢出；逐通道扫描覆盖 N=256 的最后一个通道。非法命令直接产生错误 status，不发 START、不访问 A/W。

RUN/DRAIN 以 issue_fire 和 mac_retire 的同拍加减计算 pending。最后 tile 的关闭事件只设置 input_closed；进入 EMIT 必须同时满足 pending=0、join_empty、pipe_empty、frontend_idle。DRAIN 独立存在，避免在退休沿之前读出累加值；全零 job 通过空末 tile 正常闭合，无需虚构末 MAC。

统计在 cmd fire 清零，创建 status 时锁存 next 值，包含最后 out_fire 和完成周期；STATUS 背压不继续增加 busy_cycles。增加 pending 上下界、事件阶段与最终数量断言，内部错误不伪装成外部配置错误。

### 2.2 result_reader：单槽输出保持与连续读取

采用 token/channel 游标和一个完整 qin 保持槽。只有 qin fire 推进位置；当前项消费时可同沿填入下一项，初次填槽后支持每拍一项。背压期间数据、参数、坐标和 first/last 全部稳定。

末项交付后置 done，直到下一 START 才重新启动；避免量化排空期间重复末项。reader_empty 仅表示全部 qin 已交付，任务完成仍由最后 out fire 判定。使用索引选择冻结累加器，避免整体移位 P×C×32 位结果。

修正原占位注释中相反的 qin 拼接方向，固定为：

| 字段 | 位段 |
| --- | --- |
| meta | [81:0] |
| acc | [113:82] |
| bias | [145:114] |
| scale_exp | [152:146] |
| out_int4 | [153] |

### 2.3 bsc_accel_v2：完整接线

实例化 controller、store、frontend、issue、join、MAC array、reader 和 quantizer。顶层只负责通道互连；状态机仍由 controller 独占。量化输入按上述位段显式转换 signed，输出为 meta[81:0]、q[89:82]、saturated[90]。release、tile_issued、mac_retire 保持 event 语义，无 ready。

## 3. 对已有设计的修复与优化

| 模块 | 原实现问题或冗余 | 本轮处理及理由 |
| --- | --- | --- |
| sparse_issue | BG lookup 使用有效地址，issue.k_local 却使用压缩表游标 | 两处统一使用 `head_k=addr_list[cursor]`，保证权重行匹配。例：有效表 [2,7] 应发 K=2、7，不能发 0、1 |
| sparse_issue | start 未清局部状态；EDN=16 的边界表达不够明确 | START 清 descriptor/cursor/FSM，最后项比较显式使用 5 位；空 descriptor 仍恰好产生一次 CLOSE |
| BSC frontend/bank | 初始化及控制边界不统一 | START 同步清 bank 所有权，reset/start 屏蔽握手和事件；保留请求候选冻结和 expected_seq 仲裁 |
| bsc_zero_mask | 多个生成的组合块共享 integer 循环变量 | 每个 K 使用独立 P-bit 向量归约，消除共享过程变量和调度歧义 |
| bsc_zero_mask | 为判断 D≠0 显式构造加法 | 利用非负项性质，以 `(|BG) || (sign && is_lsb)` 等价判断；实际最低 BG 的 +1 仍仅由 DSP 执行 |
| bsc_prepare_bank | raw/normalized BG/sign 与 metadata 各存两份 | C1 锁 raw，C2 在同一寄存器覆盖为 normalized；reservation metadata 作为唯一 owner，返回全字段核对 |
| operand_store | 返回路径注释与实际寄存层数不一致 | 明确 E1 接受并预留、E2 沿后响应有效、E3 最早消费；信用覆盖读流水和未消费返回 |
| operand_store | 单 load 响应槽不支持同拍替换 | 使用弹性单槽，旧 load_rsp fire 与新 load fire 可同沿发生；越界不写、strb=0 仍响应 |
| operand_store | 地址、字节写、复位控制可读性不足 | 按16字节字地址、固定profile stride重写，RAM使用nonblocking写，reset仅清控制和有效位 |
| operand_join | start 未使用，响应只按 req_id 检查，存在无效 job_id 声明 | START 清四槽；保存并核对完整47bit请求tag，拒绝错tag、重复或已释放槽响应 |
| operand_join | 保存冗余 tile metadata | 每槽只保存请求tag、BG/sign、weight；MAC从head已锁存内容组装，bank释放后无悬空引用 |
| operand_join | join_empty 只检查槽占用 | 同时要求 `!w_req_valid`，包括尚未接受的候选请求，精确满足 M08 的“无待发请求” |
| dsp_mac_array | 核心 rst 被接为0，仅清影子valid | 将全局rst接入真实核心，clear接START，复位同时取消乘法/累加与影子流水 |
| dsp_mac_array | 仅在 sum_tile 端遮罩padding | 在DSP入口同时清BG/sign及无效通道weight，消除负数最低BG伪补偿并去掉宽结果遮罩 |
| dsp_mac_array | shift位宽和退休用途不够明确 | 生成5bit `2*g`，三段影子valid给E4沿前退休；检查所有核心commit对齐，in_last=0时done必须为0 |
| pot_quantizer | 阶段命名混杂；未使用右移支路产生越界索引 | 保持三槽与33→64→8算法，统一s0/s1/s2寄存器名和signed转换；将guard/sticky索引约束为5bit |

BSC 就地存储优化在默认 P8 下减少 `2 × (3×P×T + TILE_META_W) = 922` 个声明存储位。这个数字仅来自 RTL 寄存器位宽统计，不代表综合后的 FF/BRAM 数量或频率提升。prepare 的 C1/C2/C3 仍分开寄存，未将检测与压缩合为一拍。

## 4. 反压与实现取舍

- **frontend 候选请求下一拍补位。** 接受后先让 bank 进入 FETCH，随后用更新后的 FREE 集合选择新候选；避免旧 free 导致重复分配。阻塞期间 bank/tag 始终稳定。
- **store 请求 ready 只依赖本地信用。** ACT=2、WEIGHT=4，计数从 request fire 持有到 response fire。响应 ready 不组合贯穿到请求 ready；满信用释放后的下一周期恢复接收。没有额外承诺满队列同拍旁路。
- **join 不对满槽做同拍重用。** 分配/释放可同拍发生在不同槽；已满时等待释放后的下周期，避免正在离开的 head 被新请求覆盖。返回允许乱序，MAC 始终按请求接受顺序。
- **量化保持三段弹性 ready 链。** 该链仅覆盖三个本地槽，吞吐与保持义务已有明确合同；本轮没有为了形式上寄存 ready 而引入容量缺口。
- **acc 在 START 清零，EMIT 冻结。** 完成判断依靠实际退休与接受事件，不使用固定等待周期、EDN特例或局部DSP done推测。

这些是合同内的实现选择；所有合法数值模式、位序、有效mask、空tile行为及输出顺序保持。

## 5. 端口、代码风格和验证适配

| 位置 | 原端口 | 本轮端口 |
| --- | --- | --- |
| job_controller 输出 | `context` | `context_o` |
| frontend/join/array/reader 输入 | `context` | `context_i` |
| job_controller tile事件payload | `tile_issued` | `tile_issued_payload` |

`context` 是 SystemVerilog 保留字，上述更名保证与复用的 .sv 源一起编译。逻辑通道依然叫 context，位宽/内容/稳定生命周期不变；`03_MODULES.md` 已补物理名称映射。顶层所有外部端口名称保持。

寄存器统一使用 `*_q`、下一值使用 `*_d`、握手事件使用 `*_fire`。具名字段代替含义不明的缩写；状态常量标明宽度；混合算术显式扩位和转换符号；保持 `default_nettype none`。动态索引先切出明确的行/mask，再使用适当位宽的局部地址。

每个需要宏的文件显式 include `config_v2.vh`。filelist 提供 include 搜索路径；P/C/USE_DSP48E1 的宏使用 ifndef，支持命令行 profile 覆盖。新增 `V2_ACT_RSP_W` 汇总已有位宽公式，不改变协议。

本轮没有调整验证代码来迎合实现。你本地的 adapter 需要同步 named-port 名称；窥探旧内部寄存器名的 monitor 需要调整绑定。参考模型、golden 数据与计分板算法应继续独立保留。

## 6. 空兼容外壳的处理

删除仅含 clk/rst 与提示信息的 `rtl_v2/wrappers/legacy_io_bridge.v`。spec §01.7 将该兼容层、旧串口节拍、CDC、DDR/PCIe 定为独立板级工作，当前没有完整端口协议可据以实现。该空文件原本不在核心 filelist 内，删除不影响 M00–M11。

`docs/rtl_v2/WRAPPERS.md` 记录系统外壳接入边界；核心五个 ready/valid 通道均已实现。本轮没有为未定义的旧主机协议虚构兼容行为。

## 7. 交叉审阅与基础检查

模块分为 BSC、store/join、compute/output、controller/top 四部分并行实现，随后交叉只读审阅：BSC 与 store/join 相互检查所有权/返回/索引，compute/output 另审 controller 和顶层。交叉审阅补齐了 join_empty 的待请求语义。

使用 `pyslang 12.1.0` 对正式 filelist 的完整顶层解析、展开并运行静态分析，启用 `-Weverything`：

| 编译profile | 错误 | 本轮 RTL 告警 | 原样复用 DSP 告警 |
| --- | ---: | ---: | ---: |
| P2 / C16 / USE_DSP48E1=0 | 0 | 0 | 17 |
| P4 / C32 / USE_DSP48E1=0 | 0 | 0 | 17 |
| P8 / C256 / USE_DSP48E1=0 | 0 | 0 | 17 |

17条既有诊断来自 `rtl/dsp/` 的 signed conversion / mixed arithmetic / signed comparison。检查脚本只把明确列出的原文件与诊断类型单独统计，未全局屏蔽告警；任何新增诊断或错误仍令检查失败。使用 `--show-diagnostics` 可逐条查看。`git diff --check` 通过。

复现入口：

```sh
python -m pip install pyslang==12.1.0
python scripts/check_rtl_v2.py
```

**未执行**功能仿真、UVM、数值对拍、随机回归、覆盖率、综合、布局布线或时序分析；也未编译缺少真实UNISIM库的DSP48E1后端。后续本地验收应特别覆盖稀疏有效地址有空洞、空末tile、EDN=16、N=256、连续任务、任意输出背压、返回乱序、reset中止以及错误命令优先级。此处仅指出受本轮修改影响的边界，没有新增验证模型。
