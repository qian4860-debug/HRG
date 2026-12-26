`ifndef ADC_DIG_PARAMS_VH
`define ADC_DIG_PARAMS_VH
// Shared architectural constants for LTC2255(14b) / LTC2217(16b) periphery.
// CHIP_ID 0 = mypipe2255_v1, 1 = mypipe2217_b1.
`define ADC_B0_S1_W        5
`define ADC_Q_RAW_W        32
`define ADC_RST_ID_2255    4'h5
`define ADC_RST_ID_2217    4'h7
// B9 cfg_bus[63:0] field positions
`define CFG_PWROFF_LO      0
`define CFG_GYRO_BIT       2
`define CFG_LOWLAT_BIT     3
`define CFG_DCS_BIT        4
`define CFG_CLKPHASE_LO    5
`define CFG_CLKINV_BIT     7
`define CFG_DCO_LO         8
`define CFG_OUTMODE_LO     12
`define CFG_OUTOFF_BIT     14
`define CFG_TERMON_BIT     15
`define CFG_ILVDS_LO       16
`define CFG_DDR_BIT        19
`define CFG_TWOSCOMP_BIT   20
`define CFG_RAND_BIT       21
`define CFG_ABP_BIT        22
`define CFG_OUTTEST_LO     23
`define CFG_GRAY_BIT       26
`define CFG_OFMASK_BIT     27
`define CFG_DITHEN_BIT     28
`define CFG_TPDF_BIT       29
`define CFG_DWA_BIT        30
`define CFG_DITHAMP_LO     31
`define CFG_DITHSUB_BIT    33
`define CFG_CALBG_BIT      34
`define CFG_CALFREEZE_BIT  35
`define CFG_CALLUT_BIT     36
`define CFG_GEAR_BIT       37
`define CFG_MUSHIFT_LO     38
`define CFG_USERPAT_LO     42
`endif
