# VC709 第一版 NPU / 上板验证平台

本目录对应 **2026-11-02 重新构建**的实现。源代码基线为 `wolf111108/chipds` 的 `docs/bsc-dsp-v2-spec @ 2956a1683b52a9d189afbd53df4c6b78ff20393b`。没有继承此前丢失实现的测试结论。

## 1. 在本地运行功能仿真

解压后进入 `chipds-vc709-v1/`。先运行 `python verify_delivery.py` 核对交付文件字节，再从工程根目录执行以下命令。需要 **Python 3.10+、Icarus Verilog 12+**，`iverilog`、`vvp` 在 PATH。功能仿真只使用 Python 标准库，不需要 NumPy、pyserial、Vivado 或 UVM。

```sh
# Linux/WSL：在自己的包管理环境安装 Python、Icarus；检查版本。
python --version
iverilog -V
vvp -V

# 首先执行小配置 smoke，包含故意破坏期望值的检查器负例。
python sim_board/run.py --suite smoke --check-checker

# 全量数值/协议回归 + 真实 UART 引脚波形级闭环。
python sim_board/run.py --suite full --physical --check-checker
```

Linux 上命令名为 `python3` 时统一替换 `python`。macOS 可使用 Homebrew 的 Icarus；Windows 建议在 WSL 中执行。不要用 Icarus 跑 UVM class 环境。

默认 P2/C16 保留原计算架构，减少首轮仿真工作量。GEMM 实际执行原 `bsc_accel_v2`、BSC、DSP packing 和量化 RTL。乘法器使用仓库的可移植流水模型；没有用 Python 结果替代 DUT。

`--backend native` 表示平台私有 128 位事务接口直接接行为存储模型；这里的 native **不代表 MIG native app_* 接口**。`--backend axi` 经过真实 `mem128_axi512` RTL 和 AXI512 行为模型；默认两条路径都运行。

```sh
# 自定义配置。大阵列仿真明显更重，应先用小配置定位问题。
python sim_board/run.py --suite full --p 4 --c 80 --seed 7 --backend axi --timeout 1800

# 只生成可审计的激励和期望值。
python -m sim_board.generate build/my_vectors --full --p 2 --c 16 --seed 1
```

退出码 0 且 `results.json` 的 `status` 为 `PASS` 才表示整次运行通过。缺工具、编译失败、超时、数值错误和缺少 PASS 标记都会失败。`checker_negative.log` 中预期出现一次 `BOARD_MISMATCH` 和非零退出；runner 必须识别到该错误后才将负例记为通过。

输出位于 `sim_board/out/<suite>_p<P>_c<C>_seed<seed>/`，包括逐步骤日志、实际命令、工具版本、每个源码文件 SHA256、激励 SHA256、期望数据和 `results.json`。`--out PATH` 可分开保存多轮结果；默认同名目录会重用。`--waves` 会生成工程根目录的 `board.vcd`，仅用于指定问题，避免默认产生大波形。

## 2. 本地 UVM 入口

保留原 `sim_v2/` 不变，新增板级 UVM 放在 `sim_board/uvm/`，与便携仿真使用同一组独立 Python 期望值。

```sh
# VCS，需先加载带 UVM 1.2 的已授权工具环境。
python sim_board/run_uvm.py --sim vcs --suite full --backend axi

# Questa，明确提供自己的 UVM 1.2 源码。
python sim_board/run_uvm.py --sim questa --uvm-home /path/to/uvm-1.2 --suite full --backend axi

# 仅检查生成命令；不会被记录为仿真通过。
python sim_board/run_uvm.py --sim vcs --suite smoke --dry-run
```

UVM 环境包含 sequence、driver、接收采样、scoreboard、协议 covergroup 和 ready/valid/访存守恒检查。板级 UVM 从 UART 字节边界驱动，UART 引脚级时序由便携 `--physical` 和 `tb_uart` 单独验证。交付时没有运行商业 UVM 模拟器，不能将 dry-run 当作编译或运行通过。

## 3. 真板串口测试

先按 [BOARD_BUILD.md](BOARD_BUILD.md) 在本地生成/核验 IP、综合、布线并下载 bitstream。下列命令只用于真实串口，不是功能仿真的依赖。

```sh
python -m pip install -r host/board_v1/requirements.txt
python -m host.board_v1.client --port /dev/ttyUSB0 --baud 115200 --status-only
python -m host.board_v1.client --port /dev/ttyUSB0 --baud 115200 --report board_result.json
```

将端口替换为实际设备，例如 Windows 的 `COM5`。默认 115200、8N1、无硬件流控。测试客户端会查询 P/C、写 DDR、读回全部输入、写指令 BRAM、RUN、轮询 STATUS、读回 GEMM 与 Softmax 结果并逐项比较。脚本不会自动重发 RUN；通信超时后应复位并重新装载。

## 4. 文件入口

| 路径 | 内容 |
|---|---|
| `rtl_npu/npu_core.v` | 取指、顺序 DMA、GEMM/Softmax 调度、写回 |
| `rtl_npu/softmax_row.v` | 完整行 base-2 整数 Softmax |
| `rtl_npu/npu_divider*.v`、`udiv_iter.v` | 可移植除法器及 AMD DSP 型 Divider Generator 适配 |
| `rtl_board/board_platform.v` | Host 控制、指令 BRAM、NPU、存储所有权 |
| `rtl_board/uart_*.v` | 8N1 收发、固定帧、CRC、超时恢复 |
| `rtl_board/mem128_axi512.v` | 128 位事务到 MIG AXI512 的单笔访问适配 |
| `rtl_board/vc709_top.v` | 真板管脚层与 MIG/DSP 后端连接，待本地 Vivado 验证 |
| `host/board_v1/` | 协议、指令编码、矩阵打包、独立参考模型、串口客户端 |
| `sim_board/` | 便携 RTL testbench、行为存储、生成器、回归入口 |
| `sim_board/uvm/` | 板级 UVM 验证环境 |

详细设计见 [ARCHITECTURE.md](ARCHITECTURE.md)、[PROTOCOL.md](PROTOCOL.md)、[VERIFICATION.md](VERIFICATION.md)。真实执行证据见 `evidence/`；厂商依据见 [SOURCES.md](SOURCES.md)。
