function [st, o] = adc_periph_bittrue_step(st, inp, cfg)
%ADC_PERIPH_BITTRUE_STEP One accepted raw sample through B0..B7.
%   inp.s1_raw : 2255 two's-complement 4b; 2217 T1..T15 thermometer word
%   inp.sar_bits : M-bit raw asynchronous SAR code
%   inp.sar_done : completion flag.  A zero marks a dropped sample.
%   B3 updates use the previous pipeline sample, matching the registered RTL
%   (one-sample loop latency); all data/LFSR/BIST states advance per sample.

o = struct('valid', 0, 'data', 0, 'of', 0, 's1', 0, 'bubble_events', 0, ...
    'raw_q', 0, 'sub_q', 0, 'd_new', 0, 'd_use', 0, 'dwa_code', 0, ...
    'dwa_therm', 0, 'da_data', 0, 'db_data', 0, 'da_of', 0, 'db_of', 0, ...
    'da_oen', 0, 'db_oen', 0, 'lvds_mode', 0, 'lvds_curr_sel', 0, ...
    'lvds_term_on', 0, 'ddr_lvds', 0);
if ~inp.sar_done
    st.done_miss_cnt = st.done_miss_cnt + 1;
    return;
end

[s1, bub] = adc_b0_raw_decode(inp.s1_raw, cfg);
st.bubble_err_cnt = st.bubble_err_cnt + bub;
raw_q = adc_b1_recombine(s1, inp.sar_bits, st.w1_q16, cfg);
[st, d_new, d_use, sub_q, ~, dwa_code, dwa_therm] = ...
    adc_b2_dither_lfsr31(st, raw_q, st.alpha_q16, cfg);
[fmt, of, ~, ~] = adc_b4_format(sub_q, cfg);
[scr] = adc_b5_abp_rand(fmt, cfg, false);
[st, bip_data, bip_of] = adc_b6_bist_step(st, scr, of, cfg);
[st, b7o] = adc_b7_out_formatter(st, bip_data, bip_of, cfg);

% Register loop latency model: apply B3 to the previous accepted sample.
if st.pending_valid
    st = adc_b3_cal_sign_lms(st, st.pending_sub_q, st.pending_s1, ...
        st.pending_d, cfg);
end
st.pending_valid = 1;
st.pending_sub_q = sub_q;
st.pending_s1 = s1;
st.pending_d = d_use;
if of, st.of_sticky = 1; end

o.valid = 1;
o.data = b7o.out_data;
o.of = b7o.out_of;
o.s1 = s1;
o.bubble_events = bub;
o.raw_q = raw_q;
o.sub_q = sub_q;
o.d_new = d_new;
o.d_use = d_use;
o.dwa_code = dwa_code;
o.dwa_therm = dwa_therm;
o.da_data = b7o.da_data;
o.db_data = b7o.db_data;
o.da_of = b7o.da_of;
o.db_of = b7o.db_of;
o.da_oen = b7o.da_oen;
o.db_oen = b7o.db_oen;
o.lvds_mode = b7o.lvds_mode;
o.lvds_curr_sel = b7o.lvds_curr_sel;
o.lvds_term_on = b7o.lvds_term_on;
o.ddr_lvds = b7o.ddr_lvds;
end
