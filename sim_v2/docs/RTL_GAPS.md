# rtl_v2 基线缺口与验证影响

基线：远端 `docs/bsc-dsp-v2-spec` 的 `172de8156c92b3b72e1dcca518e0ecc76b40d1f3`。这些问题来自实际源文件与 `docs/spec_v2/02_PROTOCOLS.md`、`03_MODULES.md` 的逐项比较。

| 编号 | 文件/接口 | 事实 | 影响与关闭条件 |
| --- | --- | --- | --- |
| G01 | `bsc_prepare_bank.release` | 未转义的 `release` 是 Verilog/SystemVerilog 关键字 | **已关闭**：输入端口改名为 `release_i`（与 spec M04 一致），RTL、单元 tb、接口与规范同步更新；不再需要 escaped identifier |
| G02 | `job_controller.tile_issued` | 仅有 27bit payload，缺少事件 valid/strobe | **已关闭**：RTL 现为 `tile_issued_valid` + `tile_issued_payload[26:0]`，spec 03 M03 表头记录该展开。`v2_job_controller_test` 通过 196 项检查；`v2_job_controller_completion_test` 仍是显式 `SPEC_PORT_GAP` 门控（测试侧未改写，端口阻塞已消除） |
| G03 | `bsc_frontend.lookup_bank` | 端口已经是 `input`，但骨架正文用 `assign lookup_bank = 1'b0;` 反向驱动输入端口，等于方向不可用 | **已关闭**：M03 实现后按 issue 侧输入消费 `lookup_bank`，转发所选 ACTIVE bank 的 `lookup_bg/lookup_sign`；`v2_bsc_frontend_test` 在 bank ACTIVE 期间通过公共端口逐 K 对拍 |
| G04 | `result_reader.reader_empty` | RTL 只有内部 wire，未放在模块端口 | **已关闭**：`reader_empty` 现为输出端口（`done_q && !qin_valid_q`），`v2_result_reader_test` 可黑盒验收 |
| G05 | `dsp_mac_array.m_bg/m_sign` | 源切片各少 1bit：`[44+2*P-1:45]`、`[44+3*P-1:45+2*P]` | **已关闭**：现为 `mac_payload[45 +: 2*P]` 等正确跨度；`v2_dsp_mac_array_test` 通过 1,673,983 项检查 |
| G06 | M00–M11 的主体 | 曾大量 TODO、常零输出或未驱动输出 | **已关闭**：M00 顶层已实例化 8 个子模块与 2 个 prepare bank；11 个单元 UVM（33 次运行）与整机 7 个 test（22 次运行）全部通过。见 [VALIDATION](VALIDATION.md) §9 |
| G07 | `sim_v2/tb/tb_units.sv` | RTL 归一化端口（`context_o`/`context_i`、`tile_issued_valid`+`tile_issued_payload`）后 tb 仍绑定旧名，33 次单元运行全部编译失败 | **已关闭**：tb 6 处绑定改用实际端口名，`regress --suite units --seeds 1 7 42` 恢复 33/33 通过 |

G01–G07 全部关闭，当前没有未关闭的 RTL 接口缺口。`rtl_v2/README.md` 仍描述骨架阶段；框架的可运行状态以本目录 [VALIDATION](VALIDATION.md) 为准。

剩余的不是“缺口”而是“未执行的验证面”：静态 lint 需要 uvm-core 检出（本机缺失），原 DSP 可移植回归需要 `iverilog`（本机缺失），`v2_job_controller_completion_test` 仍是测试侧显式门控（端口阻塞已消除，可改写为真实用例），以及综合/门级仿真与覆盖率闭合。

关闭缺口后的步骤：先更新端口/位宽及其 tb 连接，运行 `lint --target all`，再跑对应 unit test，最后跑 system smoke/modes/random。成功状态需要与真实仿真日志、seed、代码版本一起记录，不能由静态编译状态推导。

