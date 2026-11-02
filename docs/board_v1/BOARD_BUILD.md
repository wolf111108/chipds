# VC709 本地 IP 与真板工程入口（待工具验收）

便携功能仿真不需要此流程。本文件说明已写出的真板连接代码，以及尚未在 Vivado/板卡上执行的验收步骤；没有预生成或声称通过的bitstream。

## 1. 器件与边界

目标为 VC709 的 `xc7vx690tffg1761-2`（Virtex-7），第一版仅用J1 DDR3、板载USB-UART、固定200 MHz SYSCLK。官方预设为64位DDR3、1600 MT/s、4:1 PHY、512位AXI、32位AXI地址、1位ID。板级测试只开放低1 MiB地址窗口。

`vc709_top.v` 期望未编辑的J1预设生成 `design_1_mig_7series_1_0`，使用其 `ui_clk/ui_clk_sync_rst/mmcm_locked/init_calib_complete` 和 AXI接口。DDR管脚/时序由生成的MIG约束负责；`boards/vc709/board_v1.xdc` 仅约束板级时钟、复位、UART和指示灯。

这些是代码中的明确配置合同。当前缺少本地 Vivado 的IP生成/elaboration证据；生成版本端口变化必须对照 `.veo/.vho` 连接检查，不能直接忽略端口或约束报错。

## 2. 获取官方预设

```sh
python scripts/vivado/fetch_vc709_preset.py
```

脚本下载 XilinxBoardStore 的2022.2路径、VC709 1.8版本的原始 `mig_j1.prj` 和LICENSE，核对固定SHA256。产物在 `boards/vc709/vendor/`。下载失败或哈希不符就停止；不会自行改XML去适配错误的板卡。

官方配置未打包进本次源码；本地需访问其公开下载地址。已经存在且哈希匹配的文件可离线复用。预设存储器型号与实际DIMM不一致时，应先按MIG官方流程生成本板配置，并同时修改/核验适配合同。

## 3. 先验证真实 Divider Generator

```sh
python -m sim_board.generate build/divider_vectors
vivado -mode batch -source scripts/vivado/sim_divider_ip.tcl
```

选择 `div_gen 5.1` 的 High_Radix，50位signed dividend/quotient、50位signed divisor、fractional8、Blocking、outtready、aresetn。实际输入是48位无符号数零扩展，保证为正。High_Radix使用DSP；DSP48E1本身不提供一个可直接调用的通用除法指令。

`sim_divider_ip.tcl` 使用真实生成的AMD仿真模型，不包含 `sim_board/vc709_divider_stub.sv`。必须看到 `REAL_DIVIDER_IP_PASS`。便携回归中的 `divider_ip_interface_emulator` 仅验证AXIS握手、商提取、余数重建、背压和复位，不替代此步骤。

## 4. 建工程、综合、布线

```sh
# P C use_divider_ip action
vivado -mode batch -source scripts/vivado/create_board_v1.tcl -tclargs 2 16 1 project
vivado -mode batch -source scripts/vivado/create_board_v1.tcl -tclargs 2 16 1 synth
vivado -mode batch -source scripts/vivado/create_board_v1.tcl -tclargs 2 16 1 impl
```

1优先选择AMD DSP除法器；0显式选择可综合restoring后端。缺失IP时不会静默转成仿真stub。GEMM FPGA后端定义 `V2_USE_DSP48E1=1`；现有操作数BRAM采用综合推断模型 `V2_USE_BRAM_IP=0`。

输出目录 `build/board_v1_p2_c16_div1/`。脚本生成IP状态、综合/布线资源、DRC、时序与未约束路径报告；发现负setup/hold slack或DRC Error时不写bitstream。**仍须人工核对完整约束、CDC/RDC、警告和未约束路径报告，不能只看脚本正常退出。**

目标逻辑与UART均在MIG ui_clk域，预设UI目标200 MHz。旧core的100 MHz参考预算不能证明这个新目标已经收敛；任何Fmax/资源数字须以本地报告为准。P8/C256保留可配置入口，首轮建议先验证P2/C16。

## 5. 真板操作顺序

连接JTAG、USB-UART、板卡电源，确认实际DIMM和预设一致。按Vivado Hardware Manager下载本地验证后的bitstream，复位，等待校准指示，再运行串口 `--status-only`；calibrated=1且busy=0时执行demo。

```sh
python -m pip install -r host/board_v1/requirements.txt
python -m host.board_v1.client --port /dev/ttyUSB0 --status-only
python -m host.board_v1.client --port /dev/ttyUSB0 --report board_result.json
```

出现超时/校准丢失时保留日志，复位整个平台，重新装载指令与输入，不自动重发RUN。当前没有远程实际板卡连接，未执行上述真板操作。
