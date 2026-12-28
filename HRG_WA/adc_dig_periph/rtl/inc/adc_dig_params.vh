`ifndef ADC_DIG_PARAMS_VH
`define ADC_DIG_PARAMS_VH
// ============================================================================
// Unified Parameterized LTC2255 (14b) / LTC2217 (16b) Peripheral Constants
//   CHIP_ID = 0 -> mypipe2255_v1 (N_OUT=14, M=12, lat=5 norm / 3 low-lat)
//   CHIP_ID = 1 -> mypipe2217_b1 (N_OUT=16, M=14, lat=7 norm / 3 low-lat)
// ============================================================================
`define ADC_CHIP_ID_2255   4'h5
`define ADC_CHIP_ID_2217   4'h7

// Register Map Addresses (7-bit SPI address space 0x00..0x7F)
`define REG_RESET_ID       7'h00
`define REG_PWR_CTRL       7'h01
`define REG_CLK_DCS        7'h02
`define REG_OUT_MODE       7'h03
`define REG_DATA_FMT       7'h04
`define REG_DITHER         7'h05
`define REG_CAL_CTRL       7'h06
`define REG_USER_PAT_L     7'h07
`define REG_USER_PAT_H     7'h08

`define REG_W1_B0          7'h10
`define REG_W1_B1          7'h11
`define REG_W1_B2          7'h12
`define REG_DOS_L          7'h13
`define REG_DOS_H          7'h14
`define REG_ALPHA_L        7'h15
`define REG_ALPHA_H        7'h16
`define REG_CAL_LOAD       7'h17
`define REG_WSAR_BASE      7'h18  // 0x18..0x25 (14 x 8-bit signed Q4.4)
`define REG_LUT_BASE       7'h30  // 0x30..0x4F (16 x 12-bit signed Q4.8)

`define REG_STAT_DONE_L    7'h50
`define REG_STAT_DONE_H    7'h51
`define REG_STAT_BUB_L     7'h52
`define REG_STAT_BUB_H     7'h53
`define REG_STAT_FLAGS     7'h54
`define REG_STAT_ALPHA_L   7'h55
`define REG_STAT_ALPHA_H   7'h56
`define REG_STAT_W1_MID    7'h57

`define REG_TRANSFER       7'h7F  // Write 0x01 -> atomic shadow->active CDC
`endif
