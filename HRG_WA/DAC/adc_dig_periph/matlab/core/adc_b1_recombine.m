function raw_q = adc_b1_recombine(s1, sar_bits, w1_q16, cfg)
%ADC_B1_RECOMBINE Q16.8 redundant-weight recombination (integer-exact).
%   w1_q16 is Q16.16; the product is shifted back to the Q16.8 raw bus.
%   The extra guard bits are what let LMS converge below one Q8 LSB.
% Round-to-nearest (half toward +inf) after the /256 Q16.16->Q16.8 shift.
w1_term = floor((w1_q16 * s1 + 128) / 256);
raw_q = w1_term + cfg.offset_q8;
for j = 0:(cfg.m - 1)
    % Physical B[M-1] is the MSB and carries the largest signed weight.
    if bitand(bitshift(double(sar_bits), -(cfg.m - 1 - j)), 1)
        raw_q = raw_q + cfg.w_sar_q8(j + 1);
    else
        raw_q = raw_q - cfg.w_sar_q8(j + 1);
    end
end
if cfg.cal_lut_en
    if cfg.chip_id == 0
        li = s1 + 8;
    else
        li = floor((s1 + 15) / 2);
    end
    li = max(0, min(15, li));
    raw_q = raw_q + cfg.lut_s1_q8(li + 1);
end
end
