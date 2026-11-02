# 官方依据与来源边界

代码重建日期：2026-11-02。已有GEMM源码来自保留的 `chipds_vc709_baseline.zip/base.tar`，基线SHA见根目录 `SOURCE_BASELINE`。原softmax算法来源为 `wolf111108/softmax @ 887c8cf9e00ba58589f5ca33e9a26d30137fad7f` 的base-2整数Softmax说明；新模块明确采用本目录数值合同，不声称原ASIC RTL逐位兼容。

- AMD **UG887, VC709 Evaluation Board User Guide**, v1.6：器件、DDR3、200 MHz SYSCLK、USB-UART、GPIO。https://docs.amd.com/api/khub/documents/qHR9ufUGy3vgCXEwf7RJkg/content
- AMD **PG151, Divider Generator**, v5.1：High Radix与DSP、AXI输入输出打包、fractional output、Blocking、reset与Tcl参数。https://docs.amd.com/api/khub/documents/c_0ZEADkbrJCz1MvCirYoQ/content
- AMD **UG586, 7 Series FPGAs Memory Interface Solutions**：MIG架构及AXI/用户时钟接口。https://docs.amd.com/v/u/en-US/ug586_7Series_MIS
- AMD **UG479, 7 Series DSP48E1 Slice**：DSP48E1乘法、加法和流水硬件能力。https://docs.amd.com/v/u/en-US/ug479_7Series_DSP48E1
- Xilinx **XilinxBoardStore**, `2022.2/boards/Xilinx/vc709/1.8/mig_j1.prj`：实际J1 DDR3引脚与MIG配置。https://github.com/Xilinx/XilinxBoardStore/tree/2022.2/boards/Xilinx/vc709/1.8

预设获取脚本固定校验：

```text
mig_j1.prj  b04b11b6ac5048fd1a23512fb6c5c865a877ec04fef78347cb6e13cdd653731d
LICENSE     1172ac64342e03fc43331559614ba38e221447cdd019e3018bac1c0ea6d59375
```

厂商文档/IP/原始仓库许可证归各自所有者。功能测试的RAM/AXI模型和divider stub均为新写测试代码，不冒充AMD官方模型；Xilinx IP输出与bitstream不在本次交付包中。
