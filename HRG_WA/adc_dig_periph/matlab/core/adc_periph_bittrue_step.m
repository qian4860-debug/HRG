function [st, o] = adc_periph_bittrue_step(st, inp, cfg)
%ADC_PERIPH_BITTRUE_STEP Single accepted-sample bit-exact B0->B7 golden model.
%   Matches pipe_adc_dig_top.v bit-for-bit across all 10 blocks (B0..B9).
o = struct('valid', false, 's1', 0, 'raw_q', 0, 'sub_q', 0, ...
    'd_new', 0, 'd_use', 0, 'pn_g_new', 0, 'pn_g_use', 0, ...
    'dwa_code', 0, 'dwa_therm', 0, 'data', 0, 'of', 0, ...
    'da_data', 0, 'db_data', 0, 'da_of', 0, 'db_of', 0, ...
    'da_oen', 0, 'db_oen', 0, 'lvds_mode', 0, 'lvds_curr_sel', 0, ...
    'lvds_term_on', 0, 'ddr_lvds', 0, 'clkout_div2', 0, ...
    'clkout_is_demux', 0, 'clkout_pol', 0, 'clkout_quad_en', 0, ...
    'bubble_count', 0, 'done_miss', false);

% B0
[st, b0] = adc_b0_raw_decode(st, inp.s1_raw, inp.sar_bits, inp.sar_done, cfg);
o.bubble_count = b0.bubble_count;
o.done_miss = b0.done_miss;
if ~b0.valid
    return;
end
o.s1 = b0.s1;

% B1 (uses current w1_q16, programmable W_SAR_TRIM, D_OS, and LUT_S1)
raw_q = adc_b1_recombine(b0.s1, b0.sar_bits, st.w1_q16, cfg);
o.raw_q = raw_q;

% B2 (disjoint-tap 31b LFSR + TPDF + DWA + aligned subtraction)
[st, d_new, d_use, pn_g_new, pn_g_use, sub_q, dwa_code, dwa_therm] = ...
    adc_b2_dither_lfsr31(st, raw_q, st.alpha_q16, cfg);
o.d_new = d_new; o.d_use = d_use;
o.pn_g_new = pn_g_new; o.pn_g_use = pn_g_use;
o.sub_q = sub_q; o.dwa_code = dwa_code; o.dwa_therm = dwa_therm;

% B3 (unbiased Sign-LMS update AFTER B2 uses current alpha/w1)
st = adc_b3_cal_sign_lms(st, sub_q, pn_g_use, d_use, cfg);

% B4 (RNE, OF saturation, 2's/Offset/Gray)
[fmt_d, of_b4] = adc_b4_format(sub_q, cfg);
if of_b4
    st.of_sticky = 1;
end

% B5 (ABP + RAND, OF unchanged)
[scr_d, scr_of] = adc_b5_abp_rand(fmt_d, of_b4, cfg.abp_en, cfg.rand_en, cfg.n_out, 'tx');

% B6 (BIST pattern mux)
[st, bist_d, bist_of] = adc_b6_bist_step(st, scr_d, scr_of, cfg);

% B7 (Output formatter)
[st, b7] = adc_b7_out_formatter(st, bist_d, bist_of, true, cfg);
o.valid           = true;
o.data            = b7.out_data;
o.of              = b7.out_of;
o.da_data         = b7.da_data;
o.db_data         = b7.db_data;
o.da_of           = b7.da_of;
o.db_of           = b7.db_of;
o.da_oen          = b7.da_oen;
o.db_oen          = b7.db_oen;
o.lvds_mode       = b7.lvds_mode;
o.lvds_curr_sel   = b7.lvds_curr_sel;
o.lvds_term_on    = b7.lvds_term_on;
o.ddr_lvds        = b7.ddr_lvds;
o.clkout_div2     = b7.clkout_div2;
o.clkout_is_demux = b7.clkout_is_demux;
o.clkout_pol      = b7.clkout_pol;
o.clkout_quad_en  = b7.clkout_quad_en;
end
