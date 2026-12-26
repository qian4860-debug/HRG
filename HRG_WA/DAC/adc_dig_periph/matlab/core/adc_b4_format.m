function [data, of, sat_int, rnd] = adc_b4_format(sub_q, cfg)
%ADC_B4_FORMAT RNE Q16.8 -> N-bit, saturate, OF, offset/two's/Gray.
n = cfg.n_out;
qint = floor(sub_q / 256);
lsb = mod(qint, 2);
rnd = floor((sub_q + 127 + lsb) / 256);     % round-to-nearest-even
mn = -pow2(n - 1);
mx = pow2(n - 1) - 1;
if rnd > mx
    sat_int = mx;
    of = 1;
elseif rnd < mn
    sat_int = mn;
    of = 1;
else
    sat_int = rnd;
    of = 0;
end
tc = mod(sat_int, pow2(n));
if cfg.twoscomp
    x = tc;
else
    x = bitxor(tc, pow2(n - 1));            % offset binary: flip sign bit
end
if cfg.gray_en
    x = bitxor(x, floor(x / 2));
end
data = x;
if cfg.of_mask
    of = 0;
end
end
