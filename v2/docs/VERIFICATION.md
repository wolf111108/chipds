# 验证记录

## 3 MiB 共享缓冲系统

集成回归从 128 位共享写口输入矩阵，检查仅更新 IA、仅更新 W、乒乓装载与计算重叠、同 bank 互锁、源范围写保护、共享区末字以及非法描述符的原子拒绝。每个输出和稀疏发射数均由独立参考计算核对。

| 运行入口 | 检查规模 | 结果 |
|---|---|---|
| `bash v2/scripts/run_buffered.sh small iverilog` | P2/C33，19 行，128 位字尾部留空与非对齐读取 | 5 个输出 tile，330 组 ACC/FP32 通过。仅 W 的对齐搬运从描述符接受到 done 共 20 拍。 |
| `bash v2/scripts/run_buffered.sh full verilator` | P8/C256/K768，完整 3 MiB 配置，每块遍历全部 768 行 | 5 个输出 tile，10,240 组 ACC/FP32 通过。仅 W 的对齐搬运共 769 拍。 |

P8/C256/K768、183,552 个共享字的完整 `v2_buffered_gemm` 已用 Yosys 0.52 映射到 XC7，启用真实 DSP48E1 实例。结构检查为 0 项错误。共享 SRAM 使用 720 个 RAMB36E1，本地 W 和 IA 分别使用 57 和 16 个。整核合计 793 个 RAMB36E1、0 个 RAMB18E1、2,388 个 DSP48E1。XC7VX690T 的 BRAM36 使用率为 793/1470 = 53.95%。[完整网表层级统计](evidence/buffered_xc7_stat.json)。

从仓库根目录可用下列命令重做资源映射。Vivado 布局布线命令和相应的资源、时序检查见[实现说明](../impl/README.md)。

```bash
yosys -p 'read_verilog -sv v2/rtl/*.sv; synth_xilinx -family xc7 -top v2_buffered_gemm -noiopad -noclkbuf; stat'
```

## 直连计算核

以下计数对应计算核 `v2_gemm_core`。各入口从仓库根目录运行，参数和计数口径见 [接口](INTERFACE.md) 与 [快速测试说明](../sim/quick/README.md)。

| 项目 | 实际运行范围 | 结果 |
| --- | --- | --- |
| 单平面 K 掩码与双缓冲 | Icarus；P3/C5/K33、P8/C16/K1、P2/C1/K16、P4/C7/K65。各配置遍历四个平面，每个平面覆盖全部 256 种 A8，并检查 dense/skip、短窗口、复位与双 bank 并行读写 | 共完成 8,356 个 tile，逐项核对 110,279 次权重读取和对应 PE 发射 |
| DSP48E1 与 ACC32 | 同一 PE 记分板分别运行行为实现与 Xilinx UNISIM；P2/C34、P2/C35，含 2×3 整组及余列，跨 32 列读组 | 每个后端、每个形状各 138 次接受/退休；两轮清零后共核对 136 / 140 个 ACC。小配置整核另行比对 UNISIM 与行为模型的数值及周期 |
| FP32 反量化 | Python binary64 精确缩放后用 struct.pack 将参考值舍入到 float32；覆盖 INT32 极值、2²⁴ 附近中点、向指数进位、负指数和极端指数 | 1,105 组数值、原始整数和流水标签通过 |
| 小阵列整核 | P2/C7，K=17+17+3，bank 0→1→0，Icarus，对照同一 A/W、ACC32 与 FP32。独立四平面加权重建；另测全零、K=1、C=1 | dense、skip 和受反压的 skip 均通过；[周期快照](evidence/small_metrics.json) |
| 目标规模整核 | P8/C256，K=768+768，FP32；Verilator 5.032，行为 DSP、两块各 50% 共享组跳过 | 平面 0 每种模式核对 2,048 个输出，次块装载与首块计算在 dense/skip 下分别重叠 768/392 拍；四平面另行核对 2,048 个完整点积；[周期快照及向量 SHA256](evidence/full_metrics.json) |
| UVM | P4/C7/K17，Accellera IEEE UVM 2020.3.1、Verilator，开启断言；3 个种子，计算/排出中复位，交错写口、边界值和随机反压 | 共 4,032 个单平面输出逐项符合参考，三个种子均为零 error/fatal；[各 seed 结果](../sim/uvm/README.md) |
| 静态展开 | 行为顶层用 Verilator 5.032 的 --lint-only -Wall 检查默认和 P8/C256/K768；UVM 1.2 与 P4/C7/K17 完整 DUT 用 slang 展开 | 顶层两组无 lint 告警，UVM 展开无错误 |
| 带宽模型 | 3 个独立手算测试，检查双 bank 复用、窄链路、P8/C256/K768 写口上限。用实测 JSON 重算 384 B/cycle | 全部通过，单列模型和 RTL 周期 |
| Vivado / VCS | Vivado 2018.3 OOC 脚本提供约束、路由状态、分阶段报告和完整布线后 setup/hold；另提供 VCS UVM 1.2 入口 | 本地未运行这两个商业工具。5 ns、实际时序与 LUT/FF/DSP/BRAM 使用量以服务器新报告为准 |

## 对照仓库 RTL 规范

设计采用单时钟、同步高复位、单模块文件、具名参数与端口、双语文件头及 Author: wolf111108。SRAM、乘积载荷和指数表由所有权及有效位限定访问。两个 DSP48E1 wrapper 隔离器件原语和仿真模型。可综合核心中没有参数扫描、指令译码、异常状态和运行时错误检查；有效配置、命令互斥、bank 归属由外围遵守，验证环境检查这些前提。

端口的位序、复位边界、组合状态输出和 OOC 预算见 [接口合同](INTERFACE.md)。规范中的目标工艺结构推断和 STA 环节由 Vivado 报告验收。
