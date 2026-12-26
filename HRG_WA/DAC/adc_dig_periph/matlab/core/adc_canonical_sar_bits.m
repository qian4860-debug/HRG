function [bits, ok] = adc_canonical_sar_bits(sar_signed, cfg)
%ADC_CANONICAL_SAR_BITS Exact split of a condensed OA sar_w into raw bits.
%   The second of the two equal bridge weights is fixed to code 0.  The
%   remaining non-redundant signed powers of two then represent every odd
%   value in the OA range.  This is a canonical (not unique) inverse of the
%   observer's weighted sum and is used only to bridge CSV replay to B0/B1.
w = cfg.sar_weights;
if cfg.chip_id == 0
    extra = 5;                              % second weight 64 (zero-based)
else
    extra = 6;                              % second weight 128
end
par = sum(w) - w(extra + 1);               % keep one copy of the bridge weight
bits = 0;
ok = false;
u = 0;
extra_bit = 0;
for eb = 0:1
    contrib = (2 * eb - 1) * w(extra + 1);
    t = double(sar_signed) - contrib;
    if mod(t, 2) == 1
        uu = (t + par) / 2;
        if uu >= 0 && uu <= par && uu == floor(uu)
            u = uu;
            extra_bit = eb;
            ok = true;
            break;
        end
    end
end
if ~ok
    return;
end
for j = 0:(cfg.m - 1)
    if j == extra
        bj = extra_bit;
    else
        bj = bitand(floor(u / w(j + 1)), 1);
    end
    bits = bits + bj * pow2(cfg.m - 1 - j);
end
end
