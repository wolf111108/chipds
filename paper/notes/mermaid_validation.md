# Mermaid 与逐段逻辑映射验证

核验日期：2026-11-29。本次修改范围为逻辑图生成器、其输出及验证记录。

## 验证结果

**8 个 Mermaid 文件全部通过 Mermaid 12.4.0 解析；25 个正文段落与映射一一对应；全部图采用自上而下布局。Dagre 排名检查中单行最多 4 个节点。**

| 文件 | 解析 | 方向 | 节点数 | 边数 | 同一排名最多节点 |
|---|---|---|---:|---:|---:|
|00_argument.mmd|通过|TD（解析为TB）|11|12|3|
|01_introduction.mmd|通过|TD（解析为TB）|8|7|2|
|02_opportunity.mmd|通过|TD（解析为TB）|8|8|2|
|03_architecture.mmd|通过|TD（解析为TB）|13|14|2|
|04_evaluation.mmd|通过|TD（解析为TB）|16|16|2|
|05_abstract_conclusion.mmd|通过|TD（解析为TB）|6|9|4|
|06_tradeoffs.mmd|通过|TD（解析为TB）|9|10|3|
|07_evidence_and_replacements.mmd|通过|TD（解析为TB）|8|7|3|

## 段落映射检查

- 正文 `sections/*.tex` 有25个 `\pmark{...}`，ID互异。
- `logic/paragraph_map.md`、`paragraph_map.json`、`paragraph_plan.json` 均覆盖这25个ID，无额外或缺失条目。
- `paragraph_map.json` 中路径及行号与本次核验的正文标记一致；正文变更后运行 `python3 scripts/generate_logic.py` 即可更新。
- Mermaid图覆盖全部25个段落ID，摘要与结论图中的I-P4属于交叉引用。
- `logic_map.md` 的8个Mermaid代码块与独立 `.mmd` 文件逐字一致。
- 节点ID唯一；所用class全部已定义；图中无HTML标签、click指令或每图配置指令。

## 已完成的表达修订

- “待测P扫描”使用参数选择颜色，明确其待测状态。
- P2阶段时间设定使用预测颜色；X1至X7补测使用参数选择颜色。
- “复核后结论”标明未来验证依赖；“a=-4示例”与正文数值例对应。
- 引言与可行性图各去掉一条无标签重复边，保留“回答”和“统计口径”有标签边。
- `scripts/generate_logic.py` 支持为证据节点单独设定状态颜色，且会避开与有标签边重复的默认顺序边。

## 方法与验证范围

从 npm 官方仓库安装 Mermaid 12.4.0；通过 JSDOM 初始化所需DOM后，实际调用 `mermaid.parse` 和 `mermaid.mermaidAPI.getDiagramFromText`。使用随包依赖的 Dagre 计算节点排名，估算标签宽度并统计各排名节点数。该步骤覆盖语法、节点/边结构及布局宽度约束；浏览器像素级实渲染未执行。本环境 Chromium 启动器对应的二进制缺失。

使用标准flowchart、节点class和带标签边，未引入专有扩展。GitHub/编辑器的字体与渲染版本会影响实际像素间距。

## 本次核验的源码校验值

| Mermaid源文件 | SHA-256 |
|---|---|
|00_argument.mmd|`41cd87e73f2ae1d91a18035d3941cbbc6b6c755eeb9dbb42e4c6283f16446155`|
|01_introduction.mmd|`76e314cfe005401ae605157922f378907f2871e7739caeae8c2cb604ac2d1211`|
|02_opportunity.mmd|`f477b5dc286433472ad2f9d43fce5e1d0f30ab6a050d9a0802820e4ee321357b`|
|03_architecture.mmd|`76e8e3d8f343845375f6e984c2509c3d391818ca843a62c0879d623b0628f1d3`|
|04_evaluation.mmd|`5e4c1ecda2225fd64afb108512d2668314670fb821af7f10a76bfd2e7dd18754`|
|05_abstract_conclusion.mmd|`44c9733f0352f224cde7a37b0a7ffa0c6eea8724c1c30a7298ffe5eba559bd91`|
|06_tradeoffs.mmd|`eedd65747076ef165e2e23be35fdaf85eb30b678ddb20ce3e636faa3b4ce96bf`|
|07_evidence_and_replacements.mmd|`d8b79b831616f898f2cbd2c2998793a90ffb7bec711acb09ed59a654520d6b92`|
