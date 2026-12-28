function st = adc_state_init(cfg)
%ADC_STATE_INIT Initialize all bit-exact sequential state for B0..B8.
st = struct();
% B0 diagnostics
st.bubble_err_cnt = 0;
st.done_miss_cnt  = 0;
% B2 LFSR, delay queues, DWA
st.lfsr31 = cfg.dith_seed;
st.dly    = zeros(1, cfg.dith_delay);
st.pn_dly = zeros(1, cfg.dith_delay);
st.dwa_ptr = 0;
% B3 LMS state (Q16 alpha, Q16.16 W_S1, pipelined 2-tap e_hp2 pre-filter)
st.alpha_q16     = cfg.alpha_init_q14 * 4;
st.w1_q16        = cfg.w_s1_init_q8 * 256;
st.cal_sub_d1    = 0;
st.cal_sub_d2    = 0;
st.cal_seen      = 0;
st.cal_ehp2      = 0;
st.cal_ehp2_v    = 0;
st.cal_d_d1      = 0;
st.cal_pn_d1     = 0;
st.cal_count     = 0;
st.cal_quiet     = 0;
st.cal_converged = 0;
% B4 sticky OF
st.of_sticky = 0;
% B6 BIST generators
st.lfsr9  = hex2dec('092');
st.lfsr23 = hex2dec('003AFF');
st.chk    = 0;
st.ramp   = 0;
% B7 Demux state
st.demux_phase = 0;
st.clkout_div2 = 0;
st.da_data = 0;
st.db_data = 0;
st.da_of   = 0;
st.db_of   = 0;
end
