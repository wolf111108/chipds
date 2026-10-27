# RTL-STYLE v1.1 逐条审查矩阵

审查基线：`6a2c3fdfd6d10cb9cafbb1f54096964df181d968`；范围：12个v2模块、4个复用DSP模块及config头，共17个设计源文件。审查人：Codex；日期：2026-10-27。标准正文保持不变，逐条记录96个编号，M1不作例外豁免。

当前修改后的验证证据见 [VALIDATION](../verification/VALIDATION.md)；源码自动门禁是该表的子集。`OPEN`说明目标综合/时序证据尚未取得，已有源码/仿真证据仍在证据列列明。历史VCS报告不冒充本次执行结果。

状态统计：PASS=60，FAIL=0，OPEN=16，EXC=1，NA=10，ALT=9。

| 条款 | 等级 | 原要求（与手册逐项对应） | 基线发现 | 当前修改/确认 | 证据及验证边界 | 结论 |
| --- | --- | --- | --- | --- | --- | --- |
| ORG-01 | M2 | 一个源文件至多一个 module；公共 package/interface 各自独立。电路库使用目录与 filelist 组织，不采用多 module 合并文件 | 设计源保持每文件一个模块 | 保留目录/filelist组织；17个维护源文件 | style gate；生产filelist | **PASS** |
| ORG-02 | R | 文件名与设计单元名一致；Verilog 用 .v，SystemVerilog 用 .sv；头文件扩展名及语言模式在构建配置中统一 | 文件与模块名已一致 | 保留.v/.sv/.vh语言边界 | 生产filelist | **PASS** |
| NAM-01 | M1 | 标识符只用字母、数字、下划线；禁止仅靠大小写区分不同对象；避免 Verilog/VHDL 保留字 | 已使用context_i/o和release_i | 显式声明；无escaped identifier或大小写重名 | slang展开；spec03物理端口表 | **PASS** |
| NAM-02 | M2 | 名称以字母开头；普通单元、信号、块、实例用小写；参数和常量宏用大写 | 厂商端口为固定大写，项目对象小写 | 厂商pin名称按wrapper原接口保留 | rtl_v2及rtl/dsp源码 | **PASS** |
| NAM-03 | R | 多词用下划线；名称有语义，缩写在项目词典登记 | 缩写未集中登记 | spec08登记BG/EDN/QIN/RSP及_q/_d | spec08§2 | **PASS** |
| NAM-04 | M2 | 同一信号跨层保持一致语义和名称；时钟、复位及低有效标识统一 | context命名映射分散 | 保留context_i/o映射，clk/rst单域统一 | spec03；全量展开 | **PASS** |
| NAM-05 | M2 | 名称原则上不超过 32 字符；超长时记录可读性或外部接口兼容理由 | 未发现项目标识符超32字符 | 保留可读名称 | 源码人工核对 | **PASS** |
| NAM-06 | M2 | 实例名保留模块名，采用 `u_<module>`；多实例增加序号或有含义的后缀 | u_bank0/u_mac/mul等未保留模块名 | 改为u_bsc_prepare_bank_0、u_bg_dsp_mac_2x2等 | AST style gate | **PASS** |
| NAM-07 | R | FSM 使用 `<fsm>_cs` / `<fsm>_ns`；锁存器后缀 _lat，三态 _z，异步信号 _a | FSM使用state_q/state_d | 统一job/bank/issue_cs/ns；数据_q/_d登记 | 3个FSM源码；spec08 | **PASS** |
| DOC-01 | M1 | 每个源文件有清晰开始和结束边界的文件头。 | DSP源缺有界标准文件头 | 17个源文件统一开始/结束边界 | style gate | **PASS** |
| DOC-02 | M2 | 文件头包含文件名、作者及联系方式、版本及说明、日期、功能、参数含义/范围/默认值。 | 作者/联系方式/修订/参数信息缺失 | 标明Codex、项目issue联系入口、日期、版本及参数范围 | 全部维护文件头 | **PASS** |
| DOC-03 | M1 | 端口声明处说明方向以外的语义：单位、位序、有效条件、握手或保持要求。详细字段表可通过明确文档路径补充。 | 部分端口只有方向/位宽 | 端口处注明有效/保持及字段文档路径 | spec02/03/05；源码端口注释 | **PASS** |
| DOC-04 | R | 文件头补充时钟、复位、关键时序、异步接口与测试策略；功能段和内部信号解释设计意图。 | 部分头注未给时钟/测试入口 | 统一引用spec08和验证追踪表 | 源码文件头 | **PASS** |
| DOC-05 | M2 | 实例及函数/task 等额外构造说明用途；构造头标明名称、返回类型和参数。 | 主要实例职责分散 | 按模块职责与实例附近意图注释核对；无RTL function/task | spec01/03；互连源码 | **PASS** |
| DOC-06 | R | 优先单行注释；删除过期代码；解释编译和综合指令。使用 TODO/FIXME 标记待完成项，并给出可追踪说明。 | TODO骨架门控与过期原样复用说明 | 删除失效门控；保留真实历史到history | completion测试；文档迁移 | **PASS** |
| FMT-01 | M2 | 空格缩进、字段对齐，不使用 Tab。 | 主体为空格缩进 | 保持空格，检查无Tab | style gate | **PASS** |
| FMT-02 | M1 | 每条 HDL 语句和每个端口声明独立成行；for 头属于一条语法结构。 | 主要语句已独立；DSP连接密集 | 每条声明/语句单行；DSP连接拆行 | style gate；源码核对 | **PASS** |
| FMT-03 | R | 每行尽量不超过 72 字符；长表达式分行，保留运算关系。 | 大量字段/常量表达式超过72字符 | 保留完整位宽公式、路径与诊断行；72列为推荐 | 可读性替代实践，不作硬门禁 | **ALT** |
| FMT-04 | M2 | 端口声明、模块接口及连接采用稳定顺序，不以排版变动打乱接口对照。 | 端口顺序已有接口合同 | 保留原序，仅提取表达式到命名wire | named-port展开 | **PASS** |
| FMT-05 | R | 内部信号集中在端口之后；生成块私有信号在块内声明。复杂表达式加括号；重要块、生成块命名，SV 可使用配对结束标签。 | 多数重要块已命名 | 维持生成块和局部信号组织 | 源码评审 | **PASS** |
| TYP-01 | M1 | 必须显式声明所有信号，禁止依赖隐式网络。 | 已有default_nettype保护 | 保留并覆盖复用DSP | style gate；slang | **PASS** |
| TYP-02 | R | SV 变量使用 logic；网络连接使用 wire。`wire x = expr` 是连续驱动；变量声明初始化与连续驱动语义不同，不能互换。 | 核心是Verilog reg/wire | 保留兼容Verilog语言，不强制logic迁移 | spec08§2 | **ALT** |
| TYP-03 | M2 | 总线位序一致，默认采用 `[MSB:LSB]`，LSB 推荐为 0；非零起点注明地址对齐等用途。 | packed lane0位于LSB；RAM索引升序 | packed MSB:LSB；unpacked RAM深度采用0..DEPTH-1 | spec02字段表；模型/RTL检查 | **PASS** |
| TYP-04 | M1 | 算术、比较、位运算和赋值的位宽及 signed/unsigned 意图必须明确；扩展、截断、舍入、饱和有显式依据，不依赖告警被忽略。 | DSP有17条类型告警被整类忽略 | 显式符号扩展/cast；删除DSP整类豁免 | 4配置slang无新增告警；DSP回归 | **PASS** |
| TYP-05 | R | 固定数值注明位宽；SV 可用 '0/'1 进行上下文填充。使用类型或位宽 cast 时同时检查符号属性；算术右移的左操作数应为预期的 signed 类型。 | DSP拼接符号存在隐式转换 | 显式$signed；PoT右移左值signed64 | DSP/PoT边界验证 | **PASS** |
| TYP-06 | R | 用参数关系或 $bits 等表达派生宽度；片段选择优先使用 `base +: width` / `base -: width`。多维数据按接口布局选择 packed 表达。 | 接口宽度由宏公式导出 | 保留派生宽度和+:切片 | config_v2.vh；4配置展开 | **PASS** |
| PAR-01 | R | 模块可配置量优先 parameter，内部派生常量用 localparam；关联常量由基础常量推导。 | 共享profile宏与局部localparam | 仅P/C/backend可配置；其余派生/固定量集中 | spec08§2；config_v2.vh | **PASS** |
| PAR-02 | M2 | 参数声明明确类型及合法范围；必须由实例提供的参数可以不设默认值，并在构建中检查。 | 合法P集合在RTL和模型不同 | 统一2/4/8；C步长16；补DSP后端选择检查 | spec00/contracts；参数检查 | **PASS** |
| PAR-03 | M1 | 参数边界不能产生负宽度、空数组或截断；深度为 1、非二次幂等配置必须明确支持或拒绝。 | P=6被RTL错误地接受为已支持配置 | 明确拒绝未支持配置；支持C=48非二次幂 | 参数负例；4配置展开 | **PASS** |
| COM-01 | M1 | 组合逻辑使用 assign、always_comb 或兼容 Verilog 的 always @(*)；过程赋值使用 `=`。 | always @(*)/assign，组合用= | AST检查通过；目标综合结构未执行 | style/slang PASS；Vivado SYN OPEN | **OPEN** |
| COM-02 | M1 | 每个组合输出在所有执行路径均有赋值。可以先给默认值再覆盖，或在每个分支全部赋值。 | 组合默认赋值已存在 | 完整region case块前默认；无静态latch告警 | slang PASS；目标latch报告OPEN | **OPEN** |
| COM-03 | M1 | 组合过程必须覆盖实际依赖的全部敏感信号，保证仿真与硬件行为一致。 | 组合使用完整(*)敏感列表 | 不改敏感性；RAM行为保留 | slang PASS；目标SYN OPEN | **OPEN** |
| COM-04 | M2 | 避免组合反馈环；条件表达式明确为一位判断。不要依靠多位数据的隐式布尔解释隐藏意图。 | ready链有明确容量；tag在无效时仍被解码 | act_rsp_ready受valid门控；列明单向组合路径 | 协议回归；组合环/STA OPEN | **OPEN** |
| COND-01 | M1 | 组合逻辑不使用 else if；单条件用 if/else，多分支用 case，确有优先关系时用显式嵌套或 priority case | job_controller组合块含else-if | 显式嵌套保留version→shape→mode→qparam优先级 | AST style；negative与completion用例 | **PASS** |
| COND-02 | M1 | 使用 unique 前先确认互斥与覆盖范围；存在优先关系时显式表达，不能为了综合优化虚假声明互斥 | 当前RTL未用unique | 未虚假声明互斥 | 纯Verilog case/显式嵌套 | **NA** |
| COND-03 | M2 | 优先使用适合条件语义的 unique case / priority case；case inside 和通配比较仅在目标工具验证支持后使用 | 核心采用Verilog-2001普通case | E-COND-03：保留语言兼容；条件互斥由编码/用例检查 | 复核Codex 2026-10-27；见下方例外表 | **EXC** |
| COND-04 | M1 | 非完整枚举必须有 default，且所有组合目标完整赋值；完整枚举按 B 省略多余 default，以注释标明覆盖范围 | load_region四编码枚举仍有多余default | 块前默认+完整编码注释；顺序写过程无匹配不写 | 仅2处case-default结构豁免；X/Z检查 | **PASS** |
| COND-05 | M2 | case 最多嵌套两层；过长分支拆成具名判定或独立逻辑模块 | case嵌套深度未超2 | 优先级用if嵌套，不增加case深度 | 源码评审 | **PASS** |
| COND-06 | R | 互斥选择可采用 mask 后归并；替换时保持默认行为、位宽和未知态语义，性能由综合结果评估。 | 未使用mask归并替换多路选择 | 保留原语义；不以语法重写声称时序优化 | spec08变更边界 | **ALT** |
| LAT-01 | M1 | 允许有意设计锁存器；使用 SystemVerilog 时必须采用 `always_latch` 和阻塞赋值 `=`。该存储类型不适用 SEQ-01 的非阻塞赋值规则。 | 没有显式锁存器 | 架构使用边沿流水和组合模块 | 源码评审 | **NA** |
| LAT-02 | M1 | 锁存行为只能存在于明确标识的存储块；组合块漏赋值推断出的 latch 仍是错误。 | 无有意latch；组合全赋值 | 静态检查无漏赋值告警；需目标综合确认 | slang PASS；SYN OPEN | **OPEN** |
| LAT-03 | M2 | 应说明透明使能、保持条件、复位/初始化需求和时序约束；ASIC 说明测试策略，FPGA 确认目标器件及工具支持。 | 无透明存储设计 | 没有latch时序/DFT交付对象 | 架构范围 | **NA** |
| LAT-04 | R | 沿用 A 的 `_lat` 命名；普通边沿流水线继续使用 always_ff。 | 无锁存值命名需求 | 边沿寄存器继续使用_q | 源码评审 | **NA** |
| SEQ-01 | M1 | 使用 always_ff，或兼容 Verilog 的边沿 always；更新寄存器使用 `<=`，禁止混用赋值种类造成竞争。 | 边沿always使用<= | 保留非阻塞寄存器更新 | slang；RTL仿真 | **PASS** |
| SEQ-02 | M1 | 一个过程只使用一个时钟源；异步复位事件不计作第二个时钟。每个存储对象由单一过程负责。 | 单clk、单过程负责存储 | 事件不充当时钟；rst同步 | slang；各模块always | **PASS** |
| SEQ-03 | M2 | 控制优先顺序明确，通常为 reset、clear、enable、正常更新；复杂数据运算移入具名组合逻辑。 | reset/start优先，复杂算术多在具名wire | 提取端口运算，不改变使能优先级 | RTL回归；源码核对 | **PASS** |
| SEQ-04 | R | 保持分支直接省略，不必写 `q <= q`。复位控制状态和有效位；数据寄存器是否复位由数据有效性协议确定并说明。 | 控制valid复位，RAM不清 | 维持有效位协议；不删除必要控制复位 | reset用例；spec00§6 | **PASS** |
| FSM-01 | M1 | 状态使用有名参数常量；本版用显式位宽 localparam 表达不可覆写的编码，禁止散落的裸数值。 | 有位宽localparam状态编码 | 保留二进制编码与非法default | 3个FSM源码 | **PASS** |
| FSM-02 | R | 遵循 A：Mealy 推荐两过程，Moore 推荐三过程。状态寄存器、下一状态与输出职责清楚。 | 状态/输出以组合assign和两过程组织 | 保留清晰分工；不为过程数量增加寄存器 | spec04及代码 | **ALT** |
| FSM-03 | M2 | 组合状态转移应遵守 COM/COND 规则；采用 `<fsm>_cs` / `<fsm>_ns` 命名，并先给下一状态默认值。 | state_q/d且存在组合else-if | 统一cs/ns、默认下一态与显式优先嵌套 | style gate；completion用例 | **PASS** |
| FSM-04 | R | 宜提供明确的非法状态恢复策略，定义恢复状态和恢复期间的输出；完整枚举及未知态处理按 COND-04。 | default回初态但故障边界未说明 | spec04§10明确仅诊断，故障须reset重装 | 非法状态诊断；不承诺容错 | **PASS** |
| INT-01 | M1 | 实例端口必须使用 `.port(signal)`；参数覆写使用具名 `#()`；不采用位置连接、`.port` 简写或 `.*`。 | 全部具名参数/端口连接 | 保持无位置连接/.*简写 | AST style gate | **PASS** |
| INT-02 | M1 | 逻辑、算术、条件比较及类型转换先形成具名信号再连端口；纯位选、切片和固定连接排列不应混入计算。 | frontend端口&&、array比较/cast、top cast | 提取为具名wire，再连接端口 | AST style gate | **PASS** |
| INT-03A | M1 | 未使用输入必须连接确定值，不能无意浮空。 | 常量输入已明确，未用DSP pin有确定值 | 保留wrapper确定绑值 | 全量展开；wrapper核对 | **PASS** |
| INT-03B | R | 未使用输出宜连接明确命名的 unused 信号，并说明未使用原因。 | DSP厂商unused输出为空连接 | 空输出集中在wrapper并有用途说明，其余事件有检查 | 输出未使用不属于输入浮空 | **ALT** |
| INT-04 | M2 | 顶层以互连为主，计算和控制归属具体模块，避免散落 glue logic。 | top以互连和少量握手拼接为主 | 控制仍归job_controller | top源码；spec01 | **PASS** |
| INT-05 | M2 | IP 输出寄存化；保留组合输出时记录原因、组合路径、有效条件、时序预算和验证依据。 | 存在ready/lookup/status译码等组合输出 | 逐模块登记有效条件、理由、组合路径与预算 | spec08§3；STA未执行，禁止称EXC已验收 | **OPEN** |
| INT-06 | M1 | 交付输入到时钟及时钟到输出的时序信息；有组合输入到输出路径时补充该路径预算。 | 缺少v2独立接口预算 | 给出10ns、I/O 2/0ns、uncertainty0.2ns参考预算 | Vivado脚本已提供；目标STA OPEN | **OPEN** |
| INT-07 | R | 接口寄存器尽量使用同一时钟边沿；外部连接采用明确的总线/通道协议。 | 所有接口上升沿、通道种类明确 | 保留事件沿前采样和ready/valid保持 | spec02/04；13通道检查 | **PASS** |
| SV-01 | R | 将同方向、同生命周期的相关字段封装为 packed struct；跨模块复用类型通过 typedef 或 parameter type 传递 | 设计为扁平端口 | 保留扁平payload，位序由contracts固定 | spec02/contracts | **ALT** |
| SV-02 | M1 | packed struct 的声明顺序、打包位序与既有协议一致；类型化不能悄然重排 payload | RTL未使用packed struct | UVM字段模型另由比对验证 | RTL语言范围 | **NA** |
| SV-03 | R | 用 package 集中公共类型、常量和函数；函数使用 automatic；package 自身不作为可参数化模块使用 | RTL无公共package | 复用宏和localparam；UVM独立算术package保留 | filelist与spec08 | **ALT** |
| SV-04 | M2 | 模块间 interface 显式选择 modport；互连型 interface 主要承载连接与类型，复杂逻辑放独立模块 | RTL无interface端口 | 测试平台interface不属于综合互连 | RTL filelist | **NA** |
| SV-05 | M2 | 将 interface 用作电路封装时明确声明该用途、综合归属和工具支持；不要与纯互连接口混用 | RTL无interface电路封装 | 无此综合归属 | RTL filelist | **NA** |
| SV-06 | M2 | generate 条件为 elaboration 常量；生成块具名；生成 for 使用 genvar，过程 for 使用局部循环变量 | generate常量条件、genvar、具名块 | Verilog过程integer循环变量各块独占；无共享驱动 | 4配置展开；源码核对 | **PASS** |
| SV-07 | R | 可按对象宽度/数组维度推导遍历范围；foreach、流操作符等仅在构建工具支持时采用 | 循环上界固定profile/常量 | 不引入动态foreach综合逻辑 | slang展开 | **PASS** |
| SV-08 | R | 可按 B 省略显式 generate/endgenerate；项目保持一致，语言兼容性要求优先 | 显式generate/endgenerate | 保留Verilog兼容风格 | config/filelist语言说明 | **ALT** |
| LIB-01 | R | 配置常量优先 parameter/localparam；宏用于条件编译、必要类型模板或基础电路模板。 | 共享几何用V2宏 | 统一编译配置防止TB/DUT尺寸漂移 | spec08宏作用域 | **ALT** |
| LIB-02 | M2 | 宏有独立命名空间、重复定义保护与清理策略；局部临时宏用毕 undef。公共头文件中的有意持久定义必须声明作用范围。 | V2命名空间和include guard已有 | 补充持久定义作用域，局部编译期参数一致 | config_v2.vh；spec08 | **PASS** |
| LIB-03 | M2 | 宏模板说明参数、展开结果、适用上下文及工具要求；必要时在展开内容中加入参数检查。 | 没有宏电路模板 | 仅常量宏和条件编译 | config_v2.vh | **NA** |
| LIB-04 | R | 同功能存在 module 和宏时优先 module；复杂电路由 module 实现。 | 复杂电路均独立module | 不新增宏实现电路 | 生产filelist | **PASS** |
| LIB-05 | M2 | 宏库仍按 A 的单元文件规则组织；文件列表、公共头文件与宏文件显式登记依赖和编译顺序。 | 公共头与复用DSP由filelist列出 | 文档迁移不改源顺序 | 生产filelist/解析 | **PASS** |
| LIB-06 | M2 | 宏名和常量名用大写下划线；模块名及实例名用 A 风格。模板自动推导的宽度和类型仍须检查。 | 宏/常量大写，模块小写 | 实例名也统一A风格 | style gate；源码评审 | **PASS** |
| CLK-01 | M2 | 优先同步设计；时钟来源简单明确，避免内部随意派生时钟、双边沿和手工门控 | 单域无派生/门控clk | 维持posedge clk与CE数据使能 | 源码PASS；目标SYN OPEN | **OPEN** |
| CLK-02 | M1 | 文档列出时钟源、频率、相位关系、域边界及使用条件 | 只给单clk未给参考频率预算 | spec08说明外部源、100MHz参考、无跨域/相位关系 | spec08§3 | **PASS** |
| CLK-03 | M2 | 不将时钟用作普通数据，不以组合逻辑随意产生时钟或异步置位/复位 | 未用clk作为数据；reset同步 | 无组合异步reset/clock生成 | 源码PASS；目标SYN OPEN | **OPEN** |
| RST-01 | M2 | IP 可复位，复位后控制进入确定初始状态 | 控制/有效位可复位 | reset取消在途、保持RAM图像策略 | UVM reset及portable取消计数 | **PASS** |
| RST-02 | M1 | 文档明确极性、同步/异步、断言/释放要求、复位范围及外部假设 | 极性/范围已有，外部释放要求不集中 | spec08补上setup/hold及外壳同步责任 | spec00§6、08§3 | **PASS** |
| STA-01 | M2 | 避免组合环；多周期和 false path 有功能依据及明确端点，不用时序例外掩盖真实违规 | 无v2目标STA报告 | 脚本不设false/multicycle，输出未约束路径报告 | 目标STA OPEN | **OPEN** |
| DFT-01 | M2 | ASIC 避免内部三态和不必要双向线；测试需可控、可观测，门控及复位支持测试模式 | 本轮v2核心/FPGA范围 | 旧ASIC流程单列历史，不承诺scan/ATPG | docs/legacy | **NA** |
| DFT-02 | M2 | 显式 latch 按 LAT-03 提供测试与时序方案；不因 A 的避免 latch 条款将其自动判错 | 未采用latch且未进入ASIC DFT | 无此交付对象 | spec08范围 | **NA** |
| SYN-01 | M1 | 正式综合逻辑仅使用目标工具支持的可综合语法；禁止 # 延时、wait、real/event 及仿真波形控制进入综合逻辑。 | 生产/仿真检查隔离混用pragma | 统一SYNTHESIS guard；正式综合入口显式定义 | 解析/仿真PASS；Vivado语义OPEN | **OPEN** |
| SYN-02 | M1 | 循环范围在综合时可确定；禁止依赖运行时无界循环生成硬件。 | 循环上界在展开期确定 | 保留有限展开；无动态硬件while | 源码/展开PASS；目标SYN OPEN | **OPEN** |
| SYN-03 | M2 | 应避免在 RTL 中嵌入工具专用综合脚本及 full_case/parallel_case 指令；确需工具指令时，说明用途、工具版本和语义影响。不得以指令掩盖组合赋值缺失。 | 原先用translate_off/on隔离检查 | 统一SYNTHESIS guard；无full_case/parallel_case | 生产源码检索 | **PASS** |
| SYN-04A | M1 | 可移植 RTL 不使用 Verilog gate/switch 原语。 | 无Verilog gate/switch原语 | 厂商DSP宏为独立技术依赖 | slang；wrapper核对 | **PASS** |
| SYN-04B | M2 | 工艺或厂商专用宏单元应通过独立 wrapper 隔离，记录技术依赖、适用目标及验证证据。 | DSP48E1已有wrapper | 保留独立wrapper与backend=0模型；本次未实跑vendor后端 | portable DSP PASS；vendor SYN/SIM OPEN | **OPEN** |
| SIM-01 | M1 | 功能 RTL 不主动赋 X 作为 don't-care；仿真中的 X 检测不受此限制。 | 功能逻辑不赋X | X只作仿真检测；完整case回退确定 | 源码核对；通道known检查 | **PASS** |
| SIM-02 | M2 | 控制存储初始化明确；不能把未初始化仿真值当作确定硬件状态。 | 控制复位、RAM依装载有效性 | invalid payload不解释；无效ACT响应tag不影响ready | reset/加载/通道检查 | **PASS** |
| SIM-03 | M2 | 设计侧 initial 参数检查和断言与综合逻辑隔离，构建脚本保证综合时正确排除或支持。 | 设计检查曾混用pragma与宏 | 统一guard，综合脚本显式定义SYNTHESIS | 静态双模式检查；目标SYN OPEN | **OPEN** |
| SIM-04 | R | 错误使用带上下文的 $error/$fatal；说明模块、事务或参数信息；终止条件统一配置，普通 $display 不替代错误报告。 | 错误已有$fatal上下文 | 新增检查器含层次% m、事务类别与计数；成功标记严格 | checker负例检出错误 | **PASS** |
| SCR-01 | M2 | 综合入口包含明确 top、源文件、include、宏、参数及目标器件/库；配置时序预算。 | 只有单DSP的综合入口 | 新增完整v2 top/源/参数/器件/预算入口 | 脚本REV；Vivado SYN OPEN | **OPEN** |
| SCR-02 | M2 | 保留 A 的前端综合时钟/异步复位网络 ideal 设置要求，明确工具与阶段；物理实现阶段必须按真实时钟树和实现流程更新，不能沿用为全流程假设。 | 无v2实现阶段说明 | 说明前端ideal与route后实际时钟；同步reset正常计时 | 脚本REV；实施报告OPEN | **OPEN** |
| SCR-03A | M2 | 综合脚本应有文件头，参数和路径集中配置，避免散落硬编码。 | 缺独立v2脚本 | 新脚本文件头和集中参数、仓库相对路径 | implement_rtl_v2.tcl | **PASS** |
| SCR-03B | R | 脚本宜有必要注释，行宽尽量不超过 72 字符。 | 脚本细节分散 | 记录预算、无false path和行为RAM边界 | 脚本注释 | **PASS** |
| DEL-01 | R | 交付功能模型、接口与位序文档、时钟复位策略、综合入口、检查报告和例外清单。 | 文档多入口且部分状态互相矛盾 | 根README唯一；docs分规范/实现/验证/history | docs/INDEX；迁移表；审查表 | **PASS** |
| DEL-02 | M2 | 交付记录明确版本、配置、工具及验证范围；历史版本报告不得替代当前版本结果。 | 历史测试/当前状态混写 | 当前结果单列版本/配置/工具/hash；历史报告归档 | docs/verification/VALIDATION.md | **PASS** |

## 受控例外与工具诊断

| 编号 | 规则/范围 | 理由与影响 | 补偿/证据 | 复核及失效条件 |
| --- | --- | --- | --- | --- |
| E-COND-03 | COND-03，rtl_v2的普通case | 保留Verilog-2001接口/语言；不以unique声称未验证的互斥 | case有限编码+默认行为、独立回归、slang展开；不改变周期/功能 | Codex，2026-10-27；迁移语言/修改case条件时重审 |
| L-COND-04 | operand_store的两处case(load_region)，2bit的0/1/2/3 | 手册要求完整二态枚举不写冗余default；slang的通用case-default会提示 | checker核对文件、case选择信号、声明2bit和四个标签后精确接受；保留诊断计数2，不忽略其他case告警 | Codex，2026-10-27；增减标签/改变选择宽度自动失效；这不是规则例外 |
| P-INT-05 | spec08§3列出的组合输出 | 保留原子ready/valid、同周期lookup及同沿event | 路径/生命周期/预算已登记，功能检查已接入；目标STA待执行 | 保持OPEN，取得目标报告后才能登记EXC |

R替代实践已逐条写ALT，不纳入M2例外。Hard IP交付项：本轮未承诺硬宏/制造交付，综合模型、物理阻挡、功耗、制造测试等均NA；v2 RTL的综合/STA仍为OPEN，不能借Hard IP的NA掩盖。

`SYNTHESIS`解析另外精确登记6个仅用于仿真断言的观测线unused诊断：top的mac_retire_payload/reader_empty、frontend的release_seq、prepare_bank的tile_meta、array的commit_valid/core_done。名单仅在SYNTHESIS模式和对应unused诊断类型下生效，其他新增告警仍失败；这不是全目录告警豁免或综合通过结论。
