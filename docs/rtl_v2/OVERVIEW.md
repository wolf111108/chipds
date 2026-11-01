# RTL v2 实现与构建

当前包含M00–M11的完整核心；功能、字段和周期以 [spec v1.1](../spec_v2/INDEX.md) 为准，当前检查证据见 [VALIDATION](../verification/VALIDATION.md)。本轮没有增加接口流水级或改变BG/PoT数值合同。

| 目录 | 模块/责任 |
| --- | --- |
| rtl_v2/control | job_controller：校验、静态context、start、排空/状态统计 |
| rtl_v2/memory | operand_store：128bit同步BRAM分bank、可替换BMG后端、ACT2/W4响应预留 |
| rtl_v2/bsc | frontend、两个prepare bank、zero_mask、addr_compact、sparse_issue |
| rtl_v2/compute | operand_join四槽、dsp_mac_array及影子退休流水 |
| rtl_v2/output | 单lane reader与3级弹性PoT量化 |
| rtl/dsp | 4个保留接口和周期的DSP算术模块/厂商wrapper |

生产源列表：`rtl_v2/filelist_v2.f`；参数：`config_v2.vh`，P=2/4/8，C=16..256且为16倍数。`V2_USE_DSP48E1=0`为可移植周期模型，1选择DSP48E1原语。

```sh
python scripts/check_rtl_style.py
python scripts/check_rtl_v2.py
python sim_v2/run.py core --p 2 --c 16 --seed 1 --check-checker
```

完整FPGA入口为`scripts/vivado/implement_rtl_v2.tcl`；行为RAM的资源映射和组合输出时序还须查看实际综合/实现报告。详见 [边界时序](../spec_v2/08_RTL_CONFORMANCE.md)。

[实现取舍记录](IMPLEMENTATION_NOTES.md)保留历次修改的原理；[系统外壳计划](WRAPPERS.md)单列板级CDC/DDR/旧接口适配，不混入已实现核心范围。


同步BRAM接口、bank映射、行为测试和BMG切换见 [BRAM_BACKEND](BRAM_BACKEND.md)。
