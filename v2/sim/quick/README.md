# 快速验证与性能采样

依赖 Python 3.8+、Icarus Verilog 和 vvp。可用 `--sim verilator` 改用支持 `--binary --timing` 的 Verilator 5 与 C++ 编译器。命令从仓库根目录执行。

```bash
v2/scripts/run_quick.sh --p 2 --c 7 --k 17 --last-k 3 --out build/v2-small
v2/scripts/run_quick.sh --p 8 --c 256 --k 768 --tiles 2 --pattern half --out build/v2-full
v2/scripts/run_quick.sh --p 2 --c 1 --k 1 --pattern zero --out build/v2-empty
```

每轮先分别验证打包 PE 和 FP32 转换，再将同一批 SRAM 数据用于三个整核测试。数据来自带种子的生成器，期望值来自直接的有符号矩阵乘法及 Python `struct.pack(">f", ...)`。三次分别测稀疏模式、关闭跳过、稀疏模式加输出背压。校验每个坐标、原始 ACC32、FP32 位模式、末拍标志、每块的发射数，以及背压期间输出稳定性。默认包含三个 K 块，第三块回到第一块使用的 SRAM bank。

- `mixed` 含全零行、小整数、A8 极值和随机输入。`half` 在每个 tile 的 4K 个共享位组中随机选择恰好 2K 个保留，再生成满足指定掩码的原始 A8。`zero` 让所有激活为零。
- `--k` 指定常规块长度及综合参数 K_MAX。`--last-k` 可让末块缩短。`--tiles` 指定归约到同一 ACC 的块数。
- `metrics.json` 包含输入及期望值的 SHA256、每块的 K、有效字节数、发射数、读写重叠时长，以及各模式的完整周期记录。仿真原始日志保存在同一输出目录，重跑相同目录会替换结果。
- 每块的 `compute_cycles` 为接收 compute 的边沿至采样 compute_done 的边沿差。compute_done 可与下一条命令握手。`load_cycles` 为该块两个 SRAM 口同时写的拍数。`load_overlap_cycles` 为其中落在先前计算区间 `[compute_start,compute_done)` 的写入拍数。
- `drain_cycles` 为 drain 握手至采样 drain_done 的边沿差，`last_out` 单列最后一个结果被接收的边沿。`end_to_end_cycles` 计首个操作数写入至 drain_done 两端在内的时钟边沿数。所有列指数预先装入，初始化时间在此计数区间之前。字节统计只计 FP32 输出和实际 A8/W4 行，对奇数列的 W4 在每行补齐至整字节。

同一套整核检查也支持厂商 DSP48E1 模型。Icarus 运行时指定 `--unisim-src "$XILINX_VIVADO/data/verilog/src"`，脚本将在测试台的同步复位区间内释放器件 GSR。全尺寸性能采样建议使用 `--sim verilator` 和默认行为模型。

更细的前端数据检查见 `v2/sim/unit/run_frontend.sh`，DSP48E1 厂商模型对照见 `v2/sim/unit/run_pe.py --help`。
