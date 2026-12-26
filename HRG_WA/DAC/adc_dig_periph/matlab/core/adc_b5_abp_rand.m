function y = adc_b5_abp_rand(x, cfg, do_decode)
%ADC_B5_ABP_RAND Encode (default) or decode ABP + RAND.  RAND is self-inverse.
if nargin < 3
    do_decode = false;
end
n = cfg.n_out;
mask = pow2(n) - 1;
x = bitand(x, mask);
oddmask = 0;
for i = 1:2:(n - 1)
    oddmask = bitor(oddmask, pow2(i));
end
if do_decode
    % Reverse order: undo RAND, then undo ABP.
    z = x;
    if cfg.rand_en && bitand(z, 1)
        z = bitxor(z, bitand(bitxor(mask, 1), mask));
    end
    y = z;
    if cfg.abp_en
        y = bitxor(y, oddmask);
    end
else
    y = x;
    if cfg.abp_en
        y = bitxor(y, oddmask);
    end
    if cfg.rand_en && bitand(y, 1)
        y = bitxor(y, bitand(bitxor(mask, 1), mask));
    end
end
y = bitand(y, mask);
end
