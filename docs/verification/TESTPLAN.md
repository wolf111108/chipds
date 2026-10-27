# 测试点、检查器与验收条件

本计划区分已实现检查器与实际执行覆盖。本次实测范围见 [VALIDATION](VALIDATION.md)；未实现 RTL 上的 UVM case 不能计为通过，也没有覆盖率百分比的推断值。

## 1. M00 整机

| 测试 ID | UVM_TESTNAME | 激励/检查点 | 退出条件 |
| --- | --- | --- | --- |
| SYS-01 | `v2_system_smoke_test` | 4 个 job：单元素、K 尾段、全零贡献、skip off；非零坐标；逐结果 dense oracle | 4 个正确 status、全部输出匹配、无 outstanding |
| SYS-02 | `v2_system_modes_test` | ACT4/6/8/10/12 × W4/W8 × Q4/Q8 × skip on/off，40 个 job | 全交叉模式数值与 sparse 计数一致 |
| SYS-03 | `v2_system_random_test` | 可指定 job 数、seed；K=1/15/16/17/767/768；随机 M/N/A/W；指数极值；padding 毒值 | 每个接受任务恰好一次完成；输出数量、顺序、数据、meta 正确 |
| SYS-04 | `v2_system_backpressure_test` | sink 高概率有界停顿，最后空段、合法零贡献、部分字节装载 | 全 payload 保持；不重复出数、不提前完成 |
| SYS-05 | `v2_system_negative_test` | 四 region 越界/零 strobe；版本/reserved/shape/坐标/mode/指数/QPARAM reserved 错误及优先级 | 13 个状态正确，非法 job 零输出；后续合法 job 可恢复 |
| SYS-06 | `v2_system_reset_test` | 命令接受后、output 阻塞、status 阻塞三处 reset；之后新 job | 3 个取消 + 1 个成功，旧结果/状态不泄漏 |
| SYS-07 | `v2_system_arbitration_test` | load 与 cmd 同时有效，load response 尚未消费 | load 优先；响应交付后才允许命令执行 |
| ORA-01 | `v2_system_model_selftest` | 独立整数 ties/64bit 极值与已知小矩阵图像 | 只报告 MODEL_PASS，不报告 RTL_PASS |

整机 scoreboard 在状态创建时比较 frozen busy_cycles、output_stall_cycles、issued/retired/skipped/output_count，输出最后一项尚未 fire 时出现成功 status 也报错。状态背压期间 context/计数保持不变。对重复 job_id 使用本地任务生命周期划分，不依赖 job_id 永不复用的额外假设。

## 2. M01–M11 单元

| 测试 ID | 模块 | 数值/数据结构 | 协议/边界 |
| --- | --- | --- | --- |
| CTL-01 | job_controller | 错误码优先级、非活动 QPARAM 忽略、错误任务计数为零 | IDLE load优先、load_idle门控、START仅一拍、context/status保持、RUN reset |
| CTL-02 | job_controller | pending、issued/retired/skipped、最终成功关闭 | Python spec 模型覆盖；真实 RTL 缺 tile_issued_valid，独立 completion test 明确失败 |
| MEM-01 | operand_store | 四 region 固定stride、QPARAM双通道布局、字节strobe/零strobe/越界不写 | load_rsp 保持、load_idle、运行期拒写 |
| MEM-02 | operand_store | ACT tag/BG/sign、完整 weight 行及请求身份 | ACT两槽/W四槽预留、两读口独立背压、重复响应、reset只清控制 |
| FRT-01 | bsc_frontend | 高BG→低BG、seg递增、seq/final/k_mask、空中间/最终tile | 候选request保持、两个bank所有权、有序desc、ACTIVE期间按公共`lookup_bank/lookup_k`对拍、最后release后idle |
| BNK-01 | bsc_prepare_bank | normalized BG、mask sign、keep/rank/EDN/address与lookup一致 | reserve→FETCH→准备→READY→ACTIVE→release；desc背压、FETCH reset |
| ZER-01 | bsc_zero_mask | 每lane对照、负数raw=11最低组补偿、非最低组全零贡献 | token/K padding同时清BG和sign；skip关闭仅改变keep |
| CMP-01 | bsc_addr_compact | 严格递增有效地址、地址0合法、尾槽清零 | 默认定向/随机1024；`--plusarg N_MASKS=65536`穷举全部掩码 |
| ISS-01 | sparse_issue | EDN=0/1/4/15/16、当前bank/K lookup、tag/BG顺序 | 只随issue fire推进、背压保持、每desc恰一次release/close、最终空段 |
| JON-01 | operand_join | issue/w_req标签、slot ID、乱序W响应、有序MAC、通道屏蔽 | valid不依赖ready、四槽满载、head阻塞、slot不提前重用、reset取消 |
| MAC-01 | dsp_mac_array | 每token/channel标量乘积、W4高nibble忽略、g0..5补偿/位权、sum布局 | E1/E4退休标签、气泡继续推进、排空、START清零、RUN/DRAIN接收边界 |
| RDR-01 | result_reader | acc/bias/e/meta逐项关联、first/last/global coordinates、token-major | EMIT前无数据、qin背压保持、只按fire推进、M*N之后无多余输出 |
| QNT-01 | pot_quantizer | 指数-31..31、Q4/Q8、正负tie/饱和边界、32bit acc+bias极值、meta82 | 三槽弹性容量、精确无背压三周期、II=1、输入/输出保持、reset取消、最终守恒 |

单位 UVM 使用 `v2_<module>_test` 选择，完整逐 case 说明在 [units/README](UNIT_TESTS.md)。M03 `lookup_bank` 已按 spec 作为输入消费并在单元测试中覆盖；M10 `reader_empty` 缺端口仍限制其公开接口覆盖，不能通过 DUT 层次访问绕过。其余已知阻塞见 [RTL_GAPS](INTERFACE_HISTORY.md)。

## 3. 独立模型检查

Python 参考模型测试采用数学例子、规范 JSON、完整单值 BG 分解和不同数学路径交叉校验。dense GEMM 不读取 sparse 地址或 DSP 打包结果；sparse GEMM 单独重建位权和，从而能发现 shared-keep 或补偿错误。PoT 的整数商余数结果与 `Fraction` 的精确有理数舍入及原规范向量交叉核对。

模型状态检查覆盖 bank 所有权、tag 匹配、响应重复/未预留、join 四槽和 head 阻塞、MAC 三级退休、reader 输出顺序、quantizer 弹性流水及 controller 完成事件。状态模型是可执行规范；只有明确标注为周期模型的部分才规定固定延迟，其余允许 RTL 按协议采用不同实现延迟。

## 4. 可移植 RTL 和检查器自身

`run.py quant` 每 seed 生成 22,257 组输入：17 条规范向量、12×12 组 acc/bias 边界 × 63 个指数 × 2 种输出格式、4,096 组随机输入。SV 整机数学 oracle 先与 Fraction golden 全量比较，再对实际 `pot_quantizer` 的输出逐项对拍。reset 取消项单独计数，不当成正常输出；其余值和全部82bit metadata准确匹配。

`--check-checker` 故意损坏第一条期望值，要求仿真非零退出且出现该条 mismatch。runner 还测试“无marker”“无summary”“非零error/fatal”“前一次错误被后一次零summary掩盖”“模型PASS冒充RTL PASS”“失败重跑误用旧PASS receipt”等失败路径。测试通过以失败判定链可靠为前提。

原 `tests/dsp` 同一入口保留 packing 数学穷举、标量乘法、CE/clear/valid/累加和32组dense小矩阵对拍。指定 `UNISIM_DIR` 时可额外使用用户已有 AMD/Xilinx 功能库；本次未把该可选路径列为已运行。

## 5. 回归与关闭条件

```bash
python3 sim_v2/scripts/regress.py --suite portable --seeds 1 7 42
python3 sim_v2/scripts/regress.py --suite units --sim vcs --seeds 1 7 42
python3 sim_v2/scripts/regress.py --suite system --sim vcs --seeds 1 7 42 --jobs 20
python3 sim_v2/run.py uvm --target units --test v2_bsc_addr_compact_test --plusarg N_MASKS=65536
```

源码修改后先运行相关 unit，涉及包布局或完成协议时再跑整机；改变 DSP packing 时额外运行原穷举。覆盖率由实际 UVM covergroup 与仿真器数据库采集，不把上述静态测试清单换算成覆盖百分比。当前没有制定“仅若干随机seed即为签核”的替代规则。

核心单时钟，不在本轮增加未定义的 CDC 约束。`legacy_io_bridge` 仅有 clk/rst，数据口、转换与缓冲协议尚未定义，记录为可选板级规格阻塞；不能为它编造有效的功能参考模型。后续接口明确后另建独立 bridge/CDC agent、断言和测试。
