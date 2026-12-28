function [z, of_out] = adc_b5_abp_rand(x, of_in, abp_en, rand_en, n_out, mode)
%ADC_B5_ABP_RAND B5 ABP (odd-bit invert) + LTC2217 Fig.13 RAND (D[N-1:1]^D0).
%   mode = 'tx' (default): ABP then RAND; mode = 'rx': RAND then ABP.
if nargin < 6, mode = 'tx'; end
if n_out == 16
    odd_mask = hex2dec('AAAA');
    rand_mask = hex2dec('FFFE');
else
    odd_mask = hex2dec('2AAA');
    rand_mask = hex2dec('3FFE');
end
mask_n = pow2(n_out) - 1;
v = bitand(x, mask_n);

if strcmp(mode, 'tx')
    if abp_en
        v = bitxor(v, odd_mask);
    end
    if rand_en && bitand(v, 1) ~= 0
        v = bitxor(v, rand_mask);
    end
else
    if rand_en && bitand(v, 1) ~= 0
        v = bitxor(v, rand_mask);
    end
    if abp_en
        v = bitxor(v, odd_mask);
    end
end
z = v;
of_out = of_in;
end
