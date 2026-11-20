// =====================================================================
// File: config_v2.vh
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl_v2/config_v2.vh
// Date: 2026-10-27
// Parameters: none locally; profile definitions documented in spec 00.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
// =====================================================================
// config_v2.vh -- v2 profile parameters (spec_v2/00_SCOPE_NUMERICS.md §2)
// 新项目独立参数文件：不得通过修改旧 rtl/config1.v2 间接改变本项目。
// 位宽推导公式见 docs/spec_v2/02_PROTOCOLS.md §5；P/C 变化时按公式
// 重新推导 payload 宽度，不把默认宽度复制成魔数。
// =====================================================================
`ifndef CONFIG_V2_VH
`define CONFIG_V2_VH

// ---- 编译期 profile（单元测试可取 P=2/4, C=16） --------------------
// These three build-time choices can be supplied with -D/+define+.
// Geometry/field widths below remain the v1.0 protocol constants.
`ifndef V2_P
`define V2_P          8      // 并行 token 数，必须为偶数
`endif
`ifndef V2_C
`define V2_C          256    // 并行输出通道数，16 的正整数倍，最大 256
`endif
`define V2_T          16     // 一个 BSC 段的 K 位置数，固定
`define V2_K_MAX      768    // 每 job 最大 K
`define V2_SEG_MAX    48     // ceil(K_MAX/T)，也是 bitplane 存储固定 stride
`define V2_ACT_MAX_BITS 12   // 最多 6 个 2bit BG
`define V2_ACC_W      32     // 完整整数和位宽
`define V2_BIAS_W     32     // 偏置位宽
`define V2_JOIN_DEPTH 4      // operand_join 预留槽数量
`define V2_LOAD_W     128    // 装载口数据位宽
`define V2_ACT_RSP_DEPTH 2   // activation 读返回预留容量
`define V2_W_RSP_DEPTH   4   // weight 读返回预留容量
// Opt in to one dedicated accumulator DSP per W4 output lane.
`ifndef V2_W4_DSP_ACC
`define V2_W4_DSP_ACC 0
`endif
`ifndef V2_USE_DSP48E1
`define V2_USE_DSP48E1   0   // 0=portable DSP RTL / 1=vendor primitive
`endif

// Independent memory backend: portable model/inference or generated BMG IP.
`ifndef V2_USE_BRAM_IP
`define V2_USE_BRAM_IP 0
`endif

// ---- 派生常量（由 profile 计算，勿手改） ----------------------------
`define V2_G_MAX      (`V2_ACT_MAX_BITS / 2)                 // 6
`define V2_PT         (`V2_P * `V2_T)                        // tile 内 lane 数
`define V2_BG_BITS    (2 * `V2_PT)                           // raw_bg 位宽
`define V2_SIGN_BITS  `V2_PT                                 // sign 位宽
// tile_meta 77 = job_id16 + tile_seq16 + bank_id1 + bg_index3
//            + seg_id6 + k_base10 + token_mask P + k_mask16 + final1
`define V2_TILE_META_W (16 + 16 + 1 + 3 + 6 + 10 + `V2_P + 16 + 1)
`define V2_ACT_RSP_W  (`V2_TILE_META_W + `V2_BG_BITS + `V2_SIGN_BITS)
`define V2_DESC_W     (`V2_TILE_META_W + 16 + 5 + 64)        // + keep/edn/addr_list
`define V2_ISSUE_W    (`V2_TILE_META_W + 4 + 2*`V2_P + `V2_P)
`define V2_W_REQ_W    (16 + 2 + 16 + 3 + 10)                 // 47
`define V2_W_RSP_BITS(w) (`V2_W_REQ_W + (w)*`V2_C)
`define V2_W_RSP_W    `V2_W_RSP_BITS(8)
`define V2_MAC_BITS(w) (45 + 3*`V2_P + (w)*`V2_C)
`define V2_MAC_W      `V2_MAC_BITS(8)
`define V2_QIN_W      (82 + 32 + 32 + 7 + 1)                 // meta+acc+bias+exp+fmt
`define V2_OUT_W      (16 + 32 + 32 + 1 + 1 + 8 + 1)         // 91
`define V2_STATUS_W   280
`define V2_CMD_W      128
`define V2_LOAD_W_TOTAL (`V2_LOAD_W + 2 + 16 + 16)           // data+region+addr+strb
`define V2_LOAD_RSP_W (2 + 16 + 8)                           // 26

`endif // CONFIG_V2_VH

