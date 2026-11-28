# soft16 裸核同步清零优先级：全核 14 条 hold 链清零（`66a39ff`）

> 生成时间：2026-11-28 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`66a39ff`** `feat/v2-minimal-sparse-gemm`（远端已同步）
> 上一轮基线：`3e4609e`，证据 [`soft16_group_clear_reset_3e4609e`](../soft16_group_clear_reset_3e4609e/README.md)

---

## 结论先行

**`66a39ff` 在 200 MHz（5.000 ns）下全核 setup 与 hold 均满足。**
hold 失败端点 3 → **0**，setup 失败端点保持 **0**，WNS +0.049 → **+0.104**。

| 指标 | `3e4609e` | **`66a39ff`** | 判定 |
| --- | ---: | ---: | --- |
| **Setup WNS** | +0.049 | **+0.104** | ✅ 仍为正，翻倍 |
| Setup TNS | 0.000 | **0.000** | ✅ |
| **Setup 失败端点** | 0 | **0** | ✅ |
| **Hold WHS** | −0.414 | **+0.049** | ✅ 由负转正 |
| **Hold THS** | −1.174 | **0.000** | ✅ 归零 |
| **Hold 失败端点** | **3** | **0** | ✅ 归零 |
| WPWS / 脉宽失败 | 1.732 / 0 | **1.732 / 0** | ✅ |
| 布线网络 / 路由错误 | 114,382 / 0 | **114,309 / 0** | ✅ 全通 |
| `stage.txt` | complete | **complete** | ✅ |
| LUT1 | 7,986 | **7,936** | −50 |
| Slice LUT | 65,734（15.17 %） | **65,636（15.15 %）** | −98 |
| DRC 条目 | 1,022 | **1,022（逐条相同）** | ✅ 无新增 |
| 功能回归 | 12/12 PASS | **12/12 PASS** | ✅ |

原始摘要（`summary.csv`，列序见文件首行）：

```
8,256,768,5.000,340,114309,0,0.104,0.0,0,0.049,0.0,0,1.732,0
                              ↑    ↑      ↑   ↑   ↑       ↑   ↑      ↑
                         WNS +0.104  TNS 0  失败0  WHS +0.049 THS 0  失败0
```

---

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `66a39ff`（`git rev-parse HEAD` 与 `origin/feat/v2-minimal-sparse-gemm` 一致，`rev-list --left-right --count` = `0 0`） |
| RTL 改动 | `v2/rtl/v2_pe_array.sv`、`v2/rtl/v2_pe_cluster.sv`（共 +10 / −10） |
| 顶层 | `v2_gemm_core`（bare core，非 registered fixture） |
| 配置 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2`（见 `config.txt`） |
| 时钟 | `core_clk` 5.000 ns，`set_clock_uncertainty 0.200`；输入 `-max 1.000 / -min 0.000` |
| 启用宏 | `V2_BARE_L64_WRITE_BUFFERS`（`route.tcl` 条件：`$soft16 && !$registered && lanes==64`）、`V2_SOFT16_PLANE` |
| Vivado | 2018.3 build 2405991，`XILINX_VIVADO=/home/lfwang/tools/Xilinx/Vivado/2018.3` |
| VCS | `synopsys/vcs/P-2019.06-SP2-9` |
| DCP SHA256 | `a7db1f1f921857d55310e8eab7badaed57d4365f04dfe56b25b913bc9edee920`（未提交，50–75 MB） |

---

## 本轮 RTL 改动

### 1. `v2_pe_cluster.sv`：`valid_e5` 不再携带复位项

```systemverilog
        clear_e5 <= ACC_CLEAR_INCLUDES_RST ? acc_clear : (rst || acc_clear);
`ifdef V2_SOFT16_PLANE
        // The only consumer is v2_pe_acc.enable. On a reset edge clear_e5
        // is captured alongside valid_e5 and wins at the next ACC update.
        valid_e5 <= valid_e4;
`else
        valid_e5 <= !rst && valid_e4;
`endif
```

### 2. `v2_pe_array.sv`：删除 44 个 `u_reset_buffer` 与 `cluster_reset[]`

```systemverilog
`ifdef V2_BARE_L64_WRITE_BUFFERS
                // The E5 clear sinks can land next to their reset driver.
                // Give each group a minimum-depth clear path.
                wire clear_rst;
                mm_tile_input_delay #(.STAGES(4)) u_clear_reset (.din(rst), .dout(clear_rst));
                assign cluster_clear[rb] = clear_rst || acc_clear;
`else
                assign cluster_clear[rb] = rst || acc_clear;
`endif
...
                v2_pe_cluster #(.NC(NC), .ACC_CLEAR_INCLUDES_RST(1'b1)) u_cluster (
                    .clk(clk),
                    .rst(rst),                                  // 原本 cluster_reset[col_base/24]
                    .acc_clear(cluster_clear[col_base/24]),
```

### 3. 为什么安全：清零优先级已存在

`v2/rtl/v2_pe_acc.sv` 的 soft16 分支本身就以 `clear` 为最高优先级：

```systemverilog
    always @(posedge clk) begin
        if (clear)        partial_q <= 0;
        else if (row_shift) partial_q <= from_above[15:0];
        else if (enable)  partial_q <= partial_q + term;
    end
```

`valid_e5` 的**唯一消费者**是全仓库一处的 `.enable(valid_e5)`（`v2_pe_cluster.sv:122`）。
复位沿同拍 `clear_e5 ← 1` 与 `valid_e5 ← valid_e4` 一起被捕获，下一拍累加器先看
`clear_e5` 写 0，`valid_e5` 的取值被完全屏蔽。因此 `valid_e5` 无需再对 `rst` 去敏。

**复位窗口余量**：`valid_reset`（清 `valid_q`）是 `rst` 的 6 级延迟，`clear_e5` 是
`rst` 的 5 级延迟（4 级 `u_clear_reset` + 1 级寄存），`clear_e5` 比 `valid_e5` 迟到 1 拍。
即便 `rst` 在中途断言，落在「`valid_e5` 已为 1、`clear_e5` 未到」窗口内的累加，
也会被随后到来的 `clear_e5` 抹掉；`rst` 宽度 ≥ 3 拍即无残留。

---

## 通过验收的三个层面

### 一、Design Timing Summary（全核，含 IO）

| 分类 | 最差 slack | 违例数 | 文件 |
| --- | ---: | ---: | --- |
| setup_internal | **+0.104** | **0** | `routed_setup_internal.rpt` |
| setup_input | **+0.122** | **0** | `routed_setup_input.rpt` |
| setup_output | +0.325 | **0** | `routed_setup_output.rpt` |
| hold_internal | **+0.049** | **0** | `routed_hold_internal.rpt` |
| hold_input | +0.054 | **0** | `routed_hold_input.rpt` |
| hold_output | +0.397 | **0** | `routed_hold_output.rpt` |

六份报告 `grep -c 'Slack (VIOLATED)'` **全部为 0**。

### 二、端口全扇出审计（`audit/input_fanout.tsv`，24,709 端点）

不只查最差 N 条，而是对 `rst compute drain compute_bank* skip_enable out_ready
digit_plane* k_last* cfg_col* cfg_exp* weight_we weight_addr* weight_bank* weight_data*`
每个端口做自适应 `-max_paths` 翻倍，直到覆盖全部扇出终点。

| 检查 | 结果 |
| --- | --- |
| 审计端点总数 | **24,709** |
| **hold < 0** | **0** |
| **setup < 0** | **0** |
| `rst` 组（3,771 端点） | min_hold **+0.064** / min_setup **+0.122** |
| `compute` / `drain`（各 1,164） | min_hold **+0.109** / min_setup **+0.122** |
| 最薄端口 | `cfg_col[5]` / `cfg_col[6]` **+0.054**；`cfg_col[3]` / `cfg_col[4]` +0.057 |
| `weight_addr[2]`（最薄 weight 地址） | +0.158 |

### 三、功能回归 12/12 PASS（`regression_vcs.log`）

命令与上轮相同：

```bash
for cfg in "--replay build/bg50-smoke" "--replay build/phasep-smoke-jds1x1pf" ""; do
  for L in 64 32; do
    python3 v2/sim/soft16/run.py --sim vcs --lanes $L $cfg
  done
done
```

| replay | lanes | issues | `overlapping_writes` |
| --- | --- | --- | --- |
| `bg50-smoke` | 64 | 5760 / 2880 | 0 |
| `bg50-smoke` | 32 | 5760 / 2880 | 0 |
| `phasep-smoke-jds1x1pf` | 64 | 5760 / 4110 | 0 |
| `phasep-smoke-jds1x1pf` | 32 | 5760 / 4110 | 0 |
| 默认 5 tile（dense） | 64 | **15360** | **2262** |
| 默认 5 tile（skip） | 64 | **9979** | **1932** |
| 默认 5 tile（dense） | 32 | **15360** | **2226** |
| 默认 5 tile（skip） | 32 | **9979** | **1838** |

默认配置的 `issues`（15360 / 9979）与 `overlapping_writes`（2262 / 1932 / 2226 / 1838）
**与前七轮逐位相同**，证明 `valid_e5` 去掉复位项没有改变任何有效周期的行为，
与清零优先级的等价性论证互为印证。

---

## LUT1 精确对账：7,986 → 7,936（净 −50）

`audit/lut1_names.tsv` 由本 DCP 全量导出（`get_cells -hier -filter {REF_NAME == "LUT1"}`，
`LUT1_TOTAL=7936`，见 `lut1_census.log`），与上轮证据同名文件做集合差分
（`lut1_diff.tsv`，归一化去除 `__NN` 复制后缀与实例索引）：

| 归一化实例名 | 删除 | 新增 | 净值 | 说明 |
| --- | ---: | ---: | ---: | --- |
| `g_pair[*].g_reset_block[*].u_reset_buffer` | **44** | 0 | **−44** | 本轮删除的主体 |
| `g_pack[*].u_cluster/valid_e5_i_1` | **5** | 0 | **−5** | `valid_e5` 不再需要 `!rst` 反相器 |
| `g_lane[*].u_dequant/byte_shift_q[*]_i_1` | 32 | 31 | **−1** | 复制编号整体平移 1 位 |
| `g_lane[*].u_dequant/exponent_q[*]_i_2` | 28 | 28 | **0** | 同上，纯平移 |
| `g_lane[*].u_dequant/exponent_q[*]_i_3` | 28 | 28 | **0** | 同上，纯平移 |
| **合计** | | | **−50** | ✅ 与 7,986 − 7,936 精确吻合 |

未见计划的差异列表中有 87 个"新增"，归一化后证明全部是 `u_dequant` 的复制后缀
（`__33` → `__32` 之类）随布局重排整体平移，语义不变。

**其它缓冲组一个都没动：**

| 组 | `3e4609e` | **`66a39ff`** |
| --- | ---: | ---: |
| `u_clear_reset` | 176 | **176** ✅（44 块 × 4 级，分组清零支路完整保留） |
| `u_valid_reset` | 12 | **12** ✅ |
| `g_bank_capture` | 138 | **138** ✅ |
| `u_pending_*` | 12 | **12** ✅ |
| `clear_e5_i_` 反相器 | 0 | **0** ✅ |

---

## 最差路径换人（关键观察）

`3e4609e` 的 WNS 瓶颈在删掉 44 个缓冲后**被布局重排甩出了瓶颈位**：

```
旧（3e4609e，+0.049）
  Source:      weight_group[5].rd_row_q_reg[10]/C  (FDRE)
  Destination: weight_group[5].u_mm_tile_ram_weight/memory_reg_28/ADDRBWRADDR[12]  (RAMB36E1)
  Data Path:   4.273 ns  (logic 0.259 / route 4.014 = 93.9 %)
  Logic Levels: 0        ← 纯物理距离，加缓冲无效

新（66a39ff，+0.104）
  Source:      u_mm_tile_frontend/g_lane[9].g_present.u_mm_tile_ram_act/memory_reg_3/CLKBWRCLK
  Destination: u_mm_tile_frontend/remaining_q_reg[9]/D  (FDRE)
  Data Path:   4.668 ns  (logic 1.972 = 42.2 % / route 2.696 = 57.8 %)
  Logic Levels: 4  (LUT5×1 LUT6×3)   ← 有逻辑可优化，不是纯距离
次差: g_lane[14] 同形状，+0.135
```

上一轮预判「先稳住 internal 那条零逻辑级纯布线路径再动 `valid_e5`」，实际情况是
**删除缓冲本身就让那条路径消失**，无需额外 place 约束。

`setup_input` 最差 +0.122 来自 `rst → u_mm_tile_ram_act/memory_reg_0/ADDRBWRADDR[13]`
（5 级：3 个 CARRY4 + LUT3 + LUT6；3.657 ns 中布线 3.155 ns = 86.3 %），
正是历史记录中 `rst` 双身份的那条路径，现已为正。

---

## 各阶段时序轨迹

| 阶段 | WNS |
| --- | ---: |
| `placed_timing.rpt` | **−0.054** |
| `opt_timing.rpt` | **+0.893** |
| `physopt_timing.rpt` | **+0.110** |
| `routed_timing.rpt` | **+0.104** |

placed 为负、opt 冲到 +0.893、布线后回落到 +0.104——与历史各轮相同的形态，
说明布线器在 opt 的乐观估计上仍然吃掉约 0.79 ns，最终裕量 104 ps 属真实可达值。

---

## 已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| `valid_e5` 去掉复位项会破坏复位语义 | `v2_pe_acc` 的 `if (clear) … else if (row_shift) … else if (enable)` 使 `clear` 最高优先；`valid_e5` 唯一消费者是 `.enable` |
| `valid_e5` 还有其他消费者 | 全仓库 `grep -n 'valid_e5' v2/rtl/*.sv` 仅 6 处，实际使用只有 `v2_pe_cluster.sv:122` |
| 宏 `V2_SOFT16_PLANE` 未生效导致新分支走了 else | `route.tcl:107` 在 soft16 分支 `set defines {V2_SOFT16_PLANE}`；LUT1 差分中 `valid_e5_i_1` 的 5 个反相器全部消失，证明新分支确实被编译 |
| 删掉 44 个缓冲会削弱分组清零支路 | `u_clear_reset` 仍是精确 176（44 × 4），`clear_e5` 时序由上轮 `e5_hold.tsv` 验证过最差 +0.118 |
| 时序改善靠牺牲功能 | 回归 12/12 PASS，`issues` 与 `overlapping_writes` 与前七轮逐位相同 |
| 新增 DRC | 1,022 条逐条相同（DPIP-1 680 / AVAL-4 340 / CFGBVS-1 1 / RTSTAT-10 1），`Slack (VIOLATED)` 计数 0 |
| 审计只看了最差 N 条 | 24,709 端点全量统计，hold < 0 与 setup < 0 均为 0 |

---

## 文件清单

### 顶层

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 机器可读摘要（16 列，见首行） |
| `stage.txt` | `complete` |
| `config.txt` | 综合/实现参数与宏 |
| `route_status.rpt` | 114,309 可布网络全通，0 路由错误 |
| `routed_timing.rpt` | 全核 Design Timing Summary |
| `routed_setup_internal.rpt` / `_input` / `_output` | setup 三分类，各 20 条最差路径 |
| `routed_hold_internal.rpt` / `_input` / `_output` | hold 三分类，各 20 条最差路径 |
| `routed_util.rpt` | 资源：LUT 65,636 / FF 77,875 / BRAM 320 / DSP 340 / LUT1 7,936 / LUT2 35,899 |
| `routed_fanout.rpt` | 高扇出网络 |
| `routed_drc.rpt` | DRC 1,022 条，`Slack (VIOLATED)` = 0 |
| `placed_timing.rpt` / `placed_util.rpt` | 布局后（WNS −0.054） |
| `opt_timing.rpt` / `opt_util.rpt` | opt_design 后（WNS +0.893） |
| `physopt_timing.rpt` / `physopt_util.rpt` | phys_opt_design 后（WNS +0.110） |

### `audit/`

| 文件 | 内容 |
| --- | --- |
| `input_fanout.tsv` | 24,709 行 × 4 列（`port / endpoint / hold_ns / setup_ns`），全扇出 |
| `lut1_names.tsv` | 7,936 个 LUT1 实例全名（表头 + 7,936 行） |
| `ia_read_enable.tsv` | IA 读使能相关端点 |
| `ia_read_setup.rpt` | IA 读路径 setup 明细 |

### 其它

| 文件 | 内容 |
| --- | --- |
| `regression_vcs.log` | 12 项 VCS 功能回归完整输出 |
| `lut1_census.log` | `get_cells -hier -filter {REF_NAME == "LUT1"}` 普查日志，`LUT1_TOTAL=7936` |
| `lut1_diff.tsv` | 与 `3e4609e` 的 LUT1 归一化集合差分（5 行） |

**未提交**：`v2_gemm_core_routed.dcp`（50–75 MB，SHA256 见上）、`vivado.log` / `vivado.jou`（`.gitignore` 已忽略）。

---

## 复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 66a39ff
source /home/lfwang/tools/Xilinx/Vivado/2018.3/settings64.sh

run=build/soft16-core-66a39ff
bash v2/scripts/run_route.sh --soft16-core "$run" 8 256 768 5.000
vivado -mode batch -source v2/impl/audit_bare_inputs.tcl \
  -tclargs "$run/v2_gemm_core_routed.dcp" "$run/audit"

# 功能回归
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
for cfg in "--replay build/bg50-smoke" "--replay build/phasep-smoke-jds1x1pf" ""; do
  for L in 64 32; do
    python3 v2/sim/soft16/run.py --sim vcs --lanes $L $cfg
  done
done
```

---

## 结论与后续

1. **200 MHz 裸核已收敛**：WNS +0.104 / WHS +0.049，setup 与 hold 失败端点均为 0，
   14 条 hold 违例链（7,719 → 1,899 → 1,284 → 1,261 → 237 → 46 → 8 → 7 → 3 → **0**）全部清零。
2. **手法可复用**：本轮没有新增任何缓冲，反而**减少** 50 个 LUT1。做法是识别出
   `valid_e5` 与 `clear_e5` 之间已存在的语义优先级（累加器先看 `clear`），
   把冗余的复位项直接删掉，而不是再加一级延迟。
3. **剩余裕量**：hold 最薄 +0.049（`hold_internal`），setup 最薄 +0.104（`setup_internal`）。
   两者都不是零逻辑级的纯布线路径，仍有可优化空间，但当前已满足 5 ns 约束。
4. **下一步建议**：若需进一步抬高裕量，`hold_internal` 的 +0.049 与
   `cfg_col[5]` / `cfg_col[6]` 的 +0.054（input 侧）是最薄的两处，
   可考虑对 `drain` / `compute` 的 6 级缓冲微调；但当前已无需修改即可闭合。
   若要跑板级 registered 版时序或完整 560 tile 测量以更新端到端加速比，
   可基于本 DCP 继续。
