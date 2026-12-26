`include "adc_dig_params.vh"
// Unified parameterized LTC2255 (CHIP_ID=0) / LTC2217 (CHIP_ID=1) periphery.
module pipe_adc_dig_top #(
    parameter CHIP_ID = 0,
    parameter integer WAKE_SLEEP_CLKS = 100000,
    parameter integer WAKE_NAP_CLKS   = 100,
    parameter integer DCS_LOCK_CLKS   = 100
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        in_valid,
    input  wire [14:0] s1_code,
    input  wire [13:0] sar_bits,
    input  wire        sar_done,
    input  wire        win_gate_in,
    input  wire        shdn_i,
    input  wire        oe_i,
    input  wire [1:0]  mode_pin,
    input  wire [1:0]  lvds_pin,
    input  wire        dith_pin,
    input  wire        rand_pin,
    input  wire        spi_cs_n,
    input  wire        spi_sclk,
    input  wire        spi_mosi,
    output wire        spi_miso,
    input  wire        dbg_we,
    input  wire [7:0]  dbg_addr,
    input  wire [7:0]  dbg_wdata,
    output wire [15:0] out_data,
    output wire        out_of,
    output wire        out_valid,
    output wire [15:0] da_data,
    output wire [15:0] db_data,
    output wire        da_of,
    output wire        db_of,
    output wire        da_oen,
    output wire        db_oen,
    output wire        clkouta,
    output wire        clkoutb,
    output wire        lvds_mode_en,
    output wire [2:0]  lvds_curr_sel,
    output wire        lvds_term_on,
    output wire        ddr_lvds_mode,
    output wire        ana_bg_en,
    output wire        ana_core_en,
    output wire        ana_dcs_en,
    output wire        pad_oen,
    output wire        dcs_locked,
    output wire [1:0]  fsm_state,
    output wire [15:0] bubble_err_cnt,
    output wire [15:0] done_miss_cnt,
    output wire        of_sticky,
    output wire signed [31:0] cal_alpha_q16,
    output wire [31:0] cal_w1_q16,
    output wire        cal_converged,
    output wire [3:0]  dco_dly_out
);
    localparam integer N_OUT = (CHIP_ID == 1) ? 16 : 14;
    wire [63:0] cfg_bus;
    wire [63:0] stat_bus;

    wire [1:0] cfg_pwroff = cfg_bus[`CFG_PWROFF_LO +: 2];
    wire cfg_gyro_win_mode = cfg_bus[`CFG_GYRO_BIT];
    wire cfg_low_lat_en = cfg_bus[`CFG_LOWLAT_BIT];
    wire cfg_dcs_en = cfg_bus[`CFG_DCS_BIT];
    wire [1:0] cfg_clkphase = cfg_bus[`CFG_CLKPHASE_LO +: 2];
    wire cfg_clkinv = cfg_bus[`CFG_CLKINV_BIT];
    wire [3:0] cfg_dco_dly = cfg_bus[`CFG_DCO_LO +: 4];
    wire [1:0] cfg_outmode = cfg_bus[`CFG_OUTMODE_LO +: 2];
    wire cfg_outoff = cfg_bus[`CFG_OUTOFF_BIT];
    wire cfg_termon = cfg_bus[`CFG_TERMON_BIT];
    wire [2:0] cfg_ilvds = cfg_bus[`CFG_ILVDS_LO +: 3];
    wire cfg_ddr_en = cfg_bus[`CFG_DDR_BIT];
    wire cfg_twoscomp = cfg_bus[`CFG_TWOSCOMP_BIT];
    wire cfg_rand_en = cfg_bus[`CFG_RAND_BIT];
    wire cfg_abp_en = cfg_bus[`CFG_ABP_BIT];
    wire [2:0] cfg_outtest = cfg_bus[`CFG_OUTTEST_LO +: 3];
    wire cfg_gray_en = cfg_bus[`CFG_GRAY_BIT];
    wire cfg_of_mask = cfg_bus[`CFG_OFMASK_BIT];
    wire cfg_dith_en = cfg_bus[`CFG_DITHEN_BIT];
    wire cfg_dith_tpdf = cfg_bus[`CFG_TPDF_BIT];
    wire cfg_dith_dwa_en = cfg_bus[`CFG_DWA_BIT];
    wire [1:0] cfg_dith_amp = cfg_bus[`CFG_DITHAMP_LO +: 2];
    wire cfg_dith_sub_en = cfg_bus[`CFG_DITHSUB_BIT];
    wire cfg_cal_bg_en = cfg_bus[`CFG_CALBG_BIT];
    wire cfg_cal_freeze = cfg_bus[`CFG_CALFREEZE_BIT];
    wire cfg_cal_lut_en = cfg_bus[`CFG_CALLUT_BIT];
    wire cfg_cal_gear_fast = cfg_bus[`CFG_GEAR_BIT];
    wire [3:0] cfg_mu_shift = cfg_bus[`CFG_MUSHIFT_LO +: 4];
    wire [15:0] cfg_user_pat = cfg_bus[`CFG_USERPAT_LO +: 16];

    assign dco_dly_out = cfg_dco_dly;

    // -------- B8 power / clock FSM --------
    wire fsm_bg, fsm_core, fsm_dcs, fsm_pad_oen, fsm_data_valid;
    wire fsm_dcs_locked, fsm_pipe_clr;
    wire [1:0] fsm_state_w;
    adc_pwr_clk_ctrl_fsm #(
        .WAKE_SLEEP_CLKS(WAKE_SLEEP_CLKS),
        .WAKE_NAP_CLKS(WAKE_NAP_CLKS),
        .DCS_LOCK_CLKS(DCS_LOCK_CLKS)
    ) u_b8 (
        .clk(clk), .rst_n(rst_n),
        .shdn(shdn_i), .oe(oe_i), .pwroff(cfg_pwroff),
        .gyro_win_mode(cfg_gyro_win_mode), .win_gate_in(win_gate_in),
        .dcs_en(cfg_dcs_en), .outoff(cfg_outoff),
        .ana_bg_en(fsm_bg), .ana_core_en(fsm_core), .ana_dcs_en(fsm_dcs),
        .pad_oen(fsm_pad_oen), .data_valid(fsm_data_valid),
        .dcs_locked(fsm_dcs_locked), .fsm_state(fsm_state_w),
        .pipe_clr(fsm_pipe_clr)
    );

    // -------- B0 raw decode --------
    wire accept = in_valid & fsm_data_valid;
    wire v1;
    wire signed [4:0] s1_1;
    wire [13:0] sarb_1;
    wire b0_bub_unused, b0_dm_unused;
    wire [3:0] b0_bc_unused;
    adc_raw_sync_align #(.CHIP_ID(CHIP_ID)) u_b0 (
        .clk(clk), .rst_n(rst_n), .clear(fsm_pipe_clr),
        .in_valid(accept), .sar_done(sar_done),
        .s1_bin(s1_code[3:0]), .s1_therm(s1_code[14:0]),
        .sar_bits_in(sar_bits), .clear_diag(1'b0),
        .out_valid(v1), .s1_out(s1_1), .sar_bits_out(sarb_1),
        .bubble_event(b0_bub_unused),
        .bubble_count_sample(b0_bc_unused),
        .done_miss_pulse(b0_dm_unused),
        .bubble_err_cnt(bubble_err_cnt), .done_miss_cnt(done_miss_cnt)
    );

    // -------- B1 combinational weight recombination --------
    wire signed [31:0] raw_q1;
    wire signed [31:0] alpha_w1;
    wire [15:0] cal_count_unused;
    adc_dec_weight_recomb #(.CHIP_ID(CHIP_ID)) u_b1 (
        .s1(s1_1), .sar_bits(sarb_1),
        .w1_q16(cal_w1_q16), .offset_q8(32'sd0),
        .cal_lut_en(cfg_cal_lut_en), .lut_flat(192'd0),
        .raw_q(raw_q1)
    );

    // -------- B2 dither engine --------
    wire v2;
    wire signed [31:0] sub_q2;
    wire signed [6:0] d_new_unused, d_use2;
    wire [3:0] dwa_code_unused;
    wire [14:0] dwa_therm_unused;
    adc_dither_engine #(.DLY_DEPTH(2)) u_b2 (
        .clk(clk), .rst_n(rst_n), .clear(fsm_pipe_clr),
        .in_valid(v1), .raw_q(raw_q1), .alpha_q16(cal_alpha_q16),
        .dith_en(cfg_dith_en), .dith_tpdf(cfg_dith_tpdf),
        .dith_dwa_en(cfg_dith_dwa_en), .dith_sub_en(cfg_dith_sub_en),
        .dith_amp(cfg_dith_amp),
        .out_valid(v2), .sub_q(sub_q2), .d_new(d_new_unused),
        .d_use_out(d_use2), .dwa_code(dwa_code_unused),
        .dwa_therm(dwa_therm_unused)
    );

    // Delay Stage-1 code alongside B2 for the B3 gradient.
    reg signed [4:0] s1_2;
    always @(posedge clk) begin
        if (!rst_n) s1_2 <= 5'sd0;
        else if (fsm_pipe_clr) s1_2 <= 5'sd0;
        else if (v1) s1_2 <= s1_1;
    end

    // -------- B3 Sign-LMS state engine --------
    adc_cal_lms_engine #(.CHIP_ID(CHIP_ID)) u_b3 (
        .clk(clk), .rst_n(rst_n), .in_valid(v2), .sub_q(sub_q2),
        .s1(s1_2), .d_use(d_use2),
        .cfg_cal_bg_en(cfg_cal_bg_en), .cfg_cal_freeze(cfg_cal_freeze),
        .cfg_cal_gear_fast(cfg_cal_gear_fast), .cfg_mu_shift(cfg_mu_shift),
        .alpha_q16(cal_alpha_q16), .w1_q16(cal_w1_q16),
        .cal_count(cal_count_unused), .cal_converged(cal_converged)
    );

    // -------- B4 RNE/saturate/format --------
    wire v3;
    wire [N_OUT-1:0] fmt3;
    wire of3;
    adc_of_format_unit #(.N_OUT(N_OUT)) u_b4 (
        .clk(clk), .rst_n(rst_n), .clear(fsm_pipe_clr),
        .in_valid(v2), .sub_q(sub_q2),
        .cfg_twoscomp(cfg_twoscomp), .cfg_gray_en(cfg_gray_en),
        .cfg_of_mask(cfg_of_mask),
        .out_valid(v3), .data_out(fmt3), .of_out(of3)
    );

    // -------- B5 ABP + RAND --------
    wire [N_OUT-1:0] scr3;
    wire scr_of3;
    adc_emi_scrambler #(.N_OUT(N_OUT)) u_b5 (
        .data_in(fmt3), .of_in(of3),
        .abp_en(cfg_abp_en), .rand_en(cfg_rand_en),
        .data_out(scr3), .of_out(scr_of3)
    );

    // -------- B6 BIST --------
    wire v4;
    wire [N_OUT-1:0] bist4;
    wire bist_of4;
    adc_bist_patgen #(.N_OUT(N_OUT)) u_b6 (
        .clk(clk), .rst_n(rst_n), .clear(fsm_pipe_clr),
        .restart(1'b0), .in_valid(v3),
        .data_in(scr3), .of_in(scr_of3),
        .outtest(cfg_outtest), .user_pat(cfg_user_pat),
        .out_valid(v4), .data_out(bist4), .of_out(bist_of4)
    );

    // Latency alignment: 2255 natural 5 cycles; 2217 adds two align regs
    // between B6 and B7 for the documented 7-cycle mode.
    wire v4_to_b7;
    wire [N_OUT-1:0] data_to_b7;
    wire of_to_b7;
    generate
        if (CHIP_ID == 1) begin : g_align_2217
            reg v4a, v4b;
            reg [N_OUT-1:0] da4, db4;
            reg ofa4, ofb4;
            always @(posedge clk) begin
                if (!rst_n) begin
                    v4a <= 1'b0; v4b <= 1'b0;
                    da4 <= {N_OUT{1'b0}}; db4 <= {N_OUT{1'b0}};
                    ofa4 <= 1'b0; ofb4 <= 1'b0;
                end else if (fsm_pipe_clr) begin
                    v4a <= 1'b0; v4b <= 1'b0;
                    da4 <= {N_OUT{1'b0}}; db4 <= {N_OUT{1'b0}};
                    ofa4 <= 1'b0; ofb4 <= 1'b0;
                end else begin
                    v4a <= v4; da4 <= bist4; ofa4 <= bist_of4;
                    v4b <= v4a; db4 <= da4; ofb4 <= ofa4;
                end
            end
            assign v4_to_b7 = v4b;
            assign data_to_b7 = db4;
            assign of_to_b7 = ofb4;
        end else begin : g_align_2255
            assign v4_to_b7 = v4;
            assign data_to_b7 = bist4;
            assign of_to_b7 = bist_of4;
        end
    endgenerate

    // -------- B7 output formatter --------
    wire b7_out_valid, b7_out_of;
    wire [N_OUT-1:0] b7_out_data, b7_da, b7_db;
    wire b7_da_of, b7_db_of, b7_da_oen, b7_db_oen;
    wire b7_clkouta, b7_clkoutb;
    wire b7_lvds_en, b7_term_on, b7_ddr;
    wire [2:0] b7_curr;
    adc_out_if_formatter #(.N_OUT(N_OUT)) u_b7 (
        .clk(clk), .rst_n(rst_n), .clear(fsm_pipe_clr),
        .in_valid(v4_to_b7), .in_data(data_to_b7), .in_of(of_to_b7),
        .cfg_outmode(cfg_outmode), .cfg_outoff(cfg_outoff),
        .cfg_termon(cfg_termon), .cfg_ilvds(cfg_ilvds),
        .cfg_ddr_en(cfg_ddr_en), .cfg_clkinv(cfg_clkinv),
        .cfg_clkphase(cfg_clkphase), .cfg_dco_dly(cfg_dco_dly),
        .pad_oen(fsm_pad_oen),
        .out_valid(b7_out_valid), .out_data(b7_out_data), .out_of(b7_out_of),
        .da_data(b7_da), .db_data(b7_db), .da_of(b7_da_of), .db_of(b7_db_of),
        .da_oen(b7_da_oen), .db_oen(b7_db_oen),
        .clkouta(b7_clkouta), .clkoutb(b7_clkoutb),
        .lvds_mode_en(b7_lvds_en), .lvds_curr_sel(b7_curr),
        .lvds_term_on(b7_term_on), .ddr_lvds_mode(b7_ddr)
    );

    assign out_data = {{(16-N_OUT){1'b0}}, b7_out_data};
    assign out_of = b7_out_of;
    assign out_valid = b7_out_valid & fsm_data_valid & fsm_pad_oen & ~cfg_outoff;
    assign da_data = {{(16-N_OUT){1'b0}}, b7_da};
    assign db_data = {{(16-N_OUT){1'b0}}, b7_db};
    assign da_of = b7_da_of;
    assign db_of = b7_db_of;
    assign da_oen = b7_da_oen;
    assign db_oen = b7_db_oen;
    assign clkouta = b7_clkouta;
    assign clkoutb = b7_clkoutb;
    assign lvds_mode_en = b7_lvds_en;
    assign lvds_curr_sel = b7_curr;
    assign lvds_term_on = b7_term_on;
    assign ddr_lvds_mode = b7_ddr;
    assign ana_bg_en = fsm_bg;
    assign ana_core_en = fsm_core;
    assign ana_dcs_en = fsm_dcs;
    assign pad_oen = fsm_pad_oen;
    assign dcs_locked = fsm_dcs_locked;
    assign fsm_state = fsm_state_w;

    reg of_sticky_r;
    always @(posedge clk) begin
        if (!rst_n) of_sticky_r <= 1'b0;
        else if (v3 && of3) of_sticky_r <= 1'b1;
    end
    assign of_sticky = of_sticky_r;
    wire [7:0] stat_hi8 = {of_sticky_r, cal_converged, fsm_dcs_locked,
                           1'b0, fsm_state_w, 2'b00};
    assign stat_bus = {24'd0, stat_hi8, bubble_err_cnt, done_miss_cnt};

    // -------- B9 configuration / SPI CDC --------
    adc_cfg_spi_top #(.CHIP_ID(CHIP_ID)) u_b9 (
        .clk(clk), .rst_n(rst_n),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .mode_pin(mode_pin), .lvds_pin(lvds_pin),
        .dith_pin(dith_pin), .rand_pin(rand_pin),
        .dbg_we(dbg_we), .dbg_addr(dbg_addr), .dbg_wdata(dbg_wdata),
        .stat_in(stat_bus), .cfg_bus(cfg_bus)
    );
    wire cal_converged_w = cal_converged; // suppress unused alias warning
endmodule
