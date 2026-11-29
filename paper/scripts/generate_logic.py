#!/usr/bin/env python3
"""Generate paragraph-aligned Mermaid sources and a review guide."""
from pathlib import Path
import json
import re

PAPER = Path(__file__).resolve().parents[1]
LOGIC = PAPER / "logic"
PLAN = json.loads((LOGIC / "paragraph_plan.json").read_text())
STYLES = """classDef text fill:#EAF3F6,stroke:#3F91AB,color:#26333B;
classDef evidence fill:#EAF1E7,stroke:#8FB986,color:#26333B;
classDef prediction fill:#F7EEEE,stroke:#C8787B,color:#26333B;
classDef decision fill:#F0ECF6,stroke:#9885C4,color:#26333B;
"""

def nid(value):
    return value.replace("-", "_")

def make_chapter(prefix, title, evidences, links, evidence_classes=None):
    rows = [r for r in PLAN if r["id"].split("-")[0] == prefix]
    lines = ["flowchart TD", f'  ROOT["{title}"]:::decision']
    evidence_classes = evidence_classes or {}
    labelled_pairs = {(nid(src), nid(dst)) for src, dst, _ in links}
    previous = "ROOT"
    for row in rows:
        node = nid(row["id"])
        cls = "prediction" if "P1" in row["evidence"].split(",") or row["evidence"] == "P2" else "text"
        lines.append(f'  {node}["{row["id"]}｜{row["role"]}"]:::{cls}')
        if (previous, node) not in labelled_pairs:
            lines.append(f'  {previous} --> {node}')
        previous = node
    for key, label in evidences.items():
        cls = evidence_classes.get(key, "evidence")
        lines.append(f'  {key}["{label}"]:::{cls}')
    for src, dst, label in links:
        lines.append(f'  {src} -->|"{label}"| {nid(dst)}')
    lines.append(STYLES)
    return "\n".join(lines)

def main():
    ids, locations = [], {}
    for tex in sorted((PAPER / "sections").glob("*.tex")):
        for n, line in enumerate(tex.read_text().splitlines(), 1):
            for tag in re.findall(r"\\pmark\{([^}]+)\}", line):
                ids.append(tag)
                locations[tag] = {"path": str(tex.relative_to(PAPER)), "line": n}
    assert ids == [r["id"] for r in PLAN], (ids, [r["id"] for r in PLAN])
    assert len(set(ids)) == len(ids)
    for row in PLAN:
        row["location"] = locations[row["id"]]
    (LOGIC/"paragraph_map.json").write_text(json.dumps(PLAN, ensure_ascii=False, indent=2)+"\n")
    content = ["# 全文逐段对照", "", "正文pmark命令提供段落编号。main.pdf隐藏编号，annotated.pdf显示编号。此表及章节Mermaid由paragraph_plan.json生成。",
               "", "|编号 / 位置|功能|核心论点|证据 / 图式|承上启下|修改约束|", "|---|---|---|---|---|---|"]
    for r in PLAN:
        loc = r["location"]
        content.append(f'|{r["id"]}；{r["section"]}；[源文件](../{loc["path"]})|{r["role"]}|{r["claim"]}|{r["evidence"]}；{r["support"]}|{r["bridge"]}|{r["revise"]}|')
    (LOGIC/"paragraph_map.md").write_text("\n".join(content)+"\n")
    diagrams = {}
    diagrams["00_argument.mmd"] = """flowchart TD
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
""" + STYLES
    diagrams["01_introduction.mmd"] = make_chapter("I","I｜引言与系统目标",
        {"D":"DiTPA｜动作规划动机","SYS":"规划延迟分解与三类频率","OLD":"既有稀疏与packing机制"},
        [("D","I-P1","动机"),("SYS","I-P2","定义"),("OLD","I-P3","技术缺口"),("I_P3","I-P4","回答")])
    diagrams["02_opportunity.mmd"] = make_chapter("II","II｜可行性与设计约束",
        {"NUM":"E1｜补偿数位与a=-4示例","TRACE":"E2｜四平面计数","P":"待测P扫描｜复用、零组和尾块"},
        [("NUM","II-A-P1","精确重构"),("NUM","II-A-P2","同表示判零"),("TRACE","II-B-P1","真实机会"),
         ("P","II-B-P2","参数取舍"),("II_A_P2","II-B-P1","统计口径")],
        {"P":"decision"})
    diagrams["03_architecture.mmd"] = make_chapter("III","III｜从机会到电路",
        {"IDX":"共享有效K｜同控权重与PE","SLOT":"六槽｜各乘积最大32","BOUND":"前缀和界｜24,576","DRAIN":"代价｜每tile四次排出","TIME":"CSV｜四项互斥加总"},
        [("IDX","III-A-P1","通路"),("IDX","III-A-P2","控制"),("SLOT","III-B-P1","正确性"),
         ("SLOT","III-B-P2","实例映射"),("BOUND","III-C-P1","ACC16依据"),
         ("DRAIN","III-C-P2","L64动机"),("TIME","III-C-P3","评价模型")])
    diagrams["04_evaluation.mmd"] = make_chapter("IV","IV｜验证与系统闭环",
        {"MATCH":"同输入同核｜仅切skip","PPA":"E5｜裸核布线","NATIVE":"E2与P1｜RTL及预测分开","BW":"E3/E4｜带宽及排出","ENERGY":"E6｜功率乘各自时长","SCENE":"P2｜阶段时间设定","NEXT":"X1至X7｜补测"},
        [("MATCH","IV-A-P1","合同"),("PPA","IV-A-P2","实现"),("NATIVE","IV-B-P1","限定证据"),
         ("BW","IV-B-P2","收益条件"),("BW","IV-C-P1","选择L64"),
         ("ENERGY","IV-C-P2","能量"),("SCENE","IV-D-P1","系统换算"),("NEXT","IV-D-P2","替换预测")],
        {"SCENE":"prediction", "NEXT":"decision"})
    diagrams["05_abstract_conclusion.mmd"] = """flowchart TD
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
""" + STYLES
    diagrams["06_tradeoffs.mmd"] = """flowchart TD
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
""" + STYLES
    diagrams["07_evidence_and_replacements.mmd"] = """flowchart TD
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
""" + STYLES
    for filename, code in diagrams.items():
        (LOGIC/filename).write_text(code.rstrip()+"\n")
    md = ["# 论文逻辑拆解图", "",
          "这里包含8张Mermaid图。各图同时提供独立.mmd代码，可复制到Mermaid编辑器。逐段功能、证据和修改约束见[25段对照表](paragraph_map.md)。",
          "", "编号规则：I到V表示章节，A到D表示小节，P表示段落；A-P1表示摘要。公式与图表归属于解释它们的段落。"]
    fence = chr(96)*3
    for filename, code in diagrams.items():
        md += ["", "## "+filename.replace(".mmd",""), "", fence+"mermaid", code.strip(), fence]
    (LOGIC/"logic_map.md").write_text("\n".join(md)+"\n")
    print(json.dumps({"paragraphs":len(ids),"diagrams":len(diagrams),"status":"all paragraph IDs match"},ensure_ascii=False))

if __name__ == "__main__":
    main()
