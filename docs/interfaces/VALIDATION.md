# 文档验证记录

基线：`eff876e024cc9f187e6940b9a050b7b61fa82645`；生成日期：2026-10-20。

## 已完成的检查

- 遍历仓库全部 `.v/.sv` 声明，覆盖 33 个 module、4 个 interface、1 个 program；同名 RTL/映射网表分别编号。
- 391 个外部端口均有方向、原始范围、默认展开位宽、signed/unsigned 及用途/有效条件说明；缺少语义注释会使生成失败。
- 43 份 WaveDrom JSON 已渲染为独立 SVG。每个模块页面至少引用一张对应时序图；组合模块和验证启动模块明确采用向量/事件横轴。
- 检查每页端口顺序/方向与源码声明一致、源文件 SHA-256、位宽表达式、图片存在性、SVG XML、总线标签数量及本地链接。
- 核对论文 PDF 第 3–4 页图 3–7 与正文，单独记录最低 BG、移位累加、SSS/IAG、串行输出等实现差异。
- 对配置同步、BSC 输出、输入写脉冲、权重历史地址、半加器、SRAM、quantizer 首尾等代表图进行渲染目视检查。

## 验证边界

这些图来自实际 RTL 的静态逐拍推导，未作为 HDL 仿真导出。本文没有运行完整 UVM、门级仿真、CDC 或 STA，也未验证所有算术输入的等价性。宏模型 `specify` 参数按已检入工艺角单独列出。

本次提交只增加文档、图源和文档生成/检查工具，并在根 README 添加入口；未修改 RTL。

## 复核命令

```sh
python3 docs/interfaces/tools/build_docs.py
npm ci --prefix docs/interfaces/tools
npm run render --prefix docs/interfaces/tools
python3 docs/interfaces/tools/validate_docs.py
git diff --check
```

`inventory.json` 保存源码路径、声明范围、端口元数据和 SHA-256；图源与生成器一并提交，可在独立检出后重建。

[返回索引](README.md)
