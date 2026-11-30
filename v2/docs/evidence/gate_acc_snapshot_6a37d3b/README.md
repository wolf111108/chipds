# 双寄存器 ACC 快照：drain 与 compute 重叠的收益（`6a37d3b`）

> 记录时间：2026-11-30 · 主机 `gpupro6000c` · 器件 `xc7vx690tffg1761-2`（VC709）
> 源码提交：**`6a37d3b`** `feat/v2-minimal-sparse-gemm`
> 脚本：`v2/sim/soft16/weight_reuse.py`（`prepare-suite` / `rtl-suite`）
> 前序：`22b173a`（单寄存器三配置对照，证据见 [`gate_wreuse_22b173a`](../gate_wreuse_22b173a/README.md)）

---

## 结论先行

**每个 PE 增加一个 16 位 drain 寄存器 B 后，`compute_drain_overlap` 恒为 8,474 拍，
drain 暴露时间从 8,736 降到 262 拍。收益绝对值恒定，相对增益取决于基线长度。**

| 稀疏率 | 模式 | 单寄存器 resident | **双寄存器** | **增益** | `cd` | 暴露 drain |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 23.9087 % | dense | 173,913 | **165,439** | **1.0512×** | 8,474 | 262 |
| 23.9087 % | skip | 135,353 | **126,879** | **1.0668×** | 8,474 | 262 |
| 90.5804 % | dense | 173,913 | **165,439** | **1.0512×** | 8,474 | 262 |
| 90.5804 % | skip | 29,785 | **21,311** | **1.3976×** | 8,474 | 262 |

$$8{,}736\ (\text{drain}) - 8{,}474\ (\text{overlap}) = 262\ (\text{仍暴露})$$

四组 `cycles` 的减少量**精确等于 8,474**：

| 稀疏率 | 模式 | 基线 | 减 8,474 | 实测 |
| --- | --- | ---: | ---: | ---: |
| low | dense | 173,913 | 165,439 | **165,439** ✓ |
| low | skip | 135,353 | 126,879 | **126,879** ✓ |
| high | dense | 173,913 | 165,439 | **165,439** ✓ |
| high | skip | 29,785 | 21,311 | **21,311** ✓ |

**因此双寄存器不是让计算变快，而是把 drain 藏进 compute。** 高稀疏端基线最短，
同样 8,474 拍占比最高，所以增益最大（1.3976×）；dense 无论稀疏率都只有 1.0512×。

---

## 一、12 组完整结果

固定 **16 GB/s、200 MHz**，每组连续运行一次完整 gate projection 的 **56 个 tile**。

| 稀疏率 | 配置 | ACC | 权重调度 | dense | skip | skip/dense |
| --- | --- | --- | --- | ---: | ---: | ---: |
| 23.9087 % | `reload` | 单 | 每 tile 重载 W | 173,481 | 134,921 | 1.2858× |
| 23.9087 % | `resident` | 单 | 每块 W 连用 7 tile | 173,913 | 135,353 | 1.2849× |
| 23.9087 % | **`snapshot_resident`** | **双** | 每块 W 连用 7 tile | **165,439** | **126,879** | **1.3039×** |
| 90.5804 % | `reload` | 单 | 每 tile 重载 W | 173,481 | 69,045 | 2.5126× |
| 90.5804 % | `resident` | 单 | 每块 W 连用 7 tile | 173,913 | 29,785 | 5.8389× |
| 90.5804 % | **`snapshot_resident`** | **双** | 每块 W 连用 7 tile | **165,439** | **21,311** | **7.7631×** |

### 延迟与 PE 利用率

| 稀疏率 | 配置 | dense 延迟 | dense PE | skip 延迟 | skip PE |
| --- | --- | ---: | ---: | ---: | ---: |
| low | `reload` | 0.867405 ms | 92.97 % | 0.674605 ms | 90.96 % |
| low | `resident` | 0.869565 ms | 92.74 % | 0.676765 ms | 90.67 % |
| low | **`snapshot_resident`** | **0.827195 ms** | **97.49 %** | **0.634395 ms** | **96.72 %** |
| high | `reload` | 0.867405 ms | 92.97 % | 0.345225 ms | 22.00 % |
| high | `resident` | 0.869565 ms | 92.74 % | 0.148925 ms | 51.01 % |
| high | **`snapshot_resident`** | **0.827195 ms** | **97.49 %** | **0.106555 ms** | **71.29 %** |

PE 利用率的提升来自分母（`cycles`）变小、分子（`issues`）不变：
dense 从 92.74 → 97.49 %，high skip 从 51.01 → 71.29 %。

### 重叠明细

| 稀疏率 | 模式 | `compute_drain_overlap` | `exposed_drain` | `snapshot_wait` | `issues_while_draining` | `beats_while_computing` | `load_compute_drain_overlap` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| low | dense | 8,474 | 262 | 0 | 7,582 | 7,136 | 760 |
| low | skip | 8,474 | 262 | 0 | 7,582 | 7,136 | 760 |
| high | dense | 8,474 | 262 | 0 | 7,582 | 7,136 | 760 |
| high | skip | 8,474 | 262 | 0 | 6,675 | 7,136 | **5,016** |

`high skip` 的三重重叠显著更高（5,016），因为它的装载量小（`load_only` 1,656）
且计算短（19,392），装载、计算、排空三段更容易同时进行。

三种单寄存器配置的 `compute_drain_overlap` 全为 **0**，`exposed_drain` 全为 **8,736**
（等于完整 drain 长度），证明重叠确实由双寄存器带来，不是脚本计量口径变化。

---

## 二、RTL 机制

`v2/rtl/v2_pe_array.sv` 为每个 PE 加一个 16 位 `drain_q`（B 寄存器）：

```systemverilog
// No reset on B: snapshot initializes every bit before first reserve executes.
reg signed [15:0] drain_q;
always @(posedge clk) begin
    if (snapshot)
        drain_q <= local_sums[WORD +: 16];
    else if (shift_col[offset])
        drain_q <= from_above[WORD +: 16];
end
assign lane_sum[ROW][COL] = {{16{drain_q[15]}}, drain_q};
```

- **A 寄存器**：`local_sums`，归 compute FSM 所有，收到 `drain_start` 后立即可以接受新 compute。
- **B 寄存器**：`drain_q`，归 output FSM 所有，直到它的 `last_transfer` 才释放。
- `snapshot`（= `drain_start`）时 B 复制 A；否则 B 只在 `shift_col` 时从上一行接收数据。
- B 无复位：首次 `shift_col` 之前必有一次 `snapshot` 覆盖全部 16 位。

`v2/rtl/v2_gemm_core.sv` 的配套改动：

```systemverilog
`ifdef V2_ACC_SNAPSHOT
    reg drain_active;
    always @(posedge clk) begin
        if (state_rst || last_transfer) drain_active <= 1'b0;
        else if (drain_start)          drain_active <= 1'b1;
    end
    localparam bit OVERLAP_DRAIN = 1;
`else
    wire drain_active = core_cs == ST_DRAIN;
    localparam bit OVERLAP_DRAIN = 0;
`endif
```

三处语义随 `OVERLAP_DRAIN` 改变：

| 位置 | 单寄存器 | 双寄存器 |
| --- | --- | --- |
| `ST_IDLE` 的 `drain_start` 跳转 | 进 `ST_DRAIN` | **不跳转**（留在 `ST_IDLE`） |
| `cmd_ready` | 不额外拦截 | 额外要求 `!(drain && drain_active)`，即 A 必须已排空 |
| `partial_pending` | `pending_compute ^ pending_drain` | 追加 `!(OVERLAP_DRAIN && pending_drain && drain_active)` |
| `drain_done` | `(core_cs == ST_DRAIN) && last_transfer` | `drain_active && last_transfer` |

`v2_pe_array.sv` 在 snapshot 模式下把 `shift_col` 恒置 0（A 只清零或累加，不参与排空移位）：

```systemverilog
.shift_col({NC{1'b0}}), // A only clears or accumulates.
```

编译期保护（`v2_gemm_core.sv`）：

```systemverilog
if (ROW_DRAIN_LANES < 2) initial $fatal(1,"snapshot requires vector drain");
`ifndef V2_SOFT16_PLANE
    initial $fatal(1,"snapshot requires V2_SOFT16_PLANE");
`endif
```

---

## 三、反压定向测试

`build/gate-acc-snapshot16/backpressure/`：2 个 tile、`+stall_first=512`（首拍输出反压 512 拍）。

```
INPUT_WRITES ia=90 weight=1440
CONCURRENT issues=0 output_beats=192
OVERLAP compute_drain=279 load_both=51 blocked_snapshot=499 stalled=512
BW_PASS
```

| 观测量 | 值 | 含义 |
| --- | --- | --- |
| `stalled` | 512 | 施加的反压拍数 |
| `blocked_snapshot` | **499** | A 保留结果等待 B 排空的拍数（差值 13 为响应延迟） |
| `compute_drain` | 279 | 仍能重叠的拍数 |
| `issues_while_draining` | 0 | 反压期间未发射新 compute |
| `BW_PASS` | ✓ | **连续结果未被覆盖** |

这是关键回归：若 B 未正确隔离，512 拍反压下的后续结果会覆盖尚未排出的快照，
`BW_PASS` 会失败。12 组正式实验中 `snapshot_wait = 0`（无输出背压），
说明 A 阻塞路径不进入正常吞吐的关键路径。

---

## 四、可重复性校验

`high` 档的 `reload` 与 `resident` 六组结果与 `22b173a` **逐拍相同**：

| 配置 | 模式 | `22b173a` | 本轮 |
| --- | --- | ---: | ---: |
| `reload` | dense | 173,481 | **173,481** |
| `reload` | skip | 69,045 | **69,045** |
| `resident` | dense | 173,913 | **173,913** |
| `resident` | skip | 29,785 | **29,785** |

权重文件摘要也与 `22b173a` 完全一致：

| 文件 | SHA256 |
| --- | --- |
| `weight.mem` | `0dc38897922f3a581f64ad7c94151faae05e96cc0a3ad3459ed1fa83d4bcb203` |
| `resident_w.mem` | `87f9770a8eead2870371643468ab57cf1270d655f936c57bc955448a3d0017eb` |

`low`/`high` 共用同一份 `resident_w.mem`（脚本用 `digest` 断言相等），
保证两档稀疏率的差异只来自 IA 零掩码。

---

## 五、运行条件

| 项 | 值 |
| --- | --- |
| 源码 commit | `6a37d3b` |
| 输入形状 | `[50, 720] × [720, 2048]`，56 tile（7 M-block × 8 N-block） |
| tile 形状 | `P=8 × C=256`，`K=720` |
| 稀疏率 | low **23.908730158730158 %**（4,820 / 20,160 零组）<br>high **90.58035714285714 %**（18,261 / 20,160） |
| `issues` | dense 161,280（两档相同）；skip low 122,720 / high 15,192 |
| 带宽上限 | 16 GB/s（`+gbps=16`，`service = 80` B/拍） |
| 时钟 | 200 MHz（5.000 ns） |
| plusargs | `+tiles=56 +skip=<0\|1> +issues=<target> +gbps=16 +reuse_tiles=<1\|7>` |
| 编译开关 | 串行版：`BG_PE_BEHAVIORAL V2_SOFT16_PLANE BW_K=720 SOFT_LANES=64 BW_IA_WINDOW`<br>快照版：同上 **+ `V2_ACC_SNAPSHOT`** |
| 工具 | VCS `P-2019.06-SP2-9`；numpy 2.3.5 |
| 主机 | `gpupro6000c` |
| 墙钟 | 两次编译 + 12 组回放 + 1 次反压回归 = **4 分 47 秒**（`real 4m46.897s`） |

---

## 六、自洽校验

| 检查 | 结果 |
| --- | --- |
| `BW_PASS` | **12/12** + 反压 **1/1** |
| `cycles == compute + drain − cd + load + ctrl` | **12/12 成立** |
| `cd > 0` 当且仅当 `schedule == snapshot_resident` | ✓（脚本断言） |
| `cd ≤ min(compute, drain)` | 8,474 ≤ 8,736 ✓ |
| `load_compute_drain_overlap ≤ min(cd, load, ld)` | 760 ≤ 774（三组）、5,016 ≤ 5,142（high skip） |
| `max(issues_while_draining, beats_while_computing) ≤ cd` | 7,582 / 7,136 ≤ 8,474 ✓ |
| `stalls == 0`（正式 12 组） | ✓ 无输出反压 |
| `INPUT_WRITES ia=2520 weight=5760` | `resident` / `snapshot` 一致 |
| `weight_writes == TILES/reuse_tiles × K` | 40,320 = 56×720；5,760 = 8×720 |
| `issues` 匹配参考值 | 161,280 / 122,720 / 15,192 |
| 输入摘要 | 4 个 `.mem` 的 SHA256 逐文件复核 |
| low/high 权重同一份 | `digest` 相等（脚本断言） |
| 稀疏率与端点一致 | `unique_zero_groups == round(20160 × bp / 10000)` |

---

## 七、三点重要限制

### 1. 物理时序未验证

`V2_ACC_SNAPSHOT` **从未综合布线**。5 ns 只是本次仿真的时钟设定。
`66a39ff` 的收敛结论（WNS +0.104 / WHS +0.049 / 0 失败端点）**不覆盖**这个版本。
`drain_q` 引入了新的寄存器和 `local_sums → drain_q` 的复制路径，
对 `clear_e5` 那条已收敛的窄边界有未知影响，**不能据本轮结果宣称仍在 200 MHz 收敛**。

### 2. 资源增量是代码推算，不是综合结果

`drain_q` 在 `g_col_acc` 的 `g_row_acc` 内，按 `P × C = 8 × 256 = 2,048` 个 PE 各 16 位：

$$2{,}048 \times 16 = 32{,}768\ \text{FF}$$

相对 `66a39ff` 的 83,193 FF 约 **+39 %**（XC7VX690T 的 9.6 % → 13.4 %）。
实际数量需综合确认，且可能因 `local_sums` 窄化为 16 位而部分抵消。

### 3. `throughput_gmac_s` 是等效 dense 吞吐

`high snapshot skip` 报 691.92 GMAC/s，远超 `P×C × 200 MHz = 409.6 GMAC/s` 阵列上限。
真实发射率 = 15,192 / 21,311 = **0.713 MAC/拍/集群**，与 `pe_util_pct` 71.29 % 一致。
论文引用时须改称 *effective throughput*，或直接报发射率。

---

## 八、已排除的怀疑

| 怀疑 | 排除依据 |
| --- | --- |
| 重叠是计量口径变化 | 三种单寄存器配置 `cd` 全为 0、`exposed_drain` 全为 8,736 |
| 双寄存器改变了计算量 | `compute_cycles` dense 163,520 / low-skip 124,960 / high-skip 19,392，与单寄存器逐项相同 |
| 双寄存器改变了 golden | 12 组全 `BW_PASS`，共 7,168 个输出向量/组 |
| 加速来自权重驻留而非双寄存器 | `resident` 与 `snapshot_resident` 同为 7 路驻留、同 `weight_writes` 5,760，唯一差别是 ACC 结构 |
| 反压测试只是形式 | 512 拍反压 → `blocked_snapshot=499`，若 B 未隔离必然覆盖，`BW_PASS` 会失败 |
| 本轮结果与 `22b173a` 不一致 | `high` 的 6 组逐拍相同 |
| 两档稀疏率共用权重有误 | `digest` 断言相等，`weight.mem` SHA256 与 `22b173a` 一致 |

---

## 九、文件清单

### 顶层

| 文件 | 内容 |
| --- | --- |
| `metrics.csv` | **12 行**，含 `compute_drain_overlap`、`exposed_drain_cycles`、`snapshot_wait_cycles`、`issues_while_draining`、`beats_while_computing`、`speedup_vs_serial_resident` |
| `inputs_low.json` | low 档：`bg_percent` 23.908730158730158、`issues` [161280, 122720]、4 个 SHA256 |
| `inputs_high.json` | high 档：`bg_percent` 90.58035714285714、`issues` [161280, 15192] |
| `README.md` | 本文件 |

### `<profile>/<schedule>/<mode>/`（24 文件）

`low|high` × `reload|resident|snapshot_resident` × `dense|skip`，每目录含：

| 文件 | 内容 |
| --- | --- |
| `rtl.log` | VCS 回放输出，含 `INPUT_WRITES`、`CONCURRENT`、`OVERLAP`、`BW_PASS` |
| `metrics.txt` | 十个整数：`start end issues compute drain loadonly control lc ld writes` |

### `backpressure/`

`rtl.log` —— 512 拍输出反压定向回归，`blocked_snapshot=499`、`BW_PASS`。

26 个数据文件全部 `cmp` 逐字节校验与 `build/` 一致（OK=26，BAD=0），共 1.4 MB。

**未提交**：`low/`、`high/` 下的 `.mem` 输入（各约 19.7 MB，共 39.5 MB）——
可由 `prepare-suite --seed 20261130` 确定性重建，SHA256 已记录在 `inputs_*.json`。
另不含 `compile_serial/`、`compile_snapshot/`（VCS 中间产物）、`ucli.key`。

---

## 十、复现命令

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only   # 6a37d3b
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9

exp=build/gate-acc-snapshot16
python3 v2/sim/soft16/weight_reuse.py prepare-suite "$exp"        # 5 秒
python3 v2/sim/soft16/weight_reuse.py rtl-suite "$exp" --sim vcs   # 4 分 47 秒
```

终端直接打印四行对照（`serial reload / serial resident / snapshot resident / snapshot gain`），
完整结果在 `$exp/metrics.csv`。

---

## 十一、与其它实验的关系

| 实验 | 变更 | 关键结论 |
| --- | --- | --- |
| [`soft16_bg_bandwidth_0252bae`](../soft16_bg_bandwidth_0252bae/README.md) | 无（仅改 TB 带宽） | 每拍必须写 128 B W4 一行 → W 写入是硬下限，27.2 GB/s 载荷上限 |
| [`gate_wreuse_22b173a`](../gate_wreuse_22b173a/README.md) | 无（仅改 TB 调度） | W 常驻把输入字节减少 80.68 %，skip 端到端 2.3181× |
| **本轮 `6a37d3b`** | **RTL：每 PE 加 16 位 B 寄存器** | **drain 与 compute 重叠 8,474 拍，skip 再快 1.3976×（high）/ 1.0668×（low）** |

三轮的加速比不可直接连乘：`gate_wreuse` 的 2.3181× 混合了"量减"与"瓶颈迁移"，
本轮 1.3976× 是在其之上叠加的独立效应。若需完整的端到端叙述，应给出
`reload dense` → `snapshot_resident skip` 的比值（high 档 173,481 / 21,311 = **8.14×**），
并同时说明该比值包含稀疏、W 驻留、ACC 双缓冲三种机制。
