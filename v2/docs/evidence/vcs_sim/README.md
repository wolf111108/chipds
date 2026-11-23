# VCS 仿真原始日志

EN: Raw Synopsys VCS logs and metrics JSON produced by `v2/sim/quick/profile.py`
    and `v2/scripts/run_uvm.sh`. Files are unedited tool/testbench output.
CN: Synopsys VCS 运行的原始日志与 `metrics.json`，由 `v2/sim/quick/profile.py`
    与 `v2/scripts/run_uvm.sh` 产生，文件未经编辑。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@77b90e9` |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9（Linux 64） |
| UVM | VCS 自带 uvm-1.2 库（`-ntb_opts uvm-1.2`） |
| 主机 / 时间 | gpupro6000c，2026-11-23 |
| DSP 模型 | 可移植行为模型（`BG_PE_BEHAVIORAL`），未加载 UNISIM |

为使 `profile.py` 支持 VCS，本地曾加入 `--sim vcs` 后端（`+define+`、`-Mdir=<dir>`、
显式 `-top`）。该改动未随本次提交推送；本目录只保存运行产物。

## 目录

### `small/` — P2/C7/K17 + 17 + 3

```bash
bash v2/scripts/run_quick.sh --sim vcs --p 2 --c 7 --k 17 --last-k 3 \
  --out build/v2-small-vcs
```

| 文件 | 内容 |
| --- | --- |
| `metrics.json` | 三种模式的周期、输入哈希与期望发射数 |
| `tb_v2_pe.log`、`tb_v2_dequant.log` | PE 与反量化单元测试输出（含 `UNIT_PASS`） |
| `tb_v2_pe_compile.log`、`tb_v2_dequant_compile.log`、`tb_v2_gemm_compile.log` | VCS 编译日志 |
| `skip.log`、`dense.log`、`skip_stalled.log` | 整核三种模式的仿真输出 |

`skip.log`/`dense.log`/`skip_stalled.log` 中的 `TILE`、`DRAIN`、`GEMM_PASS` 行为逐拍原始记录。

### `full/` — P8/C256/K768，两个 K tile

```bash
bash v2/scripts/run_quick.sh --sim vcs --p 8 --c 256 --k 768 --tiles 2 \
  --pattern half --out build/v2-full-vcs
python3 v2/model/bandwidth.py build/v2-full-vcs/metrics.json --bandwidth 384
```

文件集合同 `small/`。`metrics.json` 记录两个 tile 的装载、计算、排出周期与向量 SHA256。

### `uvm/` — P8/C256/K768，三个种子

```bash
P=8 C=256 K=768 BUILD_DIR=$PWD/build/v2-uvm-full \
  bash v2/scripts/run_uvm.sh 101 202 303
```

| 文件 | 内容 |
| --- | --- |
| `seed_101.log`、`seed_202.log`、`seed_303.log` | 各种子完整 UVM 报告，含 `[MATRIX_UVM_PASS]` 与 UVM 计数 |
| `compile.log` | 一次编译的 VCS 日志（三个种子复用同一 `simv`） |

## 原文摘要（不作为结论替代）

- 小阵列：`compute=[56, 62, 18]`（skip）/ `[77, 77, 21]`（dense），`drain=22`，输出 14；
  受反压时 `drain=39`。
- 目标阵列：`compute=[1602, 1585]`（skip）/ `[3081, 3081]`（dense），`drain=2056`，
  输出 2048；受反压时 `drain=3814`。
- UVM：三个种子各有 24,576 个输出匹配，`UVM_ERROR : 0`、`UVM_FATAL : 0`。
