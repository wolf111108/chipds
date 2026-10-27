# 模块架构、数据流与所有权

## 1. 顶层组织

```mermaid
flowchart TD
  H["Host / legacy bridge"] -->|"cmd"| J["job_controller"]
  H -->|"128bit load"| S["operand_store"]
  J -->|"context / start"| F["bsc_frontend"]
  S -->|"BG tile + sign"| F
  F -->|"有序描述符"| I["sparse_issue"]
  I -->|"K地址 + BG"| O["operand_join"]
  O -->|"weight请求"| S
  S -->|"带tag的weight响应"| O
  O -->|"完整mac包"| D["dsp_mac_array"]
  D -->|"冻结的acc tile"| R["result_reader"]
  S -->|"锁定的bias / exponent"| R
  R -->|"逐元素量化输入"| Q["pot_quantizer"]
  Q -->|"ready / valid结果"| H
  D -->|"commit事件"| J
  Q -->|"末项接受"| J
```

图中的箭头表示硬件连线上的传输。所谓模块“调用”，具体指命令fire、请求fire、响应fire或完成事件；不使用软件式隐式调用栈。

## 2. 职责划分

| 模块 | 唯一主要职责 | 不承担的职责 |
| --- | --- | --- |
| `bsc_accel_v2` | 连接数据通路、控制通路与外部接口 | 不内嵌另一个全局调度FSM |
| `job_controller` | 验证/锁定job，清零，追踪关闭与退休，输出status | 不根据EDN=1/4猜测数据寄存位置 |
| `operand_store` | 操作数/参数图像及读写适配、不可停RAM响应的缓冲 | 不执行稀疏策略和算术 |
| `bsc_frontend` | 按tile_seq分配两个prepare bank，仲裁读请求/描述符 | 不发weight请求 |
| `bsc_prepare_bank`×2 | 持有一个BG tile/sign，检测、计数、压缩，保持到释放 | 不持有全局acc |
| `bsc_zero_mask` | 补偿感知的共享keep、前缀rank与EDN | 不修改存储中的activation |
| `bsc_addr_compact` | 根据keep/rank形成有序地址表 | 不以地址0表示空 |
| `sparse_issue` | 按地址表将当前BG向量与K身份逐项发出 | 不猜测weight响应延迟 |
| `operand_join` | 为请求预留4槽，关联weight与BG、按发射序提交mac包 | 不管理累加任务完成 |
| `dsp_mac_array` | 2×2分组、位权累加和commit；持有唯一psum tile | 不在BG/segment边界自动清零 |
| `result_reader` | 冻结结果按坐标读取，附加逐通道参数 | 不实现量化数值运算 |
| `pot_quantizer` | bias、PoT、RNE、饱和，转发元数据 | 不进行整块结果存储或任务调度 |

`operand_store`内部可分ACT/WEIGHT/QPARAM三个Verilog文件，但对外合同不变。`bsc_prepare_bank`显式包含两个纯组合子模块；已有DSP四层模块保留算术及周期复用。

## 3. 从输入到结果的七步

1. Host通过128bit装载接口写BG bitplanes、符号、完整weights、bias/exponent。每笔装载有响应；写入全部完成后提交job。
2. job_controller校验维度、模式、所有活动通道量化参数，锁定context。START沿清acc，发布start事件。整个job期间禁止修改图像。
3. bsc_frontend产生 `(g,seg,tile_seq)`，从空bank开始取完整BG tile及sign。两个bank可准备相邻tile；描述符始终按tile_seq输出。
4. prepare bank锁存原始BG、算共享keep与前缀计数、压缩地址。EDN=0仍发布描述符，确保进度闭合。
5. sparse_issue消费一个描述符，按0..EDN-1读取其中的有效K。向operand_join发出一笔包含已取反BG、sign、K、g的事务。join预留槽并发对应weight请求。
6. weight返回后join按原始发射顺序组成mac包。阵列每次接收一个K/g包，所有P×C输出位置同步更新；已接收的计算持续排空，输入气泡不会冻结DSP。
7. 最后描述符关闭且所有已接受请求对应的MAC退休后，冻结acc。result_reader逐项送量化，全部M×N输出被外部接受后发布成功status。status消费后才允许下一job/重新加载。

## 4. 双bank的保管责任

```mermaid
stateDiagram-v2
  [*] --> FREE
  FREE --> FETCH: 读请求被接受
  FETCH --> DETECT: 完整tile响应被接受
  DETECT --> COMPACT: keep与rank寄存
  COMPACT --> READY: 地址表完成
  READY --> ACTIVE: 描述符被issue接受
  ACTIVE --> FREE: 全部BG向量已复制进join预留槽
```

bank在ACTIVE期间保持原始BG、sign、地址表和metadata不变。EDN=0时描述符接受后即可释放。非空bank只有最后一项`issue_fire`完成才释放；`issue_fire`意味着对应BG已复制到join独立槽、weight请求已接受，后续weight响应不再引用bank。

因此释放不必等待DSP完成，也不会出现旧数据被新bank覆盖：在bank释放前保存的是BG；释放后保存者是join；mac接受后保存者是DSP流水线。若实现改成join只存bank指针，必须延长bank生命周期，不能沿用本释放条件。

## 5. 存储延迟和容量

所有读端口都是请求/响应接口。功能baseline的片上适配器可用2拍固定读延迟；上层不依赖这个常数。`act_req`最多2个已接受而未交付的请求，`w_req`最多4个；发请求前必须为返回占用预留容量，不能等RAM数据到来再询问ready。

ACT返回是整tile的BG和sign组合包，可由并行RAM bank或多拍装配生成；它们必须同tag一起交付。WEIGHT返回是一整行C个8bit槽；物理读取若为多拍，operand_store必须收齐再发布响应。

默认W8每行2048bit，128bit装载一行需16拍。完整K=768的weight图像占196608字节；ACT_MAX12位平面加sign共9984字节（P=8）；QPARAM为2048字节。INT4 baseline仍占每权重1字节，压缩存储是后续优化。

两个BSC均在完整tile响应交付后执行C1锁存/C2检测计数/C3压缩的三个寄存阶段。装载、RAM等待、描述符背压另计；不将“BSC三拍”写成“任意tile端到端三拍”。

## 6. 与原项目的具体对应

| 原文件/概念 | 新职责 | 复用程度 |
| --- | --- | --- |
| `Digit_Sparsity_Exploiting_Engine` | frontend + 两prepare bank | 保留拓扑，改连接和协议 |
| `ITSB` | prepare bank的BG/sign存储与按K选数 | 复用索引思想；取消隐式pop/freeze例外 |
| `digit_sparsity_detector` | zero_mask | 复用共享归约/前缀思路；补is_lsb与mask |
| `Address_Router`、`EDN_generator` | addr_compact + descriptor.edn | 可复用压缩网络；加入0..16数量和valid |
| `ED_mux` | prepare/issue中的取反与稳定寄存 | 复用数值变换；不复用8种边界控制 |
| `DAA`、`Digit_ACC` | dsp_mac_array + 现有DSP模块 | 保留8×256组织，替换标量计算结构 |
| `Controller` | job_controller + frontend/issue局部FSM | 复用遍历顺序与功能意图，重新写状态机 |
| `quantizer` | result_reader + pot_quantizer | 复用结果读取职责，重写数值和握手 |
| 初始化/工艺SRAM封装 | operand_store + legacy_io_bridge | 复用数据资产与装载含义，替换宏依赖/CDC |

更详细的复用、差分条件和验证缺口见[验证与迁移](06_VERIFICATION_REUSE.md)。

## 7. 系统外壳

`legacy_io_bridge`属于可选兼容外壳：把旧串行配置/加载转换成本规范load/cmd，将结果流转换为旧主机可读格式。旧端口没有ready时，外壳必须规定输入节拍并提供足够缓存；不得声称任意速率无损兼容。原12bit权重不能直接当W8，须重新量化并生成期望值。

核心采用一个clk；旧200MHz端口、DDR UI时钟等跨域使用异步FIFO或完整请求/确认桥。仅同步valid再裸采样宽数据不符合新协议。板级适配是独立里程碑，不能用核心功能仿真代替CDC/时序验收。
