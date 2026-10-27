# 系统状态、局部状态与逐拍数据流

状态名描述职责，编码可选binary或one-hot。所有状态在clk上升沿更新；状态转移不能代替ready/valid的fire判断。下表是实现合同，示例是按合同推导的时序，不是新RTL仿真波形。

## 1. job_controller系统状态

```mermaid
stateDiagram-v2
  [*] --> IDLE
  IDLE --> CHECK: cmd fire
  CHECK --> START: 全部配置合法
  CHECK --> STATUS: 配置错误
  START --> RUN: 清零和start完成
  RUN --> DRAIN: 最后tile已发射完
  DRAIN --> EMIT: 关闭且全部在途归零
  EMIT --> STATUS: 最后out fire
  STATUS --> IDLE: status fire
```

rst从任意状态直接回IDLE并取消当前job。以下信号均为当前状态组合输出，start只在START为1。

| 状态 | 启用/“调用”的模块 | 数据流与可改变的状态 | 转移条件 |
| --- | --- | --- | --- |
| IDLE | operand_store装载；cmd接收仲裁 | load写图像、load_rsp返回；无BSC/weight计算请求；cmd fire锁context | cmd fire→CHECK |
| CHECK | controller检查模式、shape；逐通道扫描qtable | 不读取A/W，不输出结果；先基本字段检查，再从c=0检查至N-1 | 首个错误→STATUS；全部通过→START |
| START | frontend/issue/join/array/reader的start事件 | 清acc、valid、游标、pending；派生G/S/masks；不接受mac | 一拍后RUN |
| RUN | 两BSC bank准备、issue、store读、join、MAC | 新tile和weight请求可接受；按fire推进；可能同时准备下一tile和退休上一项 | tile_issued.final_tile→DRAIN，锁input_closed |
| DRAIN | store回应、join发mac、MAC继续退休；处理最后release | 停止新tile/issue；ce保持推进；结果不可读 | input_closed且pending=0且join/pipe/frontend全空→EMIT |
| EMIT | reader、PoT量化、外部out | acc和qtable只读冻结；输出可任意背压；不清acc | out_fire&&out.last→STATUS |
| STATUS | status保持 | 停止load/cmd，统计和context稳定；成功/错误都只回一项status | status fire→IDLE |

CHECK的扫描延迟依赖n_count，不写成固定一拍；首个错误码按协议顺序选取。软件在STATUS被消费后可装载下一图像。IDLE不隐式将RAM内容清零。

RUN到DRAIN使用最后描述符的关闭事件。最后tile可以EDN=0；前面的weight返回和DSP流水依然必须排空。DRAIN判断至少在观察到最后实际退休更新后进行；禁止因为当拍pending沿前为0却同时有新issue就提前完成。推荐只在DRAIN用已锁定input_closed和当前计数判断，不在RUN旁路跳EMIT。

## 2. prepare bank局部状态

| 状态 | 内容所有者与操作 | 出口 |
| --- | --- | --- |
| FREE | 无有效tile；不能被lookup | reserve事件（与act_req fire相同）→FETCH |
| FETCH | 持有预期tag；等整tile+sign返回 | tile fire即C1，锁存数据→DETECT |
| DETECT | C2计算normalized BG、共享keep、exclusive rank、EDN并寄存 | 下一沿→COMPACT |
| COMPACT | C3按rank压缩地址并寄存 | 下一沿→READY |
| READY | desc_valid=1，desc及存储内容保持 | desc fire→ACTIVE |
| ACTIVE | issue按lookup读取；所有内容保持 | `release_i`事件→FREE |

无背压的三个准备沿：E1=C1接收，E2=C2，E3=C3；E3沿后desc_valid有效，最早E4接受。地址表和BG由bank自身保持到`release_i`，所以EDN=1/4不需要专用历史选择信号。

两bank示意：bank0的READY/ACTIVE期间bank1可以FETCH/DETECT/COMPACT；bank1先准备好也必须等待其tile_seq轮到。若两bank都未释放，frontend不发第三个tile请求。外部load与该内部ping-pong并发不是一回事：本版busy禁止load。

## 3. issue和join局部状态

```mermaid
stateDiagram-v2
  [*] --> WAIT_DESC
  WAIT_DESC --> ISSUE: desc fire且EDN大于0
  WAIT_DESC --> CLOSE: desc fire且EDN等于0
  ISSUE --> ISSUE: issue fire且还有地址
  ISSUE --> CLOSE: 最后issue fire
  CLOSE --> WAIT_DESC: release和tile_issued事件
```

issue_valid受run_enable与ISSUE状态控制，payload来自锁存desc及稳定lookup。ready=0时cursor不动。CLOSE无论空/非空都只执行一次；最终desc关闭时controller随后停发新工作。

join每槽的状态为`FREE→WAIT_WEIGHT→READY_MAC→FREE`；分配由w_req fire触发，返回由匹配w_rsp fire触发，释放由head的mac fire触发。它不需要为四个槽写一个大组合FSM；occupied/weight_valid数组加head/tail/count即可表达。count同时处理分配和释放；新返回槽可下一拍成为mac有效，不要求组合直通。

## 4. MAC流水线与关闭

以下只观察阵列入口；输入已经是完整BG+weight，权重访存时间不包含在表内。所有E均为连续clk上升沿，ce固定1。

| 上升沿 | mac输入fire | A/B阶段沿后 | M阶段沿后 | P阶段沿后 | 本沿acc更新 / mac_retire |
| --- | --- | --- | --- | --- | --- |
| E1 | A | A | 空 | 空 | 无 |
| E2 | B | B | A | 空 | 无 |
| E3 | 无 | 气泡 | B | A | 无 |
| E4 | C | C | 气泡 | B | A，retire=1 |
| E5 | 无 | 气泡 | C | 气泡 | B，retire=1 |
| E6 | 无 | 气泡 | 气泡 | C | 无 |
| E7 | 无 | 气泡 | 气泡 | 气泡 | C，retire=1 |

E3输入为空也要推进，A才能在E4退休。E7沿后C已累加且pipe_empty=1；controller下一沿观察关闭条件后可进入EMIT。所有metadata走同一条影子流水，不能从实时context计数器的当前BG推导旧乘积位权。

## 5. 全零job路径

1. 每个BSC tile输出EDN=0、keep=0的合法desc，仍消耗tile_seq。
2. issue依次执行WAIT_DESC→CLOSE→WAIT_DESC，w_req和mac始终没有fire。
3. 最后desc的tile_issued.final_tile置input_closed；issued=retired=pending=0。
4. 所有bank释放后DRAIN进入EMIT；acc由START保证为0。
5. reader仍读取M*N个0并附加bias/e，量化、输出、status正常完成。

空tile消耗准备和控制周期，这是首版精确基线；论文SSS的预扫描优化可在未来减少此开销，当前不声称已有。

## 6. 通用背压时序

表中是各沿之前的端口值。

| 上升沿 | valid | ready | payload | fire | 生产者下个周期行为 |
| --- | ---: | ---: | --- | ---: | --- |
| E1 | 1 | 0 | D0 | 0 | 保持D0及valid |
| E2 | 1 | 0 | D0 | 0 | 继续保持 |
| E3 | 1 | 1 | D0 | 1 | 可推进为D1 |
| E4 | 1 | 1 | D1 | 1 | 可发下一项或气泡 |
| E5 | 0 | 1 | 不解释 | 0 | 不增加计数 |

该规则同样作用于desc、load_rsp、out、status。若out.last=1在E1–E3保持，任务只能在E3完成一次。

## 7. 量化与最终输出

量化无背压时：Q1接受acc/bias并形成33bit和；Q2产生64bit缩放/RNE值；Q3沿后形成q/sat/out_valid；最早Q4由下游消费。连续接收时稳定吞吐1结果/clk。三个阶段各有独立valid和ready，具体公式见[量化规范](05_QUANTIZER.md)。

reader的最后qin fire、quantizer产生last out_valid、最后out fire是三个不同事件。EMIT只由最后一个事件结束；成功status最早在该消费沿后有效，并在后续status fire被主机接受。输出背压时acc、qtable和context持续锁定，既不重新运行MAC，也不清零。

## 8. 复位、背压与公平性假设

reset取消在途load/读响应/mac/quant结果的valid，所有owner同步回初始状态；RAM不清。系统外壳必须同步清跨域FIFO或阻止旧响应重新注入新job。所有ready/valid稳定性断言允许rst中止。

不对“下游永远ready=0”保证任务完成；活性测试假定存储最终响应、host最终接受输出/status。安全性必须在无限背压下仍成立：不覆盖、不重复、不丢失、无越界。超时用于验证定位，不作为正常硬件完成条件。

## 9. 性能统计口径

分别报告load周期、CHECK周期、BSC准备/等待、weight等待、MAC接受与退休、EMIT周期、out背压。当前单lane输出最多2048项，满tile至少2048次输出fire，单context在此期间不计算下一job；这是可解释的首版吞吐取舍。未来增加结果快照bank或多量化lane需升级所有权与输出排序合同，不能只把ready接高宣称无阻塞。

## 10. 事件采样与非法状态

`tile_issued_valid`、`release_valid`、`mac_retire_valid` 在采样上升沿前有效，payload 同沿解释；无 ready，连续有效的每个沿均是独立事件。CLOSE 的 release/tile_issued 同沿发生，空 descriptor 也恰一次；禁止借 payload 是否为零判断事件。M01 计数必须覆盖 issue 与 retire 同沿的净零更新。

FSM 非法编码使用 default 回初始状态，仿真同时报告错误；这仅用于定位内部状态损坏，不承诺故障恢复或继续完成原 job。系统须复位、重新装载再启动。正常复位仍取消在途事务，不能产生成功状态。
