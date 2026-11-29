# 论文逻辑拆解图

这里包含8张Mermaid图。各图同时提供独立.mmd代码，可复制到Mermaid编辑器。逐段功能、证据和修改约束见[25段对照表](paragraph_map.md)。

编号规则：I到V表示章节，A到D表示小节，P表示段落；A-P1表示摘要。公式与图表归属于解释它们的段落。

## 00_argument

```mermaid
flowchart TD
  M["I｜Expert规划响应需求"]:::text
  Q["II｜共享零组及数值合同"]:::text
  A["III｜索引发射、打包、累加与排出"]:::text
  V["IV｜同输入比较与条件化结果"]:::text
  C["V｜核级结论与系统复核目标"]:::text
  N["原生输入｜27.02%共享跳过"]:::evidence
  B["结构证明｜六槽精确与ACC16有界"]:::evidence
  R["已存档｜RTL、布局布线、活动估计"]:::evidence
  P["预测｜当前原生1.328倍"]:::prediction
  S["设定｜阶段延迟与统一倍率"]:::prediction
  F["规划频率｜各层加权及核外开销"]:::decision
  M --> Q --> A --> V --> C
  N --> Q
  B --> A
  R --> V
  P --> V
  V --> F
  S --> F
  F --> C
  F -. "反馈应用目标" .-> M
classDef text fill:#EAF3F6,stroke:#3F91AB,color:#26333B;
classDef evidence fill:#EAF1E7,stroke:#8FB986,color:#26333B;
classDef prediction fill:#F7EEEE,stroke:#C8787B,color:#26333B;
classDef decision fill:#F0ECF6,stroke:#9885C4,color:#26333B;
```

## 01_introduction

```mermaid
flowchart TD
  ROOT["I｜引言与系统目标"]:::decision
  I_P1["I-P1｜定位应用和实现范围"]:::text
  ROOT --> I_P1
  I_P2["I-P2｜统一系统评价量"]:::prediction
  I_P1 --> I_P2
  I_P3["I-P3｜形成技术问题"]:::text
  I_P2 --> I_P3
  I_P4["I-P4｜列出可验证贡献"]:::text
  D["DiTPA｜动作规划动机"]:::evidence
  SYS["规划延迟分解与三类频率"]:::evidence
  OLD["既有稀疏与packing机制"]:::evidence
  D -->|"动机"| I_P1
  SYS -->|"定义"| I_P2
  OLD -->|"技术缺口"| I_P3
  I_P3 -->|"回答"| I_P4
classDef text fill:#EAF3F6,stroke:#3F91AB,color:#26333B;
classDef evidence fill:#EAF1E7,stroke:#8FB986,color:#26333B;
classDef prediction fill:#F7EEEE,stroke:#C8787B,color:#26333B;
classDef decision fill:#F0ECF6,stroke:#9885C4,color:#26333B;
```

## 02_opportunity

```mermaid
flowchart TD
  ROOT["II｜可行性与设计约束"]:::decision
  II_A_P1["II-A-P1｜建立输入数值合同"]:::text
  ROOT --> II_A_P1
  II_A_P2["II-A-P2｜定义硬件可利用稀疏"]:::text
  II_A_P1 --> II_A_P2
  II_B_P1["II-B-P1｜量化实际机会"]:::text
  II_B_P2["II-B-P2｜提前说明数据流取舍"]:::text
  II_B_P1 --> II_B_P2
  NUM["E1｜补偿数位与a=-4示例"]:::evidence
  TRACE["E2｜四平面计数"]:::evidence
  P["待测P扫描｜复用、零组和尾块"]:::decision
  NUM -->|"精确重构"| II_A_P1
  NUM -->|"同表示判零"| II_A_P2
  TRACE -->|"真实机会"| II_B_P1
  P -->|"参数取舍"| II_B_P2
  II_A_P2 -->|"统计口径"| II_B_P1
classDef text fill:#EAF3F6,stroke:#3F91AB,color:#26333B;
classDef evidence fill:#EAF1E7,stroke:#8FB986,color:#26333B;
classDef prediction fill:#F7EEEE,stroke:#C8787B,color:#26333B;
classDef decision fill:#F0ECF6,stroke:#9885C4,color:#26333B;
```

## 03_architecture

```mermaid
flowchart TD
  ROOT["III｜从机会到电路"]:::decision
  III_A_P1["III-A-P1｜将零组变为少访存少计算"]:::text
  ROOT --> III_A_P1
  III_A_P2["III-A-P2｜明确时序和比较变量"]:::text
  III_A_P1 --> III_A_P2
  III_B_P1["III-B-P1｜证明打包精确性"]:::text
  III_A_P2 --> III_B_P1
  III_B_P2["III-B-P2｜说明映射与选择代价"]:::text
  III_B_P1 --> III_B_P2
  III_C_P1["III-C-P1｜证明窄累加可行性"]:::text
  III_B_P2 --> III_C_P1
  III_C_P2["III-C-P2｜说明优化的伴随代价"]:::text
  III_C_P1 --> III_C_P2
  III_C_P3["III-C-P3｜建立统一核级计时"]:::text
  III_C_P2 --> III_C_P3
  IDX["共享有效K｜同控权重与PE"]:::evidence
  SLOT["六槽｜各乘积最大32"]:::evidence
  BOUND["前缀和界｜24,576"]:::evidence
  DRAIN["代价｜每tile四次排出"]:::evidence
  TIME["CSV｜四项互斥加总"]:::evidence
  IDX -->|"通路"| III_A_P1
  IDX -->|"控制"| III_A_P2
  SLOT -->|"正确性"| III_B_P1
  SLOT -->|"实例映射"| III_B_P2
  BOUND -->|"ACC16依据"| III_C_P1
  DRAIN -->|"L64动机"| III_C_P2
  TIME -->|"评价模型"| III_C_P3
classDef text fill:#EAF3F6,stroke:#3F91AB,color:#26333B;
classDef evidence fill:#EAF1E7,stroke:#8FB986,color:#26333B;
classDef prediction fill:#F7EEEE,stroke:#C8787B,color:#26333B;
classDef decision fill:#F0ECF6,stroke:#9885C4,color:#26333B;
```

## 04_evaluation

```mermaid
flowchart TD
  ROOT["IV｜验证与系统闭环"]:::decision
  IV_A_P1["IV-A-P1｜固定比较合同"]:::text
  ROOT --> IV_A_P1
  IV_A_P2["IV-A-P2｜证明规模可实现"]:::text
  IV_A_P1 --> IV_A_P2
  IV_B_P1["IV-B-P1｜建立原生证据并隔离预测"]:::prediction
  IV_A_P2 --> IV_B_P1
  IV_B_P2["IV-B-P2｜解释收益兑现条件"]:::text
  IV_B_P1 --> IV_B_P2
  IV_C_P1["IV-C-P1｜完成L64选择论证"]:::text
  IV_B_P2 --> IV_C_P1
  IV_C_P2["IV-C-P2｜用功率乘时长回答能量"]:::text
  IV_C_P1 --> IV_C_P2
  IV_D_P1["IV-D-P1｜闭合应用动机"]:::prediction
  IV_C_P2 --> IV_D_P1
  IV_D_P2["IV-D-P2｜将缺口变为复核任务"]:::text
  IV_D_P1 --> IV_D_P2
  MATCH["同输入同核｜仅切skip"]:::evidence
  PPA["E5｜裸核布线"]:::evidence
  NATIVE["E2与P1｜RTL及预测分开"]:::evidence
  BW["E3/E4｜带宽及排出"]:::evidence
  ENERGY["E6｜功率乘各自时长"]:::evidence
  SCENE["P2｜阶段时间设定"]:::prediction
  NEXT["X1至X7｜补测"]:::decision
  MATCH -->|"合同"| IV_A_P1
  PPA -->|"实现"| IV_A_P2
  NATIVE -->|"限定证据"| IV_B_P1
  BW -->|"收益条件"| IV_B_P2
  BW -->|"选择L64"| IV_C_P1
  ENERGY -->|"能量"| IV_C_P2
  SCENE -->|"系统换算"| IV_D_P1
  NEXT -->|"替换预测"| IV_D_P2
classDef text fill:#EAF3F6,stroke:#3F91AB,color:#26333B;
classDef evidence fill:#EAF1E7,stroke:#8FB986,color:#26333B;
classDef prediction fill:#F7EEEE,stroke:#C8787B,color:#26333B;
classDef decision fill:#F0ECF6,stroke:#9885C4,color:#26333B;
```

## 05_abstract_conclusion

```mermaid
flowchart TD
  I["I-P4｜三项贡献合同"]:::text
  A["A-P1｜摘要压缩动机、方法和证据"]:::text
  V["V-P1｜结论逐条兑现"]:::text
  E["E2｜原生机会与历史RTL"]:::evidence
  R["E3/E5/E6｜当前条件化结果"]:::evidence
  P["P1/P2｜原生预测与系统设定"]:::prediction
  I --> A
  I --> V
  E --> A
  E --> V
  R --> A
  R --> V
  P --> A
  P --> V
  A -. "数字与范围同步" .-> V
classDef text fill:#EAF3F6,stroke:#3F91AB,color:#26333B;
classDef evidence fill:#EAF1E7,stroke:#8FB986,color:#26333B;
classDef prediction fill:#F7EEEE,stroke:#C8787B,color:#26333B;
classDef decision fill:#F0ECF6,stroke:#9885C4,color:#26333B;
```

## 06_tradeoffs

```mermaid
flowchart TD
  Q["参数折中放在哪一节"]:::decision
  D["数据流成立条件"]:::text
  H["电路映射条件"]:::text
  X["优劣验证"]:::text
  P["II｜P、共享零率、尾块及复用"]:::decision
  A["III｜槽宽、符号及ACC16边界"]:::decision
  L["III到IV｜四次排出与L选择"]:::decision
  V["IV｜同合同PPA及带宽曲线"]:::evidence
  S["IV末｜完整Expert及规划频率"]:::prediction
  Q --> D --> P
  Q --> H --> A
  Q --> X --> V
  A --> L --> V
  P --> V
  V --> S
classDef text fill:#EAF3F6,stroke:#3F91AB,color:#26333B;
classDef evidence fill:#EAF1E7,stroke:#8FB986,color:#26333B;
classDef prediction fill:#F7EEEE,stroke:#C8787B,color:#26333B;
classDef decision fill:#F0ECF6,stroke:#9885C4,color:#26333B;
```

## 07_evidence_and_replacements

```mermaid
flowchart TD
  E2["历史原生RTL｜1.341倍"]:::evidence
  E3["当前BG50 RTL｜1.851倍"]:::evidence
  P1["当前原生预测｜1.328倍"]:::prediction
  X1["X1｜当前原生完整回放"]:::decision
  X3["X3｜同合同packing与ACC PPA"]:::decision
  X5["X5｜逐层及系统计时"]:::decision
  X6["X6｜代表窗口及板级能量"]:::decision
  F["复核后结论｜原生核及完整投影收益"]:::text
  E2 -->|"发射与空窗校准"| P1
  E3 -->|"当前开销校准"| P1
  P1 -->|"待复核"| X1
  X1 --> X5
  X3 --> F
  X5 --> F
  X6 --> F
classDef text fill:#EAF3F6,stroke:#3F91AB,color:#26333B;
classDef evidence fill:#EAF1E7,stroke:#8FB986,color:#26333B;
classDef prediction fill:#F7EEEE,stroke:#C8787B,color:#26333B;
classDef decision fill:#F0ECF6,stroke:#9885C4,color:#26333B;
```
