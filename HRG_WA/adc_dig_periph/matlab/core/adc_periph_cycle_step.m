function [p, out] = adc_periph_cycle_step(p, in_valid, s1_raw, sar_bits, sar_done, cfg)
%ADC_PERIPH_CYCLE_STEP Cycle-accurate RTL pipeline mirror of pipe_adc_dig_top.v.
%   Models EVERY register boundary exactly as in synthesizable Verilog:
%     Cycle 1: B0 (adc_raw_sync_align)
%     Cycle 2: B1 (adc_dec_weight_recomb, REGISTERED!)
%     Cycle 3: B2 (adc_dither_engine, REGISTERED; bypassed if low_lat_en & !dith & !pn_g)
%              B3 (adc_cal_lms_engine updates on B2 registered outputs)
%     Cycle 4: B4+B5+B6 (registered at B6; bypassed if low_lat_en & outtest==0)
%     Cycle 5..6 (2217 normal only): 2-cycle Align2 registers
%     Final:   B7 (adc_out_if_formatter, REGISTERED!)
%   Total latency:
%     - 2255 normal: 5 cycles
%     - 2217 normal: 7 cycles
%     - 2255/2217 LOW_LAT_EN=1 (dith=0, pn_g=0, outtest=0): 3 cycles!

if isempty(p)
    p = struct();
    p.st = adc_state_init(cfg);
    % B0 reg
    p.v1 = false; p.s1_1 = 0; p.sarb_1 = 0;
    % B1 reg
    p.v2 = false; p.raw_q2 = 0; p.s1_2 = 0;
    % B2 reg
    p.v3 = false; p.sub_q3 = 0; p.d_use3 = 0; p.pn_g_use3 = 0;
    p.d_new3 = 0; p.dwa_code3 = 0; p.dwa_therm3 = 0; p.pn_g_new3 = 0;
    % B6 reg
    p.v4 = false; p.bist4 = 0; p.of4 = 0;
    % Align2 reg (2217 normal)
    p.v4a = false; p.d4a = 0; p.of4a = 0;
    p.v4b = false; p.d4b = 0; p.of4b = 0;
    % B7 reg
    p.out_valid = false; p.out_data = 0; p.out_of = 0;
    p.da_data = 0; p.db_data = 0; p.da_of = 0; p.db_of = 0;
    p.clkout_div2 = 0;
    return;
end

low_lat_b2_bypass = logical(cfg.low_lat_en) && ~logical(cfg.dith_en) && ~logical(cfg.dith_pn_g_en);
low_lat_b6_bypass = logical(cfg.low_lat_en) && (cfg.outtest == 0);
use_align2 = (cfg.chip_id == 1) && ~logical(cfg.low_lat_en);

% --- Read current-cycle inputs to every sequential block (pre-clock edge) ---
% Current B3 weights seen by B1 & B2 on this clock edge:
cur_w1_q16    = p.st.w1_q16;
cur_alpha_q16 = p.st.alpha_q16;

% B0 next state
[st_b0, b0o] = adc_b0_raw_decode(p.st, s1_raw, sar_bits, sar_done, cfg);
if ~in_valid
    b0o.valid = false;
    % Undo done_miss increment when in_valid=0
    st_b0.done_miss_cnt = p.st.done_miss_cnt;
    st_b0.bubble_err_cnt = p.st.bubble_err_cnt;
end
next_v1 = logical(in_valid) && b0o.valid;
next_s1_1 = b0o.s1;
next_sarb_1 = b0o.sar_bits;

% B1 next state (driven by p.v1, p.s1_1, p.sarb_1, cur_w1_q16)
next_v2 = p.v1;
if p.v1
    next_raw_q2 = adc_b1_recombine(p.s1_1, p.sarb_1, cur_w1_q16, cfg);
    next_s1_2 = p.s1_1;
else
    next_raw_q2 = p.raw_q2;
    next_s1_2 = p.s1_2;
end

% B2 next state (driven by p.v2, p.raw_q2, cur_alpha_q16)
st_b2 = st_b0;
if p.v2
    [st_b2, dn, du, pgn, pgu, sq, dc, dt] = adc_b2_dither_lfsr31(st_b2, p.raw_q2, cur_alpha_q16, cfg);
    next_v3 = true; next_sub_q3 = sq; next_d_use3 = du; next_pn_g_use3 = pgu;
    next_d_new3 = dn; next_dwa_code3 = dc; next_dwa_therm3 = dt; next_pn_g_new3 = pgn;
else
    next_v3 = false; next_sub_q3 = p.sub_q3; next_d_use3 = p.d_use3; next_pn_g_use3 = p.pn_g_use3;
    next_d_new3 = p.d_new3; next_dwa_code3 = p.dwa_code3; next_dwa_therm3 = p.dwa_therm3; next_pn_g_new3 = p.pn_g_new3;
end

% B3 next state (driven by p.v3, p.sub_q3, p.pn_g_use3, p.d_use3)
st_b3 = st_b2;
if p.v3
    st_b3 = adc_b3_cal_sign_lms(st_b3, p.sub_q3, p.pn_g_use3, p.d_use3, cfg);
end

% Mux after B2 (bypass B2 register if low_lat_b2_bypass)
if low_lat_b2_bypass
    v_to_b4 = p.v2;
    sub_to_b4 = p.raw_q2;
else
    v_to_b4 = p.v3;
    sub_to_b4 = p.sub_q3;
end

% Combinational B4 + B5
[fmt_d, of_b4] = adc_b4_format(sub_to_b4, cfg);
[scr_d, scr_of] = adc_b5_abp_rand(fmt_d, of_b4, cfg.abp_en, cfg.rand_en, cfg.n_out, 'tx');
if v_to_b4 && of_b4
    st_b3.of_sticky = 1;
end

% B6 next state (driven by v_to_b4, scr_d, scr_of)
st_b6 = st_b3;
if v_to_b4
    [st_b6, bd, bof] = adc_b6_bist_step(st_b6, scr_d, scr_of, cfg);
    next_v4 = true; next_bist4 = bd; next_of4 = bof;
else
    next_v4 = false; next_bist4 = p.bist4; next_of4 = p.of4;
end

% Align2 next state
next_v4a = p.v4; next_d4a = p.bist4; next_of4a = p.of4;
next_v4b = p.v4a; next_d4b = p.d4a; next_of4b = p.of4a;

% Mux feeding B7
if low_lat_b6_bypass
    v_to_b7 = v_to_b4;
    d_to_b7 = scr_d;
    of_to_b7 = scr_of;
elseif use_align2
    v_to_b7 = p.v4b;
    d_to_b7 = p.d4b;
    of_to_b7 = p.of4b;
else
    v_to_b7 = p.v4;
    d_to_b7 = p.bist4;
    of_to_b7 = p.of4;
end

% B7 next state
st_b7 = st_b6;
if v_to_b7
    [st_b7, b7o] = adc_b7_out_formatter(st_b7, d_to_b7, of_to_b7, true, cfg);
    next_out_valid = true;
    next_out_data = b7o.out_data; next_out_of = b7o.out_of;
    next_da_data = b7o.da_data; next_db_data = b7o.db_data;
    next_da_of = b7o.da_of; next_db_of = b7o.db_of;
    next_clkout_div2 = b7o.clkout_div2;
else
    [~, b7o] = adc_b7_out_formatter(st_b7, 0, 0, true, cfg);
    next_out_valid = false;
    next_out_data = p.out_data; next_out_of = p.out_of;
    next_da_data = p.da_data; next_db_data = p.db_data;
    next_da_of = p.da_of; next_db_of = p.db_of;
    next_clkout_div2 = p.clkout_div2;
end

% --- Commit all registers on posedge clk ---
p.st = st_b7;
p.v1 = next_v1; p.s1_1 = next_s1_1; p.sarb_1 = next_sarb_1;
p.v2 = next_v2; p.raw_q2 = next_raw_q2; p.s1_2 = next_s1_2;
p.v3 = next_v3; p.sub_q3 = next_sub_q3; p.d_use3 = next_d_use3; p.pn_g_use3 = next_pn_g_use3;
p.d_new3 = next_d_new3; p.dwa_code3 = next_dwa_code3; p.dwa_therm3 = next_dwa_therm3; p.pn_g_new3 = next_pn_g_new3;
p.v4 = next_v4; p.bist4 = next_bist4; p.of4 = next_of4;
p.v4a = next_v4a; p.d4a = next_d4a; p.of4a = next_of4a;
p.v4b = next_v4b; p.d4b = next_d4b; p.of4b = next_of4b;
p.out_valid = next_out_valid; p.out_data = next_out_data; p.out_of = next_out_of;
p.da_data = next_da_data; p.db_data = next_db_data;
p.da_of = next_da_of; p.db_of = next_db_of;
p.clkout_div2 = next_clkout_div2;

% Output observation (post-posedge clk)
out = struct();
out.valid           = p.out_valid;
out.data            = p.out_data;
out.of              = p.out_of;
out.da_data         = p.da_data;
out.db_data         = p.db_data;
out.da_of           = p.da_of;
out.db_of           = p.db_of;
out.da_oen          = b7o.da_oen;
out.db_oen          = b7o.db_oen;
out.lvds_mode       = b7o.lvds_mode;
out.lvds_curr_sel   = b7o.lvds_curr_sel;
out.lvds_term_on    = b7o.lvds_term_on;
out.ddr_lvds        = b7o.ddr_lvds;
out.clkout_div2     = p.clkout_div2;
out.clkout_is_demux = b7o.clkout_is_demux;
out.clkout_pol      = b7o.clkout_pol;
out.clkout_quad_en  = b7o.clkout_quad_en;
end
