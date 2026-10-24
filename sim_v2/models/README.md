# Python 参考模型：M00–M11

本目录只依赖 Python 标准库。入口为 `from sim_v2.models import ...`，仓库根目录运行
`python3 sim_v2/run.py models`。实现依据 `docs/spec_v2/00`、`02`–`05`，不调用 DUT 输出生成期望结果。

## API 与对应合同

| 模块 | API | 检查内容与时间粒度 |
| --- | --- | --- |
| M00 | `ReferenceModel(profile).store` / `.run(command)` | 完整四 region 图像→命令校验→dense integer GEMM→量化结果与工作量统计。输出字典的成功/错误字段一致 |
| M01 | `JobController.accept_command()` / `.step()` | CHECK 逐通道检查、错误优先级、START、issue/retire 同沿统计、DRAIN、last fire、冻结 status。每次 step 一沿 |
| M02 | `OperandStore.load()` / `accept_load_response()` | 128bit 字节 strobe、同序单响应、越界无写入、禁止 busy 装载、固定 P/C/SEG_MAX stride |
| M02 | `read_activation()` / `read_weights()` / `read_qparam()` | 位精确图像解码，未初始化字节、符号/BG 不一致在整机运行时拒绝 |
| M02 | `request_activation()` / `request_weight()`；`act_port.step()` / `weight_port.step()` | 独立2/4个返回预留槽、最早两沿返回、背压期间不释放信用、reset取消在途响应 |
| M03 | `planned_tiles()`；`Frontend.request/accept_request/receive/step/descriptor/accept_descriptor/release` | 高BG→低BG、segment递增、尾部mask；候选请求稳定、双bank所有权、desc按序 |
| M04 | `PrepareBank.reserve/receive/step/accept_descriptor/lookup/release` | FREE→FETCH→DETECT→COMPACT→READY→ACTIVE；C1/C2/C3；tag与释放所有权 |
| M05 | `zero_mask()` | 一次取反、最低组补偿后的共享非零判定、BG/sign同时mask、exclusive rank |
| M06 | `addr_compact()` | 地址0合法、有效地址严格递增、剩余16槽清0；可检查rank一致性 |
| M07 | `SparseIssue.accept_descriptor/peek/accept_issue/close` | 仅接受推进cursor、EDN=0闭合、每个desc恰一次release/tile_issued |
| M08 | `OperandJoin.request/accept_issue/accept_weight/peek/accept_mac` | request/issue原子预留、4槽、req_id复用保护、响应乱序/输出保序、非活动通道清0 |
| M09 | `MacArray.step()` | 三槽影子流水、E1接受/E4退休、气泡排空、padding mask、signed W4低nibble、32bit范围 |
| M10 | `ResultReader.peek/accept` | token-major顺序；qin fire推进；acc、通道参数与82bit meta配对；单元素first+last |
| M11 | `pot_quantize()` | signed33加bias、整数除法ties-to-even、完整signed64缩放、先舍入后饱和 |
| M11 | `QuantizerPipeline.step()` | 精确三槽弹性valid/ready递推；E3沿后输出有效，最早E4消费；reset丢弃在途 |

`Profile(p=8,c=256)` 是默认生产 profile；`Profile(2,16)` 是快速验证 profile。
`Command.pack/unpack` 与128bit命令位段一致；`QParam.pack/unpack` 使用32+7+25布局。
非法主机命令返回外部错误码1–4；重复响应、非法状态事件、无初始化读取、越界内部tag等
验证协议违例抛出 `ProtocolError`，不会伪装成成功或外部可恢复错误。

### 整机最小示例

```python
from sim_v2.models import Profile, Command, QParam, ReferenceModel

model = ReferenceModel(Profile(2, 16))
model.store.load_image([[0, -1, 5, -8], [0, 3, -2, 4]],
                       [[9, -2], [2, -3], [-4, 1], [1, -2]],
                       [QParam(2, -2), QParam(-1, -1)], act_bits=4)
result = model.run(Command(job_id=7, m_count=2, n_count=2,
                           k_count=4, act_bits=4))
assert result["accumulators"] == [[-30, 24], [18, -19]]
assert [item.q for item in result["outputs"]] == [-7, 12, 5, -10]
assert (result["issued_packs"], result["skipped_packs"]) == (5, 3)
```

`load_image` 是host测试便利函数，使用真实load语义写完整固定stride图像并初始化padding为0。
它不表示生产软件必须每次重写全图。逐字节初始化监视器允许未reset前复用已有图像；
reset保留RAM字节，清除初始化有效标记，要求软件重新保证将读取的数据已初始化。

## 独立性与覆盖

`dense_gemm` 直接计算整数点积，不调用BG分解。`sparse_gemm` 单独按sign-aware BG重建并生成
每个包的贡献与累加轨迹。整机同时对拍这两条路径。量化模型用整数商/余数做RNE，测试用
Python `Fraction` 的精确有理数舍入作第二oracle；SV/RTL的guard/sticky实现没有复制进本模型。

`tests/test_models.py` 覆盖规范的17个量化边界、walkthrough全部逐包trace、全部63个exponent、
65,536种keep、全部5,456个合法activation值的M05重建、所有activation/weight模式、skip开/关、
K跨16边界、全零job、2048个结果。状态测试另外检查bank/tag/信用/乱序/背压/reset/最后输出。
组合测试把store→frontend→issue→join→array→reader→quantizer→controller真实模型API串接，
注入随机气泡和背压，与独立dense结果比较；包含正常、skip关闭、全零三条路径。

## 使用边界

- Python通过证明模型及已覆盖合同自洽，不能替代UVM对DUT的动态验证。
- `ReferenceModel.run()` 返回事务级结果，不预测`busy_cycles`或`output_stall_cycles`；统计须由
  观察实际fire的controller模型或SV monitor检查。错误返回也有零值`retired_packs/output_count`
  和空`accumulators/trace`，便于共用scoreboard。
- bank与MAC/量化的局部阶段有明确step；frontend/issue/join/reader为事务级语义API。
  组合测试刻意不声明整个设计的逐周期最优调度。全局cycle契约由UVM时序检查负责。
- `Frontend`、`ResultReader` 按job构造；reset或新START时重建实例。组合链检查事务与
  数学一致性，整机实际busy周期仍由RTL monitor观察并核对。
- `ReadPort` baseline返回保序；`OperandJoin`独立测试覆盖协议允许的乱序权重响应。
- Store在响应入队时快照数据，用于检查隔离与返回信用；此后busy期间host写入由调用者
  `enabled=False`或系统仲裁阻止。它不模拟BRAM电气行为或FPGA资源。
- `legacy_io_bridge`还没有定义可独立验证的完整v2合同；这里覆盖M00–M11，不推测兼容wrapper语义。
