# 接口、位序、存储布局与完成协议

## 1. 全部事务通道的共同规则

通道X由 `X_valid`、`X_ready`、`X_payload`组成；生产者驱动valid/payload，消费者驱动ready。除另标为event/static/lookup的信号外，全部通道都服从以下规则。

1. 在clk上升沿且`!rst && valid && ready`时传输一次，称为fire。valid不等于已消费。
2. `valid && !ready`期间，valid及全部payload（包括tag、mask、last）保持不变，直到fire或rst。
3. 生产者有数据就能置valid，不等待ready；消费者可任意背压。禁止组合ready/valid闭环。
4. 仅fire推进地址、指针、数量和序号。气泡不消耗一项；连续valid可以逐拍fire。
5. rst期间禁止fire；沿后清所有valid与占用。payload在valid=0时不解释。
6. 多条支路需要同时接受时必须原子握手，或分别记录支路已接受状态；不能只让其中一支多消费一次。

采用扁平Verilog也可把payload拆为同前缀字段端口；语义、字段位序和保持义务不变。定义`U(n)`为无符号n bit，`S(n)`为二补码有符号n bit。表中未给固定bit位置的复合payload，**按表列字段顺序从LSB向MSB连接**；重复数组lane0放低位。向量整体不必声明signed，取出标量后必须显式转换signed。

event是同clk一拍通知，不带ready，接收方必须无条件记录；同一事件可连续每拍发生。static在整段声明的生命周期内保持。lookup为组合寻址，所有者保证所读内容稳定。

## 2. 外部装载通道

`load`为host→operand_store，payload162bit：`region U2, word_addr U16, data U128, strb U16`。`strb[i]`控制data的第i个字节；未选字节保持，strb=0允许作为无操作写入。

`load_rsp`反向返回，payload26bit：`region U2, word_addr U16, code U8`，与请求同序，每个load fire恰有一次响应。code=0成功，1地址越界；错误写不改变存储。响应有效表示全部被选字节已经写入。最多一个尚未被消费的load_rsp；可在上一响应fire同拍接收下一load。

只有IDLE允许load；busy期间load_ready=0，不能覆盖活动图像。若load_valid与cmd_valid同时存在，load优先，cmd_ready=0。cmd_ready只在所有写已提交、所有load_rsp已被消费后置1。

### 2.1 128bit字地址布局

每region独立从word_addr=0计数，一个word为16字节，字节0/bit0在低位。数组按编译profile的P/C/SEG_MAX编址，与job的尾部有效数量无关。

| region编码 | 内容 | 字节/位地址公式 |
| --- | --- | --- |
| 0 ACT_BG | 原始2bit BG，尚未取反 | tile内bit=`2*(t*T+k_local)`；tile字节起点=`(g*SEG_MAX+seg)*(P*T*2/8)` |
| 1 ACT_SIGN | 原activation符号，所有BG共用 | tile内bit=`t*T+k_local`；tile字节起点=`seg*(P*T/8)` |
| 2 WEIGHT | 一个完整权重占1字节 | byte=`k_abs*C+c`；W4使用低4bit，W8使用全部8bit |
| 3 QPARAM | 每通道一个64bit字 | byte=`8*c`；word[31:0]=bias signed32，[38:32]=exponent signed7，[63:39]=0 |

小profile(P=2/4)的ACT_SIGN tile可小于一个装载word，用strb按字节更新；允许相邻tile共享装载word。区域最大容量按上述公式计算并向16字节取整，尾部padding可写但不参与计算。

ACT_BG的存储g是数学位权编号，g=0放在最前面；计算却从G-1开始读。旧文件若按MS-first存储，软件导入适配器必须重排，不能把文件slot直接当g。

软件负责加载所有将读取的BG/sign/weight/参数并保持符号与原值一致；硬件v1不配置每字节初始化位图。未初始化图像是接口违规，验证必须检测X/未知或由初始化覆盖监视器拒绝。可重用前job已加载且未修改的内容。reset后软件重新保证初始化。

## 3. 128bit job命令

`cmd_valid/cmd_ready/cmd_payload[127:0]`。cmd fire锁定以下字段；单一输出tile、一个活动job。

| 位段 | 字段 | 合法值/含义 |
| --- | --- | --- |
| [7:0] | version U8 | 1 |
| [23:8] | job_id U16 | 主机标识，返回原值 |
| [55:24] | m_base U32 | 输出全局token起点 |
| [87:56] | n_base U32 | 输出全局通道起点 |
| [91:88] | m_count U4 | 1..P |
| [100:92] | n_count U9 | 1..C；256必须能编码 |
| [110:101] | k_count U10 | 1..768 |
| [114:111] | act_bits U4 | 4/6/8/10/12 |
| [118:115] | weight_bits U4 | 4或8 |
| [122:119] | out_bits U4 | 4或8 |
| [123] | skip_enable U1 | 1精确BSC；0保留全部有效K |
| [127:124] | reserved U4 | 0 |

CHECK先校验版本/reserved，再校验数量与base+count-1不溢出32bit，再校验模式，最后扫描全部活动通道QPARAM的指数范围和reserved。非法命令仍发生cmd fire并返回错误status；不会读取activation/weight或产生部分结果。

## 4. 外部结果和状态

`out` payload91bit，字段从低位依次为：`job_id U16,m_index U32,n_index U32,first U1,last U1,q S8,saturated U1`。前82bit即quantizer原样转发的meta。Q4结果符号扩展到8bit；不在一个byte塞两项。first/last同时适用于单元素job。

结果顺序为`t`外循环、`c`内循环，坐标为`m_base+t,n_base+c`。只有out fire计入已输出数；last即便保持多拍也只消费一次。M*N个结果接收完毕后才能发布成功status。

`status` payload280bit，字段从低位依次为：

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| job_id | U16 | 接受的命令标识 |
| code | U8 | 0=OK；1=BAD_VERSION_OR_RESERVED；2=BAD_SHAPE_OR_COORD；3=BAD_MODE；4=BAD_QPARAM |
| busy_cycles | U64 | cmd fire之后至status创建的非IDLE周期，含CHECK/输出等待，不含装载和status背压 |
| issued_packs | U32 | 已接受weight请求数，等于issue fire数 |
| retired_packs | U32 | 已退休MAC包数；成功时等于issued |
| skipped_packs | U32 | 所有tile中有效K位置数减EDN之和，不计K padding |
| output_count | U32 | out fire数；成功时M*N，错误命令为0 |
| output_stall_cycles | U64 | out_valid && !out_ready的周期数 |

计数在cmd fire清零，status创建时冻结。创建status必须采用纳入该沿out_fire和周期更新后的next计数，不能锁存旧值而漏掉最后一项/末周期。64bit统计采用自然无符号回绕，验证时间范围不得达到2^64周期；工作量计数在v1尺寸下不溢出。STATUS阶段status稳定保持，load_ready/cmd_ready=0；status fire后回IDLE。内部tag/重复响应/信用违例属于设计错误，必须assert失败；v1不伪装为可恢复的外部错误码。

## 5. 内部channel字典

公共`tile_meta`字段按低位顺序：`job_id U16,tile_seq U16,bank_id U1,bg_index U3,seg_id U6,k_base U10,token_mask U(P),k_mask U16,final_tile U1`。`k_base=16*seg_id`；final_tile仅当g=0且seg=S-1。默认P8时总77bit。channel_mask为job static `c<n_count`，不必逐包重复携带。

| 通道 | 生产者→消费者 | payload（依次从LSB） |
| --- | --- | --- |
| act_req | frontend→store | tile_meta |
| act_rsp | store→frontend | tile_meta, raw_bg U(P*T*2), sign U(P*T) |
| desc | frontend→issue | tile_meta, keep U16, edn U5, addr_list U64 |
| issue | issue→join | tile_meta, k_local U4, bg U(2P), sign U(P) |
| w_req | join→store | job_id U16, req_id U2, tile_seq U16, bg_index U3, k_abs U10 |
| w_rsp | store→join | 同w_req字段, weight U(8C) |
| mac | join→array | job_id U16,tile_seq U16,bg_index U3,k_abs U10,bg U(2P),sign U(P),weight U(8C) |
| qin | reader→quantizer | meta U82, acc S32,bias S32,scale_exp S7,out_int4 U1 |

`addr_list[4*i+:4]`为第i个有效K下标，前edn项严格递增，其余必须为0但不消费。bg[k]已按sign取反、尚未加一；mask掉的token统一bg/sign=0。所有请求/响应tag必须逐字段匹配；调试monitor用(job_id,tile_seq,k_abs)检测重复/丢失。

act_req/act_rsp各自保持序，但两bank准备完成可以先后不同；frontend按tile_seq输出desc。w_rsp允许不同req_id乱序返回；join严格按w_req接受顺序输出mac。每个响应至少晚于对应请求一个上升沿；不支持同拍零延迟返回。

## 6. 预留、join与原子发射

join以4槽环形表实现，槽包含BG/sign/metadata、weight、occupied、weight_valid。w_req.req_id就是槽号。槽从w_req fire保留到对应mac fire；此期间不能重用。响应只写已occupied且尚未weight_valid的匹配槽。

```text
w_req_valid = issue_valid && free_slot_available
issue_ready = free_slot_available && w_req_ready
issue_fire  = w_req_fire
```

候选tail槽和w_req.payload在w_req_valid&&!w_req_ready期间保持不变；不要让ready影响valid。只有请求fire才复制BG并增加tail/占用。w_rsp_ready仅在匹配槽能接收时为1。head未返回weight时，即使后面的weight已到，也不能越序发mac。

RAM wrapper的返回信用独立计算：`response_reserved = accepted_requests - delivered_responses`；必须在发RAM读命令前预留响应槽。join有槽并不代替store自身的不可停读返回缓冲。

## 7. 不带ready的接口

| 名称 | 类型/来源 | 规则 |
| --- | --- | --- |
| start | event，controller→frontend/issue/join/array/reader | 仅START；context已稳定，清空本job局部状态 |
| context | static，controller→所有模块 | cmd字段及派生mask；cmd fire后至status fire保持 |
| release | event，issue→frontend | bank_id U1,tile_seq U16；最后issue fire后或空desc接受后发一次；frontend 送到 bank 的输入端口名为 `release_i`。17bit 扁平端口按 §1 LSB-first：`[0]=bank_id`，`[16:1]=tile_seq` |
| tile_issued | event，issue→controller | tile_seq U16,edn U5,k_valid_count U5,final_tile U1 |
| lookup | lookup，issue→frontend | bank_id U1,k_local U4；返回bg U(2P),sign U(P)，只读ACTIVE bank |
| mac_retire | event，array→controller | 在实际更新acc的同一上升沿采样为1，携带job_id/tile_seq/g/k |
| sum_tile | static，array→reader | U(P*C*32)，仅EMIT阶段读取；bit offset=(t*C+c)*32 |
| qtable | static，store→controller/reader | 每通道bias S32、exp S7、reserved U25；整个活动job只读 |
| pipe_empty / join_empty / frontend_idle | level | 分别表示无在途MAC / 无占用join槽 / 两bank及请求都空 |

qtable总宽度64*C，`qtable[64*c+:64]`对应QPARAM[c]，内部bit字段与装载布局一致。

mac_retire采用阵列入口valid的3级影子流水线，在E4沿前表示E1那项将退休；不能直接把已有核心E4沿后产生的registered commit_valid当成同沿前事件。后者可用于沿后assert核对。所有2×2核心共享valid/ce，必须同步退休。

## 8. 四个不同的“完成”

`tile_issued(final_tile=1)`表示全部tile中需要的weight请求已接受，置`input_closed`。它不表示响应已返回或累加已完成。

`pending = issued_packs - retired_packs`，每沿更新 `pending_next=pending+issue_fire-mac_retire`，必须同时处理加减。只计包，不乘以DSP数量。join最多4包、MAC最多3包，所以正常pending<=7；使用至少4bit计数并assert上界，禁止静默回绕。

controller只有在input_closed且pending=0、join_empty、pipe_empty且frontend_idle时才进入EMIT。空job的全部EDN均为0，仍通过final_tile事件关闭，pending一直为0；不伪造末MAC，也不等待现有核心done。v1把核心in_last固定0，任务结束由此闭合协议负责。

EMIT结束以最后out fire为准；STATUS结束以status fire为准。累加器在下一START清零，不连接旧quantizer_hand_shake清零脉冲。

## 9. 规范审查补充（v1.1）

ready/valid 的保持义务适用于所有内部通道，不能只检查 out/status。同步高有效 rst 在有效上升沿取消事务；核心对外 valid/ready 使用 rst 门控，复位期间无 fire，payload 无效时不要求清零。static/lookup 的持有条件见 [边界时序表](08_RTL_CONFORMANCE.md)。

`cmd_ready` 保留 load_valid/load_idle 组合仲裁；量化器保留三级弹性 ready 链；lookup 保留同周期读出。寄存化改造需要单独升级周期合同、容量和测试，本次不增加接口延迟。组合输出受 INT-05 管理，边界时序在没有 STA 报告前保持 OPEN。
