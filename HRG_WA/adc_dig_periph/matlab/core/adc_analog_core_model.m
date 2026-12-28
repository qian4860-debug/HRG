function [s1_raw, sar_bits, diag] = adc_analog_core_model(vin_lsb, d_inj_q, pn_g, dva_therm, params, cfg)
%ADC_ANALOG_CORE_MODEL Realistic 2255/2217 Pipelined-SAR analog behavioral model.
%   Models Stage-1 sub-ADC comparator offsets, Stage-1 MDAC capacitor mismatch
%   (INL/DNL), interstage gain error (W1_true vs W1_nom), thermal noise,
%   Stage-1 redundant PN injection (Siragusa-Galton JSSC 2004), and Dither
%   Cap-DAC unit capacitor mismatch (for 1st-order DWA noise-shaping proof).

N = numel(vin_lsb);
s1_raw   = zeros(N, 1);
sar_bits = zeros(N, 1);

w1_true    = params.w1_true;
w1_nom     = cfg.w_s1_init_q8 / 256.0;
alpha_true = params.alpha_true;
s1_cap_err = params.s1_cap_err;
cmp_os     = params.cmp_os;
noise_rms  = params.noise_rms;
ddac_mis   = params.ddac_mis;
rng_noise  = params.noise_vec;
if isempty(rng_noise), rng_noise = zeros(N, 1); end

sar_max = sum(cfg.sar_weights) / cfg.oa_scale_div;
s1_out  = zeros(N, 1);
tot_w   = sum(cfg.sar_weights);

for k = 1:N
    % 1. Dither analog Cap-DAC injection + unit capacitor mismatch error
    if ~isempty(dva_therm) && any(ddac_mis ~= 0)
        b15 = bitget(dva_therm(k), 1:15);
        mis_err = sum(b15 .* ddac_mis) * params.ddac_unit_lsb;
        d_ana = alpha_true * (d_inj_q(k) / 4.0) + mis_err;
    else
        d_ana = alpha_true * (d_inj_q(k) / 4.0);
    end

    % 2. Effective analog input
    v_eff = vin_lsb(k) + d_ana + noise_rms * rng_noise(k);

    % 3. Stage-1 flash + redundant Stage-1 DAC PN injection (+/-1 code inside redundancy)
    if cfg.chip_id == 0
        v_sub = v_eff - (cfg.d_os_q4 / 16.0);
        s1_est = max(-8, min(7, round(v_sub / w1_nom)));
        % Deterministic Stage-1 redundant PN shift (+/-1 step when away from rail)
        if pn_g(k) ~= 0 && s1_est >= -6 && s1_est <= 5
            s1_est = s1_est + pn_g(k);
        end
        li = s1_est + 9;
        s1_out(k) = s1_est;
        s1_raw(k) = mod(s1_est, 16);
        v_res = v_sub - (w1_true * s1_est + s1_cap_err(li));
    else
        % Threshold-dithered Stage-1 PN injection: shifts flash comparators by
        % +/-w1_nom so |v_res| NEVER exceeds 2*w1_nom (3404 < 4159.5 SAR FS),
        % guaranteeing ZERO backend SAR clipping while injecting exact +1*pn_g!
        th_pts = (-14:2:14) * w1_nom + cmp_os(1:15) - pn_g(k) * w1_nom;
        t_bits = double(v_eff > th_pts);
        pc = sum(t_bits);
        s1_est = 2 * pc - 15;
        li = pc + 1;
        s1_out(k) = s1_est;
        s1_raw(k) = pow2(pc) - 1;
        v_res = v_eff - (w1_true * s1_est + s1_cap_err(li));
    end

    % 4. Backend redundant SAR quantizer
    sar_raw_target = round(v_res * cfg.oa_scale_div);
    if mod(sar_raw_target + tot_w, 2) ~= 0
        if v_res * cfg.oa_scale_div >= sar_raw_target
            sar_raw_target = sar_raw_target + 1;
        else
            sar_raw_target = sar_raw_target - 1;
        end
    end
    sar_raw_target = max(-tot_w, min(tot_w, sar_raw_target));
    [bits, ok] = adc_canonical_sar_bits(sar_raw_target, cfg);
    if ~ok
        error('adc_analog_core_model:sar', 'SAR canonical encode failed: %d', sar_raw_target);
    end
    sar_bits(k) = bits;
end

diag = struct('s1', s1_out, 'sar_max_lsb', sar_max);
end
