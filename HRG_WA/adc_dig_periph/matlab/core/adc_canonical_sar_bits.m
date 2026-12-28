function [bits, ok] = adc_canonical_sar_bits(sar_signed, cfg)
%ADC_CANONICAL_SAR_BITS Decompose signed redundant SAR sum into raw M bits.
%   Finds canonical b[M-1..0] in {0,1} such that sum((2*b_j-1)*W_j) == sar_signed.
w = cfg.sar_weights;
m = cfg.m;
total = sum(w);
% Since sum((2*b_j-1)*w_j) = 2*sum(b_j*w_j) - total, target = (sar_signed + total)/2
if mod(sar_signed + total, 2) ~= 0
    bits = 0; ok = false; return;
end
remv = (sar_signed + total) / 2;
if remv < 0 || remv > total
    bits = 0; ok = false; return;
end
bits = 0;
for j = 1:m
    if remv >= w(j)
        bits = bitor(bits, bitshift(1, m - j));
        remv = remv - w(j);
    end
end
ok = (remv == 0);
end
