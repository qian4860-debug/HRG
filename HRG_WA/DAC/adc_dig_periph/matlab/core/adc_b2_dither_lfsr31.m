function [st, d_new, d_use, sub_q, sub_term, dwa_code, dwa_therm] = ...
    adc_b2_dither_lfsr31(st, raw_q, alpha_q16, cfg)
%ADC_B2_DITHER_LFSR31 Internal subtractive dither engine.
%   d_new is a signed zero-mean value in quarter-LSB units:
%   Uniform: 2*u4-15 (odd, -15..15); TPDF: sum of two such values (-30..30).
%   The analog DAC receives D = d_new/4 LSB.  Q16.8 subtraction is
%   floor(alpha_q16*d_use/1024) so d_use=+4 at alpha=1 subtracts one LSB.

d_new = 0;
dwa_code = 0;
dwa_therm = 0;

if cfg.dith_en
    % Four high-quality non-adjacent nibbles per accepted sample.  Advancing
    % the maximal-length state 8 steps/sample keeps gcd(8,2^31-1)=1, so the
    % sample-indexed period is still 2^31-1 while the TPDF spectrum is white.
    ua = bitand(bitshift(st.lfsr31, -24), 15);
    ub = bitand(bitshift(st.lfsr31, -27), 15);
    dua = 2 * ua - 15;
    dub = 2 * ub - 15;
    if cfg.dith_tpdf
        du = dua + dub;
    else
        du = dua;
    end
    d_new = fix(du / pow2(cfg.dith_amp));   % symmetric truncation, zero mean
    for lfsr_i = 1:8
        st.lfsr31 = adc_lfsr31_next(st.lfsr31);
    end
    d_use = st.dly(end);
    st.dly = [d_new, st.dly(1:end-1)];
else
    d_use = 0;
    st.dly(:) = 0;
end

% 4-bit DAC-code / 15-cell DWA view.  The arithmetic and pointer are kept
% deterministic even when the analog macro ignores the thermometer.
if cfg.dith_en
    dwa_code = max(0, min(15, floor((d_new + 32) / 4)));
    if cfg.dith_dwa_en
        base = pow2(dwa_code) - 1;
        p = st.dwa_ptr;
        if p == 0
            dwa_therm = base;
        else
            dwa_therm = bitor(bitand(bitshift(base, p), 32767), ...
                floor(base / pow2(15 - p)));
        end
        st.dwa_ptr = mod(p + dwa_code, 15);
    else
        dwa_therm = 0;
    end
else
    dwa_code = 0;
end
st.dwa_therm = dwa_therm;
st.last_dwa_code = dwa_code;

sub_term = 0;
if cfg.dith_en && cfg.dith_sub_en
    sub_term = floor(alpha_q16 * d_use / 1024);
end
sub_q = raw_q - sub_term;
end
