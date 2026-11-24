# VCS 仿真原始日志（`fb080fe`）

EN: Raw Synopsys VCS output for the registered-handshake revision. Files are
    unedited simulator and testbench output.
CN: 握手寄存修订版的 Synopsys VCS 原始输出，文件未经编辑。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@fb080fe` |
| 仿真器 | Synopsys VCS P-2019.06-SP2-9（Linux 64） |
| UVM | VCS 自带 uvm-1.2 库（`-ntb_opts uvm-1.2`） |
| DSP 模型 | 可移植行为模型（`BG_PE_BEHAVIORAL`），未加载 UNISIM |
| 主机 / 时间 | gpupro6000c，2026-11-24 02:57–03:00 |

## 批量入口

`build/v2f-tests/run_all.sh`（未入库，位于被忽略的 `build/` 下）在本机依次执行
五个仿真步骤与两个布线步骤，把 `PASS/FAIL <名称> <秒>` 追加到 `status.txt`。
本目录的 `status.txt` 即该文件的原始副本。

## 目录

### `quick-small/` — 直连计算核，P2/C7/K17 + 17 + 3

```bash
bash v2/scripts/run_quick.sh --sim vcs --p 2 --c 7 --k 17 --last-k 3 \
  --out build/v2f-tests/quick-small
```

| 文件 | 内容 |
| --- | --- |
| `metrics.json` | 三种模式的周期、期望发射数、向量 SHA256 |
| `plane0_{skip,dense,skip_stalled}.log` | 逐拍 `TILE`/`DRAIN`/`GEMM_PASS` 原始记录 |
| `tb_v2_pe.log`、`tb_v2_dequant.log` | 单元测试输出（含 `UNIT_PASS`） |
| `tb_v2_*_compile.log` | VCS 编译日志 |

### `quick-full/` — 直连计算核，P8/C256/K768，两个 K tile

```bash
bash v2/scripts/run_quick.sh --sim vcs --p 8 --c 256 --k 768 --tiles 2 \
  --pattern half --out build/v2f-tests/quick-full
```

文件集合同 `quick-small/`。

### `buffered/` — 共享缓冲顶层 `v2_buffered_gemm`

```bash
bash v2/scripts/run_buffered.sh small vcs
bash v2/scripts/run_buffered.sh full  vcs
```

脚本在临时目录编译运行并清理，故保留完整标准输出。

### `uvm/` — P8/C256/K768，三个种子

```bash
P=8 C=256 K=768 BUILD_DIR=build/v2f-tests/uvm-full \
  bash v2/scripts/run_uvm.sh 101 202 303
```

## 原文摘要（不作为结论替代）

`status.txt`：

```
PASS quick-small 7s
PASS quick-full 8s
PASS buffered-small 3s
PASS buffered-full 4s
PASS uvm-full 51s
```

- `quick-small/metrics.json`：skip `compute_cycles=[22, 23, 11]`、dense `[26, 26, 12]`，
  `drain_cycles=22`，`output_beats=14`；受反压时 drain 41、stall 19。
- `quick-full/metrics.json`：skip `compute_cycles=[393, 393]`、dense `[777, 777]`，
  `drain_cycles=2056`，`output_beats=2048`；受反压时 drain 3815、stall 1759。
- `buffered/buffered-small.log`：
  `PASS shared stripe depth=22944 boundary_addresses=16 checked_reads=83`；
  `PASS buffered GEMM P=2 C=33 K_MAX=21 shared_words=158 computes=7 aligned_W_cycles=26/19 rows`。
- `buffered/buffered-full.log`：
  `PASS buffered GEMM P=8 C=256 K_MAX=768 shared_words=183552 computes=7 aligned_W_cycles=775/768 rows`。
  上一版 `980bd0e` 为 774 拍，本次增加 1 拍来自新增的主机写握手寄存，稳态仍为每拍一行。
- `uvm/seed_*.log`：三个种子均为
  `[MATRIX_UVM_PASS] cases=6 planes_per_case=4 outputs=98304`，
  `UVM_ERROR : 0`、`UVM_FATAL : 0`。

## 复现前提

`profile.py` 与 `run_buffered.sh` 的 `vcs` 选项由本机添加，未随仓库提交；复现时需先
具备该选项，其余文件全部来自未修改的 RTL 与测试平台。
