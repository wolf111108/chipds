# 论文与当前 RTL 的对应关系

参考：Zhongyu Zhao 等，*A 3.51 TOPS/mm² Transformer Accelerator Exploiting Bipolar Sparsity and Approximate Gating*，IEEE TCSI，2025，DOI [10.1109/TCSI.2025.3601717](https://doi.org/10.1109/TCSI.2025.3601717)。页码按用户提供的 accepted manuscript PDF 内页码。

RTL 基线：`eff876e024cc9f187e6940b9a050b7b61fa82645`。论文定义架构和数学规则；本手册的端口、优先级及逐拍图以实际 RTL 为依据。所有 SVG 都是静态推导的接口示意图，未标为 RTL 仿真导出。

| 论文位置 | 概念 | 当前仓库对应 | 已观察到的实现边界 |
| --- | --- | --- | --- |
| §II，图 2，p.2 | 双 BSC、BPE 阵列、量化、非线性 | Accelerator_top、Controller、Engine、DAA、quantizer | 当前顶层没有完整非线性/SSS/IAG 模块 |
| §III-A，图 3，p.3 | C1 装载、C2 检测/计数、C3 地址过滤 | ITSB、digit_sparsity_detector、Address_Router、Controller | 模块寄存器边界与论文章节边界不一一对应；detector 在 load 沿锁存，路由四层是组合网络 |
| 图 4(a)，p.3 | 符号相关稀疏检测与前缀计数 | digit_sparsity_detector | RTL D_reg=1 表示全 token 稀疏；应根据定义理解其极性，不按图中字母名称替换 |
| 图 4(b)，p.3 | 地址压缩 | Address_Router、EDN_generator | FIFO 无 empty/valid；地址 0 合法；EDN=0..16 限制消费次数 |
| §III-B，图 5，p.3–4 | 负 BG 取反、LSBG 加权重、符号恢复、移位累加 | ED_mux、Digit_ACC、DAA | 取反和最低位补偿已分散实现；Digit_ACC 仅 acc+out，缺少显式 BG 位权移位 |
| §III-C，图 6–8，p.4–5 | p=8 sparse / p=64 dense；pre-scan；Eg 阈值 | 当前 config1 固定 p=8，Controller 双缓冲 FSM | 未找到完整动态 p 切换、坐标 FIFO 和 pre-scan 调度接口；图 7 不作为当前 RTL 的实测时序 |
| §III-D，图 9，p.5 | token/head importance gating | 当前顶层未例化完整模块 | 不为缺失模块虚构输入输出端口 |
| §III-E，p.6 | d=2、t=16 等设计空间 | config1、硬编码的 8 token/16 槽/16 DAA | 宏修改不代表结构自动参数化，需同时核对展开循环与固定连接 |

## 已确认的接口差异

### 1. 最低 BG 的负数 11 保留条件

论文 §III-B 明确说明：最低 BG 需要补偿，因此负数 `11` 在该层不跳过。当前检测器在所有 significance 都使用：

```verilog
skip_token = (!sign && raw_bg == 2'b00)
          || ( sign && raw_bg == 2'b11);
skip_k = &skip_token_for_8_tokens;
```

检测器没有 `last_digit/is_lsb` 输入。若同一 k 的八个激活均为 -1，所有 BG 在取反后为 0，而最低 BG 必须贡献 -W；当前掩码会把这个 k 删除。`Digit_ACC` 后端的 +1 无法恢复已被地址压缩删除的项。

后续修复应在检测/装载阶段使用与该 tile 对齐的最低 BG 标志，并令负数 `11` 仅在非最低 BG 可跳过。本次文档提交保留现有 RTL。

### 2. 位权重建与量化

论文图 5 包含 Shift Accum；当前 `Digit_ACC` 的累加语句为 `acc_out <= acc_out + out`。Controller 输出的三个 shift 字段没有接到 quantizer。文档按单 digit 的实际运算接口定义，不将其称为已经验证的完整跨 BG GEMM。

`quantizer` 锁存 2048×14bit，但计数器只串行读 1024 次；并且接收沿拉高 `quantization_out`，下一沿才产生 D0，最后 D1023 出现时标志已拉低。详见 [quantizer 时序图](modules/quantizer.md)。

### 3. 双缓冲的周期口径

| 口径 | 代码中的含义 |
| --- | --- |
| EDN | 一个 tile 的有效 k 数，0..16 |
| squeeze 阶段 | 无冻结/等待时固定 3 个 phase |
| compute 阶段 | 无冻结/等待时 max(3,EDN) 拍 |
| ITSB 选数 | pop 沿后产生所选原 BG/sign |
| ED_mux 输出 | 再经过输出寄存器，正常连续 pop 时晚 ITSB 一沿 |
| DAA 累加 | Digit_ACC 先存 out，再按下一沿 compute_en 累加；DAA 还对四个控制信号打一拍 |

局部流水延迟、tile 调度占用和整个矩阵的执行周期应分别统计。等待、末段冻结和跨 significance 握手都会延长实际处理时间。

## 图的使用范围

- `I` 行：相应时钟上升沿之前稳定、被采样的输入。
- `O` 行：该沿之后的寄存器值/组合输出；SRAM 输出另需等待模型的 CLK→Q 延迟。
- `pre` 行：沿前内部状态或组合控制；`post` 行：沿后状态。
- 组合模块及无时钟验证入口的横轴为向量/事件编号，不表示时钟周期。
- 图内数值用于说明指定路径。建立保持时间、CDC 亚稳态、时钟树和频率收敛需要对应的仿真/时序分析。

[返回端口与时序索引](README.md)
