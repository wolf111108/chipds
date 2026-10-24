# 参考模型 API 与适用边界

Python 模型位于 `sim_v2/models/reference.py`，只依赖标准库。它们遵守 spec v2，独立于 RTL 的 TODO 和已知位切片缺陷。SV oracle 在 UVM 中直接运行，Python oracle 用于规范自检、fixture 生成和跨路径排错；无 Python DPI runtime 依赖。

## 1. 快速使用整机模型

```python
from sim_v2.models import Profile, Command, QParam, ReferenceModel

model = ReferenceModel(Profile(p=2, c=16))
command = Command(job_id=7, m_count=2, n_count=3, k_count=2,
                  act_bits=8, weight_bits=8, out_bits=8)
activation = [[-1, 2], [3, -4]]
weight = [[4, -3, 1], [-2, 5, 3]]
model.store.load_image(activation, weight, [QParam(0, -1)] * 3,
                       act_bits=8, weight_bits=8)
result = model.run(command)
assert result['accumulators'] == [[-8, 13, 5], [20, -29, -9]]
assert [output.q for output in result['outputs']] == [-4, 6, 2, 10, -14, -4]
```

`load_image` 是 host 侧适配器，按固定 P/C/SEG_MAX stride 编码，初始化未使用字节。测试部分写、未初始化或毒值时，应直接调用 `store.load()`；其响应必须由 `accept_load_response()` 消费后才能继续，不能绕开 load 事务合同。`Command.pack/unpack` 与 `QParam.pack/unpack` 可生成规范的物理字段。

## 2. 全模块映射

| 规范模块 | Python API | 核心状态/返回 |
| --- | --- | --- |
| M00 整机 | `ReferenceModel.run(command)` | 合法性、dense acc、逐项 `QuantOutput`、issued/retired/skipped/output_count、BSC trace |
| M01 controller | `JobController.accept_command/step` | CHECK/START/RUN/DRAIN/EMIT/STATUS、计数、冻结status、取消 |
| M02 store | `OperandStore`、`ReadPort` | 四region字节镜像、初始化位图、load response、ACT/W独立预留 |
| M03 frontend | `Frontend`、`planned_tiles` | 候选request保持、两个bank、按tile_seq输出desc、idle |
| M04 prepare bank | `PrepareBank` | reserve/receive/step/accept_descriptor/lookup/release |
| M05 zero mask | `zero_mask` | normalized BG、masked sign、keep、exclusive rank、EDN |
| M06 address compact | `addr_compact` | 固定16槽升序地址表，尾槽0，EDN由keep解释 |
| M07 issue | `SparseIssue` | peek/accept_issue、最后一项后close、空desc关闭 |
| M08 join | `OperandJoin` | 四槽request预留、accept_weight乱序响应、peek/accept_mac按序 |
| M09 MAC array | `MacArray.step` | 三个影子槽、E1接受/E4退休、P×C精确累加、tag去重 |
| M10 reader | `ResultReader.peek/accept` | `(t,c)`游标、冻结acc/qparams、first/last/meta82、empty |
| M11 quantizer | `pot_quantize`、`QuantizerPipeline.step` | 独立RNE/sat及三段弹性流水、输入fire/已消费输出 |

数据类型包括 `TileMeta`、`Descriptor`、`IssuePack`、`WeightRequest`、`MacPack`、`QuantInput`、`QuantOutput`。输出 q 是带符号 Python 整数；与 wire 对比时使用 `q & 0xff`，Q4 的 -8…7 仍按 signed8 编码。

## 3. 独立性与周期语义

`dense_gemm` 直接计算原始 signed A×W，不读取 BSC 地址。`sparse_gemm` 独立生成 BG 系数和共享keep，返回每包的 `g/k/bg/sign/coefficient/contribution/sum_after`，与规范 walkthrough 的逐包轨迹比对。两条路径的最终 acc 必须一致。

`pot_quantize` 用整数商余数做 RNE；`scripts/gen_quant_vectors.py` 用 `Fraction` 的精确有理数舍入；SV math 包用绝对值除法与余数；实际 RTL 使用算术右移、guard/sticky/prefix OR。边界输入共同对拍，同时保留实现上的独立性。

`MacArray` 和 `QuantizerPipeline` 是明确的周期模型：调用一次 `step` 表示一个时钟沿，返回的是该沿真正退休/消费的旧项。输入在 E1 接受，量化结果在 E3 沿后有效，第一次可在 E4 沿消费。背压时重新呈现同一 `QuantInput`，仅在返回的 input_fire 为真时前进。reset 优先，取消槽内数据。

Frontend/bank/issue/join/reader 为事务状态模型，`peek/request` 不消费；消费与所有权迁移由 `accept_*`、`reserve/receive`、`close/release` 及各模块规定的 `step` 推进。这些模型不规定 FPGA RAM 或未来实现的所有插泡位置。`ReadPort` 另外提供固定两沿返回基线和响应容量预留。禁止把事务模型的 Python 调用次数当成 RTL latency。`Frontend` 和 `ResultReader` 按 job 构造，在 reset 或新 START 时重建实例。

`JobController` 是规范状态模型，显式传入 issue/retire/tile_issued/out/status 事件；成功关闭依赖所有tile关闭、pending=0、join_empty/pipe_empty/frontend_idle，再依赖最后out fire。`ReferenceModel.run` 只返回与工作量有关的统计；真实 busy_cycles/output_stall_cycles 由 UVM monitor 按 DUT 的实际时间线核算。

## 4. 错误与初始化

外部非法命令按规范返回 code 1/2/3/4，零输出，统一结果schema。QPARAM按活动通道顺序检查，首个错误立即返回，不再读取后续未初始化参数。内部协议错误（重复/未预留响应、错误tag、owner重用、容量越界、非法状态事件）抛出 `ProtocolError`，不能伪装成可恢复的外部状态码。

RAM reset 保留字节值、清除响应控制。初始化覆盖位图同时失效，用于落实“reset后软件重新保证初始化”的 host 合同；后续 job 需重新装载或通过明确的初始化保证流程。该位图属于验证模型，不代表 RTL 增加初始化存储硬件。

全设计参考在命令合法性确认后读取 A/W，检查符号图与 raw BG 一致，避免把错误图像静默解码为另一个合法任务。测试应使用明确的物理byte语义：W4高nibble可随机，数学值只来自低4bit；旧12bit完整weight必须经过有记录的迁移规则。
