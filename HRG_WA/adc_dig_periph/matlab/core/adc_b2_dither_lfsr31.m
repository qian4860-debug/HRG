function [st, d_new, d_use, pn_g_new, pn_g_use, sub_q, dwa_code, dwa_therm] = ...
    adc_b2_dither_lfsr31(st, raw_q, alpha_q16, cfg)
%ADC_B2_DITHER_LFSR31 B2 31b Galois LFSR (disjoint taps) + TPDF + DWA + sub.
%   Disjoint taps: ua = lfsr31[23:20], ub = lfsr31[30:27], pn_g = lfsr31[15].

d_new = 0;
d_use = 0;
pn_g_new = 0;
pn_g_use = 0;
dwa_code = 0;
dwa_therm = 0;
sub_q = raw_q;

active_lfsr = logical(cfg.dith_en) || logical(cfg.dith_pn_g_en);
if ~active_lfsr
    st.dly(:) = 0;
    st.pn_dly(:) = 0;
    return;
end

s = st.lfsr31;
ua = bitand(bitshift(s, -20), 15);
ub = bitand(bitshift(s, -27), 15);
pn_bit = bitand(bitshift(s, -15), 1);

if cfg.dith_en
    dua = 2 * ua - 15;
    dub = 2 * ub - 15;
    if cfg.dith_tpdf
        du = dua + dub;
    else
        du = dua;
    end
    d_new = fix(du / pow2(cfg.dith_amp));
end
if cfg.dith_pn_g_en
    pn_g_new = 2 * pn_bit - 1;
end

% Advance 8 Galois steps per sample
for k = 1:8
    s = adc_lfsr31_next(s);
end
st.lfsr31 = s;

% Pull aligned delayed dither / PN
d_use = st.dly(end);
pn_g_use = st.pn_dly(end);
if numel(st.dly) > 1
    st.dly(2:end) = st.dly(1:end-1);
    st.pn_dly(2:end) = st.pn_dly(1:end-1);
end
st.dly(1) = d_new;
st.pn_dly(1) = pn_g_new;

% Digital subtraction: alpha_q16 * d_use >>> 10 (quarter-LSB dither to Q18.8)
if cfg.dith_en && cfg.dith_sub_en
    sub_term = floor((alpha_q16 * d_use) / 1024);
    sub_q = raw_q - sub_term;
end

% 15-element DWA thermometer rotation (maps d_new in [-30..+30] to 0..15)
if cfg.dith_en
    addv = d_new + 32;
    dwa_code = max(0, min(15, floor(addv / 4)));
    if cfg.dith_dwa_en
        base15 = pow2(dwa_code) - 1;
        ptr = st.dwa_ptr;
        if ptr == 0
            dwa_therm = base15;
        else
            lo = bitand(bitshift(base15, ptr), 32767);
            hi = bitshift(base15, -(15 - ptr));
            dwa_therm = bitor(lo, hi);
        end
        st.dwa_ptr = mod(ptr + dwa_code, 15);
    end
end
end
