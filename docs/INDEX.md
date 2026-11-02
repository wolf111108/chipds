# 文档导航

当前项目入口只有根目录 [README](../README.md)。本目录区分规范、实现、验证与历史资料；历史结果不能替代本版验收。

| 内容 | 唯一入口 |
| --- | --- |
| RTL编码标准（96条） | [RTL设计技术手册](RTL_Design_Manual_v1.1.md) |
| v2功能/数值/接口/周期合同 | [spec v1.1](spec_v2/INDEX.md) |
| 每条规范的前后对照与证据 | [RTL审查矩阵](review/RTL_STYLE_AUDIT.md) |
| 本轮变更与验收边界 | [重构结果](review/REFACTOR_SUMMARY.md) |
| v2源码和构建说明 | [实现概览](rtl_v2/OVERVIEW.md) |
| 实现取舍与优化细节 | [实现记录](rtl_v2/IMPLEMENTATION_NOTES.md) |
| UVM/模型/可移植回归 | [验证使用手册](verification/GUIDE.md) |
| 当前版本验证结果 | [VALIDATION](verification/VALIDATION.md) |
| 合同要求→检查/测试 | [验证追踪表](verification/TRACEABILITY.md) |
| 历史VCS覆盖率与验收 | [基线验证记录](verification/history/VALIDATION_20261027_BASELINE.md) |
| 旧DAA/ASIC项目 | [旧项目概览](legacy/PROJECT_OVERVIEW.md)；[接口索引](interfaces/INDEX.md) |
| DSP packing数值与器件依赖 | [DSP说明](DSP_PACKING_CN.md) |

文档移动保留正文与链接；源码目录只保存实现、测试、配置和构建文件。新结果写入当前验证记录，旧结果按原版本保留在history。


## BRAM后端

- [同步BRAM封装、bank映射与BMG切换](rtl_v2/BRAM_BACKEND.md)
- [本轮行为级验证证据](verification/BRAM_VALIDATION.md)

## VC709 第一版测试平台

- [运行入口与交付范围](board_v1/README.md)
- [NPU架构与数值合同](board_v1/ARCHITECTURE.md)
- [UART、指令集与地址协议](board_v1/PROTOCOL.md)
- [功能验证证据与未完成验收](board_v1/VERIFICATION.md)
- [本地IP/板级工程生成](board_v1/BOARD_BUILD.md)
