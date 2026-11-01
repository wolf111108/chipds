# 逐模块端口、职责与旧代码复用

本文件给出模块边界，字段定义以[协议字典](02_PROTOCOLS.md)为准。除两个纯组合BSC子模块外，所有模块都有输入`clk U1,rst U1`。表中的“接收X”完整展开为输入`X_valid/X_payload`、输出`X_ready`；“发送X”方向相反。event、lookup和static逐项标明，不隐含ready。子模块可以使用本表的扁平端口直接写Verilog-2001，无需SV interface。

默认payload宽度：cmd128、load162、load_rsp26、out91、status280、tile_meta77、act_rsp461、desc162、issue105、w_req47、w_rsp2095、mac2117、qin154。P/C变化时按协议公式推导，不把默认宽度复制成魔数。

### RTL 物理端口名称

本表中的 `context` 表示逻辑静态通道。由于 `context` 是 SystemVerilog 保留字，实际 RTL 使用 `job_controller.context_o` 和各接收模块的 `context_i`，顶层内部连线为 `job_context`。`tile_issued` 事件实际展开为 `tile_issued_valid` 与 `tile_issued_payload`。该命名映射不改变任何字段、位宽、握手或生命周期；named-port 实例化应使用实际名称。完整实现与优化记录见 [`docs/rtl_v2/IMPLEMENTATION_NOTES.md`](../rtl_v2/IMPLEMENTATION_NOTES.md)。

## M00 `bsc_accel_v2`

| 端口组 | 相对模块方向 | 行为 |
| --- | --- | --- |
| clk,rst | 输入，各1 | 单核心时钟、同步复位 |
| load | 接收 | 128bit数据装载事务 |
| load_rsp | 发送 | 每次装载的完成/错误 |
| cmd | 接收 | 单输出tile任务 |
| out | 发送 | 有坐标的量化结果 |
| status | 发送 | 整个job完成或配置错误 |
| busy | 输出1，level | 从cmd fire后至status fire期间为1 |

此顶层只实例化/连接下述模块。编译参数P/C、USE_DSP48E1等见范围表。数组通道/子模块之间不允许跨clk。

## M01 `job_controller`

| 端口组 | 方向/类型 | 用途 |
| --- | --- | --- |
| cmd / status | 接收 / 发送 | 命令、状态 |
| load_valid / load_idle | 输入各1 | 仲裁load优先；load_idle表示无未完成写和响应 |
| qtable | 输入U(64C)，static | CHECK扫描活动通道指数/reserved |
| context | 输出U128，static | 锁存的cmd；所有派生量按此计算 |
| start | 输出1，event | START沿清任务状态/acc |
| run_enable | 输出1，level | 只在RUN允许计划/issue新请求 |
| mac_enable | 输出1，level | RUN和DRAIN接收mac包 |
| emit_enable | 输出1，level | EMIT允许reader发数 |
| load_enable / busy | 输出各1，level | IDLE装载许可/任务占用 |
| tile_issued | 输入event+payload U27 | tile_seq16,edn5,k_valid_count5,final_tile1 |
| issue_fire | 输入1，event | join实际接受请求；统计增加 |
| mac_retire | 输入1，event | 退休计数减少 |
| join_empty / pipe_empty / frontend_idle | 输入各1 | DRAIN闭合条件 |
| out_fire / out_last / out_stall | 输入各1 | 输出数量、最后接受、背压统计 |

context锁到status fire，CHECK非法时不发start。pending计数只在start后更新，不能用EDN或固定等待拍数代替。参考旧`Controller`的功能阶段、遍历顺序与复位；重新写状态逻辑，删除Wait/Exception类跨模块协议。

## M02 `operand_store`

| 端口组 | 方向/类型 | 用途 |
| --- | --- | --- |
| load / load_rsp | 接收 / 发送 | 含字节写使能的图像访问 |
| load_enable | 输入1 | 只在IDLE接收装载 |
| load_idle | 输出1 | 所有写提交且响应已消费 |
| act_req / act_rsp | 接收 / 发送 | 整BG tile与对应sign |
| w_req / w_rsp | 接收 / 发送 | 完整weight行 |
| qtable | 输出U(64C)，static | 活动job只读参数表 |

baseline读延迟2拍，但端口是弹性请求/响应，必须为不可停的RAM响应预留槽。请求tag保存在读流水中，不从当前地址总线反推。读端口独立仲裁，不允许ACT背压破坏WEIGHT数据。单job执行时无读写冲突。RAM内容不用rst清零，只清请求/响应控制。

实现可分成`act_store`（bitplane/sign）、`weight_store`、`quant_param_store`和两个response FIFO。参考旧`sram_combo_*`的职责与初始化代码的数据组织；核心通过 `bram_sdp_128` 的同步读接口访问ACT/WEIGHT，默认行为模型、可切换BMG后端；QPARAM保留静态寄存器表。不依赖旧工艺宏。详见 [BRAM后端](../rtl_v2/BRAM_BACKEND.md)，读响应周期和外部存储布局不变。

## M03 `bsc_frontend`

| 端口组 | 方向/类型 | 用途 |
| --- | --- | --- |
| context / start / run_enable | 输入static/event/level | 计划与启动 |
| act_req / act_rsp | 发送 / 接收 | 带bank_id的内存操作 |
| desc | 发送 | 按tile_seq递增，含EDN=0 |
| release | 输入event：bank_id1,tile_seq16 | 将ACTIVE bank交还。在17bit扁平端口中按LSB-first连接：`release_payload[0]=bank_id`，`release_payload[16:1]=tile_seq` |
| lookup_bank / lookup_k | 输入U1/U4，lookup | issue读ACTIVE bank |
| lookup_bg / lookup_sign | 输出U(2P)/U(P)，lookup | 取反后BG、mask后的原符号 |
| frontend_idle | 输出1，level | 所有计划已结束、无候选请求、两个bank均FREE |

包含两份prepare_bank。调度器把下一tile请求先放在候选寄存器，再置act_req_valid；即使另一个bank此时释放，也不能改已阻塞的请求bank/tag。act_req fire时向选中bank发reserve事件，推进计划游标。同沿补下一候选必须用更新后的free集合，排除本沿刚reserve的bank；简单实现可下一拍再补，禁止采旧free重复分配。act_rsp按bank_id路由，校验tile_seq。desc始终选择下一个预期seq，先完成的后续bank等待。

lookup结果仅在所选bank ACTIVE且k属于当前地址项时有效；不要把lookup当第三个独立消费指针。参考旧Engine双ITSB/地址路由结构，复用数据组织，统一所有权与背压。

## M04 `bsc_prepare_bank`（实例两份）

| 端口组 | 方向/类型 | 用途 |
| --- | --- | --- |
| reserve / reserve_meta | 输入event/U(tile_meta) | act_req被接受时记录预期tag，FREE→FETCH |
| skip_enable | 输入U1，job static | 精确跳过开关，在本tile接受时锁存 |
| tile | 接收，payload与act_rsp相同 | C1锁存完整raw_bg/sign与metadata |
| desc | 发送 | C3后有效；直到frontend/issue接受 |
| release_i | 输入1，event | ACTIVE→FREE（frontend已按`bank_id`解码并选中本bank） |
| lookup_k | 输入U4 | 当前有效K选择 |
| lookup_bg / lookup_sign | 输出U(2P)/U(P) | ACTIVE期间组合读取 |
| free | 输出1 | bank可分配 |

内部状态：FREE、FETCH、DETECT、COMPACT、READY、ACTIVE。完整tile接受时同时保存context-derived skip_enable（可作为job static输入，端口`skip_enable U1`），C2形成normalized BG/sign、keep、rank、EDN；C3形成addr_list并置desc_valid。准备流水在本bank内无外部停顿点，READY用自身存储保持数据。`release_i`不允许出现在READY/计算中。

需要保存的寄存器：tile_meta、raw或normalized BG矩阵、mask后sign、keep16、rank80、edn5、addr_list64。可删除阶段结束后不用的原始副本。参考ITSB/ED_mux/detector/router，避免同时修改数值定义与时序协议而无独立测试。

## M05 `bsc_zero_mask`（纯组合）

| 端口 | 方向/类型 | 定义 |
| --- | --- | --- |
| raw_bg / sign | 输入U(2PT)/U(PT) | lane offset为t*T+k |
| token_mask / k_mask | 输入U(P)/U16 | 有效lane |
| bg_index / skip_enable | 输入U3/U1 | LSB补偿条件/关闭跳过 |
| normalized_bg / masked_sign | 输出U(2PT)/U(PT) | 负数取反且padding置零；尚未加一 |
| keep | 输出U16 | k_valid且任一有效token修正后D非零 |
| rank | 输出U80 | rank[5*k+:5]=sum(keep[j],j<k)，exclusive prefix |
| edn | 输出U5 | sum(keep)，0..16 |

normalized BG与masked_sign在token或K无效时都为0。skip_enable=0仅改变keep，不改变数值正规化。该模块逻辑对应论文C2。不要复用旧detector中缺少最低BG条件的完整判式。

## M06 `bsc_addr_compact`（纯组合）

输入keep U16、rank U80；输出addr_list U64。默认清全部输出，再对每个keep[k]=1写`addr_list[rank[k]*4+:4]=k`。rank必须为M05输出，天然无写冲突；数量由外部edn解释，地址0不是哨兵。实现可直接用prefix/scatter，也可适配旧四层路由网络；输出顺序必须严格递增。该模块逻辑对应C3。

## M07 `sparse_issue`

| 端口组 | 方向/类型 | 用途 |
| --- | --- | --- |
| start / run_enable | 输入event/level | 任务初始化、发射许可 |
| desc | 接收 | 锁存当前tile metadata与地址表 |
| lookup_bank / lookup_k | 输出U1/U4 | 指向当前head地址 |
| lookup_bg / lookup_sign | 输入U(2P)/U(P) | 当前BG向量 |
| issue | 发送 | 对应一行weight请求的完整BG上下文 |
| release | 输出event+bank_id1,tile_seq16 | 复制完最后BG后释放 |
| tile_issued | 输出event+payload U27 | 每desc恰一次，含空desc |

状态WAIT_DESC、ISSUE、CLOSE。WAIT_DESC的desc fire将cursor置0；edn=0直接进入CLOSE，issue_valid始终0。非空每次issue fire推进cursor；最后一次进入CLOSE。CLOSE发release/tile_issued并回WAIT_DESC。当前bank不会在issue受阻时改变，lookup输出自然稳定。旧poping/ITSB selector只保留其“按有效地址顺序选数”的意图。

## M08 `operand_join`

| 端口组 | 方向/类型 | 用途 |
| --- | --- | --- |
| context / start | 输入static/event | 通道mask、模式、任务初始化 |
| issue | 接收 | 当前BG向量与K身份 |
| w_req / w_rsp | 发送 / 接收 | 预留槽对应的weight读取 |
| mac | 发送 | 按原发射顺序提交完整操作数 |
| issue_fire | 输出1，event | 等于issue_valid&&issue_ready |
| join_empty | 输出1，level | 4槽全部空；无待发请求 |

4槽的占用随w_req fire增加、mac fire减少，可同拍发生；weight_valid随匹配响应fire置1。w_rsp中非活动通道weight清0后保存。所有token padding已在BSC清零，阵列再次mask作防御性合同检查。head返回晚时后项只能暂存。并发读写同一槽、req_id重用和响应重复需assert。该模块取代旧“猜测SRAM/ED_mux当前还是历史值”的跨模块对齐方式。

## M09 `dsp_mac_array`

| 端口组 | 方向/类型 | 用途 |
| --- | --- | --- |
| context / start / mac_enable | 输入static/event/level | 模式、清acc、接收许可 |
| mac | 接收 | 相同K和g的P路BG及C路weight |
| mac_retire | 输出event+job_id16,tile_seq16,bg_index3,k_abs10 | 同沿acc提交通知 |
| pipe_empty | 输出1，level | valid影子流水线全0 |
| sum_tile | 输出U(P*C*32)，static | bit offset=(t*C+c)*32，EMIT期间冻结 |

每两个token、两个channel实例化一个既有 `bg_dsp_mac_2x2`。全部核心`ce=1`；`clear=start`；`in_valid=mac_fire`；`in_shift=2*bg_index`；`last_bg=(bg_index==0)`；`weight_int4=(context.weight_bits==4)`；`in_last=0`。阵列mac_ready在RUN/DRAIN为1，其余为0。输入空闲时仍推进流水，不因无新输入停止末项退休。

影子valid和tag管线与DSP的A/B、M、P三层相同。E1接受，E3沿后产物有效，E4沿更新acc；E4沿前的valid[2]驱动mac_retire，E4沿后全部核心commit_valid应一致为1。start保证无旧在途数据，清全部影子valid。

分组 `(tp,cp)`映射`t=2*tp,c=2*cp`，四路acc回填(t,c)、(t,c+1)、(t+1,c)、(t+1,c+1)。旧16个DAA分组可以保留为generate层级；对外sum_tile统一token-major。旧顶层DAA-major打平布局由兼容adapter转换，不泄漏进新协议。

直接复用文件：`rtl/dsp/dsp48e1_mul_model.sv`、`dsp48e1_mul.sv`、`bg_dsp_pack_2x2.sv`、`bg_dsp_mac_2x2.sv`。四模块现有端口/时序见[已验证DSP说明](../DSP_PACKING_CN.md)。v1.1 允许不改变算术、端口和周期的显式类型/命名/排版修订；复用模块同样进入 lint 和 DSP 回归。

## M10 `result_reader`

| 端口组 | 方向/类型 | 用途 |
| --- | --- | --- |
| context / start / emit_enable | 输入static/event/level | shape、坐标、输出阶段 |
| sum_tile / qtable | 输入U(P*C*32)/U(64C)，static | 冻结结果和锁定参数 |
| qin | 发送 | acc+bias/e+82bit元数据，尚未计算 |
| reader_empty | 输出1，level | M*N项全部交付且输出寄存器空 |

使用(t,c)索引加一个输出保持寄存器，不整体移位65536bit结果。预取下一元素仅在寄存器空或当前qin fire时允许；计数按qin fire推进，不按外部out fire推进。first=(t=0,c=0)，last=(t=M-1,c=N-1)。qin最后一项进入quantizer后reader_empty可为1，但任务仍要等待最后out fire。

## M11 `pot_quantizer`

完整14个扁平端口、82bitmeta、3段弹性流水与位宽证明见[量化专章](05_QUANTIZER.md)。它对应qin输入、out输出通道，无全局compute_en、无quantizer_hand_shake清acc信号。算术固定为bias33→PoT/RNE64→sat/format8；配置随每项进入流水线。原quantizer只可复用“按顺序输出”的职责。

## 规划目录和文件命名

| 计划目录 | 模块 |
| --- | --- |
| `rtl_v2/control/` | job_controller |
| `rtl_v2/memory/` | operand_store及RAM适配/FIFO |
| `rtl_v2/bsc/` | frontend、prepare_bank、zero_mask、addr_compact、sparse_issue |
| `rtl_v2/compute/` | operand_join、dsp_mac_array；引用原rtl/dsp文件列表 |
| `rtl_v2/output/` | result_reader、pot_quantizer |
| `rtl_v2/wrappers/` | legacy_io_bridge、未来板级CDC/DDR外壳 |
| `rtl_v2/` | bsc_accel_v2、只放新profile参数的include文件 |

避免修改旧全局config1.v来间接改变新项目；新filelist显式列出复用DSP源文件和新模块，防止重复定义。命名约定：FSM采用`<fsm>_cs/<fsm>_ns`；其他`*_q`寄存器，`*_d`下一值，`*_fire`接受事件，`*_mask`有效为1，`*_count`可表示容量本身；输入端口若与语言关键字冲突（如`release`）加`_i`后缀（`release_i`），避免escaped identifier。

