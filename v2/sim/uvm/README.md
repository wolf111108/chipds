# 矩阵核 UVM 验证

从仓库根目录运行。VCS 使用内置的 UVM 1.2。Verilator 路径使用 Accellera IEEE UVM 2020.3.1，需支持 UVM 计时仿真、断言和 C++20 的新版 Verilator。开发验证使用 5.048 系列。

```bash
bash v2/scripts/run_uvm.sh 101 202 303
SIM=verilator UVM_HOME=/path/to/uvm-core-2020.3.1 bash v2/scripts/run_uvm.sh 101
P=8 C=256 K=768 PAIRS=6 bash v2/scripts/run_uvm.sh 101
```

默认配置 P4/C7/K17 同时覆盖 2×3 PE 的末列、一个完整的 16 个 K 窗口和一个短尾窗口。每个种子先在 PE 计算期间和输出反压期间分别复位。随后使用六组输入，包含全零、带符号边界值和随机数据。每组输入各选取四个 digit 平面，每个平面分别运行 dense 和 skip。同一平面沿 K 累加三个 tile，bank 顺序为 0 → 1 → 0，第三个 tile 长度为 1。测试在命令接收后改变 `digit_plane` 输入，用以检查硬件是否锁存命令。

记分板按时钟采样实际写入的 A/W、指数和命令，以整数除法提取所选平面的系数，独立计算该平面的部分和。它逐项核对原始 ACC32、按列指数缩放的 FP32、行列标记和 last。测试台从握手成功的输出中收集四份稀疏 ACC32，在核外分别乘 1、4、16、64 后相加，逐项与完整的 A8 × W4 点积比较。验证还检查每块的有效发射数、全零窗口的周期收益、反压稳定性及双 bank 的读写重叠。日志位于 `v2/build/uvm/<sim>/seed_<seed>.log`，通过时包含 `MATRIX_UVM_PASS` 和零 UVM 错误。可用 `BUILD_DIR` 改变输出目录，`JOBS` 控制 Verilator 编译并行度。

## 本地实测

P4/C7/K17，Verilator + IEEE UVM 2020.3.1，开启协议断言。三次均已运行计算和反压排出期间的复位场景。

| seed | 比对通过的结果字 | 输出反压拍 | 计算期间向另一 bank 写入的拍数 | UVM error / fatal |
| ---: | ---: | ---: | ---: | ---: |
| 101 | 1,344 | 600 | 523 | 0 / 0 |
| 202 | 1,344 | 601 | 604 | 0 / 0 |
| 303 | 1,344 | 598 | 668 | 0 / 0 |

三次全零输入的三块 K 长度为 17、9、1，每个平面的三块累计计算窗口均为 dense 54 拍、skip 19 拍。窗口从各块 compute 接受到 compute_done 被采样计算周期差，独立于排出阶段。VCS 入口已准备，UVM 1.2 和完整 DUT 通过静态展开；VCS 实际运行留给服务器。
