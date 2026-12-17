# V3.1 首轮 RTL 回归与 IP 生成

| 检查 | 结果 | 原始文件 |
|---|---|---|
| Linear / QK 六个用例 | 全部按行列逐字节匹配，包括 Softmax 尾部填零。行为模型最大在途突发读 4、写 2 | [run.log](run.log)、[jobs.txt](jobs.txt) |
| VIO 后端、无复位重启、传输中复位、地址溢出、RRESP/BRESP | 通过 | [run.log](run.log) |
| Vivado J1 MIG 4.2、VIO 3.0 | IP 目标生成成功。未在此次测试进行 PHY 仿真、布线或上板 | [gen.log](gen.log) |

2026-12-13，gpupro6000a，HEAD 7eb83e1。V3 和 V3.1 源码当时未被 Git 跟踪，以 [sources.sha256](sources.sha256) 为准。VCS P-2019.06-SP2-9，Vivado 2018.3 build 2405991。无输入 DCP。输入为 Python 随机种子 20261213，见 [vectors.sha256](vectors.sha256)。[compile.log](compile.log) 中有操作系统与内核版本支持警告，Vivado 因用户 Tcl Store 不可写使用安装目录。

VCS 在仓库根目录执行，工具环境见 [上级说明](../README.md)。

```bash
python3 v3.1/sim/run.py /tmp/v31_1797101465419
```

IP 探针在空目录 /tmp/v31_ip.yBXHv8Y1 运行 `vivado -mode batch -source probe.tcl > gen.log 2>&1`。probe.tcl 内容如下。

```tcl
create_project probe . -part xc7vx690tffg1761-2
source /home/lfwang/lrn/chipds_new/v3.1/impl/gen_ip.tcl
puts GENERATED_OK
```

四份原始文件 run.log、compile.log、jobs.txt、gen.log 的 cmp 结果为 4 OK / 0 BAD。初次生成黄金文件时换行转义错误，已修正并重新回放。仿真计时含人为停顿，不能据此推断 MIG 持续带宽、校准成功或硬件时序。
