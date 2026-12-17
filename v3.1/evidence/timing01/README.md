# V3.1 第一轮时序修复

| 证据 | 结果 |
|---|---|
| [旧布线报告](routed_timing.rpt#L129) 和 [布线状态](routed_status.rpt) | 旧全系统 5 ns，WNS −0.929 ns，17,224 个 setup 失败端点，WHS +0.012 ns，无布线错误 |
| [旧 DCP 端点导出](paths.tsv) 与 [最差路径](worst.rpt) | 每个失败端点取最差 setup 路径。11,250 条由 snapshot_q 发起，28 条由 awindows 发起。仅拆地址算术无法覆盖主要违例 |
| [新 RTL 的 VCS 回放](run.log) 与 [编译日志](compile.log) | 6 个数值用例、错误响应、复位、重启、地址溢出与 IA 尾部重叠通过。仿真边界为 v31_control，不覆盖板级复位、PHY 和物理时序 |

2026-12-13，gpupro6000a，Vivado 2018.3、VCS P-2019.06-SP2-9。工作区未跟踪文件以 [源文件与旧 DCP 摘要](sources.sha256) 标识。测试输入沿用 [原向量](../vectors.sha256)。

从仓库根目录取旧 DCP 的绝对路径，在空目录使用 [paths.tcl](paths.tcl) 执行以下探针，见 [原始日志](probe.log)。

```bash
vivado -mode batch -source paths.tcl -tclargs /home/lfwang/lrn/chipds_new/v3.1/build/vc709.SqFaHgJI/routed.dcp
```

新 RTL 回归在仓库根目录执行。

```bash
python3 v3.1/sim/run.py /tmp/v31_timing_sim.EvCkh3t5
```

原报告、探针和 VCS 文件 cmp 为 8 OK / 0 BAD。这里的 routed 文件只属于旧实现。新实现以独立构建目录下的 first/ 和最终报告为准。
