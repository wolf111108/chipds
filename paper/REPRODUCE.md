# 编译、数值复算与图形编辑

## Overleaf

将 overleaf.zip 作为新项目上传。压缩包根目录包含 main.tex。项目设置选择 **XeLaTeX**，Main document 选择 **main.tex**。主稿使用标准 IEEEtran v1.8b，中文通过 xeCJK 配置；优先选择 TeX Live 自带 Fandol 字体，缺失时回退到 Noto CJK。完整原版类文件及许可随包提供。

主稿隐藏段落 ID。把 Main document 切换为 **annotated.tex** 即可编译显示 ID 的审阅稿。两份 PDF 内容一致，换行和分页由新增 ID 独立决定。末页 IV-D 前有一处带注释的手动换栏，修改篇幅后可以调整。

LaTeX 直接加载 figures/ 中的五个 PDF；SVG 用于后续图形修改。无需在 Overleaf 重新运行绘图脚本，无需打开 shell escape。

## 本地 LaTeX

环境：TeX Live 或 MiKTeX，含 XeLaTeX、fontspec、xeCJK、amsmath、amssymb、booktabs、graphicx、hyperref。推荐使用系统完整的 TeX Live。进入 paper/ 后执行：

```sh
latexmk -xelatex main.tex
latexmk -xelatex annotated.tex
```

也可分别运行两遍 xelatex。main.tex 与 .latexmkrc 均声明 XeLaTeX。

## 数值复算

Python 3 标准库即可执行：

```sh
python3 scripts/reproduce_numbers.py
python3 scripts/generate_logic.py
```

第一条验证 12 个原始证据文件 SHA-256、28 行带宽记录的周期加总、256 种 A8 的数位重构、18,225 组合法幅值的打包解包，重新生成 data/derived_numbers.json。该操作使用存档结果；本次文稿工作未新运行 RTL、GPU 或板级实验。

第二条以 logic/paragraph_plan.json 为语义源，检查正文段落 ID 的集合和顺序，再生成段落对照表与八张 Mermaid 图。可把 .mmd 文件直接复制到支持 Mermaid 的编辑器；logic_map.md 可在 GitHub 中查看。ID 用于论证对应，更新内容时请同时修改段落的 claim/evidence/support/bridge/revise 字段。

## 重新生成插图

依赖：Python 3、NumPy、Matplotlib、Inkscape，以及 Noto Sans CJK SC 等中文字体。依赖版本范围见 requirements.txt；Inkscape 与字体由操作系统安装。

```sh
python3 -m pip install -r requirements.txt
python3 scripts/generate_figures.py
```

输入是 data/raw/ 中的 CSV 和脚本内可追踪的结构参数；输出是五组 figures/*.svg 与 *.pdf，PNG 预览写到 figures/previews/。脚本固定图幅、语义色彩、图例和轴口径；SVG 文字转换为路径，PDF 经 Inkscape 由 SVG 导出，保留全部矢量精度。

文本转轮廓用于避免 CJK 字体映射在不同 PDF 阅读器中的差异。需要修改文字时，优先编辑 scripts/generate_figures.py 并重新生成；SVG 中的图形元素仍可用矢量编辑器调整。

## 数据更新约定

- 原始实验来自 sources.md 中的冻结仓库提交，各实验另记录自身 RTL 源版本。manifest 文件中的原始 SHA-256 应随新增数据一同更新。
- main.tex 的 S/E/P 来源代号分别表示外部来源、项目证据和预测/设定，最终投稿时可以替换为正式 cite 引用。
- 预测、设定和已存档结果在正文、图注及 data/derived_numbers.json 中保持相同类型。
- 保留同输入的 Dense/Skip 配对条件，完整保存硬件版本、输入哈希、频率、带宽、输出 ready 设置和计时起止点。
- Overleaf 压缩包与 PDF 属于提交时的快照。后续修改完成后重新打包即可。
