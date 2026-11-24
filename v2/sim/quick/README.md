# 快速验证与性能采样

依赖 Python 3.8+、Icarus Verilog 和 vvp。可用 `--sim verilator` 改用支持 `--binary --timing` 的 Verilator 5 与 C++ 编译器；有 Synopsys VCS 时可用 `--sim vcs`，编译参数为 `+define+`、`-Mdir=<dir>` 和显式 `-top`。命令从仓库根目录执行。

```bash
bash v2/scripts/run_quick.sh --p 2 --c 7 --k 17 --last-k 3 --check-all-planes --out build/v2-small
bash v2/scripts/run_quick.sh --sim verilator --p 8 --c 256 --k 768 --tiles 2 --pattern half --check-all-planes --out build/v2-full
bash v2/scripts/run_quick.sh --sim vcs --p 8 --c 256 --k 768 --tiles 2 --pattern half --out build/v2-vcs
bash v2/scripts/run_quick.sh --p 2 --c 1 --k 1 --pattern zero --out build/v2-empty
```

每轮先分别验证打包 PE 和 FP32 转换，再将同一批 SRAM 数据用于三个整核测试。数据来自带种子的生成器，单平面期望值由所选平面有符号系数与 W4 直接相乘并沿 K 归约，FP32 通过 Python `struct.pack(">f", ...)` 舍入。三次分别测稀疏模式、关闭跳过、稀疏模式加输出背压。校验每个坐标、原始 ACC32、FP32 位模式、末拍标志、每块的发射数，以及背压期间输出稳定性。默认包含三个 K 块，第三块回到第一块使用的 SRAM bank。

- `mixed` 含全零行、小整数、A8 极值和随机输入。`half` 对每个平面独立选择恰好 ⌊K/2⌋ 个有效 K 位置，再生成同时满足四组掩码的 A8。`zero` 让所有激活为零。
- `--plane 0…3` 选择本次采样的平面，默认为 0。`--check-all-planes` 另行运行四个单平面命令序列，在测试台外按 1、4、16、64 加权重建 ACC，并与直接 A8×W4 点积比较。同一检查也采样叠加平面位权后的 FP32 输出，统计可精确求和的坐标。
- `--k` 指定常规块长度及综合参数 K_MAX。`--last-k` 可让末块缩短。`--tiles` 指定归约到同一 ACC 的块数。
- `metrics.json` 包含输入及期望值的 SHA256、每块的 K、有效字节数、发射数、读写重叠时长，以及各模式的完整周期记录。仿真原始日志保存在同一输出目录，重跑相同目录会替换结果。
- 每块的 `compute_cycles` 为接收 compute 的边沿至采样 compute_done 的边沿差。compute_done 可与下一条命令握手。`load_cycles` 为该块两个 SRAM 口同时写的拍数。`load_overlap_cycles` 为其中落在先前计算区间 `[compute_start,compute_done)` 的写入拍数。
- `drain_cycles` 为 drain 握手至采样 drain_done 的边沿差，`last_out` 单列最后一个结果被接收的边沿。`end_to_end_cycles` 计首个操作数写入至 drain_done 两端在内的时钟边沿数。列指数在计时区间之前初始化，测试还在排出边界更新第 0 列以校验首个结果的指数。字节统计只计 FP32 输出和实际 A8/W4 行，对奇数列的 W4 在每行补齐至整字节。

同一套整核检查也支持厂商 DSP48E1 模型。Icarus 或 VCS 运行时指定 `--unisim-src "$XILINX_VIVADO/data/verilog/src"`，脚本将在测试台的同步复位区间内释放器件 GSR；VCS 下 `glbl` 作为第二顶层。全尺寸性能采样建议使用 `--sim verilator` 和默认行为模型。

## 通道优先的向量排出

```bash
python3 v2/sim/quick/row_profile.py --p 8 --c 256 --lanes 32 --k 17 --tiles 2 --last-k 3 --out build/v2-row32
python3 v2/sim/quick/row_profile.py --p 4 --c 10 --lanes 4 --k 17 --out build/v2-row-tail
```

第一组检查每路连续 8 个通道的 ACC32、逐通道反量化 FP32、输出顺序和反压。第二组覆盖末路仅有一个有效通道的情形。4 路的首组通道为 0、3、6、9，后三个 token 依次从同样四列读出。下一组选择 1、4、7，lane 3 的掩码清零。该测试的 `metrics.json` 记录向量传输次数和排出周期。

更细的前端数据检查见 `v2/sim/unit/run_frontend.sh`，DSP48E1 厂商模型对照见 `v2/sim/unit/run_pe.py --help`。
