# 实验设置（Experiment Setup）

- **实验名称**：`2026-12-05_power_row-zero-gating-10x256`
- **状态**：`done`
- **负责人**：wolf111108
- **创建日期**：2026-12-05
- **相关前序实验**：
  - [`2026-12-04_pi05_captured-kv8-kv4-power-edap`](../../2026-12-04_pi05_captured-kv8-kv4-power-edap/docs/results.md)（10×256 实采 π₀.₅ 门级 SAIF 功耗与 EDAP 基线）
  - [`2026-12-05_power_pblock-colocation-10x256`](../../2026-12-05_power_pblock-colocation-10x256/docs/results.md)（6-CR Pblock 省时钟 `-0.080 W` 并证明 `Signals`/`PE array` 降功耗需转向 RTL 级操作数隔离）

---

## 1. 实验目的

1. **实测 RTL 行对级 + 单行级零值操作数隔离（`V2_ROW_ZERO_GATE`）在 200 MHz 下的物理可实现性（WNS/WHS 与 LUT/FF 资源开销）**：
   验证前端提前一拍按 24 列分块（`RESET_BLOCKS=11`）寄存 `issue_pair_ce` / `issue_row_valid` 的低扇出使能树能否在 `10×256 @ 200 MHz` 下一次布线收敛（`WNS >= 0, WHS >= 0`）。
2. **实测全量门级 SAIF 降功耗幅度**：
   利用 FPGA Slice `FDRE` 与 `DSP48E1` 原生硬件 `CE` 引脚，在行对全零（`digit[5:0]==0`）或气泡拍冻结 E1–E3（`magnitude_e1`、`digit_e1`、`signs_e1..e3`、`DSP48 MREG/PREG`），并在单行为零（`digit[2:0]==0`）时进一步冻结 E4–E6（`signed_e4`、`term_e5`、`v2_pe_acc.enable`），定量测量 `PE array`、`Signals`、`Slice Logic` 与 `DSPs` 动态功耗下降。
3. **验证与 6-CR 紧凑 Pblock（`CLOCKREGION_X0Y2:CLOCKREGION_X1Y4`）的正交叠加收益**：
   对比无约束 `rzg_unconstrained` 与叠加 6-CR Pblock 的 `rzg_pblock_6cr`，检验「RTL 降翻转率 $\alpha$ + 物理压缩时钟区降时钟电容 $C_{\text{clk}}$」能否在 200 MHz 合规前提下正交叠加。

## 2. 环境与版本

| 项目 | 值 |
| :--- | :--- |
| 主机与环境 | `gpupro6000a` · conda `chipds` Python 3.12（临时 `.saif` 与网表定向至 `/dev/shm` 自动清理） |
| 仓库分支 | `feat/v2-sparse-gemm-10x256`（可回退编译宏 `V2_ROW_ZERO_GATE`） |
| 仿真与综合工具 | Synopsys VCS `P-2019.06-SP2-9` · Xilinx Vivado `2018.3`（`xc7vx690tffg1761-2`） |

## 3. 硬件配置与微架构机制

- **阵列参数**：`P=10, C=256, K_MAX=768, ROW_DRAIN_LANES=64, IA_WINDOW_WRITE=1`，目标频率 `200 MHz (5.000 ns)`。
- **控制与数据完全无损**：不改动 `mm_tile_frontend` 16-K 选址、Weight BRAM 读取、`issue_valid`、`pipe_busy` 或 `retire`，保证所有工况总周期数与算术输出相对基线 **100% 逐拍、逐位恒等**。
- **两级粒度冻结**：
  1. **E1–E3 行对级（`5` 对 × `11` 个 24 列分块）**：`pair_ce = !valid_rst && issue_next && (|digit_next[6*p +: 6])`，门控 `magnitude_e1`、`digit_e1`、`signs_e1..e3` 及 `425` 颗 `DSP48E1` 的 `CEM`/`CEP`。
  2. **E4–E6 单行级（`10` 行 × `11` 个 24 列分块）**：`row_ce = !valid_rst && issue_next && (|digit_next[3*r +: 3])`，门控 `signed_e4`、`term_e5` 与 `v2_pe_acc.enable`。

## 4. 评测协议

1. **前置 RTL 等价性门禁（`verify_rtl_equivalence.py`）**：验证 `tb_v2_pe`、`tb_mm_tile_frontend`、`tb_snapshot_reset`、实采 π₀.₅ 流式回放及 `512` 拍输出反压在开启 `+define+V2_ROW_ZERO_GATE` 后 `BW_PASS` 且 `metrics.txt` 与基线逐字一致。
2. **同源 Vivado 200 MHz 实现**：一次 `synth_opt` 生成 `v2_resident_registered_opt.dcp`，分叉跑出 `rzg_unconstrained` 与 `rzg_pblock_6cr` 两份路由 DCP。
3. **三档稀疏度实采 π₀.₅ 全量门级 SAIF + `report_power`（共 `3 × 3 = 9` 组）**：
   - `qkv_proj_k256`（50 tiles，10 行跳零 `40.84%`，已发射内行对零 `15.40%` / 单行零 `30.47%`）；
   - `down_proj_k256`（20 tiles，10 行跳零 `65.46%`，已发射内行对零 `22.02%` / 单行零 `34.85%`）；
   - `pv_kv4_k768`（80 tiles，10 行跳零 `98.48%`，已发射内行对零 `39.09%` / 单行零 `48.61%`）。

## 5. 实验变量与分组

| 组名 | 编译宏 | Pblock 约束 | 测试目标 |
| :--- | :--- | :--- | :--- |
| `baseline_af5acbf` | `V2_SOFT16_PLANE V2_ACC_SNAPSHOT` | 无（10 CR） | 现行 200 MHz 收敛基线（`WNS +0.166 ns`） |
| `rzg_unconstrained` | `+ V2_ROW_ZERO_GATE` | 无 | 纯 RTL 行对/单行零值操作数隔离净收益 |
| `rzg_pblock_6cr` | `+ V2_ROW_ZERO_GATE` | `CLOCKREGION_X0Y2:CLOCKREGION_X1Y4`（左右半区） | RTL 操作数隔离 + 6-CR 时钟区压缩联合收益 |

## 6. 运行命令

```tcsh
setsid nohup bash /home/lfwang/lrn/chipds_new/experiments/2026-12-05_power_row-zero-gating-10x256/scripts/run_all.sh >&! /home/lfwang/lrn/chipds_new/outputs/2026-12-05_power_row-zero-gating-10x256/nohup_run.log < /dev/null &
```

## 7. 输出与证据目录映射

| 类别 | 路径 | 入库策略 | 状态 |
| :--- | :--- | :---: | :---: |
| 大体积检查点与门级编译产物 | `outputs/2026-12-05_power_row-zero-gating-10x256/` | 不入库 | `done`（`2.3 GB`，临时目录已自动清理） |
| STA 时序、资源、SAIF 功耗原始 `.rpt` 与汇总 `ab_comparison.csv` | `experiments/2026-12-05_power_row-zero-gating-10x256/evidence/` | 入库 | `done`（`62` 文件 / `7.4 MB`，无单文件 > `1 MB`） |

## 8. 风险与引用限制

- 仅当某分支满足 `0` 路由错误且 `WNS >= 0, WHS >= 0` 时可作为 200 MHz 签核配置引用；门级功耗不含片外 DRAM。
