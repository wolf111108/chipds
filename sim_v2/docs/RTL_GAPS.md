# rtl_v2 基线缺口与验证影响

基线：远端 `docs/bsc-dsp-v2-spec` 的 `172de8156c92b3b72e1dcca518e0ecc76b40d1f3`。这些问题来自实际源文件与 `docs/spec_v2/02_PROTOCOLS.md`、`03_MODULES.md` 的逐项比较。

| 编号 | 文件/接口 | 事实 | 影响与关闭条件 |
| --- | --- | --- | --- |
| G01 | `bsc_prepare_bank.release` | 未转义的 `release` 是 Verilog/SystemVerilog 关键字 | **本次已修复语法**：端口改为 `\release `。逻辑端口仍叫 release，无功能实现改动 |
| G02 | `job_controller.tile_issued` | 仅有 27bit payload，缺少事件 valid/strobe | payload 不能区分“没有事件”和“合法空 tile 的事件”；无法完整验证 skipped 统计和最终关闭。需补 event valid 并接入 controller/top；`v2_job_controller_completion_test` 当前明确失败 |
| G03 | `bsc_frontend.lookup_bank` | spec 要求 issue→frontend 的输入，RTL 声明为输出 | 当前测试能检查规划、bank reserve/release 与 desc；无法从外部按规范选 bank 查数。需修方向并更新 tb 连接 |
| G04 | `result_reader.reader_empty` | RTL 只有内部 wire，未放在模块端口 | 可以检查 qin 的内容/数量/顺序，不能在公共端口验收 empty。需增加输出并接到顶层 |
| G05 | `dsp_mac_array.m_bg/m_sign` | 源切片各少 1bit：`[44+2*P-1:45]`、`[44+3*P-1:45+2*P]` | 正确跨度分别为 `45 +: 2*P`、`45+2*P +: P`。本次保留生产算术，由阵列高 token lane/sign 测试暴露 |
| G06 | M00–M10 的主体 | 大量 TODO、常零输出或未驱动输出；顶层尚未实例化完整数据通路 | 真实 UVM 功能测试预期 mismatch、X 检查或 timeout；不能签署整个 RTL 通过 |

`pot_quantizer` 的 S0/S1/S2 已实现，本次针对它运行了实际 RTL 回归。`rtl_v2/README.md` 仍描述总体骨架阶段；框架的可运行状态以本目录 [VALIDATION](VALIDATION.md) 为准。

本次不补写 M00–M10 的设计功能，不为测试修改数值、握手或接口定义。`release` 的语法转义是让公共接口真实参与编译的必要修正。G02–G05 保留明确记录，避免验证代码通过猜测事件或访问内部寄存器绕开接口问题。

关闭缺口后的步骤：先更新端口/位宽及其 tb 连接，运行 `lint --target all`，再跑对应 unit test，最后跑 system smoke/modes/random。成功状态需要与真实仿真日志、seed、代码版本一起记录，不能由静态编译状态推导。

