// ============================================================================
// Top-Level Unified Parameterized Commercial ADC Digital Periphery
//   CHIP_ID = 0 -> mypipe2255_v1 (14-bit, 5-cycle normal / 3-cycle low-lat)
//   CHIP_ID = 1 -> mypipe2217_b1 (16-bit, 7-cycle normal / 3-cycle low-lat)
//   Integrates B0..B9 with balanced 125 MHz pipeline, ZERO dbg backdoor,
//   ZERO TIM-052 clock-network logic, exported Dither DAC ports, live SPI
//   LUT_S1 / W_SAR_TRIM / D_OS / W_S1 / ALPHA atomic shadow CDC!
// ============================================================================
`include "adc_dig_params.vh"
`ifndef DEFAULT_CHIP_ID
`define DEFAULT_CHIP_ID 0
`endif
module pipe_adc_dig_top #(
    parameter integer CHIP_ID         = `DEFAULT_CHIP_ID,
    parameter integer WAKE_SLEEP_CLKS = 100000,
    parameter integer WAKE_NAP_CLKS   = 100,
    parameter integer WAKE_GYRO_CLKS  = 4,
    parameter integer DCS_LOCK_CLKS   = 100
) (
    input  wire        clk,
    input  wire        rst_n,
    // Raw ADC core inputs (from mypipe2255_v1 / mypipe2217_b1 OA core)
    input  wire        in_valid,
    input  wire [14:0] s1_code,
    input  wire [13:0] sar_bits,
    input  wire        sar_done,
    // External control & HRG_WA TDM window gate
    input  wire        win_gate_in,
    input  wire        shdn_i,
    input  wire        oe_i,
    // 4-level window comparator pin-strap inputs
    input  wire [1:0]  mode_pin,
    input  wire [1:0]  lvds_pin,
    input  wire        dith_pin,
    input  wire        rand_pin,
    // 4-wire 16-bit SPI Mode-0 slave
    input  wire        spi_cs_n,
    input  wire        spi_sclk,
    input  wire        spi_mosi,
    output wire        spi_miso,
    // Exported Analog Dither Cap-DAC & Stage-1 PN_g outputs (closes DSH Bug #2!)
    output wire signed [6:0] dith_code_out,
    output wire [3:0]        dith_dwa_code,
    output wire [14:0]       dith_dwa_therm,
    output wire signed [1:0] dith_pn_g_out,
    // Standard digital data & Demux/LVDS outputs
    output wire [15:0] out_data,
    output wire        out_of,
    output wire        out_valid,
    output wire [15:0] da_data,
    output wire [15:0] db_data,
    output wire        da_of,
    output wire        db_of,
    output wire        da_oen,
    output wire        db_oen,
    // CTS-clean IO Clock Pad controls (ZERO TIM-052!)
    output wire        clkout_div2,
    output wire        clkout_is_demux,
    output wire        clkout_pol,
    output wire        clkout_quad_en,
    output wire [3:0]  dco_dly_out,
    // Physical LVDS Pad controls
    output wire        lvds_mode_en,
    output wire [2:0]  lvds_curr_sel,
    output wire        lvds_term_on,
    output wire        ddr_lvds_mode,
    // Analog macro power/DCS controls
    output wire        ana_bg_en,
    output wire        ana_core_en,
    output wire        ana_dcs_en,
    output wire        pad_oen,
    output wire        dcs_locked,
    output wire [1:0]  fsm_state,
    // Live diagnostics & calibration observability
    output wire [15:0] bubble_err_cnt,
    output wire [15:0] done_miss_cnt,
    output wire        of_sticky,
    output wire signed [31:0] cal_alpha_q16,
    output wire signed [31:0] cal_w1_q16,
    output wire        cal_converged
);
    localparam integer N_OUT = (CHIP_ID == 1) ? 16 : 14;

    // -------- B9: Configuration & Atomic Shadow SPI CDC --------
    wire [7:0]  r_pwr, r_clk, r_out, r_fmt, r_dith, r_cal;
    wire [15:0] cfg_user_pat;
    wire signed [23:0] cfg_w1_init_q8;
    wire signed [15:0] cfg_d_os_q4;
    wire signed [15:0] cfg_alpha_init_q14;
    wire [111:0] cfg_w_sar_trim_flat;
    wire [191:0] cfg_lut_s1_flat;
    wire w1_load_p, alpha_load_p, sw_rst_p, clr_diag_p;
    wire [63:0] stat_bus;

    adc_cfg_spi_top #(.CHIP_ID(CHIP_ID)) u_b9 (
        .clk(clk), .rst_n(rst_n),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk),
        .spi_mosi(spi_mosi), .spi_miso(spi_miso),
        .mode_pin(mode_pin), .lvds_pin(lvds_pin),
        .dith_pin(dith_pin), .rand_pin(rand_pin),
        .stat_in(stat_bus),
        .reg_pwr_ctrl(r_pwr), .reg_clk_dcs(r_clk),
        .reg_out_mode(r_out), .reg_data_fmt(r_fmt),
        .reg_dither(r_dith),  .reg_cal_ctrl(r_cal),
        .reg_user_pat(cfg_user_pat),
        .cfg_w1_init_q8(cfg_w1_init_q8),
        .cfg_d_os_q4(cfg_d_os_q4),
        .cfg_alpha_init_q14(cfg_alpha_init_q14),
        .cfg_w_sar_trim_flat(cfg_w_sar_trim_flat),
        .cfg_lut_s1_flat(cfg_lut_s1_flat),
        .w1_load_pulse(w1_load_p),
        .alpha_load_pulse(alpha_load_p),
        .sw_rst_pulse(sw_rst_p),
        .clear_diag_pulse(clr_diag_p)
    );

    // Unpack control fields
    wire [1:0] cfg_pwroff        = r_pwr[1:0];
    wire       cfg_gyro_win_mode = r_pwr[2];
    wire       cfg_low_lat_en    = r_pwr[3];
    wire       cfg_dcs_en        = r_clk[0];
    wire [1:0] cfg_clkphase      = r_clk[2:1];
    wire       cfg_clkinv        = r_clk[3];
    wire [3:0] cfg_dco_dly       = r_clk[7:4];
    wire [1:0] cfg_outmode       = r_out[1:0];
    wire       cfg_outoff        = r_out[2];
    wire       cfg_termon        = r_out[3];
    wire [2:0] cfg_ilvds         = r_out[6:4];
    wire       cfg_ddr_en        = r_out[7];
    wire       cfg_twoscomp      = r_fmt[0];
    wire       cfg_rand_en       = r_fmt[1];
    wire       cfg_abp_en        = r_fmt[2];
    wire [2:0] cfg_outtest       = r_fmt[5:3];
    wire       cfg_gray_en       = r_fmt[6];
    wire       cfg_of_mask       = r_fmt[7];
    wire       cfg_dith_en       = r_dith[0];
    wire       cfg_dith_tpdf     = r_dith[1];
    wire       cfg_dith_dwa_en   = r_dith[2];
    wire       cfg_dith_pn_g_en  = r_dith[3];
    wire [1:0] cfg_dith_amp      = r_dith[5:4];
    wire       cfg_dith_sub_en   = r_dith[6];
    wire       cfg_cal_bg_en     = r_cal[0];
    wire       cfg_cal_freeze    = r_cal[1];
    wire       cfg_cal_lut_en    = r_cal[2];
    wire       cfg_cal_gear_fast = r_cal[3];
    wire [3:0] cfg_mu_shift      = r_cal[7:4];

    assign dco_dly_out = cfg_dco_dly;

    // -------- B8: Power / Clock / Gyro TDM FSM --------
    wire fsm_data_valid, fsm_pipe_clr;
    adc_pwr_clk_ctrl_fsm #(
        .WAKE_SLEEP_CLKS(WAKE_SLEEP_CLKS),
        .WAKE_NAP_CLKS(WAKE_NAP_CLKS),
        .WAKE_GYRO_CLKS(WAKE_GYRO_CLKS),
        .DCS_LOCK_CLKS(DCS_LOCK_CLKS)
    ) u_b8 (
        .clk(clk), .rst_n(rst_n), .sw_rst(sw_rst_p),
        .shdn(shdn_i), .oe(oe_i), .pwroff(cfg_pwroff),
        .gyro_win_mode(cfg_gyro_win_mode), .win_gate_in(win_gate_in),
        .dcs_en(cfg_dcs_en), .outoff(cfg_outoff),
        .ana_bg_en(ana_bg_en), .ana_core_en(ana_core_en), .ana_dcs_en(ana_dcs_en),
        .pad_oen(pad_oen), .data_valid(fsm_data_valid),
        .dcs_locked(dcs_locked), .fsm_state(fsm_state),
        .pipe_clr(fsm_pipe_clr)
    );
    wire pipe_clear = fsm_pipe_clr | sw_rst_p;

    // -------- B0 (Cycle 1): Raw Capture & 15b Thermometer Popcount --------
    wire accept = in_valid & fsm_data_valid;
    wire v1;
    wire signed [4:0] s1_1;
    wire [13:0] sarb_1;
    wire b0_bub_ev_unused, b0_dm_p_unused;
    wire [3:0] b0_bc_unused;

    adc_raw_sync_align #(.CHIP_ID(CHIP_ID)) u_b0 (
        .clk(clk), .rst_n(rst_n), .clear(pipe_clear),
        .clear_diag(clr_diag_p | sw_rst_p),
        .in_valid(accept), .sar_done(sar_done),
        .s1_bin(s1_code[3:0]), .s1_therm(s1_code[14:0]),
        .sar_bits_in(sar_bits),
        .out_valid(v1), .s1_out(s1_1), .sar_bits_out(sarb_1),
        .bubble_event(b0_bub_ev_unused),
        .bubble_count_sample(b0_bc_unused),
        .done_miss_pulse(b0_dm_p_unused),
        .bubble_err_cnt(bubble_err_cnt),
        .done_miss_cnt(done_miss_cnt)
    );

    // -------- B1 (Cycle 2, REGISTERED!): Weight Recombination + LUT_S1 --------
    wire v2;
    wire signed [25:0] raw_q2;
    wire signed [4:0]  s1_2_unused;

    adc_dec_weight_recomb #(.CHIP_ID(CHIP_ID)) u_b1 (
        .clk(clk), .rst_n(rst_n), .clear(pipe_clear),
        .in_valid(v1), .s1(s1_1), .sar_bits(sarb_1),
        .w1_q16(cal_w1_q16), .d_os_q4(cfg_d_os_q4),
        .w_sar_trim_flat(cfg_w_sar_trim_flat),
        .cal_lut_en(cfg_cal_lut_en), .lut_flat(cfg_lut_s1_flat),
        .out_valid(v2), .raw_q(raw_q2), .s1_out(s1_2_unused)
    );

    // -------- B2 (Cycle 3, REGISTERED): Dither + DWA + Digital Subtraction --------
    wire v3;
    wire signed [25:0] sub_q3;
    wire signed [6:0]  d_use3;
    wire signed [1:0]  pn_g_use3;

    adc_dither_engine #(.DLY_DEPTH(2)) u_b2 (
        .clk(clk), .rst_n(rst_n), .clear(pipe_clear),
        .in_valid(v2), .raw_q(raw_q2), .alpha_q16(cal_alpha_q16),
        .dith_en(cfg_dith_en), .dith_tpdf(cfg_dith_tpdf),
        .dith_dwa_en(cfg_dith_dwa_en), .dith_pn_g_en(cfg_dith_pn_g_en),
        .dith_sub_en(cfg_dith_sub_en), .dith_amp(cfg_dith_amp),
        .out_valid(v3), .sub_q(sub_q3),
        .d_new(dith_code_out), .d_use_out(d_use3),
        .pn_g_new(dith_pn_g_out), .pn_g_use_out(pn_g_use3),
        .dwa_code(dith_dwa_code), .dwa_therm(dith_dwa_therm)
    );

    // -------- B3 (Parallel to B4): Unbiased Background Sign-LMS --------
    wire [15:0] cal_cnt_unused;
    adc_cal_lms_engine #(.CHIP_ID(CHIP_ID)) u_b3 (
        .clk(clk), .rst_n(rst_n), .sw_rst(sw_rst_p),
        .in_valid(v3), .sub_q(sub_q3), .pn_g_use(pn_g_use3), .d_use(d_use3),
        .cfg_cal_bg_en(cfg_cal_bg_en), .cfg_cal_freeze(cfg_cal_freeze),
        .cfg_cal_gear_fast(cfg_cal_gear_fast), .cfg_mu_shift(cfg_mu_shift),
        .w1_load_en(w1_load_p), .w1_load_q8(cfg_w1_init_q8),
        .alpha_load_en(alpha_load_p), .alpha_load_q14(cfg_alpha_init_q14),
        .alpha_q16(cal_alpha_q16), .w1_q16(cal_w1_q16),
        .cal_count(cal_cnt_unused), .cal_converged(cal_converged)
    );

    // -------- LOW_LAT_EN Bypass Selection (HRG_WA TDM 3-Cycle Path!) --------
    wire low_lat_b2_bypass = cfg_low_lat_en & ~cfg_dith_en & ~cfg_dith_pn_g_en;
    wire low_lat_b6_bypass = cfg_low_lat_en & (cfg_outtest == 3'd0);
    wire v_to_b4           = low_lat_b2_bypass ? v2     : v3;
    wire signed [25:0] sub_to_b4 = low_lat_b2_bypass ? raw_q2 : sub_q3;

    // -------- B4 + B5 (Combinational) -> B6 (Cycle 4, REGISTERED) --------
    wire [N_OUT-1:0] fmt_d, scr_d;
    wire of_b4_raw, of_b4, scr_of;

    adc_of_format_unit #(.N_OUT(N_OUT)) u_b4 (
        .sub_q(sub_to_b4), .cfg_twoscomp(cfg_twoscomp),
        .cfg_gray_en(cfg_gray_en), .cfg_of_mask(cfg_of_mask),
        .data_out(fmt_d), .of_raw(of_b4_raw), .of_out(of_b4)
    );

    adc_emi_scrambler #(.N_OUT(N_OUT)) u_b5 (
        .data_in(fmt_d), .of_in(of_b4),
        .abp_en(cfg_abp_en), .rand_en(cfg_rand_en),
        .data_out(scr_d), .of_out(scr_of)
    );

    wire v4;
    wire [N_OUT-1:0] bist4;
    wire bist_of4;

    adc_bist_patgen #(.N_OUT(N_OUT)) u_b6 (
        .clk(clk), .rst_n(rst_n), .clear(pipe_clear), .restart(1'b0),
        .in_valid(v_to_b4), .data_in(scr_d), .of_in(scr_of),
        .outtest(cfg_outtest), .user_pat(cfg_user_pat),
        .out_valid(v4), .data_out(bist4), .of_out(bist_of4)
    );

    // -------- Exact Datasheet Latency Align: 2255=5, 2217=7, LOW_LAT=3 --------
    wire v_to_b7;
    wire [N_OUT-1:0] data_to_b7;
    wire of_to_b7;

    generate
        if (CHIP_ID == 1) begin : g_align_2217
            reg v4a, v4b;
            reg [N_OUT-1:0] d4a, d4b;
            reg of4a, of4b;
            always @(posedge clk) begin
                if (!rst_n) begin
                    v4a <= 1'b0; v4b <= 1'b0;
                    d4a <= {N_OUT{1'b0}}; d4b <= {N_OUT{1'b0}};
                    of4a <= 1'b0; of4b <= 1'b0;
                end else if (pipe_clear) begin
                    v4a <= 1'b0; v4b <= 1'b0;
                    d4a <= {N_OUT{1'b0}}; d4b <= {N_OUT{1'b0}};
                    of4a <= 1'b0; of4b <= 1'b0;
                end else begin
                    v4a <= v4;  d4a <= bist4; of4a <= bist_of4;
                    v4b <= v4a; d4b <= d4a;   of4b <= of4a;
                end
            end
            assign v_to_b7    = low_lat_b6_bypass ? v_to_b4 : (cfg_low_lat_en ? v4      : v4b);
            assign data_to_b7 = low_lat_b6_bypass ? scr_d   : (cfg_low_lat_en ? bist4   : d4b);
            assign of_to_b7   = low_lat_b6_bypass ? scr_of  : (cfg_low_lat_en ? bist_of4: of4b);
        end else begin : g_align_2255
            assign v_to_b7    = low_lat_b6_bypass ? v_to_b4 : v4;
            assign data_to_b7 = low_lat_b6_bypass ? scr_d   : bist4;
            assign of_to_b7   = low_lat_b6_bypass ? scr_of  : bist_of4;
        end
    endgenerate

    // -------- B7 (Final Cycle, REGISTERED): Output Interface Formatter --------
    wire b7_ov;
    wire [N_OUT-1:0] b7_od, b7_da, b7_db;

    adc_out_if_formatter #(.N_OUT(N_OUT)) u_b7 (
        .clk(clk), .rst_n(rst_n), .clear(pipe_clear),
        .in_valid(v_to_b7), .in_data(data_to_b7), .in_of(of_to_b7),
        .cfg_outmode(cfg_outmode), .cfg_outoff(cfg_outoff),
        .cfg_termon(cfg_termon), .cfg_ilvds(cfg_ilvds),
        .cfg_ddr_en(cfg_ddr_en), .cfg_clkinv(cfg_clkinv),
        .cfg_clkphase(cfg_clkphase), .pad_oen(pad_oen),
        .out_valid(b7_ov), .out_data(b7_od), .out_of(out_of),
        .da_data(b7_da), .db_data(b7_db), .da_of(da_of), .db_of(db_of),
        .da_oen(da_oen), .db_oen(db_oen),
        .clkout_div2(clkout_div2), .clkout_is_demux(clkout_is_demux),
        .clkout_pol(clkout_pol), .clkout_quad_en(clkout_quad_en),
        .lvds_mode_en(lvds_mode_en), .lvds_curr_sel(lvds_curr_sel),
        .lvds_term_on(lvds_term_on), .ddr_lvds_mode(ddr_lvds_mode)
    );

    assign out_data  = {{(16-N_OUT){1'b0}}, b7_od};
    assign da_data   = {{(16-N_OUT){1'b0}}, b7_da};
    assign db_data   = {{(16-N_OUT){1'b0}}, b7_db};
    assign out_valid = b7_ov & fsm_data_valid & pad_oen & ~cfg_outoff;

    // -------- Sticky OF & Read-Only Status Bus --------
    reg of_sticky_r;
    always @(posedge clk) begin
        if (!rst_n)
            of_sticky_r <= 1'b0;
        else if (clr_diag_p || sw_rst_p)
            of_sticky_r <= 1'b0;
        else if (v_to_b4 && of_b4_raw)
            of_sticky_r <= 1'b1;
    end
    assign of_sticky = of_sticky_r;

    wire [7:0] stat_flags = {of_sticky_r, cal_converged, dcs_locked,
                             (low_lat_b2_bypass & low_lat_b6_bypass),
                             fsm_state, 2'b00};
    wire [15:0] alpha_ro_q14 = cal_alpha_q16[17:2];
    assign stat_bus = {cal_w1_q16[23:16], alpha_ro_q14, stat_flags,
                       bubble_err_cnt, done_miss_cnt};
endmodule
