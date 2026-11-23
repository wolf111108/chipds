# VCS 仿真原始日志（时序修复后）

EN: Raw Synopsys VCS output for `980bd0e`. Files are unedited simulator and
    testbench output.
CN: `980bd0e` 的 Synopsys VCS 原始输出，文件未经编辑。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@980bd0e` |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9（Linux 64） |
| UVM | VCS 自带 uvm-1.2 库（`-ntb_opts uvm-1.2`） |
| DSP 模型 | 可移植行为模型（`BG_PE_BEHAVIORAL`），未加载 UNISIM |
| 主机 / 时间 | gpupro6000c，2026-11-24 01:31–01:33 |

为在本机使用 VCS，`v2/sim/quick/profile.py` 与 `v2/scripts/run_buffered.sh` 各加了
一个 `vcs` 后端（`+define+`、`-Mdir=<dir>`、显式 `-top`）。这两处脚本改动**未包含在
本目录**，复现时需先具备该选项；其余文件全部来自未修改的 RTL 与测试平台。

## 目录

### `small/` — 直连计算核，P2/C7/K17 + 17 + 3

```bash
bash v2/scripts/run_quick.sh --sim vcs --p 2 --c 7 --k 17 --last-k 3 \
  --out build/v2r-small-vcs
```

| 文件 | 内容 |
| --- | --- |
| `metrics.json` | 三种模式的周期、期望发射数、向量 SHA256（由 `profile.py` 解析下方日志得到） |
| `plane0_{skip,dense,skip_stalled}.log` | 整核三种模式的逐拍记录（原始 `TILE`/`DRAIN`/`GEMM_PASS` 行） |
| `tb_v2_pe.log`、`tb_v2_dequant.log` | 单元测试输出（含 `UNIT_PASS`） |
| `tb_v2_*_compile.log` | VCS 编译日志 |

每条 `TILE` 行的字段为 `索引 装载起始 装载结束 计算起始 计算完成 发射组数`，`DRAIN` 行为
`排出起始 排出完成 末个输出 输出拍数 反压拍数`。以小阵列 skip 为例，原文为：

```
TILE 0 11 27 28 50 13
TILE 1 29 45 50 73 14
TILE 2 51 53 73 84 2
DRAIN 84 106 105 14 0
GEMM_PASS
```

`metrics.json` 由此折算出 `compute_cycles = [22, 23, 11]`、`drain_cycles = 22`、`output_beats = 14`。

### `full/` — 直连计算核，P8/C256/K768，两个 K tile

```bash
bash v2/scripts/run_quick.sh --sim vcs --p 8 --c 256 --k 768 --tiles 2 \
  --pattern half --out build/v2r-full-vcs
```

文件集合同 `small/`。

### `buffered/` — 共享缓冲顶层 `v2_buffered_gemm`

```bash
bash v2/scripts/run_buffered.sh small vcs
bash v2/scripts/run_buffered.sh full  vcs
```

该脚本在临时目录中编译运行并清理，因此这里保留的是完整标准输出：

| 文件 | 内容 |
| --- | --- |
| `small.log` | 条带 RAM 单测与 P2/C33/K21 缓冲装载的回放 |
| `full.log` | P8/C256/K768 完整 3 MiB 配置的回放 |
| `summary.txt` | 上述两文件中的 `PASS` 行 |

### `uvm/` — P8/C256/K768，三个种子

```bash
P=8 C=256 K=768 BUILD_DIR=$PWD/build/v2r-uvm-full \
  bash v2/scripts/run_uvm.sh 101 202 303
```

| 文件 | 内容 |
| --- | --- |
| `seed_101.log`、`seed_202.log`、`seed_303.log` | 各种子完整 UVM 报告 |
| `compile.log` | 一次编译的 VCS 日志（三种子复用同一 `simv`） |

## 原文摘要（不作为结论替代）

- `buffered/small.log`：`PASS shared stripe depth=22944 boundary_addresses=16 checked_reads=83`；
  `PASS buffered GEMM P=2 C=33 K_MAX=21 shared_words=158 computes=7 aligned_W_cycles=25/19 rows`。
- `buffered/full.log`：`PASS buffered GEMM P=8 C=256 K_MAX=768 shared_words=183552 computes=7 aligned_W_cycles=774/768 rows`。
  对照 `45a5fc9` 的 769 拍，增加的是新增流水级的填充延迟，稳态仍为每拍一行。
- `small/plane0_*.log` + `small/metrics.json`：skip `compute_cycles=[22, 23, 11]`、
  dense `[26, 26, 12]`，`drain_cycles=22`，受反压时 41，`output_beats=14`。
- `full/plane0_*.log` + `full/metrics.json`：skip `compute_cycles=[393, 393]`、
  dense `[777, 777]`，`drain_cycles=2056`，受反压时 3815，`output_beats=2048`。
- `uvm/seed_*.log`：三个种子均为 `[MATRIX_UVM_PASS] cases=6 planes_per_case=4 outputs=98304`，
  `UVM_ERROR : 0`、`UVM_FATAL : 0`。

## 与上一轮的差异说明

`45a5fc9` 的入口日志在 `../vcs_sim/`。本版 `compute_cycles` 明显下降（小阵列 56→22，
目标阵列 1602→393），原因是窗口语义改为每窗口 16 个 K、单 digit 平面，属于接口变化
而非回归；`drain` 周期与输出数量保持不变。
