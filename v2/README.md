# 3 MiB 片上缓冲与 digit 平面稀疏 GEMM

`v2_buffered_gemm` 是 VC709 的带缓冲顶层，默认 P=8、C=256、K_MAX=768。3 MiB 逻辑容量包括 2,868 KiB 共享 BRAM、12 KiB IA 双缓冲和 192 KiB W4 双缓冲。主机通过 128 位写口一次装入多个 tile，随后用独立的 IA、权重基址选择要计算的 tile。一次装载可只更新 IA，或只更新权重。共享缓冲的地址布局、bank 仲裁和 SmolVLA 调度示例见[接口说明](docs/INTERFACE.md#共享缓冲顶层)。

`v2_gemm_core` 每次 compute 计算一个二位 digit 平面的 P×C 部分和。外部按 K 写入完整 A8/W4 行，命令 `digit_plane[1:0]` 选择 0…3 中的一个平面。前端按每 16 个 K 建立共享有效掩码，依次选出有效 K，以其绝对地址读取权重 SRAM 并送入 PE。全零窗口在稀疏模式中产生零次权重读和零次 PE 发射；最后窗口屏蔽超过 k_last 的位置。

**32 路配置**（`ROW_DRAIN_LANES=32`）支持核内位权累加。一次写入 A8/W4，每个平面发一个 compute，依次令 `weight_code=0,1,2,3` 得到完整整数点积，最后统一反量化。P8/C256 时，每路负责连续 8 个输出通道，例如 lane 16 负责 128 至 135。每路锁存当前通道的指数，按 token 7 至 0 接收完该通道的 8 个 ACC，再切换到相邻通道。每次输入握手让当前 32 列各下移一格，一个 tile 共传输 64 个向量。输出坐标、有效掩码与背压语义见[接口说明](docs/INTERFACE.md#32-路位权累加与通道优先排出)。

原标量配置（默认参数 0）下，同一平面可跨 K tile 续加。drain 提供未计入 digit 位权的 ACC32 和逐列 PoT 反量化的 FP32。外围可配置平面指数 a+w+2g，让 FP32 表示该平面对完整点积的贡献，再在核外合并各平面。整数全精度对照、浮点舍入边界及配置示例见 [接口合同](docs/INTERFACE.md)。

[修改方案](docs/PLAN.md) · [快速仿真](sim/quick/README.md) · [Phase P 真实输入回放](sim/phasep/README.md) · [UVM](sim/uvm/README.md) · [布局布线](impl/README.md) · [带宽模型](model/bandwidth.md)

Vivado 2018.3 的 P8/C256/K768 缓冲系统（`980bd0e`）全部布通，占用 749.5 个 BRAM tile。5 ns 约束下，最差输入 setup / hold 为 −0.146 / −0.489 ns。本轮描述符修复的回归结果与实现入口见[验证记录](docs/VERIFICATION.md)。

## 计算核直连写口的 RTL 周期

P8/C256、两个 K=768 的 tile，输入为同一组合成 A8/W4，所选平面 g=0 在每块恰好保留 384 个 K。以下是单平面运行的 Verilator 行为仿真，输出端一直可接收。

| 指标 | 稠密发射 | 稀疏发射 |
|---|---:|---:|
| 每块发射的 K 地址数 | 768 | 384 |
| 每块 compute 至 compute_done（拍） | 777 | 393 |
| 两块计算时间合计（拍） | 1,554 | 786 |
| 第二块装载与第一块计算重叠（拍） | 768 | 392 |
| 2,048 个结果的 drain（拍） | 2,056 | 2,056 |
| 首次 SRAM 写入至 drain_done（含两端，拍） | 4,379 | 3,987 |

计算窗口加速 1.98×，计入输入装载和排出后为 1.10×。每块输入 104,448 B，原始 A/W 写口合计每拍 136 B，连续装满需要 768 拍。稀疏执行缩短到 393 拍后，第二块的装载开始限制整体速度。每个数字均对应一个选定平面；四平面的外部重建单独验证。

[小阵列原始计数](docs/evidence/small_metrics.json) · [目标规模原始计数和输入哈希](docs/evidence/full_metrics.json)

## Phase P 连续回放

在保存 Phase P trace 的机器上运行回放，可测量真实 A8/W4 在双缓冲调度下的周期。

```bash
bash v2/scripts/run_phasep.sh smoke --architecture row32 --sim vcs
bash v2/scripts/run_phasep.sh full --architecture row32 --sim vcs
# 以同一 trace 为起点，生成约 50% 共享 BG 跳过率的派生输入
bash v2/scripts/run_phasep.sh full --architecture row32 --sim vcs --target-bg-sparsity 0.50 --seed 42
```

Phase P 回放默认采用 row32，对全部选定 tile 连续仿真，dense 和 skip 各运行一次。第一块从 bank 0 冷启动，计算期间可向另一 bank 装载下一块。同一块的四个 digit 平面共用一次装载。计时从第一次写本地 SRAM 持续到末块排空完成，包含首块预装、实际重叠和末块 drain。`--schedule serialized` 可复现早期逐 tile 独立运行的结果。逐块计数、对照命令和测量边界见 [Phase P 回放说明](sim/phasep/README.md)。

## 在服务器复现

在 chipds 仓库根目录执行。快速回归需要 Python 3 和 Icarus Verilog（含 vvp），也可选 Verilator 或 Synopsys VCS。

```bash
# 32 路整核快速检查：四个 compute、一次排出，覆盖反压及跨 K 块累加
python3 v2/sim/quick/row_profile.py --p 8 --c 256 --lanes 32 --k 17 --tiles 2 --last-k 3
# 带缓冲顶层：共享存储、tile 装载、PE 发射与结果回读
bash v2/scripts/run_buffered.sh
# 小阵列端到端；包含 PE 与反量化单元测试
bash v2/scripts/run_quick.sh --p 2 --c 7 --k 17 --last-k 3 --check-all-planes --out build/v2-small
# 目标阵列，两个 K 块，输出三种模式的周期、数据指纹与对照结果
bash v2/scripts/run_quick.sh --sim verilator --p 8 --c 256 --k 768 --tiles 2 \
  --pattern half --plane 0 --check-all-planes --out build/v2-full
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
# 3 MiB 带缓冲顶层，包含共享 BRAM 利用率
bash v2/scripts/run_route.sh --buffered build/v2-route-3mib
# 同一缓冲核，VC709 差分时钟和片内收发寄存器边界
bash v2/scripts/run_route.sh --buffered-registered build/v2-route-registered
# 同一注册边界，核内位权累加与 32 路反量化
bash v2/scripts/run_route.sh --buffered-registered --row32 build/v2-route-row32
# 同一器件、时钟和 RTL，将每个输出列的 ACC 放到相邻 DSP 位置
bash v2/scripts/run_route.sh --buffered-registered --row32 --acc-column-placement build/v2-route-row32-adjacent
```

row32 的基线实现在 PE 阵列南北向出现 6 级拥塞。同列 ACC 相邻布局用于检验排出移位连线距离对布通率和时序的影响。两组实现的布局距离、拥塞与时序报告见[实现说明](impl/README.md)。

[验证记录](docs/VERIFICATION.md)标明使用的工具及范围。目标器件为 `xc7vx690tffg1761-2`。5 ns 是约束目标。实际资源见 `routed_util.rpt`，完整布线后的 setup/hold 及路由计数见 `summary.csv`。
