# 系统外壳边界

核心入口为 `bsc_accel_v2`，提供同一 `clk` 上的 load / cmd / out / status
ready/valid 通道。`docs/spec_v2/01_ARCHITECTURE.md` §7 将旧串行接口、CDC、
DDR/PCIe 和板级适配明确列为独立里程碑，未定义可据以实现的旧外设端口合同。

本轮移除了只有 `clk/rst` 和提示信息的 `legacy_io_bridge.v` 空模块，防止被误当成
可工作的兼容外壳。它从未进入核心 filelist；M00–M11 的核心合同不依赖它。

接入旧系统时，需先固定串行字段/节拍、输入溢出处理、输出读取协议及各时钟域的
复位与取消规则，再添加具名适配器。无 ready 的旧输入必须有明确的接收节拍或
溢出报告；旧 12-bit 权重需先重新量化为 W4/W8，跨时钟宽数据必须经过完整 CDC。
