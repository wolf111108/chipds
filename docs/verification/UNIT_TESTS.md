> 当前清单包含11个模块测试及额外completion测试，共12类。执行证据以 [当前验证记录](VALIDATION.md) 为准；下文早期计数属于历史说明。

# RTL v2 模块级 UVM 验证

`tb_units` 实例化实际 `rtl_v2` 模块，`v2_units_if` 逐端口连接。未选中的模块输入为 0；各 DUT 没有互连，不会污染被测模块。测试类以 `+UVM_TESTNAME=v2_<模块名>_test` 选择，使用独立参考计算验证实际输出。任何超时、X、数据错误都会失败；没有 DUT 比较时不会产生 `SIM_V2_UVM_PASS`。

所有输入在下降沿驱动，握手在上升沿、DUT NBA 更新前观察。静态累加结果在退休沿 NBA 更新后检查。同步 reset 会取消在途事务，不能把 reset 丢弃数计成正常退休。

## 运行

从仓库根目录运行，例如：

```bash
python3 sim_v2/run.py uvm --target units --test v2_pot_quantizer_test --sim vcs --seed 7
python3 sim_v2/run.py uvm --target units --test v2_operand_join_test --sim questa --p 2 --c 16
python3 sim_v2/scripts/lint_sv.py --target units --uvm-home /path/to/uvm --p 2 --c 16
```

编译源清单为 `sim_v2/filelists/units.f`，需编译器提供或预编译 Accellera UVM。脚本的静态检查只做解析和 elaboration，不能替代动态回归。`+N_QUANT=<n>` 调整量化器随机项数（另有固定边界项）；`+N_MASKS=65536` 对压缩地址逐一覆盖全部 keep 掩码（默认 1024 个定向/随机样本）。

## 每个测试实际检查的内容

| UVM_TESTNAME | 实际 DUT / 参考 | 当前测试点 |
| --- | --- | --- |
| `v2_bsc_zero_mask_test` | `bsc_zero_mask` / 独立 magnitude digit、prefix 计算 | 600 组；负数最低 BG 的 +1 补偿、最高 BG、token/K padding 同时清 sign 和 BG、skip on/off、EDN 0..16、逐 lane/keep/rank 比较 |
| `v2_bsc_addr_compact_test` | `bsc_addr_compact` / 独立递增有效下标列表 | 地址 0 合法、全零/全一/奇偶 mask、严格顺序、尾槽清零；可穷举全部 65536 masks |
| `v2_bsc_prepare_bank_test` | `bsc_prepare_bank` / 独立 tile/descriptor 计算 | reserve→tile→descriptor→ACTIVE lookup→release；空 tile、补偿、padding、skip off、desc 背压保持、FETCH reset |
| `v2_sparse_issue_test` | `sparse_issue` / 地址表计数模型 | EDN 0/1/4/15/16、lookup 顺序、issue 数据与 tag、背压不推进、每 tile 恰一次 release/close、最终空 tile |
| `v2_bsc_frontend_test` | `bsc_frontend` / `(g,seg,seq)` 计划+独立 BSC 模型 | G=2/K=17 的 4 tile、尾 K mask、空中间/最终 tile、有序 ACT 请求/desc、2 bank 所有权、请求/描述符阻塞保持、ACTIVE 期间按公共 `lookup_bank/lookup_k` 逐 K 对拍 BG/sign、最后 release 后 idle |
| `v2_operand_join_test` | `operand_join` / 请求队列+tag 配对模型 | 四槽满载、原子 issue/w_req、valid 不依赖 ready、候选请求稳定、req_id 不提前重用、逆序响应、头阻塞、有序 MAC、通道 padding、重复/丢失检查、reset 取消预留 |
| `v2_dsp_mac_array_test` | `dsp_mac_array` / 独立 `coefficient×weight×4^g` 累加 | W8/W4 × full P/C、odd tail (P-1)/(C-1)、1×1 三种 shape；每组前6个接受包定向覆盖 g0..5，最高活动 token BG高位/sign=1、最高活动 channel 非零；高 nibble 噪声、负数补偿、P/C padding 防御、E1/E4 退休与 tag、输入气泡继续排空、token-major sum 布局、pipe_empty、RUN 外不接收 |
| `v2_result_reader_test` | `result_reader` / `(t,c)` 结果坐标模型 | 输出格式4/8 × 2×3/1×1；单元素 first&&last 同项、EMIT 前无输出、token-major 顺序、acc/bias/e 对齐、first/last/global coordinates、qin 背压保持、M*N 后不重复输出 |
| `v2_operand_store_test` | `operand_store` / 字节图像+请求身份模型 | 四 region 基本读写、byte strobe、strb=0、越界错误且不写、QPARAM lane 顺序、load_rsp 保持/idle、ACT 两槽/weight 四槽响应信用、两读口背压独立、tag/数据/重复响应、reset 保留 RAM 清控制 |
| `v2_job_controller_test` | `job_controller` / 命令合法性与阶段合同 | IDLE 装载优先/未决响应阻塞、错误码 1..4 优先级、坐标溢出、非法命令不 start、status/context 保持、错误计数为0、合法 START→RUN、忽略非活动通道 QPARAM、RUN reset |
| `v2_pot_quantizer_test` | `pot_quantizer` / 独立符号绝对值除法 RNE oracle | 完整 UVM sequencer/driver/monitor/scoreboard/coverage；exp -31..31、INT4/INT8、正负 ties/endpoints、32bit acc/bias、metadata、随机背压、3槽容量、reset flush、无背压精确3周期、连续流 II=1、最终队列守恒 |
| `v2_job_controller_completion_test` | M01完成/统计闭环 | 非空及全零job；连续关闭事件；同沿issue/retire；空尾tile；DRAIN所有权；last/status背压；错误门控已删除 |

量化器环境保持旧验证环境的 transaction→driver/monitor→scoreboard 组织方式，代码重新实现，不复制旧版本带专有声明的源码。其 scoreboard 只接受 monitor 观察到的 `valid && ready && !rst`；先核对输出再入队同周期输入，禁止零周期穿透被误认为正确。参考 RNE 使用绝对值除法、余数和偶数判定，与 RTL 的算术右移/guard/sticky 路径独立。

其他模块通过 `v2_unit_base` 复用 UVM 配置、复位、超时、断言、最终非空验证门控；模块自身保留清晰的事务和参考模型，便于后续扩充序列。当前 11 个单元在 `10ae72a` 上全部通过（33 次运行，seed 1/7/42）；测试仍保留非空检查门控，骨架或空转不会产生 PASS。

## 已发现的 spec / RTL 接口差异

基线：`172de8156c92b3b72e1dcca518e0ecc76b40d1f3`。

| 差异 | 影响 | 框架处理 |
| --- | --- | --- |
| `job_controller` 曾只有 27bit `tile_issued` payload、无 event valid | 无法区分非最终 tile 的事件与空闲 | **已关闭**：RTL 现为 `tile_issued_valid` + `tile_issued_payload`；`v2_job_controller_completion_test` 仍是测试侧显式门控，可改写为真实用例 |
| `bsc_frontend.lookup_bank` 曾被骨架正文反向驱动（端口本已声明 input） | issue 无法通过正式端口选择 ACTIVE bank | **已关闭**：已按 spec 消费该输入；测试在 bank ACTIVE 期间驱动 `lookup_bank/lookup_k` 并逐 K 对拍转发结果 |
| `result_reader.reader_empty` 曾只是内部 wire | spec 中公开完成电平无法在黑盒接口检查 | **已关闭**：现为输出端口，测试可直接验收 |
| `dsp_mac_array` 的 `m_bg`/`m_sign` slice 曾高位各少 1bit | 会漏最高 token 的 bit | **已关闭**：现为 `mac_payload[45 +: 2*P]` 等正确跨度，1,673,983 项检查通过 |
| `bsc_prepare_bank.release` 与语言关键字冲突 | 不同 HDL 前端无法编译 | 端口已改名 `release_i`；RTL、tb 绑定与 spec M04 同步，named-port 直接绑定无需转义 |
| `context` 为 SV 保留字 | RTL 与 tb 端口名需一致 | RTL 用 `context_o`/`context_i`、`tile_issued_valid`+`tile_issued_payload`；`tb_units.sv` 已按实际端口名绑定（RTL_GAPS G07） |

上表全部差异已关闭。`regress.py --suite units --seeds 1 7 42` 现为 33/33 通过，整机 `--suite system --seeds 1 7 42` 为 22/22 通过；覆盖率与工具限制见 [VALIDATION §9](VALIDATION.md)。
