# Board v1 通信和指令协议

所有多字节字段 little-endian；最低地址对应最低有效字节。除说明的位域外，保留字段为0。首版串口为115200、8数据位、无校验、1停止位，Host 等收到一整帧响应后才能发下一请求。

## UART 固定32字节帧

| 字节 | 请求 | 响应 |
|---|---|---|
| 0..1 | A5 5A | 5A A5 |
| 2 | 版本1 | 版本1 |
| 3 | 操作码 | 请求操作码 OR 0x80 |
| 4..5 | sequence uint16 | 回显 sequence |
| 6..7 | 保留0 | 协议状态 uint16 |
| 8..11 | 字节地址 uint32 | 回显地址 |
| 12..27 | data[127:0] | 响应数据 |
| 28..29 | auxiliary uint16 | 默认0 |
| 30..31 | CRC16 | CRC16 |

CRC 是 CCITT-FALSE：初始0xFFFF、多项式0x1021、不反射、无最终异或，覆盖字节2..29，CRC本身低字节先传。Python 用 `binascii.crc_hqx(body, 0xffff)`；标准向量 `123456789` 的CRC为0x29B1。

CRC错误帧不产生存储或启动副作用，返回 BAD_FRAME。版本/保留位错误也返回 BAD_FRAME。接收停止位错误会丢弃部分帧；部分帧超时后重新寻找 magic。真实 UART 层的帧间隙超时配置为约1秒，仿真字节级为256周期。Host 不应流水发送帧；没有请求队列和重复 sequence 去重语义。丢响应后的 RUN 不可盲目重发。

| op | 名称 | 参数 / 行为 |
|---|---|---|
| 1 | PING | 返回4个uint32：magic=0x3155504E、版本2、P低16/C高16、Softmax上限512 |
| 2 | WRITE | 地址16字节对齐；data16；auxiliary 为16个字节写使能；完成后ACK |
| 3 | READ | 地址16字节对齐；返回完整16字节 |
| 4 | IMEM_WRITE | 指令 BRAM 字节地址16对齐、范围[0,4096)；auxiliary必须FFFF |
| 5 | RUN | 地址64对齐，起始 PC；ACK仅代表启动被接受 |
| 6 | STATUS | 返回 flags、NPU error、PC、retired 四个uint32 |

STATUS flags：bit0 busy，bit1 done，bit2 calibrated。done/error 保持到下一 RUN 或复位。成功 HALT 后 busy=0,done=1,error=0；trap 后 busy=0,done=1,error非0。Host 应检查三者，不能只检查 done。

协议状态：0 OK、1 BAD_FRAME、2 BAD_OP、3 BAD_ADDRESS、4 BUSY、5 NOT_READY、6 MEMORY_ERROR。运行中只允许 PING/STATUS；其他有效命令被 BUSY 拒绝。DDR尚未校准时可写IMEM和查询状态，不能READ/WRITE/RUN。非法输入返回错误，不截断地址。

## 64字节指令

指令 BRAM 为256个128位字，4个字组成一条指令，复位后有效位全部失效。Host 必须写入一条指令的全部四个字；读到任一未写字触发错误。PC按64字节递增，不循环回绕，不隐式HALT。

| uint32 word | 内容 |
|---|---|
| 0 | bits7:0 opcode；bits15:8 version（WEIGHT LOAD 和 GEMM 为 2，其他为 1）；bits23:16 region；bits31:24 保留0 |
| 1 | source，DDR字节地址 |
| 2 | destination，DDR或片上区域内字节偏移 |
| 3 | count，语义由opcode决定 |
| 4..7 | 原GEMM cmd128，word4为最低32位 |
| 8..15 | 全部保留0 |

| opcode | 指令 | 约束 |
|---|---|---|
| 0 | HALT | 除version外全部为0；不增加retired |
| 1 | LOAD | region0..3；source/destination16对齐；count为128位字数量且>0；cmd128=0 |
| 2 | GEMM | region/source/count=0；destination16对齐；cmd128按旧合同；输出M*N个字节 |
| 3 | SOFTMAX | region=0；source/destination16对齐；count是元素数1..512；cmd128=0；输出2*count字节 |

所有DDR有效字节范围必须落在1 MiB窗口内，LOAD的完整16字节读范围也受检查；目的片上区域不能越界。长度和地址加法用加宽位宽判断，不接受32位回绕。最后不足16字节的GEMM/Softmax结果只打开对应WSTRB，保留目的区域尾部字节。

LOAD region沿用原设计：0 ACT_BG，1 ACT_SIGN，2 WEIGHT，3 QPARAM；destination 是本region内**字节**偏移，转换到原load接口时除16。`host/board_v1/reference.py::pack_operands` 提供布局实现，WEIGHT 每个 K 行从 128 位字边界起始，每字容纳 32 个 signed INT4，低通道在低 nibble。行占 ceil(C/32) 个字，尾部补零。旧版 WEIGHT LOAD/GEMM 指令会触发版本错误。其他区域公式见 `docs/spec_v2/02_PROTOCOLS.md`。

GEMM cmd128位域：version[7:0]=1；job_id[23:8]；m_base[55:24]；n_base[87:56]；M[91:88]；N[100:92]；K[110:101]；act_bits[114:111]；weight_bits[118:115]；out_bits[122:119]；skip_enable[123]；reserved[127:124]=0。

支持ACT4/6/8/10/12、固定 W4、Q4/Q8，bias32、PoT exponent -31..31。NPU并不返回旧core完整统计payload；当前板级返回PC、retired和错误码，旧core在sim_v2环境仍可验证全部统计。

NPU错误码：1非法指令/版本/保留字段；2非法PC/未初始化指令；3维度/布局/地址范围错误；4内存响应错误；5core LOAD错误；6结果数量/last不匹配；7非法FSM；0x100+core code 表示原GEMM命令错误，例如0x101版本错误。错误停止后先检查原因，重新装载再RUN；部分结果与之前成功的指令写入不会自动回滚。

## 数据流示例

Host将普通 A/W 转成BG/sign/W/QPARAM镜像，分别写DDR并读回验证；程序执行多条LOAD把这些DDR片段搬入原GEMM片上BRAM，再GEMM写出Q8结果，随后SOFTMAX从结果首行读取INT8并写出uint16概率，最后HALT。示例矩阵的GEMM输出为[-7,12,5,-10]，首行Softmax为[0,4095]。所有输出比较使用独立dense和整数舍入模型。
