function [st, data_out, of_out] = adc_b6_bist_step(st, data_in, of_in, cfg)
%ADC_B6_BIST_STEP BIST mux; test patterns override DATA and force OF=0.
mode = cfg.outtest;
mask = pow2(cfg.n_out) - 1;
if mode == 0
    data_out = bitand(data_in, mask);
    of_out = of_in;
    return;
end
of_out = 0;
switch mode
    case 1
        data_out = 0;
    case 2
        data_out = mask;
    case 3
        if st.bist_chk == 0
            data_out = bitand(hex2dec('AAAA'), mask);
        else
            data_out = bitand(hex2dec('5555'), mask);
        end
        st.bist_chk = 1 - st.bist_chk;
    case 4
        data_out = bitand(st.bist_ramp, mask);
        st.bist_ramp = mod(st.bist_ramp + 1, pow2(cfg.n_out));
    case 5
        [data_out, st.bist9] = adc_b6_prbs_word(9, st.bist9, cfg.n_out);
    case 6
        [data_out, st.bist23] = adc_b6_prbs_word(23, st.bist23, cfg.n_out);
    case 7
        data_out = bitand(cfg.user_pat, mask);
    otherwise
        data_out = bitand(data_in, mask);
end
end
