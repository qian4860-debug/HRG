function [st, out] = adc_b0_raw_decode(st, s1_raw, sar_bits, sar_done, cfg)
%ADC_B0_RAW_DECODE B0 raw capture, 15b thermometer popcount/bubble, done check.
out = struct('valid', false, 's1', 0, 'sar_bits', 0, ...
    'bubble_event', false, 'bubble_count', 0, 'done_miss', false);

if ~sar_done
    out.done_miss = true;
    if st.done_miss_cnt < 65535
        st.done_miss_cnt = st.done_miss_cnt + 1;
    end
    return;
end

out.valid = true;
if cfg.chip_id == 0
    v4 = bitand(round(s1_raw), 15);
    if v4 >= 8
        out.s1 = v4 - 16;
    else
        out.s1 = v4;
    end
    out.sar_bits = bitand(round(sar_bits), 4095);
else
    t15 = bitand(round(s1_raw), 32767);
    bits = bitget(t15, 1:15);
    pc = sum(bits);
    out.s1 = 2 * pc - 15;
    % Bubble: a '1' bit immediately above a '0' bit
    bc = sum(bits(2:15) & ~bits(1:14));
    out.bubble_count = bc;
    out.bubble_event = (bc > 0);
    st.bubble_err_cnt = min(65535, st.bubble_err_cnt + bc);
    out.sar_bits = bitand(round(sar_bits), 16383);
end
end
