function st = adc_b3_cal_sign_lms(st, sub_q, s1, d_use, cfg)
%ADC_B3_CAL_SIGN_LMS One foreground/background Sign-LMS state update.
%   alpha_q16: Q16 dither-gain estimate.  w1_q16: Q16.16 Stage-1 weight
%   (8 guard bits beyond the Q16.8 architectural register view).
%   The update is pure shifts.  The weight sign is positive feedback for the
%   residual convention used here (raw = W*s1 + ...), correcting the minus
%   typo in the planning prose.  CAL_FREEZE gates all sequential activity.

if ~cfg.cal_bg_en || cfg.cal_freeze
    if cfg.cal_freeze && cfg.cal_bg_en
        st.cal_converged = 1;
    end
    return;
end

k = cfg.mu_shift;
if cfg.cal_gear_fast && st.cal_count < 4096
    k = max(4, cfg.mu_shift - 4);           % coarse acquisition
end
k = max(4, min(24, k));

delta_a = 0;
if sub_q > 0
    sb = 1;
elseif sub_q < 0
    sb = -1;
else
    sb = 0;
end
if sb ~= 0 && d_use ~= 0
    base = sb * d_use;
    if k <= 16
        delta_a = base * pow2(16 - k);
    else
        % Symmetric truncation avoids a one-sided rounding pump at the LMS
        % equilibrium; RTL uses an explicit sign/magnitude shift.
        delta_a = fix(base / pow2(k - 16));
    end
    st.alpha_q16 = st.alpha_q16 + delta_a;
    st.alpha_q16 = max(-2^31, min(2^31 - 1, st.alpha_q16));
end

% Amplitude gate and clipping before the pure-shift weight update.
gate = abs(sub_q) <= cfg.cal_clip_q8;
delta_w = 0;
% Also skip the centre two 2217 codes / zero 2255 code: at |s1|<=1 the
% quantization step is too small to observe a trustworthy weight gradient.
if gate && abs(s1) > 1
    ec = max(-cfg.cal_clip_q8, min(cfg.cal_clip_q8, sub_q));
    if s1 > 0
        base_w = ec;
    else
        base_w = -ec;
    end
    % err is Q16.8; convert mu_g=2^-k to Q16.16 weight units: 2^(8-k).
    if k <= 8
        delta_w = base_w * pow2(8 - k);
    else
        delta_w = fix(base_w / pow2(k - 8));
    end
    st.w1_q16 = st.w1_q16 + delta_w;
    st.w1_q16 = max(-2^31, min(2^31 - 1, st.w1_q16));
end

st.cal_count = st.cal_count + 1;
if abs(delta_a) <= 1 && abs(delta_w) == 0
    st.cal_quiet = st.cal_quiet + 1;
else
    st.cal_quiet = 0;
end
if st.cal_quiet >= 2048
    st.cal_converged = 1;
end
end
