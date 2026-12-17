# chipds 智能体交接文档（AGENTS.md）

> 编写时间：2026-11-26 · 最近更新：**2026-12-01** · 分支 `feat/v2-minimal-sparse-gemm` @ **`a6c094b`** · 主机 `gpupro6000c`
> 面向对象：接手本仓库的下一个 AI 智能体（人或机器）。目标是一份文档即可开工，不必重读会话历史。

---

## 0. 四条最重要的规则（用户明确要求）

1. **先汇报，再修改。** 遇到问题或错误时不要立刻动手改仓库文件。
   允许：读文件、跑只读命令、跑测试、在 `/tmp` 写探针副本。
   禁止：未经明确批准编辑仓库内任何文件。
   原话：「之后遇到问题和错误不要第一时间做修改，需要先汇报出来，确认修改方案我明确要求修改后再修改」
2. **禁止轮询。** 长任务用 `setsid nohup cmd > /tmp/log 2>&1 < /dev/null & disown` 启动，然后**结束回合**。
   下一轮用 `read_file` / `list_dir` 读日志。**不要**在交互 shell 里写 `until ...; do sleep N; done` —— 它会把整个会话占死（见 §7.3）。
3. **证据优先于摘要。** 用户要求提交**原始工具输出**（`.rpt` / `.log` / `csv`），不是复述。证据目录约定见 §8。
4. **限制必须随引用标注。** 任何未综合/未布线/超物理上限的数字，引用时要同时写出限制条件（例：
   `V2_ACC_SNAPSHOT` 只有仿真周期，**没有**布线时序；`throughput_gmac_s` 是等效 dense 吞吐而非发射率）。

---

## 1. 项目概况

`chipds` 是一个 **BSC（Bit-Slice / 位切片稀疏）GEMM 加速器**研究工程，含 RTL、验证、综合/布线实验与 DSE 脚本。

- 上游仓库：`https://github.com/wolf111108/chipds.git`
- 当前主线分支：**`feat/v2-minimal-sparse-gemm`**
- 关键子目录：
  - `v2/rtl/`：v2 独立矩阵核 RTL（顶层 `v2_gemm_core`）
  - `v2/impl/`：OOC / 板级时序夹具与布线脚本
  - `v2/sim/`：仿真（`quick/` 定向、`bandwidth/` 带宽扫描、`soft16/` 完整测量）
  - `v2/docs/`：设计文档、`VERIFICATION.md`、`evidence/` 原始报告
  - `v2/scripts/run_route.sh`：Vivado OOC / 板级实现入口
  - `rtl/`、`rtl_npu/`、`rtl_v2/`：历史版本，一般不动

### 1.1 硬件目标

| 项 | 值 |
| --- | --- |
| 器件 | `xc7vx690tffg1761-2`（VC709） |
| 时钟 | 5.000 ns（200 MHz），`set_clock_uncertainty 0.200` |
| 阵列 | P=8 行、C=256 通道、K_MAX=768 |
| 排空 | `ROW_DRAIN_LANES` = 32 或 64（lane j 负责通道 `C/LANES` 连续段） |

### 1.2 五种累加器 / 写口配置（重要）

| 配置 | 开关 | ACC 实现 | 端到端加速比 | 布线 WNS |
| --- | --- | --- | ---: | ---: |
| row32（原） | `--soft16-plane` 之前 | DSP48E1 ×2388 | **1.8992** | +0.005 |
| soft16 L32 | `--soft16-plane` | LUT `signed [15:0]` ×340 | 1.79020 | +0.152 |
| **soft16 L64（基线）** | 默认（窄 IA 写口） | 同上 | **1.85105** | **+0.146** |
| soft16 L64 + 128 B IA 窗口 | `--window-serial` | 同上 | **无收益**（28/32 档与窄口逐拍相同，见 §4.4） | 见 §4.2 |
| soft16 L64 + IA 窗口 + **双 ACC 快照** | `--window-snapshot`（`V2_ACC_SNAPSHOT`） | 每 PE 多一个 16 位 `drain_q` | skip 再快 **1.07–1.40×** | 见 §4.2 |

**soft16 语义**：每次 `compute` 清 16 位累加器、只算一个 digit 平面，`drain` 排出该平面部分和；
核外按权重 1/4/16/64 把四个平面加权求和。
平面部分和上界：plane0 = 768×4×8 = 24,576，plane1–3 = 18,432（均 < 32767，不溢出）。

**双 ACC 快照语义**（`V2_ACC_SNAPSHOT`）：`drain_start` 时 B 寄存器（`drain_q`）复制 A（`local_sums`），
A 立刻可以接受下一次 `compute`，B 由输出 FSM 持有到 `last_transfer`。
效果是把 drain 藏进 compute：`compute_drain_overlap` 恒为 **8,474 拍**（与稀疏率无关），
`exposed_drain` 从 8,736 降到 **262**。代价约 **+32,768 FF**。

资源对比（64 路、窄 IA 写口）：LUT 59,860 / FF 83,193 / BRAM 320 / DSP 340
（row32 是 LUT 42,556 / BRAM 749 / DSP 2,388）。

---

## 2. 环境与工具链

### 2.1 主机 `gpupro6000c`

| 项 | 值 |
| --- | --- |
| CPU / RAM | 64 核 / 503 GB |
| `/home/lfwang` | isilon NAS，300 G 配额（曾用到 90%，注意大文件） |
| Python（系统） | `/usr/bin/python3` 3.12.10，有 `/usr/local/lib64` 的 numpy 2.3.5 |
| Python（conda `chipds`） | `/home/lfwang/.conda/envs/chipds/bin/python3` 3.12.15 |

### 2.2 工具加载（每条新 shell 都要做）

```bash
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9     # 全名带版本，没有短别名
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh   # vivado / xvlog / xelab / xsim
```

Vivado 2018.3 build 2405991，`XILINX_VIVADO=/home/lfwang/tools/Xilinx/Vivado/2018.3`。

### 2.3 Python 依赖

`chipds` 环境原有 `pyslang 9.1.0`、`matplotlib`；**2026-11-26 已补装 `numpy 2.5.5` + `pillow 13.0.0`**。
（此前 `matplotlib` 因缺 `PIL` 而不可导入，`run.py` 因缺 numpy 直接报 ModuleNotFoundError。）

装包用**直连**，比代理快 7 倍：

```bash
env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY \
  python3 -m pip install --proxy "" --no-cache-dir <pkg>
```

实测 pypi 直连 22 MB/s，走 `proxy.amsv.um:8080` 只有 3 MB/s。

---

## 3. 快速开始（复制粘贴可用）

```bash
cd /home/lfwang/lrn/chipds
git switch feat/v2-minimal-sparse-gemm && git pull --ff-only
source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9
source ~/tools/Xilinx/Vivado/2018.3/settings64.sh
```

### 3.1 功能性回归（VCS，秒级）

```bash
cd v2/sim/soft16
python3 run.py --sim vcs --soft16-plane <replay_dir> <out_dir>
```

### 3.2 完整 560 tile 测量（分钟级）

```bash
python3 v2/sim/soft16/measure.py full build/<replay> build/<out>
```

输出 `metrics.csv`（周期、延迟、PE 利用率、吞吐、加速比）。

### 3.3 带宽扫描

```bash
python3 v2/sim/soft16/measure.py sweep build/<replay> build/<out>
```

### 3.4 VC709 5 ns 实现（板级夹具，15–25 分钟）

```bash
bash v2/scripts/run_route.sh --soft16-plane build/soft16-l64-route
# 产物：stage.txt / summary.csv / routed_*_timing.rpt / config.txt
```

### 3.5 裸核 OOC + 证据打包（**推荐入口**，每条 20–90 分钟）

```bash
bash v2/scripts/route_standalone_core.sh --window-snapshot --postroute-opt build/gate-snapshot-200m
bash v2/scripts/route_standalone_core.sh --window-serial   --postroute-opt build/gate-serial-200m
# 自动产出 config.txt / summary.csv / routed_*.rpt / postroute/ / timing_evidence.tar.gz
echo $?   # 非 0 = 时序未收敛（属常态，不是脚本失败）
```

- `--window-serial`：只开 `IA_WINDOW_WRITE=1`（128 B IA 写口）。
- `--window-snapshot`：再加 `V2_ACC_SNAPSHOT`。
- 公共宏：`V2_SOFT16_PLANE V2_BARE_L64_WRITE_BUFFERS`；固定 `P=8 C=256 K_MAX=768`、64 路。
- `--postroute-opt` 只在 `stage.txt == routed_timing_failed` 时触发一轮 `ExploreWithHoldFix`，
  但**实测对输入 hold 完全无效**（见 §7.7）。

### 3.6 几种复用 / 稀疏率实验（纯 RTL 回放，分钟级，不产 SAIF）

```bash
# 权重驻留四组（reload / resident × dense / skip）
python3 v2/sim/soft16/weight_reuse.py prepare build/gate-wreuse16
python3 v2/sim/soft16/weight_reuse.py rtl     build/gate-wreuse16 --sim vcs

# 两档稀疏率 × 三配置 × dense/skip = 12 组，含 512 拍反压回归
python3 v2/sim/soft16/weight_reuse.py prepare-suite build/gate-acc-snapshot16
python3 v2/sim/soft16/weight_reuse.py rtl-suite     build/gate-acc-snapshot16 --sim vcs

# 50 % 中间点：三档同图用 --matched-suite（复用同份 W4 + 同 IA 生成法）
python3 v2/sim/soft16/average_snapshot.py prepare build/gate-matched-bg50 \
        --matched-suite build/gate-acc-snapshot16
python3 v2/sim/soft16/average_snapshot.py rtl build/gate-matched-bg50 --sim vcs

# 高稀疏端带宽扫描 / IA 宽口对照
python3 v2/sim/soft16/bg_extremes.py prepare build/bg-extremes32
python3 v2/sim/soft16/bg_extremes.py high-bandwidth build/bg-extremes32 [--ia-window]
```

---

## 4. 已知达标结果（可作为回归基线）

### 4.1 板级夹具 soft16 L64（`a4d9244`，窄 IA 写口）

| 项 | soft16 L64（`a4d9244`） |
| --- | --- |
| 加速比 | **1.85105**（dense 1,723,281 / skip 930,977 周期） |
| `cycles_per_drain` | 39.0（32 路为 71） |
| 延迟 | dense 8.6164 ms / skip 4.6549 ms |
| PE 利用率 | 93.59 % / 86.62 % |
| 吞吐 | 85.57 / 158.39 GMAC/s |
| 布线 | 113,385 / 113,385 全通，0 路由错误 |
| WNS / WHS | **+0.146 / 0.000**（0 失败端点） |

带宽扫描 14 点全过，32/64/128 GB/s 三档逐位相同（端口饱和，非加速比饱和）。

### 4.2 裸核 OOC 的 200 MHz 历程（六种结果，别混用）

| commit | 配置 | WNS / setup 失败 | WHS / hold 失败 | 可引用为「200 MHz 收敛」？ |
| --- | --- | --- | --- | --- |
| `a4d9244` | 窄 IA 写口裸核 | +0.005 / 0 | **−0.761 / 7,719** | ❌ 只能当 SAIF 源 |
| **`66a39ff`** | 窄 IA 写口裸核 | **+0.104 / 0** | **+0.049 / 0** | ✅ **已收敛（唯一一个）** |
| `9ca27d5` | `--window-serial` | +0.017 / 0 | −0.436 / 64 | ❌ hold 缺 64 条输入端口路径 |
| `9ca27d5` | `--window-snapshot` | −0.041 / 4 | −0.436 / 65 | ❌（优化后 −0.010 / 1） |
| `3f25e4e` | `--window-serial` | **−2.430 / 1,458** | **+0.033 / 0** ✅ | ❌ **hold 修好了，setup 崩了** |
| `3f25e4e` | `--window-snapshot` | −2.514 / 10,085 | −1.410 / 2 | ❌ |

四条关键事实：

1. **窄 IA 写口下 200 MHz 已真正收敛**（`66a39ff`：WNS +0.104 / WHS +0.049 / 两个方向均 0 失败端点）。
   办法是删掉 `valid_e5` 上冗余的 `!rst` 项（clear 在 ACC 更新时优先于 enable），共 −50 LUT1。
   **注意版本对应关系**：这个 DCP 只对「窄 IA 写口 + 单 ACC」的 RTL 成立。
   其后的 `0252bae`（IA 窗口）与 `6a37d3b`（快照）都改了 RTL，**必须重新布线才能声称收敛**。
2. **128 B IA 写口的 hold 缺口与快照无关**。`--window-serial` 与 `--window-snapshot`
   最差 hold 同为 **−0.436 ns**，都是 `act_we → u_mm_tile_ram_act/memory_reg_0/ENARDEN`，
   数据通路 **0.510 ns 全是走线（0 逻辑级）**，根因是 `core_ooc.xdc` 的 `set_input_delay -min 0.000`。
3. **快照寄存器银行自己不在关键路径上**：`snapshot_{setup,hold}_{to,from}_bank.rpt` 四份报告
   在布线与优化后均 **0 违例**，匹配到 `matched_drain_registers=32768`。
   快照的代价是**资源 + 控制分发**：LUT +13,944（+21.1 %）、FF +33,120（+42.5 %）、
   可布网络 +32,625；新增 setup 违例中 3 个终点是 `valid_e5` / `clear_e5` / `drain_active`。
4. **`3f25e4e` 是一次负结果**：它把 hold 从 64 条清到 0（WHS +0.033），但 setup 从 +0.017 塔到 −2.430。
   根因是 `HD.CLK_SRC BUFGCTRL_X0Y16` 把 `clk` 端口 DCD 从 0.51–0.54 ns 抬到 1.57–1.90 ns，
   布线器用绕线换 hold（`route_design` 4 min 51 s → **1 h 13 min 52 s**），
   把一条 fo=64 的共享地址网络拉到 3.403 ns。**不能据它否定 `3f25e4e` 的 RTL 改动**。

---

### 4.3 性能基线：权重驻留 × ACC 快照（纯 RTL 回放）

固定 **16 GB/s、200 MHz**，一次完整 gate projection `[50,720] × [720,2048]` = **56 tile**，
同一份 W4（`resident_w.mem` SHA256 `87f9770a…`）、同一 `seed 20261130`。

**`skip` 周期（三档稀疏率同图，matched-suite）**：

| BG 零组 | `reload` | `resident` | **`snapshot_resident`** | 双寄存器增益 |
| ---: | ---: | ---: | ---: | ---: |
| 23.9087 % | 134,921 | 135,353 | **126,879** | 1.0668× |
| 50.0000 % | 92,841 | 93,273 | **84,799** | 1.0999× |
| 90.5804 % | 69,045 | 29,785 | **21,311** | 1.3976× |

`skip / dense`（`snapshot_resident`）：1.3039× / **1.9510×** / **7.7631×**。
三档 dense 逐拍相同（173,481 / 173,913 / 165,439）—— 这是同图可比的前提。

三条可直接引用的机制结论：

1. **双寄存器是常数节省，不是按比例提速**。`compute_drain_overlap` 在 **6 组独立输入**上恒为 **8,474**，
   `exposed_drain` 恒为 262，所以每组 `cycles` 的减少量**精确等于 8,474**
   （173,913−8,474=165,439；135,353−8,474=126,879；29,785−8,474=21,311）。
   相对增益只取决于基线长度，所以高稀疏端最大。
2. **`resident` 的拐点在 50 %–90 % 之间**。50 % 档 `resident` 仍比 `reload` **慢 432 拍**
   （与 23.91 % 档相同），90.58 % 才转为 −39,260。原因是首装量 132,480 B vs 97,920 B，差 34,560/80=432。
3. **输入字节不是唯一变量**。IA 零组总数同为 10,080 时，零组落在哪些 K 位置会差 **1,216 拍 `compute`**
   （Phase P 归档 vs 合成 BG）。**三档趋势图必须用 matched-suite，Phase P 只用于真实工作负载**。

### 4.4 带宽与功耗（有限制，引用必标）

| 项 | 值 | 限制 |
| --- | --- | --- |
| 窄口有效载荷上限 | **27.2 GB/s**（136 B/拍 ÷ 5 ns） | 扩 IA 写口到 128 B 仍为 27.2（`weight_writes` 是硬下限） |
| 高稀疏端窄口扫描 | `cycles − input_floor_cycles` 恒为 **521** | 六档 16–32 GB/s 精确验证 |
| 两 tile 门级功耗 | dense **3.331 W / 0.122864 mJ**，skip **3.738 W / 0.084759 mJ** | 仅 **2 tile**；外推到 560 tile 属推算非实测 |
| 32 tile 功耗 | **未完成** | SAIF 密度 794,108 B/cycle，四工况需 251.4 GB vs 76 GB 可用 |

---

## 5. 仍开放的缺陷：门级夹具 bit 0 丢失

> **状态（2026-12-01）：仍未修复，但已不再阻塞主线工作。**
> 门级功耗回放（`measure.py power2`）仍会在 beat 0 报 `Fatal: mismatch`；
> §4 的所有性能数字全部来自 **RTL 回放**，不依赖门级夹具，因此不受影响。
> 完整证据在 `v2/docs/evidence/soft16_power2_bg50_724f633/`，`v2/docs/VERIFICATION.md` 也有摘要。

### 5.1 症状

门级功耗回放（`measure.py power2`）在 **cycle 2242 / tile 0 plane 0 beat 0** 报
`Fatal: mismatch`。核输出 lane 0 的 ACC 是 **`0xFFFFFE5A`（−422）**，golden 是 **`0xFFFFFD8D`（−627）**，
差 **+205**。

### 5.2 已确定的事实链

| 结论 | 证据 |
| --- | --- |
| 偏差在**核输出端口之前**（夹具传递无误） | 同拍 `u_dut.out_acc_vec` 低 16 位也是 `0xFE5A` |
| 偏差发生在**累加（MAC）阶段**，不在 drain | 首次 `row_shift` 前 `PE[7,0]` 累加器已是 `0xFE5A` |
| ACC 每次增量都与 `term` 引脚一致 | `audit_pe7_terms.py`：`write_mismatches = 0`，`term_error = final_error = 205` |
| 720 拍里 **278 拍乘积错**（正负抵消后净 +205） | `term_mismatches = 278` |
| 错的模式 = **ch0 的 W4 补码 bit 0 恒为 0** | `clear_bit0` 模型 **720/720 命中**，`minus_one_only` 命中 0，其余模型有反例 |
| 差异就在**核边界输入** | 地址 14：`weight.mem`=TB=`1101`，而 `u_dut.weight_data` = `1100` |
| 网表连线本身**没问题** | `launch_q_reg[weight_data][0]` 全文唯一，`.Q`→`\launch_q[weight_data][0]` 单驱动，`u_dut` 直连 |
| `fixture.svh` 的 **1024 位绑定完整** | 4338–5361 连续 1024 行，bit0 的 RHS 就是 `weight_data[0]` |
| 字面量 force **能到 DUT** | B 试验：`want=0/1/0` → `q=0/1/0` → `dut=0/1/0` |
| 动态 RHS force **未生效** | A 试验：5 个地址 `tb=1` 但 `q=0`、`dut=0` |

**机制结论**：`initial force ... .Q = weight_data[0];` 的 RHS 在语句执行时刻被求值一次（t=0 时为 0），
之后不再跟随输入。正确写法是「跟随输入」的 force（见 §5.4 的 C/D 方案）。

### 5.3 已验证的两个修法（`check_fixture_bit0.py --verify-fix`）

| 方案 | 做法 | 写入口 | PE 720 拍 | 完整回放 |
| --- | --- | --- | --- | --- |
| **C** | `initial begin wait (rst == 0); #1; force PIN = weight_data[0]; end` | **20/20 match=1** | **MATCH，`pre_shift_acc` = −627** | `dense` **FAILED** |
| **D** | 每个下降沿后按 `weight_data[0]` 的稳定值施加字面量 force | **20/20 match=1** | **MATCH，`pre_shift_acc` = −627** | `dense` **FAILED** |

C/D 的 `tracks_input` 均为 `true`，且覆盖了 `0→1` 与 `1→0` 两个方向。

### 5.4 剩余失败的原因（已定位到方向，未最终证实）

C 修复后 lane 0 **已经完全正确**：

```
TB_ACC32   0xFFFFFD8D = -627     ✓
TB_FP32    0xC41CC000 = -627.0   ✓
DUT_ACC32  1111111111 zzzzzz 1111110110001101   （低16位 0xFD8D ✓，[21:16] 为 z）
```

但 `tb_stream.sv` 比对的是**整个 2048 位向量**，所以仍有其他 lane 失败。
最可能的原因是：**`check_fixture_bit0.py` 的 C/D 只改了 `weight_data[0]` 这一根**，
而同一缺陷会命中所有 channel 的 bit 0（`weight_data[4k]`，k = 1..255）。

**下一步建议（尚未执行）**：
1. 写一个逐 lane 比对探针，把 beat 0 的 64 个 lane 与 `plane.mem` 第 1 行逐 lane 对照，只打印不一致的 lane → 确认失败范围。
2. 确认后把「跟随输入」的绑定方式推广到**全部 1024 位**，写进 `v2/sim/soft16/fixture.py`（生成器），而不是只补丁 bit0。
3. 顺带修 `capture_q_reg[out_acc][16..21]` 的悬空（见 §5.5）。

### 5.5 另一个独立缺陷：端口上 6 位悬空

`core.v` 里 2,048 个 `capture_q_reg[out_acc][N]` 中有 **6 个 `.D` 引脚偏移 +6**：

| FF 实例 | `.D` 实际连接 |
| --- | --- |
| `capture_q_reg[out_acc][16..21]` | `result[out_acc][22..27]` |

后果：网表顶层出现 `wire [21:16]NLW_u_dut_out_acc_vec_UNCONNECTED;`，直接读核端口 `[21:16]` 得到 `zzzzzz`。
`fixture.py` 按 `.D` 采样，所以 TB 侧不回读 `z`，该缺陷只污染 `[21:16]` 的观测。
在 `golden = 0xFFFFFD8D` 时 `[23:16]` 期望本身就是 `0xFF`，镜像后仍 `0xFF`，**因此它不解释 +205**，与 bit0 缺陷相互独立。

---

## 6. 代码地图（改哪儿）

| 需求 | 文件 |
| --- | --- |
| BSC 稀疏语义（符号/取反/低组+1/跨 token OR 掩码） | `v2/rtl/mm_tile_frontend.sv:117-142` |
| 操作数 RAM 地址与深度 | `v2/rtl/mm_tile_frontend.sv`、`mm_tile_ram.sv`（`BANK_BITS`） |
| 权重读流水与分组 | `v2/rtl/mm_tile_frontend.sv` 的 `g_w_pipeline`（8 组 × 32 通道） |
| 128 B IA 窗口写入 | `mm_tile_frontend.sv` 的 `IA_WINDOW_WRITE`（`g_ia_data_block` / `DATA_BIT`） |
| PE 累加器（soft16 = LUT 16 位） | `v2/rtl/v2_pe_acc.sv` 的 `partial_q`（`use_dsp="no"`） |
| DSP 打包乘法 | `v2/rtl/v2_pe_cluster.sv:57-96`（`packed_a` / `packed_b` / `packed_product`） |
| **双 ACC 快照寄存器 B** | `v2/rtl/v2_pe_array.sv` 的 `g_col_acc` → `reg signed [15:0] drain_q` |
| 快照的 FSM 语义（`OVERLAP_DRAIN`） | `v2/rtl/v2_gemm_core.sv`（4 处：`ST_IDLE` 跳转 / `cmd_ready` / `partial_pending` / `drain_done`） |
| 排空 lane 映射 | `v2/rtl/v2_row_drain.sv`（`cfg_group` / `cfg_lane`） |
| 反量化与指数表 | `v2/rtl/v2_dequant.sv`、`v2_result_drain.sv` |
| 板级时序夹具（每端口位 launch/capture FF） | `v2/impl/v2_resident_registered.sv` |
| OOC 约束 | `v2/impl/core_ooc.xdc`（**hold 缺口的根源**） |
| ACC 站点分配 | `v2/impl/acc_column_placement.tcl` |
| 裸核 OOC 入口 / `--postroute-opt` | `v2/scripts/route_standalone_core.sh` → `run_route.sh` → `route.tcl` |
| 快照路径报告 | `v2/impl/report_snapshot_paths.tcl` |
| 布线后 hold 修复 | `v2/impl/repair_core_hold.tcl` |
| 门级端口适配器生成 | `v2/sim/soft16/fixture.py`（**bit0 缺陷修改点**） |
| 权重驻留 / 快照回放 | `v2/sim/soft16/weight_reuse.py`（`prepare` / `rtl` / `prepare-suite` / `rtl-suite`） |
| 50 % 中间点 | `v2/sim/soft16/average_snapshot.py`（`--replay` / `--matched-suite` / `--all-steps`） |
| 高稀疏端带宽扫描 | `v2/sim/soft16/bg_extremes.py`（`high-bandwidth [--ia-window]`） |

---

## 7. 工具使用经验（血泪教训，务必先读）

### 7.1 XSim 2018.3 内嵌 **Tcl 8.6**，不是 9.0

| 写法 | 结果 |
| --- | --- |
| `format %04b $n` | ❌ `bad field specifier "b"` |
| `scan $s %b n` | ❌ `bad scan conversion character "b"` |

**替代**：

```tcl
proc bin4 {n} { set s ""; foreach w {8 4 2 1} { append s [expr {($n & $w) ? 1 : 0}] }; return $s }
proc binval {bits} { set n 0; foreach b [split $bits ""] { set n [expr {$n*2 + $b}] }; return $n }
```

`format %x %d %o` 和 `scan %x` 都正常。

### 7.2 无法用路径直接访问 escaped 实例名

`/tb_bw/core/\launch_q_reg[weight_data][0] .Q` 会报
`ERROR: [Simtcl 6-8] No such HDL object`。

**正确做法**（本仓库所有可用探针都这么写）：

```tcl
current_scope /tb_bw/core
set hits {}
foreach s [get_scopes *] {
    set leaf [lindex [split [string trim $s] /] end]
    if {[string trimleft $leaf "\\"] eq {launch_q_reg[weight_data][0]}} { lappend hits $s }
}
if {[llength $hits] != 1} { error "matched [llength $hits]" }
current_scope [lindex $hits 0]
set q [get_objects Q]
```

### 7.3 终端与后台运行

| 现象 | 原因 / 对策 |
| --- | --- |
| 命令被回显但完全不执行（连 `echo` 都无输出） | 交互 shell 被占住。**别 kill**（会断 SSH）。新开终端，或把输出重定向到文件后 `read_file` |
| `sleep` / `until ...; do sleep N; done` | 在工具终端里不会真正阻塞（空闲判定立即返回），而且会占死会话。**长任务必须 `setsid nohup ... & disown` 后结束回合** |
| VS Code 任务终端不执行 | 本机实测不可靠，优先用 `run_in_terminal` + 文件重定向 |

健康的后台启动模板：

```bash
setsid nohup <cmd> > /tmp/<name>.log 2>&1 < /dev/null & disown
```

### 7.4 `get_value` 的位宽陷阱

- `get_value -radix bin` 对 **2048 位对象截断**：返回 512 字符 + `...`（长度 515）。
  → **必须逐位读取**：`for i in 31..0 { get_value -radix bin "$base\[$i\]" }`。
- 但**路径里的 `[` 不能加反斜杠**（那是 Tcl 的 `format` 字符串，反斜杠会被保留）：
  在 `format {%s[%d]}` 里写 `\[` 会让路径带字面反斜杠 → 全部解析失败。
- VCD 的 `$var` 头部给出**真实位宽**，判断语义前必须先看它。曾经把 1 位对象当 16 位累加器，
  得出过完全错误的结论。

### 7.5 门级 testbench 的编译开关

`v2/sim/soft16/tb_stream.sv` 有分支：

```systemverilog
`ifdef BW_REGISTERED_FIXTURE
    `include "fixture.svh"          // core = v2_resident_registered（正确）
`else
    v2_gemm_core core(...);          // 裸核，默认参数（错误）
`endif
```

必须同时给：`-i <导出目录> -d BW_REGISTERED_FIXTURE -d BW_NETLIST -d SOFT_LANES=64 -d BW_K=720 -d RATE=80`。
**只给 `BW_NETLIST`** 会实例化裸核，此时 `core.\capture_q_reg[...]` 层次名不存在，
`$display` 会打出成片 `z`，极易误判为网表缺陷（本仓库曾因此写出过错误结论）。

### 7.6 其它小坑

- `rg` **未安装**，用 `grep -n -A/-B/-F`。
- `grep_search` 的显示有上限（"Found 501 matches ... showing 100"），**不要用它的条数做统计**。
  统计请用 Python 或 `grep -c`。
- `grep '^Slack \(VIOLATED\)'` 会失败（括号被当字面量）。读 `Design Timing Summary` 的数值行，
  或用 Python `text.count("Slack (VIOLATED)")`。
- `vivado.log` / `*.log` 被 `.gitignore` 忽略，**提交证据需 `git add -f`**。
- DCP 50–75 MB **从不提交**。
- `open_checkpoint` 会把设计名改成 `checkpoint_<文件名>`，严格相等判断会失败
  （`power.tcl` 曾因此必失败，已改为 `ni {v2_gemm_core checkpoint_v2_gemm_core_routed}`）。
- 门级 elaborate（3.19 M 对象，`-debug all`）约 **7–10 分钟**；`run 11207 ns` 约 2.5 分钟（CPU 仅 0.05 s）。
  单次 `core.saif` 曾达 **5.96 GB**，磁盘只有 300 G，注意清理。
- **`read_saif -out_file` 在 NFS 上是灾难**：39.2 M 次写、均值 109.5 B → 4 KB NFS 块上 **26.8× 写放大**
  （4.30 GB 逻辑 → 115.3 GB 物理），墙钟 **5 h 25 min**。**不传 `-out_file` 后 6 min 47 s（48×）** 且不写任何文件。
  生成 SAIF 时务必省略该参数。
- `report_switching_activity` **必须给对象列表**，否则 `Vivado 12-1004 Please provide a list of objects`，
  在注解已成功之后中止整个 run（`-all` 也不能替代显式 probe 列表）。
- `route_standalone_core.sh` 的退出码**非 0 是常态**（= 时序未收敛），不代表脚本失败。
- **`average_snapshot.py --replay` 的默认值 `build/bg50` 在本机不存在**。
  归档回放在 `build/phasep-full-96l85t12`（`workload.json` 的 `replay` 字段指向它），
  用它之前先核对 `act.mem` = `9d6b097f…`、`weight.mem` = `ce747e99…` 与 `workload.json` 一致。
- 三档稀疏率同图必须用 `--matched-suite build/gate-acc-snapshot16`，不要用 Phase P 归档版（差 1,216 拍 `compute`）。

### 7.7 `--postroute-opt` 对输入 hold 无效，而且会抬高 setup

`ExploreWithHoldFix` 只能处理**内部** hold。实测（`9ca27d5`）：64 条 `act_we` 输入路径一条未动，
只把 `out_ready` 的 −0.414 清掉（65 → 64），代价是插入 LUT1 缓冲链，setup 从 −0.041 → −0.010。

更危险的是**它能触发布线器用绕线换 hold**（`3f25e4e`）：一旦约束里出现
`set_property HD.CLK_SRC BUFGCTRL_X0Y16 [get_ports clk]`，`clk` 端口 DCD 从 0.51 ns 抬到 1.57–1.90 ns，
`route_design` 从 4 min 51 s 涨到 **1 h 13 min 52 s（15.2×）**，然后把 setup 从 +0.017 拉到 −2.430。
**看 hold 报告之前先看 `summary.csv` 的 WNS**，否则很容易把负结果当成成果。

---

## 8. 证据与提交约定

1. 每个实验一个目录：`v2/docs/evidence/<topic>_<短commit>/`。
2. 必含 `README.md`：**结论先行表** → 运行条件（源码 commit / 输入 / DCP SHA256 / 工具版本 / 主机）→
   原始命令 → 通过的阶段 → 失败的阶段 → **已排除的怀疑** → 文件清单。
3. 原始报告**原样复制**，不改写。复制后跑一遍 `cmp` 逐字节校验，把 OK/BAD 计数写进 README。
4. `v2/docs/VERIFICATION.md` 里加一节摘要，链到证据 README。
5. 提交信息用英文，写清「测了什么 / 结果是什么 / 为什么是这个结论」，不要只写 "update"。
6. **大输入不提交**：`.mem`（每个约 20 MB）可由 `seed` 确定性重建时，只提交 `inputs.json`（含 SHA256）。
   同理不提交 `compile/`、`csrc/`、`simv*`、`ucli.key`、`.dcp`。
7. **两套数据不能混图**：同一稀疏率但不同 IA 来源（真实 trace 去噪 vs 合成 BG 注入）
   会给出不同的 `compute_cycles`（实测差 1,216 拍）。在 README 里明确写哪套用于趋势图。
8. **限制随引用标注**：每条数字后面跟一句适用条件（几个 tile / 是否综合布线 / 是否实测）。

---

## 9. 术语表

| 术语 | 含义 |
| --- | --- |
| BSC | Bit-Slice / 位切片稀疏；按 digit 平面跳过零 |
| digit / plane | 一个 16 位操作数拆成 4 个 2 位 digit，对应 4 个计算平面 |
| soft16 | 每个平面用 16 位 LUT 累加器，核外按 1/4/16/64 加权 |
| drain / lane | 排空通道；64 路时 lane j 负责通道 `4j..4j+3` |
| 夹具（fixture） | `v2_resident_registered`，给每个核端口位加一个 launch source FF 和一个 capture sink FF |
| OOC | Out-of-Context 综合/实现，只布核、不含 IO |
| BG50 | 50 % BG 稀疏的派生输入（seed 42，`achieved_skip_fraction=0.5`） |
| `pre_shift_acc` | `PE[7,0]` 第一次 `row_shift` 之前的累加值，soft16 golden 应为 **−627** |
| `window-serial` / `--window-serial` | 128 B IA 写口，单 ACC（`IA_WINDOW_WRITE=1`） |
| `window-snapshot` / `--window-snapshot` | 再叠加双 ACC 快照（`V2_ACC_SNAPSHOT`） |
| `reload` / `resident` | 每 tile 重装 W / 每组 7 个 IA tile 共用一份 W |
| `snapshot_resident` | `resident` 调度 + 双 ACC 快照寄存器 |
| `compute_drain_overlap` | drain 与下一次 compute 重叠的拍数；快照版恒 **8,474** |
| `exposed_drain` | 仍暴露的 drain 拍数；单寄存器 8,736，快照 262 |
| `load_only` | 装载既未与 compute 也未与 drain 重叠的拍数 |
| matched-suite | 三档稀疏率共用同一份 W4 + 同一 `generate_ia` 的合成输入 |
| `throughput_gmac_s` | **等效 dense 吞吐**（分子恒为 `M×K×N`），**不是**发射率；可与 `P×C×200 MHz = 409.6` 做上限对照 |

---

## 10. 交接清单（拿到文档先做这五件事）

1. 四条规则，别犯（先汇报再修改、禁止轮询、证据优先、限制随引用标注）。
2. 跑第 3 节的快速开始，确认工具链可用（`vcs -ID`、`vivado -version`、`python3 -c "import numpy"`）。
3. 读第 4.2 节，**分清哪个 commit 才是真正的 200 MHz 收敛**（只有 `66a39ff`），
   不要把 `9ca27d5` / `3f25e4e` 的负结果当成果。
4. 读第 5 节，了解门级夹具 bit0 缺陷（仍未修，但已不阻塞 RTL 回放）。
5. 读第 7 节，避免重复已经踩过的坑（尤其 Tcl 8.6、`BW_REGISTERED_FIXTURE`、
   `read_saif -out_file`、`--postroute-opt` 对 hold 无效）。

---

## 11. 未完成的实验（接手可直接继续）

| 项 | 阻塞原因 | 建议方案 |
| --- | --- | --- |
| 32 tile 门级功耗 | SAIF 需 251.4 GB，磁盘只有 76 GB | A：逐工况跑完删（峰值 79.1 GB，需先清 13 GB）；B：稳态窗口；C：单工况 |
| 128 B IA / 快照版的 200 MHz | hold 缺口来自 `core_ooc.xdc` 的 `min 0.000` | 先给输入真实保持预算，或拆 setup/hold uncertainty，再重跑 |
| 门级夹具 bit0 | `initial force` 的 RHS 不跟随输入 | 把「跟随输入」的绑定推广到全部 1024 位（写进 `fixture.py` 生成器） |
| `pe_dsp` 功耗探针为 0 | `P*` glob 命中 `PATTERNBDETECT`；精确 `P` 又是降序位序 | 取「前两根**带网络**的引脚」；只影响 `activity_pe_dsp.rpt` |
