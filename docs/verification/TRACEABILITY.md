# Spec → 验证追踪

所有编号来自`docs/spec_v2/contracts.json.verification_requirements`。模型、自检、静态展开、真实RTL和UVM回归分别记录；未执行的层级保持OPEN。

| 合同编号 | 风险/验收点 | 独立检查器/测试 | 当前执行证据 |
| --- | --- | --- | --- |
| V2-RV-01 | 背压时valid、payload、tag和last保持；reset可取消 | v2_rv_assertions，整机13通道及单元DUT输出；checker负例 | VALIDATION：保持激励与数值负例分别记录 |
| V2-EVT-01 | 空/非空desc均关闭一次；连续事件；无valid不重复计数 | v2_job_controller_completion_test；v2_core_accounting | completion与core结果分列 |
| V2-OWN-01 | ACT容量2、W容量4，不可停返回预留 | v2_operand_store_test；独立req-rsp计数 | units/core回归 |
| V2-OWN-02 | issue=w_req原子接受，join≤4且有序提交 | v2_operand_join_test（乱序返回）；v2_core_accounting | units/core回归 |
| V2-DRAIN-01 | 退休对应已接受MAC；最终空tile后仍排空 | completion；v2_dsp_mac_array_test；core计数 | units/core回归 |
| V2-CTX-01 | context/活动QPARAM锁到status fire | core checker；UVM system scoreboard；controller completion | core/UVM分别记录 |
| V2-OUT-01 | M*N结果，最后接受才成功；status全字段冻结 | dense oracle、system scoreboard、portable精确status比较 | core/UVM分别记录 |
| V2-RST-01 | RUN/输出阻塞/STATUS复位取消，后续job无旧结果 | v2_system_reset_test；portable三处取消+新job | completed/cancelled计数及复位检查 |
| V2-NUM-01 | BG补偿、W4高半字节忽略、signed扩展、RNE/saturation | Python dense与sparse交叉；DSP穷举；Fraction量化；40模式core/UVM | models/dsp/quant/core/UVM分别记录 |
| V2-PAR-01 | P合法集合、C非二次幂、边界一致 | check_rtl_v2四配置、参数拒绝测试、Profile校验 | 静态/运行负例 |

## 新旧框架差异

| 基线问题 | 本轮处理 | 防止的假通过 |
| --- | --- | --- |
| completion固定报已不存在的端口缺口 | 真实事件驱动，加入units默认矩阵 | 不再用基础非法命令测试代称完成路径已测 |
| assertions文件存在但没有实例 | 接入UVM system、units、portable core | 文件存在不等于断言执行 |
| 仅最终输出验证，内部信用错误定位晚 | 用公开通道事件独立记账 | 不读取DUT私有count来验证同一个count |
| 覆盖率bins写死P8/C256 | 编译profile决定rows/channels合法bins | 小profile不再留下无法达到的大小边界 |
| quant依赖$urandom线程播种 | 私有xorshift流由seed初始化 | 不同seed确实改变背压轨迹 |
| lint依赖9.1但RTL检查用12.1 | 统一12.1.0及Driver导入 | 避免同仓库工具API漂移 |
| 没有可移植整机验证入口 | core连接真实RTL，复用独立模型/协议检查 | 模型自测不能冒充RTL运行 |
| 历史/当前结果混排 | history归档；VALIDATION写本版环境/命令/hash | 不沿用历史覆盖率为当前结论 |

最终DSP累计守恒移到UVM check_phase，以持久字段记录跨job计数；report_phase仅在check_phase无错误后输出通过标记。量化宏与end分行；UVM包装层去除过时的1364关键词限制。
