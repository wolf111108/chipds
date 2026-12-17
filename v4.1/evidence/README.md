# V4.1 首轮对照与板级接口检查

| 项目 | 结果 | 证据 |
|---|---|---|
| 六组 Linear 和 QK + Softmax | 87,040 个输出字节匹配 Python 参考，六组各自与 V3.1 的周期和读写拍数相同 | [V4.1 日志](run.log) · [V3.1 基准](../../v3.1/evidence/run.log) · [逐组 CSV](comparison.csv) |
| 量化前部分和 | 核对 481,280 个有符号平面和及其行号、列分组，范围 −831 至 1129 | [用例](jobs.txt) · [参考生成器](../sim/run.py) · [测试台](../sim/tb_system.sv) |
| V4 分页边界 | 512 × 8 个 K 位置，写满一个 4096 行 W 半区，探测 2047、2048、4095 行。读 8832 拍、写 40 拍，2560 字节均为 7 | [VCS 日志](run.log) |
| DMA 异常与恢复 | 单行读写、无复位重启、加载中复位、输出地址越界、RRESP 和 BRESP 错误注入均通过 | [VCS 日志](run.log) |
| 板级接口 | J1 MIG 4.2 和 VIO 3.0 生成成功。基于生成端口的复位、校准门控、VIO 写入和 B 响应测试通过 | [生成日志](gen.log) · [接线仿真](board.log) |

## 条件与边界

2026-12-13，gpupro6000a，仓库 HEAD 7eb83e1。V4.1 和依赖包含未跟踪文件，版本以 [源码摘要](sources.sha256) 及 [V3.1 摘要](../../v3.1/evidence/sources.sha256) 为准。VCS P-2019.06-SP2-9，Vivado 2018.3 build 2405991。首轮测试没有使用 DCP。

对比使用 V3.1 的六组种子 20261213 输入及其归档 VCS 日志。生成的 input.mem 和 gold.mem 已核对 [V3.1 哈希](../../v3.1/evidence/vectors.sha256)。[本轮哈希](vectors.sha256) 另含 planes.mem。比较时验证最终 DDR 字节、AXI 传输量、保护区和写响应，并记录周期差。V4 跨页测试单独运行，不进入六组统计。

本轮未发现失败用例，六组数据未出现最终平面和超过 ACC12 的情况，不能排除其他输入超范围。VCS 使用行为乘法器与 1 MiB AXI 存储模型。板级测试只提取 Vivado 生成的端口声明，手动驱动校准与响应信号。以上不覆盖物理 DDR3 校准、真实吞吐、时序或功耗。[系统编译](compile.log) 和 [板级编译](board_compile.log) 有操作系统、内核版本支持警告，Vivado 的用户 Tcl Store 不可写，已使用安装目录。

## 原始命令和文件

工具环境见 [复现说明](../README.md#复现)。在仓库根目录执行，IP 探针在独立目录运行。

```bash
python3 v4.1/sim/run.py "$PWD/v4.1/build/sim.DLsLXMqG"
(cd v4.1/build/ip.aYi95npx && vivado -mode batch -source probe.tcl > gen.log 2>&1)
bash v4.1/sim/check_board.sh v4.1/build/ip.aYi95npx/probe.srcs/sources_1/ip "$PWD/v4.1/build/board.UxYruUjq"
```

当次 probe.tcl 的内容如下，仓库内 [等效探针](../impl/probe.tcl) 使用相对路径。

```tcl
create_project probe . -part xc7vx690tffg1761-2
source /home/lfwang/lrn/chipds_new/v4.1/impl/gen_ip.tcl
puts GENERATED_OK
```

与各自 build 目录逐字节 cmp 核对 compile.log、run.log、jobs.txt、comparison.csv、gen.log、board_compile.log、board.log，7 OK，0 BAD。大向量及编译目录留在 build 下。
