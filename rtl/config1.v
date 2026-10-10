`define d 2
`define p 8
`define b 256
`define t 16
`define s 768
`define WEIGHT_D 4     // weight digit size


// EDD macro
`define NPE 1024          // number of PE array
`define EDD_LAYER 4        // number of layers in EDD, equals to log2(t), and equals to the effective address width
`define ZERO_COUNT_NUM 15  // equals to t-1

// ITSB macro
`define Wiaddr 7
`define WEDA 4

// DAA macro
`define PE_OUT 14
`define PE_BANK 16

`define CONFIG_BIT 36

// weight SRAM macro
`define WEIGHT_SRAM_ADDR `EDD_LAYER + 6

// input SRAM macro
`define INPUT_SRAM_ADDR 9

// EDA SRAM macro
`define EDA_SRAM_ADDR 9
`define EDA_SIGN_SRAM_SUB_ADDR 6
// `EDA_SRAM_ADDR - `EDA_SIGN_SRAM_SUB_ADDR
`define EDA_SIGN_BASE_ADDR 3
`define EDA_SRAM_IO 64
