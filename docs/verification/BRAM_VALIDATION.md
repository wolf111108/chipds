# BRAM 后端验证记录（2026-11-01）

基于远端 `docs/bsc-dsp-v2-spec` 的 `b1c363e7fc5f6f9e94b307b8be12bb5193fd564d` 修改。此记录只描述本次BRAM替换；[既有完整基线](VALIDATION.md)中的UVM/DSP结果不等同于对本次改动重新执行。

## 已执行

| 检查 | 结果 |
| --- | --- |
| RTL风格 | 20个生产文件，0违规 |
| pyslang 12.1.0，普通及SYNTHESIS模式 | P2/C16、P4/C32、P2/C48、P8/C256全部0错误、0新增警告；保留既有穷尽case说明及6项仅断言使用信号豁免 |
| Python参考模型 | 38/38通过 |
| Icarus BRAM，P2/C48 seed1 | 深度1/17/768及store全部通过；4个故意破坏期望值的负例均被检出 |
| Icarus BRAM，P4/C80 seed7 | 同上，覆盖5个WEIGHT bank的非二次幂寻址 |
| Icarus BRAM，P8/C256 seed42 | 同上，覆盖16个WEIGHT bank及双BG bank |
| Icarus整机，P2/C16 seed1 | 53完成、3复位取消、782输出匹配、27510周期；负例被检出 |
| 缺少BMG的IP模式编译 | 按预期失败，不能静默落回模型 |
| 同址读写负例 | 按预期触发碰撞fatal |
| ready/valid四态检查 | 已知值通过；valid/ready各自的X和Z均触发fatal |
| Vivado Tcl结构 | 三个脚本通过Tcl语句完整性检查；这不是Vivado命令执行 |

各store配置均得到ACT=292、WEIGHT=774、复位取消=4；周期分别为6489、9947、27617。测试以外部平坦字节布局计算期望值，不读取DUT内部存储，检查所有6×48 BG tile和768个权重行、所有单字节mask、非法装载地址、装载应答保持、E2发布/E3最早消费、独立背压及复位保留数据。

本次也修正了两处Icarus兼容问题：装载地址判定使用连续函数调用，避免时间零输入全零时组合过程未求值；ready/valid检查改用显式四态比较，避免对拼接表达式使用`$isunknown`时误报，同时保持X/Z检测。

## 复现和证据

[BRAM使用说明](../rtl_v2/BRAM_BACKEND.md)列出完整运行命令。使用`python sim_v2/run.py bram --p P --c C --seed SEED --check-checker`，以及`core`入口运行整机。结果摘要和仿真日志归档于[bram_results.json](results/bram_results.json)；本次改动的代码SHA256见[bram_source_sha256.json](results/bram_source_sha256.json)。归档不把本地临时快照的Git编号当作远端提交编号。

## 扩展整机运行的限制

额外尝试了P8/C256 seed42整机回归。Icarus和Verilator的长时间运行在本次会话中主动中止，未得到最终PASS，不能计入通过项；Verilator初次运行还出现退出139，提高栈限制后的运行未立即退出但也未完成。这里不据此判断最大配置整机通过或失败。最大配置的BRAM/store定向测试已经完成并通过。

## 未执行边界

当前环境没有Vivado，未执行真实BMG生成/仿真、UNISIM、综合资源映射、布局布线/STA或VC709板上测试。`--synthesis`仅是带宏的静态编译。`create_bram_ip.tcl`和`sim_bram.tcl`提供实际IP替换与对照验证入口，其Vivado兼容性仍需在目标工具版本确认。没有把行为仿真结果作为硬件通过依据。
