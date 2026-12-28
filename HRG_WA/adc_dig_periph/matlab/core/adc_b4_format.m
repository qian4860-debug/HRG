function [data_out, of_out] = adc_b4_format(sub_q, cfg)
%ADC_B4_FORMAT B4 RNE rounding, no-wrap OF saturation, 2's/Offset/Gray format.
n_out = cfg.n_out;
maxv = pow2(n_out - 1) - 1;
minv = -pow2(n_out - 1);

% Exact bit-true RNE matching Verilog:
% qint = sub_q >>> 8; rnd = (sub_q + 127 + qint[0]) >>> 8
qint = floor(sub_q / 256);
lsb_odd = mod(qint, 2);
rnd = floor((sub_q + 127 + lsb_odd) / 256);

if rnd > maxv
    satv = maxv;
    of_raw = 1;
elseif rnd < minv
    satv = minv;
    of_raw = 1;
else
    satv = rnd;
    of_raw = 0;
end
of_out = double(of_raw && ~cfg.of_mask);

% Two's complement unsigned N_OUT-bit container
tc = mod(satv, pow2(n_out));
if cfg.twoscomp
    xfmt = tc;
else
    xfmt = bitxor(tc, pow2(n_out - 1));
end
if cfg.gray_en
    data_out = bitxor(xfmt, bitshift(xfmt, -1));
else
    data_out = xfmt;
end
end
