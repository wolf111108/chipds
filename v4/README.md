# V4 整数 GEMM 核

[顶层 v4_gemm_core](rtl/v4_gemm_core.sv) 沿用当前 V3 的端口和命令握手。默认几何为 10 × 256、每次计算 K ≤ 768、64 路排空。顶层参数 `PLANE_W` 默认设为 12，控制 PE 本地累加器、可选快照、移位排空、FIFO 和 Psum 输入。排空后先符号扩展到 24 位，再按 digit 平面移位，后端 ACC24 和 5 位 PoT 移位保持不变。

## 12 位实验的数值范围

每个 K 块的每个平面仍只排空一次。没有提前排空、溢出检测或饱和保护。12 位加法按模 4096 回绕。只要排空时的数学平面和在 −2048 到 2047 内，暂时越界后再回到范围内仍能得到正确结果。排空时仍越界会丢失高位，ACC24 无法恢复。K ≤ 768 是调度能力，不能保证任意输入都无损。

在 K=768、激活全为 −4、权重全为 −8 的定向 RTL 测试中，BG0 数学和为 24576。12 位存为 0，16 位存为 24576。右移 8 位后 INT8 输出分别为 0 和 96。可设置 `PLANE_W=16` 做全宽对照。

[文件清单](rtl/files.f) 中路径相对于仓库根目录。复用 V2 的 IA RAM、DSP 乘法器和移位使能，以及 V3 的 Softmax。V4 的 [Row Drain](rtl/v4_row_drain.sv) 支持可配置平面位宽。V4 的计算、前端与 Psum 模块独立命名。请按文件清单编译，单独编译 v4/rtl 目录会缺少共享模块。

## 保留的三项优化

| 部分 | 实现与接口约定 |
|---|---|
| [PE](rtl/v4_pe_cluster.sv#L125) 与 [阵列](rtl/v4_pe_array.sv#L51) | E4 寄存带符号的 7 位乘积，符号扩展后在 E5 直接更新本地累加器。去掉原来的乘积转发寄存器和额外一拍的有效信号。行门控使用 row_ce_e5，串行配置使用 valid_e4。pipe_busy 和 retire 同步提前，外部调度应依据 cmd_ready 和完成信号。 |
| [权重前端](rtl/v4_tile_frontend.sv#L335) 与 [分页 RAM](rtl/v4_weight_ram.sv) | 默认 RESIDENT_TILES=2，每个 128 位权重组分为 4 页，每页 2,048 行。页号为 {半区, 行地址最高位}，低 11 位选行。8 组总容量为 1 MiB。读写分别译码使能，读页号随同步读更新，空闲时保持数据。读写同一地址的冲突由调度端避免。其他存储配置沿用原来的直接寻址。 |
| [Psum](rtl/v4_psum_accum_requant.sv#L59) | 只在 accept && !cfg_first_accum 时读取旧值。首次贡献继续锁存数据和元数据、写入新值。跨 K 分块时仅第一块的第一个平面置 first。单 K 块每个输出 tile 的读请求由 160 次减至 120 次，T 个 K 块时由 160T 次减至 160T−40 次。 |

## 验证

从仓库根目录运行。默认验证 serial 和 snapshot_rzg 两种模式，也可用 --mode 单独选择。

```bash
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
python3 v4/sim/run_sim.py
python3 v4/sim/run_sim.py --plane-width 16
```

[测试台](sim/tb_v4_gemm_core.sv) 使用 V3 的 Python 整数参考向量。检查页边界、并发读写、读暂停、E5 提交、跳零和稠密模式、双 K 块、最大正乘积、空平面、输出反压和 Softmax 双缓冲。边界用例检查 2047、−2048、2048、−2049，极值用例同时核对发射次数和回绕结果。通过测试仅说明符合相应位宽的预期。两种位宽的原始记录在 build/v4_sim_acc12 和 build/v4_sim_acc16 的各模式子目录下。改位宽前的记录见 [V4 验证证据](docs/evidence/rtl_20261212/README.md)。

## Vivado OOC 综合

脚本接受 weight、psum、serial、snapshot_rzg 四个目标。后两个目标用于整核。serial 不打开快照和门控，snapshot_rzg 打开 V2_ACC_SNAPSHOT 与 V2_ROW_ZERO_GATE。行为乘法器宏 BG_PE_BEHAVIORAL 仅用于仿真。

```bash
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh
target=weight
mkdir -p "build/v4_synth/$target"
(cd "build/v4_synth/$target" && vivado -mode batch -source ../../../v4/impl/synth_v4_ooc.tcl -tclargs "$target" .)
```

比较整核资源与时序时，请核对各次实验保存的源码和原始报告。先前 16 位实现的布线数据不适用于 12 位配置。
