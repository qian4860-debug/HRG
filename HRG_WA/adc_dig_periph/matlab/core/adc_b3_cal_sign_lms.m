function st = adc_b3_cal_sign_lms(st, sub_q, pn_g_use, d_use, cfg)
%ADC_B3_CAL_SIGN_LMS B3 2-stage pipelined pure-shift dual-speed Sign-LMS.
%   Stage A: e_hp2[n] = sub_q[n] - 2*sub_q[n-1] + sub_q[n-2] (registered!)
%   Stage B: alpha[n+1] = alpha[n] + mu_a * sgn(e_hp2_r) * d_use_d1 * I_gate
%            W_S1[n+1]  = W_S1[n]  - mu_g * clip(e_hp2_r) * pn_g_d1 * I_gate
%   6-bit gear-shifting: coarse (k_base - 6) for 16k updates -> fine (k_base).

% --- Stage B: update from registered previous-cycle e_hp2_r ---
if cfg.cal_bg_en && cfg.cal_freeze
    st.cal_converged = 1;
elseif cfg.cal_bg_en && ~cfg.cal_freeze && st.cal_ehp2_v
    e_hp2 = st.cal_ehp2;
    d_u   = st.cal_d_d1;
    pn_u  = st.cal_pn_d1;

    k_base = 8 + cfg.mu_shift;
    if cfg.cal_gear_fast && st.cal_count < 16384
        k = max(8, k_base - 6);
    else
        k = k_base;
    end
    k = max(8, min(23, k));

    gate_q8 = cfg.cal_clip_q8;
    in_gate = abs(e_hp2) <= gate_q8;

    % 1. Alpha Sign-LMS (k_a = k + 3)
    delta_a = 0;
    if e_hp2 > 0, sb = 1; elseif e_hp2 < 0, sb = -1; else, sb = 0; end
    k_a = k + 3;
    if in_gate && sb ~= 0 && d_u ~= 0
        base_a = sb * d_u;
        if k_a <= 16
            delta_a = base_a * pow2(16 - k_a);
        else
            delta_a = fix(base_a / pow2(k_a - 16));
        end
        st.alpha_q16 = max(-2147483648, min(2147483647, st.alpha_q16 + delta_a));
    end

    % 2. W_S1 unbiased PN-correlation LMS (strict MINUS sign!)
    delta_w = 0;
    if in_gate && pn_u ~= 0
        ec = max(-gate_q8, min(gate_q8, e_hp2));
        if pn_u > 0, base_w = -ec; else, base_w = ec; end
        delta_w = fix(base_w / pow2(k - 8));
        st.w1_q16 = max(-2147483648, min(2147483647, st.w1_q16 + delta_w));
    end

    if st.cal_count < 65535
        st.cal_count = st.cal_count + 1;
    end
    if abs(delta_a) <= 1 && abs(delta_w) <= 1
        if st.cal_quiet >= 2047
            st.cal_converged = 1;
        else
            st.cal_quiet = st.cal_quiet + 1;
        end
    else
        st.cal_quiet = 0;
    end
end

% --- Stage A: register 2-tap e_hp2 pre-filter ---
next_ehp2      = sub_q - 2 * st.cal_sub_d1 + st.cal_sub_d2;
st.cal_sub_d2  = st.cal_sub_d1;
st.cal_sub_d1  = sub_q;
st.cal_ehp2    = next_ehp2;
st.cal_ehp2_v  = double(st.cal_seen >= 2);
st.cal_d_d1    = d_use;
st.cal_pn_d1   = pn_g_use;
if st.cal_seen < 2
    st.cal_seen = st.cal_seen + 1;
end
end
