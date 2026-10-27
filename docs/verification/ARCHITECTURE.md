# 验证架构与旧环境复用边界

## 一、数值与协议采用独立判据

整机模型以输入镜像为唯一数据来源。monitor 在 `valid && ready` 的采样沿记录 load/cmd/out/status；模型按字节 strobe 更新四个 region，从 bitplane/sign 图像重建原始 signed A，从 weight 图像解释 signed W4/W8，从 QPARAM 取 bias/exponent。最终期望值直接计算完整 K 的 dense GEMM，再加入 bias、执行精确 PoT RNE 与饱和。

稀疏事件模型另外生成高 BG→低 BG、每组 seg 升序、段内 K 升序的有效项，预测 `issued_packs` 与 `skipped_packs`。最终结果仍由 dense 路径决定，避免 DUT 与稀疏软件模型共享同一索引错误。

```mermaid
flowchart TD
  S["job / load sequences"] --> D["ready-valid driver"]
  D --> DUT["实际 rtl_v2 DUT"]
  D --> M["被动 monitor"]
  DUT --> M
  M --> R["输入镜像 + dense / BSC oracle"]
  M --> C["scoreboard + 协议检查"]
  R --> C
  M --> F["functional coverage"]
```

UVM 整机环境使用明确的 `sample_cb`，输入 skew 为 `#1step`，取得接收边沿前的值；driver 在下降沿改变激励。unit 环境使用下降沿驱动和上升沿采样，在需要观察更新后寄存器状态时显式等待 `#1ps`。不要把更新后的 ready 与刚过去的接受事件混用。

## 二、两种验证粒度

**整机环境**只绑定 `bsc_accel_v2` 的公共端口。一个 host sequencer 管理 load、cmd、reset 和测试中的并发仲裁事务；三个 sink 的 ready 独立产生有界停顿。scoreboard 对每个已接受 job 登记期望输出、错误状态和期望统计，检查 first/last、坐标、顺序、值、饱和标志、busy、状态冻结及最终 outstanding。配置错误按规范优先级判断，非法 job 必须零输出。

**模块环境**实例化各模块的真实公共端口，通过 `UVM_TESTNAME` 选择激励和检查。PoT 使用完整 sequencer/driver/monitor/scoreboard/coverage；其余模块使用共享 UVM 生命周期和专用协议测试类、独立函数/队列模型。模块测试对任意延迟输出采用有界握手等待；仅规范明确固定的流水段检查精确周期。未选模块的初始输入保持安静，不能参与选中测试的通过判定。

M01 的完成事件缺口、M03 lookup 方向和 M10 reader_empty 缺口使当前公共端口不能表达全部规范。框架明确报告这些缺口；后续修正端口时同时更新 `v2_units_if.sv`、`tb_units.sv` 和对应测试。

## 三、复位与结束

同步 reset 取消未交付事务，清除 scoreboard 的活跃 job 和待返回队列，并累加 cancelled 统计；输入镜像遵守 RAM 不因 reset 清零的合同。每个成功 job 只有在全部 `M*N` 个输出真正握手后才允许出现成功 status，status 握手后才能接受下一个 job。量化器采用 `accepted = matched + reset_cancelled + pending`；队列深度不得超过三个弹性槽。

源端被阻塞时必须保持 valid 和全部 payload。随机 ready 有最大连续低电平周期，保证测试给出前进机会。另有硬件周期 watchdog 和 runner 的 wall-clock timeout；永久背压场景与被测设计死锁分开设计。

## 四、从旧 sim 复用的内容

| 旧资产 | 本次处理 | 理由 |
| --- | --- | --- |
| `sim/ben/top`、agent/env/sequencer/phase 组织 | 继承分层组织与 UVM 工厂/phase 惯例 | 保持项目熟悉的验证方式 |
| clock/reset VIP 的职责 | 为单核心时钟写轻量 tb 时钟与同步复位 | 旧多时钟及 pulse 协议不进入 v2 |
| driver 中按文件配置的意图 | 提供明确 v2 图像构建与字节 strobe | 新协议字段、布局和模式独立 |
| 旧 model/scoreboard 骨架 | 实现真正预测、配对、比较、出队、最终审计 | 旧代码没有完整端到端数值判定 |
| 旧层级 monitor / DPI `rm_main` | 保留旧目录；v2 不依赖其固定路径或内部信号 | 与重构后模块边界解耦 |
| `tests/dsp` | 原样复用，由新 runner 调用 | 保留已有穷举与标量 oracle 证据 |
| `rtl/dsp` | 仍使用原四个实现文件 | unit 阵列验证核对 v2 接入与退休合同 |

没有把旧 12bit 权重数据静默截断成 W8。需要迁移旧 fixture 时，先声明维度、原位宽、转置方式和量化策略，再重算 v2 golden；详见 `docs/verification/FIXTURES.md`。

## 五、编译边界

`sim_v2/tb/rtl_v2_compile.sv` 统一profile宏并在SystemVerilog模式包含生产`.v`文件，使仿真侧`$fatal`/`$isunknown`具有标准语义；综合逻辑仍保留Verilog写法。已删除过时的Verilog-2005关键词域限制。生产RTL避免保留字冲突：`job_controller` 输出 `context_o`，其余模块接收 `context_i`，`tile_issued` 事件展开为 `tile_issued_valid`/`tile_issued_payload`；`bsc_prepare_bank` 的释放事件端口为 `release_i`。因此单元 tb 的 named-port 绑定直接使用这些实际名称，不再需要 escaped identifier。映射关系见 `docs/spec_v2/03_MODULES.md` M03 表头与 `docs/rtl_v2/IMPLEMENTATION_NOTES.md`。

每份 filelist 明确列出四个 DSP 文件，旧 `rtl/filelist.f` 不参与，以免重复定义。P/C 测试 profile 在 include config 后局部覆写，默认 P8/C256；所有包布局继续从宏推导，禁止直接复制默认宽度到可变 P/C 的内部通道。

