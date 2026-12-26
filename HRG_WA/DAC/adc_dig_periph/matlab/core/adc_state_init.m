function st = adc_state_init(cfg)
%ADC_STATE_INIT Initial state for the bit-true sample-level reference.
st = struct();
st.alpha_q16 = cfg.alpha_init_q16;
% Calibration coefficient carries 8 guard fraction bits: Q16.16 internally,
% while the Q16.8 B1 view is round/truncated at the interface.
st.w1_q16 = cfg.w_s1_init_q8 * 256;
st.cal_count = 0;
st.cal_converged = 0;
st.cal_quiet = 0;
st.pending_valid = 0;
st.pending_sub_q = 0;
st.pending_s1 = 0;
st.pending_d = 0;

st.lfsr31 = cfg.dith_seed;
st.dly = zeros(1, cfg.dith_delay);
st.dwa_ptr = 0;
st.dwa_therm = 0;
st.last_dwa_code = 0;
st.done_miss_cnt = 0;
st.bubble_err_cnt = 0;
st.of_sticky = 0;

st.bist9 = hex2dec('092');
st.bist23 = hex2dec('003AFF');
st.bist_chk = 0;
st.bist_ramp = 0;

st.b7 = struct('phase', 0, 'half_tog', 0, 'da_data', 0, 'db_data', 0, ...
    'da_of', 0, 'db_of', 0, 'da_oen', 0, 'db_oen', 0, 'out_valid', 0, ...
    'out_data', 0, 'out_of', 0, 'lvds_mode', 0, 'lvds_curr_sel', 0, ...
    'lvds_term_on', 0, 'ddr_lvds', 0);
end
