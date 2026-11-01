# 可替换 BRAM 后端（2026-11-01）

## 范围和选择

`operand_store` 的 ACT_BG、ACT_SIGN 和 WEIGHT 已通过 `bram_sdp_128` 访问同步存储。接口、外部128bit字地址、字节使能、响应次序及 E1/E2/E3 合同保持不变。QPARAM 继续采用小型寄存器表，保留 `qtable[64*C-1:0]` 的全表静态输出；本次不改变 controller/reader 接口。

| 文件 | 职责 |
| --- | --- |
| `rtl_v2/memory/bram_sdp_128.v` | 稳定接口、后端选择、地址/碰撞检查 |
| `rtl_v2/memory/bram_sdp_128_model.v` | 可移植同步读写行为模型；带 `ram_style="block"` 推断提示 |
| `rtl_v2/memory/bram_sdp_128_ip.v` | 连接生成的 AMD Block Memory Generator native IP |
| `scripts/vivado/create_bram_ip.tcl` | 生成当前 profile 所需的六种128bit bank类型 |
| `scripts/vivado/sim_bram.tcl` | 同一测试平台对照行为模型与真实BMG，需本地Vivado |

`V2_USE_BRAM_IP=0`（默认）选择行为/推断模型；设为1选择BMG适配器，与 `V2_USE_DSP48E1` 独立。**缺少对应IP时编译失败，不会静默退回行为模型。** 单独复用 wrapper 时也可用 `USE_BRAM_IP` 参数选择。

## 端口合同

所有端口同一上升沿时钟。数据宽128bit，地址单位为128bit字，byte0在低8bit。

- `wr_en/wr_addr/wr_data/wr_strb[15:0]`：在使能沿按字节提交写入；零strobe不改内容。
- `rd_en/rd_addr/rd_data`：E1采样读地址，E1沿后更新数据，E2可由接收寄存器采样；`rd_en=0`保持此前输出。连续使能支持每拍一读。
- 无存储内容复位、无隐含零初始化；上层用valid标识有效性。行为模型在首次读前的输出不作承诺。
- 允许两端口同拍访问不同地址。同址读写（至少一个字节被写）不在可移植合同内，仿真直接fatal；上层必须避免，不能依赖模型读旧值的偶然结果。
- DEPTH可为非二次幂；行为wrapper支持DEPTH>=1，ADDR_W固定为max(1,clog2(DEPTH))。IP适配器只支持12/24/48/144/288/768深度，越界访问由wrapper拒绝。

## 保持现有响应周期

| 边沿 | operand_store行为 |
| --- | --- |
| E1 | `req_valid && req_ready`；预留响应槽，启动BRAM读，锁存metadata、槽号及ACT子字选择 |
| E1后 | BRAM同步读数据有效 |
| E2 | BRAM数据与锁存metadata一起写入预留响应槽 |
| E2后 | `rsp_valid`有效，payload保持至消费 |
| E3 | 最早响应握手，释放信用 |

E1不再额外锁存一份读数据，否则会把返回延迟增加一拍。`rd_en`来自实际请求fire，不能由阻塞的裸valid反复发起。ACT=2和W=4的预留容量保持；信用只在响应被消费时释放。满时即使本拍将消费也不组合借用信用，保持原ready边界，因此不能把BRAM每拍能力等同于整条ACT通道持续每拍吞吐。

复位门控所有BRAM读写使能，清除响应valid和预留计数，保留存储内容。未被消费的旧BRAM输出因valid已清零而不再发布。

## 物理分bank和原地址映射

| 区域 | P2 | P4 | P8 |
| --- | --- | --- | --- |
| ACT_BG | 1×(144字×128bit)，每字两个tile | 1×(288字×128bit) | 2×(288字×128bit)，每tile两bank |
| ACT_SIGN | 1×(12字×128bit)，每字四个tile | 1×(24字×128bit)，每字两个tile | 1×(48字×128bit) |
| WEIGHT | C/16个bank，每bank768字×128bit | 同左 | 同左 |

WEIGHT：`bank=word_addr%(C/16)`，`row=word_addr/(C/16)`；读时所有bank使用同一 `k_abs`，bank0放返回向量最低128bit。支持C=48/80等非二次幂通道数。

ACT_BG的128bit装载字按 `bank=word_addr%BG_BANKS`、`row=word_addr/BG_BANKS` 分布；仍以 `g*48+seg` 索引tile。P2的BG半字选择、P2/P4的SIGN子字选择随E1请求锁存，E2使用，不能引用下一请求地址。

PG058规定启用byte-write时非对称端口宽度比最多4:1；默认128bit写/2048bit读为16:1。因此这里采用等宽bank并联，不依赖不支持的单IP形状。表中是逻辑bank数量，实际RAMB18/RAMB36数量以Vivado综合报告为准。

## BMG替换配置和操作

固定设置：Native、Simple Dual Port RAM、common clock、128bit等宽、byte size=8、byte-write enable；A写/B读；读端Primitive/Core Output Register关闭、mux pipeline=0、ECC关闭、无reset/REGCE接口。读延迟固定1。写端READ_FIRST用于明确IP配置，上层仍禁止同址冲突。

先在Vivado执行真实IP对照仿真（不用板卡）：

```sh
vivado -mode batch -source scripts/vivado/sim_bram.tcl
```

脚本覆盖P2/C48、P4/C80、P8/C256的行为/IP两个后端，每次要求显式PASS且无fatal/error。生成文件只放 `build/`，不提交厂商产物。

生成IP并综合/布局布线当前核心：

```sh
# 末参数1选择BMG；0保留推断模型。其余参数是现有时序预算。
vivado -mode batch -source scripts/vivado/implement_rtl_v2.tcl \
  -tclargs 8 256 10.0 2.0 0.2 1
```

也可单独执行 `create_bram_ip.tcl` 后将生成的六个XCI加入自己的Vivado工程，并全局定义 `V2_USE_BRAM_IP=1`。无须改动 `operand_store` 的实例连接。若今后启用输出寄存器/额外流水，必须一起升级响应时序、tag/slot流水和信用测试；不能只改IP复选框。

## 验证入口和边界

```sh
python scripts/check_rtl_style.py
python scripts/check_rtl_v2.py
python scripts/check_rtl_v2.py --synthesis
python sim_v2/run.py bram --p 2 --c 48 --seed 1 --check-checker
python sim_v2/run.py bram --p 4 --c 80 --seed 7 --check-checker
python sim_v2/run.py bram --p 8 --c 256 --seed 42 --check-checker
python sim_v2/run.py core --p 2 --c 16 --seed 1 --check-checker
```

`bram`包含wrapper深度1/17/768的随机读写、全部单字节mask、零/全strobe、读禁用保持，以及公开接口的store测试。store检查全部6×48 BG tile、768个权重行、非二次幂bank映射、E2精确发布、背压稳定、两端口独立进展、信用耗尽/恢复、非法写、QPARAM及两种在途复位；负例翻转期望值要求scoreboard报错。

当前执行结果见 [BRAM验证记录](../verification/BRAM_VALIDATION.md)。真实BMG生成/仿真、BRAM资源映射及布线时序仍须在Vivado运行，不将行为模型通过称为板级通过。

## 官方参考

- [UG473：7 Series Memory Resources](https://docs.amd.com/v/u/en-US/ug473_7Series_Memory_Resources)，同步读、输出寄存器、字节写和碰撞行为。
- [UG901：单时钟简单双口RAM模板](https://docs.amd.com/r/en-US/ug901-vivado-synthesis/Simple-Dual-Port-Block-RAM-with-Single-Clock-Verilog)。
- [PG058：Block Memory Generator](https://docs.amd.com/api/khub/documents/V70n09duEdKgzrX2d1W97g/content)，§Aspect Ratio Limitations、Read Latency、表4-1的Tcl参数。
