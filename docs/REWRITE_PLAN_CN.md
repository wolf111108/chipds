# BSC v2：保留数据流与验证资产，重写模块边界和时序协议

> 历史草案，已由 [BSC-DSP v2 实现规范 v1.0](spec_v2/README.md) 替代。下文“DSP为后续工作”“INT8拆4bit”“量化可选”等提议已经失效，保留此文只用于追溯早期方案；实现以新版规范为准。

状态：设计草案；本文没有实现或替换现有 RTL，也没有宣称新核心已通过仿真。范围是精确 BSC 计算、INT4/INT8 权重、清晰接口及可执行验证。DSP packing、近似门控和板级 DDR 接入作为后续独立工作。

## 1. 重写的边界

建议并行建立 `rtl_v2/` 和 `tests_v2/`，保留 `rtl/`、`alg/`、`sim/` 作为对照。新版按数学结果和明确的外部协议验收；内部流水线延迟不要求逐拍复制旧实现。

保留的架构骨架：

- activation 仍按 2bit BG 分组。
- 每个输入段含 8 路 token × 16 个 K 位置；同一 K 位置在全部有效 token 上为零才共享跳过。
- 保留双缓冲准备/计算重叠，以及有效 K 地址驱动权重读取。
- 保留 BG 向输出通道广播、权重在 token 之间共享的阵列组织。旧 RTL 为 16 个 DAA × 每个 8×16 个单元，共 8×256 个单元；首个功能测试使用较小输出通道参数。
- 原始测试向量、软件数据布局和参考模型作为复用资产；参考模型先建立可运行基线，再进入新版回归。

重新设计的部分：跨模块控制、buffer 所有权、BG/权重对齐、数值位权重构、输出完成条件及验证 scoreboard。旧 `first_load`、`Wait1_Exception`、`EDN1_Exception` 不作为新接口语义。

## 2. 先固定数学契约

首版核心计算精确整数矩阵乘法 `Y[m,n] = sum_k A[m,k] * W[k,n]`。偏置、缩放、舍入与饱和放在结果层并显式配置。测试 oracle 使用足够宽的整数，避免输入类型导致 NumPy 等工具在窄位宽上先溢出。

对一个补码 activation，令 `b_g` 是原始 2bit BG，`s` 是原数符号，`g=0` 是最低 BG：

```text
D_g = (b_g XOR {2{s}}) + (s AND (g == 0))
c_g = s ? -D_g : D_g
A   = sum_g c_g * 2^(2*g)
```

`c_g` 范围是 -4…3，使用 signed 3bit。这个正规化系数封装了旧 ED_mux 的取反、Digit_ACC 的最低组加一和 activation 符号处理；原始分组仍然是 2bit。

稀疏条件统一从同一个系数定义导出：

```text
keep[k] = OR_m (token_mask[m] AND (c_g[m,k] != 0))
```

负数最低 BG 为 `11` 时，`c_g=-1`，必须保留。首版也可以采用与旧 C 模型一致的最低 BG 全保留策略；两种策略的最终值相同，有效地址轨迹不同，测试须区分。

INT4/INT8 首版建议复用 4bit 权重片段宽度：

| 权重模式 | 片段解释 | 位移 |
| --- | --- | --- |
| INT4 | 一个 signed 4bit 片段 | 0 |
| INT8 低片段 | unsigned 4bit | 0 |
| INT8 高片段 | signed 4bit | 4 |

将片段正规化为 signed 5bit 的 `weight_value`，可同时表达 -8…7 和 0…15，避免 signed/unsigned 混算。每次发射的数学贡献为：

```text
contribution[m,n] = coeff[m] * weight_value[n]
                   * 2^(2*bg_index + weight_shift)
```

INT8 每个地址需要两次片段计算，不能计作与 INT4 相同的每权重吞吐。将来切换完整 INT8 乘法/DSP 后端时，使用 signed 8bit 权重和 `weight_shift=0`；BSC 的系数、有效地址及累加数学定义保持一致。该后端会改变访存带宽、资源及流水线延迟，需重新测量。

累加器建议首版 32bit（针对 INT8 activation、INT4/INT8 权重、K≤768）；其他位宽和 K 上限必须重新推导。保守检查可使用 `ACC_W >= ACT_W + WEIGHT_W + ceil(log2(K_MAX))`。乘积先符号扩展到累加宽度，再移位。原 C 模型的 12bit 数据应作为单独兼容配置或受控重生成向量，不能直接截成 INT8 后沿用原期望值。

## 3. 八个主要模块

| 模块 | 负责的事情 | 主要输入 | 主要输出 |
| --- | --- | --- | --- |
| `job_scheduler` | 接收任务、遍历矩阵/tile、汇总完成 | `job_cmd`、阶段完成事件 | `tile_cmd`、context 开始/结束 |
| `tile_store` | 保存数据、双缓冲所有权、封装存储器读写 | 加载流、读请求、释放事件 | tile 就绪、带 tag 的读响应 |
| `bsc_encoder` | 生成正规化系数、共享有效掩码与地址描述符 | 原始 BG tile、符号、BG 索引、token mask | `sparse_desc` |
| `sparse_issue` | 遍历有效地址与权重片段，管理发射进度 | 描述符、可用响应缓冲额度 | `operand_req`、发射完成事件 |
| `operand_align` | 对齐 activation、权重和元数据，缓存预取响应 | 带 tag 的读响应 | 完整 `mac_packet` |
| `mac_array` | 广播/共享操作数、并行局部乘法 | `mac_packet` | 带元数据的乘积向量 |
| `psum_store` | 恢复位权、累加、清零、完成和结果快照 | 乘积、context 事件 | 完成的结果 tile |
| `result_writer` | 输出排序、背压；可选独立量化 | 结果 tile、输出格式配置 | `{data,index,last}` 流 |

`digit_mul` 是 `mac_array` 内的小模块，可以先用显式扩宽的乘号实现，再替换为门级或 DSP 后端。SRAM/BRAM 适配和跨时钟桥放在存储/系统外壳，BSC 与算术核心使用一个时钟域。

```mermaid
flowchart TD
  J["任务调度"] --> T["双缓冲存储"]
  T --> B["BSC 编码与地址描述符"]
  B --> I["稀疏发射"]
  I --> A["操作数对齐与响应队列"]
  T --> A
  A --> M["MAC 阵列"]
  M --> P["位权重构与累加"]
  P --> R["结果输出"]
  R -->|"完成 / 释放"| J
```

## 4. 接口规范

使用 SystemVerilog `package` 定义类型、`parameter/localparam` 定义规模、`generate` 复制 token/输出通道逻辑。端口名与模块名对应职责。数组结构和打包顺序必须在接口文档中固定。

### 4.1 事务边界

tile 命令、存储请求/响应、完整操作数包、结果流采用 `valid/ready/payload`：

```systemverilog
// 接口示意，字段类型在 bsc_types_pkg 中定义。
input  logic        in_valid;
output logic        in_ready;
input  mac_packet_t in_payload;

wire accept = in_valid && in_ready;
```

统一规则：上升沿 `accept=1` 才消费该包；`valid=1 && ready=0` 时，`valid` 和完整 payload 保持稳定。生产端在有数据时置 valid，不能等 ready 才决定是否存在数据。

MAC 阵列内部使用固定延迟流水线和共享 valid/enable，不给每个 PE 独立布置 ready 网络。入口必须为已经接受的包预留出口容量；若支持整条流水线暂停，数据、valid、tag 及全部元数据必须一起保持。响应缓冲容量与最大在途请求数一起设计。

### 4.2 关键 payload

字段宽度从配置推导，下表表示逻辑语义；实现可在限定顺序/单 context 下缩减物理 tag。

| payload | 必需字段 |
| --- | --- |
| `job_cmd` | job/context ID、M/K/N、activation 位宽、权重 INT4/INT8 模式、存储布局、输出规则 |
| `tile_cmd` | context/tile ID、token/K/输出通道基址、有效 lane mask、BG 索引、bank ID |
| `sparse_desc` | tile ID、bank ID、BG 索引、有效地址 mask/list、有效个数（能表达 0…16） |
| `operand_req` | 请求 ID、context/tile ID、K 索引、BG 索引、权重片段与位移、bank ID |
| `mac_packet` | 上述身份/位权信息、有效 lane mask、8 路系数、对应输出通道的权重片段值、末包标记 |
| `result_packet` | context ID、token/输出通道索引、数据、last |

`bg_index` 与“本 tile 最后一项”是不同字段；稀疏跳过不能改变 BG 的数学位权。一个片段完成和整个 INT8 地址完成也必须区分。

### 4.3 双缓冲与预取

bank 生命周期：`FREE → FILLING → READY → ACTIVE → DRAINING → FREE`。新任务只能写 FREE bank。旧 bank 发出最后一个读请求后，仍要等全部响应已返回且需要的数据已独立保存，才能释放。

允许提前读取 B1，但必须先有队列空间保存 B0 和 B1。B0 未被消费时不能被覆盖；对外只暴露队头。这样上游可以预取，下游仍然按 B0、B1 顺序消费，外部不需要根据 EDN=1/4 猜测应选当前值还是历史值。

对于不能停顿的同步 SRAM/BRAM 读响应，发请求前预留队列位置；仅在请求接口加 ready 不能保护已经发出的响应。首版每个计算阵列只激活一个累加 context，下一 tile 可以独立准备，先避免多 context 交错增加调试负担。

### 4.4 完成语义

- EDN=0：产生无工作完成事件，不能等待不存在的末包。
- 末包被发射不等于计算完成：等待乘法/累加流水线排空。
- context 开始时清零；完整结果快照保存后，才允许复用其累加存储。
- 输出 last 只与最后一个有效结果同拍；背压时结果保持。输出项总数必须与 M×N 一致。
- 核心不跨时钟直接传宽数据；外部旧 200M/计算域接口通过明确的异步 FIFO 或握手桥适配。

## 5. 验证资产复用与新增验收

现有 `alg` 的 C 模型、向量和 UVM 测试入口保留。旧软件直接矩阵乘法、BSC 模型、新 RTL 使用共同的数据布局适配器，但数学 oracle 独立实现，避免复制同一处算法错误。

已静态检查的风险：

- `sim/ben/vip/dut_vip/vip_dut_scb.sv` 的 `main_phase` 收集期望和实际事务，但没有执行比较；其 `check_phase` 为空。
- `sim/ben/vip/dut_vip/vip_dut_mdl.sv` 的 `main_phase` 为空。具体 testcase 中的额外检查需要单独保留/迁移，不能用通用 scoreboard 的存在推断端到端自检完整。
- `rtl/digit_sparsity_detector.v` 没有最低 BG 标志；正 00/负 11 的判定需要与补码最低组修正统一。
- `rtl/Digit_ACC.v` 只有局部乘积累加；新版显式规定 BG 和权重片段位权的归属。
- `rtl/quantizer.v` 容纳 2048 个 14bit 槽位，计数到1023结束输出；新版按目标形状验证数量与索引，不继承该计数作为默认协议。

建议测试主线为 Verilator + cocotb；原 UVM 路径继续保留。当前环境尚未安装这两个工具，本草案没有执行 RTL 仿真。工具版本在建立首个可运行测试时锁定；新测试不依赖工艺 SRAM 模型，存储适配层采用可综合行为模型。商业工具/目标 FPGA 工具负责后续 CDC、综合、时序和实现验证。

| 层级 | 必须验证的内容 |
| --- | --- |
| 数学模型 | INT8 activation 全值域、INT4/INT8 权重、负数最低 BG 修正、系数重构等于原值 |
| BSC 单 tile | 共享 mask、EDN=0/1/4/16、有效地址0、末尾无效lane、稀疏与稠密结果一致 |
| 算术 | 系数与权重全组合、符号扩展、移位前扩宽、多个片段重构、累加边界 |
| 事务/流水线 | 随机停顿、不丢不重、metadata 一致、固定/变化读延迟、预取队列占用上界 |
| 双缓冲 | 准备快/慢于计算、bank 不提前覆盖、空 tile、连续任务、复位 |
| 系统 | 精确 dense GEMM 对拍、输出数量/顺序、旧向量适配、INT4/INT8 切换 |
| 性能 | 周期、计算利用率、权重读次数/字节、准备等待、输出背压、资源及频率 |

## 6. 实施顺序与退出条件

1. **固定数值契约和验证基线。** 旧 C 参考模型形成可重复命令与结果；新增独立 dense oracle、输入布局适配和误差报告。检查原12bit数据的范围及新版模式适配。
2. **完成单 tile 精确闭环。** 小规模 token/输出通道配置跑通 BSC → 操作数 → MAC → 位权重构；INT4/INT8 数值与 oracle 一致。先提供简单参考乘法后端。
3. **接入双缓冲和完整阵列。** 固定初版 SRAM 读延迟，运行随机停顿和全部边界计数；证明无丢失、重复、覆盖及提前完成。扩展到原8×256并行布局，分别报告功能与资源。
4. **适配旧软件和系统外壳。** 复用初始化数据格式/测试意图；UVM 增加真正的最终输出比较，或调用同一oracle。旧串行引脚协议与新核心之间使用独立 wrapper；无ready旧接口要规定允许的发送节奏与容量。
5. **优化后端。** DSP packing、位权合并优化、BRAM布局、IAG/SSS等逐项启用；每次通过相同数值回归，再报告加速与资源变化。近似算法单独定义误差验收。

判断重写收益的首个里程碑是：一条可读的单 tile 数据路径、一个可复现的验证命令、错误能够定位到数学/数据/调度之一。不能以“新模块数量更少”或“删掉例外信号”代替正确性和性能证明。

## 7. 资料与证据

- [现有 RTL 架构分析](RTL_ARCHITECTURE_CN.md)
- [现有 C 模型说明](C_MODEL_CN.md)
- [原模块端口与时序](interfaces/README.md)
- [cocotb 仿真器支持](https://docs.cocotb.org/en/stable/simulator_support.html)
- [Verilator SystemVerilog 支持及限制](https://verilator.org/guide/latest/languages.html)

源码分析基于本会话恢复的 chipds 快照。先前文档远端检查点为 `83bebb97aeac20fb1264628ca8e94fe997f9579b`；本地快照 Git 历史与远端提交历史不同，不应直接将本地分支强推到远端。
