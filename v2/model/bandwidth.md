# 基于 RTL 计数的外部带宽估算

`bandwidth.py` 读取 直连 tile 写口的 quick 回归写出的 `metrics.json`，估算该入口的外部传输。共享 BRAM 的填充、驻留复用及其 tile 搬运器有各自的传输周期。一个样本对应一个 P×C 输出块，允许各 K 分块有各自的长度和计算周期。以下命令在仓库根目录运行。

```sh
python3 v2/model/bandwidth.py path/to/metrics.json --bandwidth 384
python3 v2/model/bandwidth.py path/to/metrics.json --bandwidth 128 --mode skip --json
python3 v2/model/test_bandwidth.py
```

结果表同时给出 dense 和 skip 的两种装载条件。每个分块传入 A8 与 W4 原始数据，共 K × (P + ⌈C/2⌉) 字节。两条 SRAM 写口共用带宽预算 B。一个 K 地址写入 P 个激活和 C 个权重，片上稀疏检测能省下的周期已计入各块实测的 `compute_cycles`。

| 装载条件 | 每块装载占用周期 | 条件 |
| --- | --- | --- |
| `ideal` | ⌈块字节 / B⌉ | 外围有足够宽的入口，可按外部带宽写入 |
| `native` | max(K, ⌈块字节 / B⌉) | 现有独立 A、W 写口各自每拍最多写一个 K 地址 |

两种条件均假设有效载荷可连续打包，外围有行缓冲，未计入突发启动延迟、仲裁、刷新及跨时钟开销。每块独立向上取整，所有数据均需从外部装入。按顺序向两个 bank 交替装载；同一时刻只装一个块。下一块就绪且计算核空闲时即可计算。bank 的上一次计算结束后即可复用。首块预填计入总周期。指数配置假设预先写好。

最后一个分块计算结束后，排出耗时取该模式的实测 `drain_cycles`。本例假设外围先收齐整个 FP32 结果，再从输出缓冲按同一带宽写回 4PC 字节。`drain_end` 给出核的完成时刻，`writeback` 是额外外部写回，`total_cycles` 是二者相加。零点为首次装载开始，各区间使用左闭右开计数。单平面样本中，MAC/cycle 按 P×C×ΣK 个逻辑 digit 乘加除以该平面总周期计算。完整 A8 的吞吐还需计入其余三个平面的计算及重建。

例如 P8/C256/K768 的单块输入为 104448 B。384 B/cycle 下传输需 272 拍，当前双写口至少占 768 拍；2048 个 FP32 输出的集中写回占 22 拍。这些为装载与传输模型值。计算和排出周期取自相应配置的 RTL 实测。目标样本的 native 模型给出 dense/skip 的 drain_end 为 4,378/3,985 拍，RTL 对应边沿差为 4,378/3,986 拍。测试台在首块开始计算的下一拍才开始写第二块，模型允许同拍启动；稀疏模式下这一个装载周期会影响总延迟。

可用下面这一组小算例核对模型与 RTL 的时间边界。

```sh
bash v2/scripts/run_quick.sh --out build/v2-model-check --p 2 --c 7 --k 17 --tiles 3 --last-k 3
python3 v2/model/bandwidth.py build/v2-model-check/metrics.json
```

此配置默认 seed 20261123、平面 0、mixed 输入。384 B/cycle 下，从首次装载边沿计至 `drain_done`，native 得到 dense 103 拍和 skip 95 拍，与 RTL 的 `drain_done - tiles[0].load_start` 一致。随后写回 56 B 结果再占一拍。quick 的 `end_to_end_cycles` 对首尾边沿均计数，比上述边沿差多一。
