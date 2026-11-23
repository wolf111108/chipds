# 双缓冲稀疏矩阵乘法核心

`v2_gemm_core` 计算一个 P×C 的输出块。外围向两组片上 SRAM 轮流写入 A8 和 W4，发 `compute` 执行一个 K tile。多个 tile 可连续累加到同一组 ACC32。最后发 `drain`，按行得到 FP32 反量化结果和原始 ACC32。DDR、指令获取、分块调度与矩阵边界裁剪由外围负责。

[修改方案与原 RTL 对照](docs/PLAN.md) · [接口、数值和调用顺序](docs/INTERFACE.md) · [快速仿真](sim/quick/README.md) · [UVM](sim/uvm/README.md) · [布局布线](impl/README.md) · [带宽模型](model/bandwidth.md)

## 一个可复现的测量

P=8、C=256，以两个 K=768 的 tile 连续归约，整体计算 `[8,1536] × [1536,256]`。每块恰好一半共享二位组为零。两种模式使用同一组 A/W 和列指数，逐项核对 2,048 个 ACC32 及对应 FP32 位模式。下表 RTL 部分取自 Verilator 5.032，输出一直可接收。种子 20261123，配置预先完成。

| 指标 | 关闭跳过 | 开启跳过 |
| --- | ---: | ---: |
| 每块 PE 发射次数 | 3,072 / 3,072 | 1,536 / 1,536 |
| 每块 compute 至 compute_done（拍） | 3,081 / 3,081 | 1,602 / 1,585 |
| **两个计算窗口合计（拍）** | **6,162** | **3,187** |
| 第二块装载与第一块计算重叠（拍） | 768 / 768 | 768 / 768 |
| 全块 drain 至 drain_done（拍） | 2,056 | 2,056 |
| 首次 SRAM 写入至 drain_done（含两端，拍） | 8,987 | 6,012 |
| 384 B/cycle 模型，现有 SRAM 写口，含集中写回（拍） | 9,008 | 6,033 |

两个计算窗口合计加速 **1.933×**。两个稀疏 tile 的发射数相同，第一个含 57 个全零 K 行，第二个含 40 个；每个这样的 K 仍需占一拍扫描，所以相差 17 拍。排出端稳态每拍接收一个结果；在另一次主动施加 1,758 拍反压的测试中，排出耗时增至 3,814 拍，2,048 项结果全部匹配。

每个输入 tile 共 104,448 B。按 384 B/cycle 传输只需 272 拍，当前 A/W 两个写口合计每拍最多写 8 + 256/2 = 136 B，实测写满需 768 拍。模型将首块装载、交替复用两 bank、实测计算和排出串接，最后再加 8,192 B FP32 的 22 拍集中写回。由此得到表中 9,008 / 6,033 拍（1.493×）。若外围另有足以吃满 384 B/cycle 的片上写入口，模型给出 8,512 / 5,537 拍。报告所用输入为合成样本，应用吞吐率需另取真实模型的 A/W 与 K 分布进行评估。

[小阵列原始计数](docs/evidence/small_metrics.json) · [P8/C256 两块原始计数与输入哈希](docs/evidence/full_metrics.json)

## 在服务器复现

在 chipds 仓库根目录执行。快速回归需要 Python 3 和 Icarus Verilog（含 vvp），也可选 Verilator。

```bash
# 小阵列端到端；包含 PE 与反量化单元测试
bash v2/scripts/run_quick.sh --p 2 --c 7 --k 17 --last-k 3 --out build/v2-small
# 目标阵列，两个 K 块，输出三种模式的周期、数据指纹与对照结果
bash v2/scripts/run_quick.sh --sim verilator --p 8 --c 256 --k 768 --tiles 2 \
  --pattern half --out build/v2-full
python3 v2/model/bandwidth.py build/v2-full/metrics.json --bandwidth 384
# 前端逐发射检查与 Xilinx DSP48E1 原语检查（先设置 Vivado 环境）
bash v2/sim/unit/run_frontend.sh
python3 v2/sim/unit/run_pe.py --unisim-src "$XILINX_VIVADO/data/verilog/src"
```

```bash
# UVM 1.2，VCS，P4/C7/K17，3 个种子，可用 P/C/K/PAIRS 指定规模
bash v2/scripts/run_uvm.sh 101 202 303
# VC709，Vivado 2018.3，先测小阵列，再测 P8/C256
bash v2/scripts/run_route.sh build/v2-route-small 2 16 64 5.0
bash v2/scripts/run_route.sh build/v2-route-full  8 256 768 5.0
```

[验证记录](docs/VERIFICATION.md)标明使用的工具及范围。目标器件为 `xc7vx690tffg1761-2`。5 ns 是约束目标。实际资源见 `routed_util.rpt`，完整布线后的 setup/hold 及路由计数见 `summary.csv`。
