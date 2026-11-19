# W4 products 阵列 RTL SAIF

在仓库根目录、已加载 Vivado 2018.3 的环境中运行：

```bash
python3 dse/bg_pe/run_w4_saif.py
```

已有 campaign 中断时，从原路径继续，例如：

```bash
python3 dse/bg_pe/run_w4_saif.py --resume dse/bg_pe/out/xc7vx690tffg1761-2_5.0ns_route/compare/saif_w4_p8_gkbi4k1p
```

恢复时核对 inputs.mem 的 SHA256、testbench 及采样窗口。已有完整功耗报告和 SAIF 的用例只打开原 DCP、重新读入 SAIF 并检查输入 net 的活动来源，再将原报告计入汇总。其余用例使用同一激励执行 RTL 仿真。恢复进度写入 comparison.resume.csv，七行完成后替换 comparison.csv。每例日志追加到 vivado.resume.log.txt。

默认读取 `dse/bg_pe/out/xc7vx690tffg1761-2_5.0ns_route/compare`。其他位置用第一个参数传入原始 compare 目录。保留 manifest.json、summary.csv、power_summary.csv 和七个顶层的 route.dcp。脚本校验 HDL 和生成器版本，用原 manifest 中的 tile 映射重建仿真顶层，直接打开原布线结果。只生成激励和 testbench 可加 `--prepare-only`。

范围为 ungated 的 W4、8×256、products 边界。每拍接收一个八 token 的 BG 向量与 256 个 signed INT4 权重。默认 seed=20261112，64 拍复位/预热后测 4096 拍。按固定通道及 BG 位置八路共同判零；在 **PE 输入**上准确安排 2048 个全零组并打乱顺序，其余组至少一项非零。每拍 ce、in_valid 保持有效，零组也发射。符号及 BG 系数由合法 signed A8 取值条件采样，四个 BG 位置轮换。权重采用逐拍刷新的均匀 INT4，理论零率 1/16。该合成激励仅拟合给定的全组零率；权重复用、时间相关性及前端压缩后的发射序列需实测 trace 表征。

每次运行单独创建 `compare/saif_w4_p8_*/`。inputs.mem 与 trace.json 记录共享输入、样本数、实际零值计数和 SHA256。每例保留 activity.saif、未匹配网络列表 saif_annotation.rpt、输入活动报告 input_activity.rpt、power_saif.rpt 和 Vivado 日志。检查功耗报告的 confidence 和回标覆盖。CSV 逐例写入，完整运行有七行；用 case 与 setup/hold slack 检查时序，包括 p8。saif_change_vs_vectorless_pct 为相对该方案 vectorless 功耗的变化，saif_saving_vs_soft_pct 为相对同激励 soft 的动态功耗降幅。pJ 分母为每拍发射的 2048 个 BG 乘积槽，包含零乘积。这些值属于 RTL 活动回标的布线后功耗估计。

## W4 r2c3 低功耗对照

在仓库根目录加载 Vivado 2018.3，指定上一轮的 SAIF campaign。脚本复制并核验原始激励，复用 A 的 route.dcp，在独立目录内为 B、C 各布局布线一次，然后对三个顶层用相同采样窗口做 RTL SAIF。默认种子的原始实验共采样 4096 拍。准备文件可加 `--prepare-only`。

```bash
python3 dse/bg_pe/run_w4_lowpower.py \
  dse/bg_pe/out/xc7vx690tffg1761-2_5.0ns_route/compare/saif_w4_p8_gkbi4k1p
```

| 组 | 顶层后缀 | 实验条件 |
|---|---|---|
| A | r2c3 | 原始 ungated products 基线 |
| B | r2c3_g | 同一 tiling，所有 tile 启用 GATE_ZERO，包含 soft 尾列 |
| C | r2c3_g_hold | B 加上阵列入口的共享权重保持寄存器和旁路选择器；8 个 BG 均为零时广播上一组权重，非零拍直通。w_signed 同步隔离 |

三组的顶层原始输入完全一致。C 在 DUT 内估计隔离逻辑、广播、归一化和所有乘积输出的成本；BRAM 读口位于本实验边界之外。每拍的 valid 照常流动，ce 停顿时保持，延迟与 A 一致。每次运行创建 `compare/saif_w4_r2c3_*/`，每个完成的用例写一行 `comparison.csv`。读取动态 W、pJ/乘积槽、相对 A 的降幅、LUT/FF/Slice、DSP、setup/hold 和 timing_met；报告中的 Clocks/Signals/Logic/DSPs 分项按可用项写入，空白代表该报告未提供。比较收敛的用例，并检查各目录的功耗报告、SAIF 匹配及输入活动。

使用 Icarus Verilog 可独立运行三组的逐拍功能对照。将 D 设为上面命令打印的 campaign 绝对路径。

```bash
iverilog -g2012 -DBG_PE_BEHAVIORAL -s tb_w4_lowpower -o "$D/equiv.vvp" \
  rtl/bg_pe/*.sv "$D/bg4_a8c256_r2c3/bg4_a8c256_r2c3.sv" \
  "$D/bg4_a8c256_r2c3_g/bg4_a8c256_r2c3_g.sv" \
  dse/bg_pe/bg4_a8c256_r2c3_g_hold.sv tests/bg_pe/tb_w4_lowpower.sv
vvp "$D/equiv.vvp"
# 默认 4096 拍的 campaign 可再做完整激励回放
vvp "$D/equiv.vvp" "+TRACE=$D/inputs.mem"
```
