function raw_q = adc_b1_recombine(s1, sar_bits, w1_q16, cfg)
%ADC_B1_RECOMBINE B1 Q18.8 multiplier-free CSA weight recombination + LUT_S1.
%   Exact bit-for-bit match to Verilog adc_dec_weight_recomb.v.

% w1_q16 (Q16.16) * s1 -> Q18.8 rounded via (wabs + 128) >>> 8
w1_term = floor((w1_q16 * s1 + 128) / 256);

sar_sum = 0;
m = cfg.m;
for j = 1:m
    w_eff = cfg.w_sar_nom_q8(j) + cfg.w_sar_trim_q4(j) * 16;
    if bitget(sar_bits, m - j + 1) == 1
        sar_sum = sar_sum + w_eff;
    else
        sar_sum = sar_sum - w_eff;
    end
end

os_term = cfg.d_os_q4 * 16;

lut_term = 0;
if cfg.cal_lut_en
    if cfg.chip_id == 0
        li = s1 + 8;
    else
        li = floor((s1 + 15) / 2);
    end
    li = max(0, min(15, li));
    lut_term = cfg.lut_s1_q8(li + 1);
end

raw_q = w1_term + sar_sum + os_term + lut_term;
end
