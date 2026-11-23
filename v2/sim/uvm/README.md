# 矩阵核 UVM 验证

从仓库根目录运行。VCS 使用内置的 UVM 1.2。Verilator 路径使用 Accellera IEEE UVM 2020.3.1，需支持 UVM 计时仿真、断言和 C++20 的新版 Verilator。开发验证使用 5.048 系列。

```bash
bash v2/scripts/run_uvm.sh 101 202 303
SIM=verilator UVM_HOME=/path/to/uvm-core-2020.3.1 bash v2/scripts/run_uvm.sh 101
P=8 C=256 K=768 PAIRS=6 bash v2/scripts/run_uvm.sh 101
```

默认几何为 P4/C7/K17，覆盖 2×3 PE 的末列和非二次幂地址。每个 seed 先在 PE 计算中、以及排出反压中分别复位，然后在同一组输入上各完成 dense 和 skip 两次矩阵乘。每次累加三个 K tile，按 bank 0 → 1 → 0 调度。三组 K 长度含满深度和 K=1。默认六对输入包含全零、有符号边界和随机数。

记分板按时钟沿采集 A/W 实际写口、配置与计算命令，独立执行有符号整数 GEMM 并核对每个 ACC32、FP32、行列标记和 last。它还检查每个 tile 的有效发射数、全零跳过节省的计算周期、反压稳定性及装载与计算的实际重叠。各 seed 的日志位于 `v2/build/uvm/<sim>/seed_<seed>.log`，成功时包含 `MATRIX_UVM_PASS` 和零 UVM 错误。可用 `BUILD_DIR` 改变输出目录，`JOBS` 控制 Verilator 编译并行度。

## 本地实测

P4/C7/K17，Verilator + IEEE UVM 2020.3.1，开启协议断言。三次均已运行计算和反压排出期间的复位场景。

| seed | 比对通过的结果字 | 输出反压拍 | 计算期间向另一 bank 写入的拍数 | UVM error / fatal |
| ---: | ---: | ---: | ---: | ---: |
| 101 | 336 | 172 | 154 | 0 / 0 |
| 202 | 336 | 184 | 162 | 0 / 0 |
| 303 | 336 | 166 | 136 | 0 / 0 |

三次全零输入的三块 K 长度为 17、9、1，累计计算窗口均为 dense 135 拍、skip 42 拍。窗口从各块 compute 接受到 compute_done 被采样计算周期差，独立于排出阶段。VCS 入口已准备，UVM 1.2 和完整 DUT 通过静态展开；VCS 实际运行留给服务器。
