# rtl_v2 -- BSC + DSP packing + PoT quantizer 新设计 RTL

依据规范：[`docs/spec_v2/`](../docs/spec_v2/README.md)（数值合同 `00` / 架构 `01` / 协议 `02` / 模块 `03` / 状态时序 `04` / 量化 `05` / 验证 `06`）。

**当前状态：`pot_quantizer`（M11）、`bsc_zero_mask`/`bsc_addr_compact`（M05/M06）、`bsc_prepare_bank`（M04）与 `bsc_frontend`（M03）已实现并通过单元 UVM（VCS）。其余模块仍为端口框架 + TODO，整机不可综合出正确功能。**

## 目录

| 目录 | 模块 | 规范条目 |
| --- | --- | --- |
| `rtl_v2/` | `bsc_accel_v2`（顶层）、`config_v2.vh`（参数）、`filelist_v2.f` | M00 / 00 §2 |
| `rtl_v2/control/` | `job_controller` | M01 |
| `rtl_v2/memory/` | `operand_store`（内部可拆 act/weight/qparam store + 响应 FIFO） | M02 |
| `rtl_v2/bsc/` | `bsc_frontend`、`bsc_prepare_bank`×2、`bsc_zero_mask`*、`bsc_addr_compact`*、`sparse_issue` | M03–M07 |
| `rtl_v2/compute/` | `operand_join`、`dsp_mac_array` | M08–M09 |
| `rtl_v2/output/` | `result_reader`、`pot_quantizer` | M10–M11 |
| `rtl_v2/wrappers/` | 预留 `legacy_io_bridge`、板级 CDC/DDR 外壳 | 01 §7 |

\* 纯组合模块。

## 复用（不修改）

`rtl/dsp/` 下四个已验证模块直接引用：`dsp48e1_mul_model.sv`、`dsp48e1_mul.sv`、`bg_dsp_pack_2x2.sv`、`bg_dsp_mac_2x2.sv`。新 filelist 显式列出，防止与旧 `rtl/filelist.f` 重复定义。

## 建议实现顺序（对应 06 §8 验收阶段）

1. **V1** `pot_quantizer`：先实现 `z_next`/`q_next` 两个 TODO 组合块，用 `docs/spec_v2/quantizer_vectors.json` 与 §10 边界表对拍；**已完成**
2. **V2** `bsc_zero_mask` → `bsc_addr_compact` → `bsc_prepare_bank` → `bsc_frontend` → `sparse_issue` → `operand_store` → `operand_join`；前三项与 `bsc_frontend` **已完成**，其余待实现
3. **V3** `dsp_mac_array`（generate P/2×C/2 组 + 3 级影子 valid）；
4. **V4** `job_controller`、`result_reader`、顶层互连，跑通单 job 全流程。

## 命名约定（03 末节）

`*_q` 寄存器 / `*_d` 下一值 / `*_fire` 接受事件 / `*_mask` 有效=1 / `*_count` 可表示容量本身；与 Verilog 关键字冲突的输入端口加 `_i`（如 `release_i`）。
