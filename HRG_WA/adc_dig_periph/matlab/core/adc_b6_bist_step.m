function [st, data_out, of_out] = adc_b6_bist_step(st, data_in, of_in, cfg)
%ADC_B6_BIST_STEP B6 8-mode BIST pattern generator (LTC2185/AD9650 compatible).
n_out = cfg.n_out;
mask_n = pow2(n_out) - 1;
if n_out == 16
    pat_a = hex2dec('AAAA'); pat_5 = hex2dec('5555');
else
    pat_a = hex2dec('2AAA'); pat_5 = hex2dec('1555');
end

switch cfg.outtest
    case 0
        data_out = bitand(data_in, mask_n);
        of_out = of_in;
    case 1
        data_out = 0;
        of_out = 0;
    case 2
        data_out = mask_n;
        of_out = 0;
    case 3
        if st.chk == 0, data_out = pat_a; else, data_out = pat_5; end
        st.chk = 1 - st.chk;
        of_out = 0;
    case 4
        data_out = bitand(st.ramp, mask_n);
        st.ramp = bitand(st.ramp + 1, 65535);
        of_out = 0;
    case 5
        [data_out, st.lfsr9] = adc_b6_prbs_word(st.lfsr9, n_out, 'pn9');
        of_out = 0;
    case 6
        [data_out, st.lfsr23] = adc_b6_prbs_word(st.lfsr23, n_out, 'pn23');
        of_out = 0;
    case 7
        data_out = bitand(cfg.user_pat, mask_n);
        of_out = 0;
    otherwise
        data_out = bitand(data_in, mask_n);
        of_out = of_in;
end
end
