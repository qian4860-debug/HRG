function out = run_phase_m2_cal_sign_lms()
%RUN_PHASE_M2_CAL_SIGN_LMS M2: gated/dual-speed pure-shift Sign-LMS study.
%   Exercises the exact B3 update arithmetic.  The joint experiment is a
%   residual-domain behavioural study (true gain/dither error vs estimate),
%   not a replacement for a transistor-level calibration Monte-Carlo.
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'), fullfile(here, 'metrics'));
N = 200000;
idx = [1000 5000 20000 50000 100000 150000 200000];
out = struct();
out.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');
out.N = N;
out.mu_shift = 15;
out.gear_fast = true;

% ---- A: dither-gain (alpha) convergence, alpha_true = 1.0 ---------------
out.alpha = struct('alpha0', {}, 'trajectory', {}, 'final', {}, ...
    'error_final', {}, 'converged_flag', {});
for a0 = [0.75 0.90 1.10]
    cfg = adc_defaults(2217);
    cfg.cal_bg_en = 1; cfg.cal_gear_fast = true; cfg.dith_en = 1;
    cfg.dith_tpdf = 1; cfg.dith_amp = 3; cfg.mu_shift = 15;
    st = adc_state_init(cfg);
    st.alpha_q16 = round(a0 * 65536);
    s = cfg.dith_seed;
    traj = zeros(1, numel(idx));
    for n = 1:N
        [d_new, s] = local_dither(s, cfg);
        sub = floor(65536*d_new/1024) - floor(st.alpha_q16*d_new/1024);
        st = adc_b3_cal_sign_lms(st, sub, 0, d_new, cfg);
        for q = 1:numel(idx)
            if n == idx(q), traj(q) = st.alpha_q16 / 65536; end
        end
    end
    rec = struct('alpha0', a0, 'trajectory', traj, ...
        'final', st.alpha_q16/65536, ...
        'error_final', abs(st.alpha_q16/65536 - 1), ...
        'converged_flag', logical(st.cal_converged));
    out.alpha{end+1} = rec;
    fprintf('[M2 alpha %.2f] final=%.7f err=%.2e converged=%d traj=%s\n', ...
        a0, rec.final, rec.error_final, rec.converged_flag, mat2str(traj, 7));
end

% ---- B: Stage-1 weight drift +/-1.5 %, dither off ------------------------
out.weight = struct('drift', {}, 'true_q8', {}, 'trajectory_lsb', {}, ...
    'final_error_lsb', {}, 'converged_flag', {});
for drift = [-0.015 0.015]
    cfg = adc_defaults(2217);
    cfg.cal_bg_en = 1; cfg.cal_gear_fast = true; cfg.mu_shift = 15;
    st = adc_state_init(cfg);
    w_true_q16 = round(cfg.w_s1_init_q8 * 256 * (1 + drift));
    traj = zeros(1, numel(idx));
    for n = 1:N
        s1 = local_s1_seq(n);
        sub = local_w_residual(w_true_q16, st.w1_q16, s1);
        st = adc_b3_cal_sign_lms(st, sub, s1, 0, cfg);
        for q = 1:numel(idx)
            if n == idx(q)
                traj(q) = (st.w1_q16 - w_true_q16) / 65536; % output-LSB units
            end
        end
    end
    rec = struct('drift', drift, 'true_q8', w_true_q16/65536, ...
        'trajectory_lsb', traj, ...
        'final_error_lsb', (st.w1_q16-w_true_q16)/65536, ...
        'converged_flag', logical(st.cal_converged));
    out.weight{end+1} = rec;
    fprintf('[M2 weight %+.3f] finalError=%.5f LSB converged=%d traj=%s\n', ...
        drift, rec.final_error_lsb, rec.converged_flag, mat2str(traj, 4));
end

% ---- C: joint dither-gain + weight drift, background vs freeze ----------
out.joint = {};
scenarios = {'background', true, false; 'foreground_only', false, false; ...
    'frozen', true, true};
for k = 1:size(scenarios, 1)
    cfg = adc_defaults(2217);
    cfg.cal_bg_en = scenarios{k,2};
    cfg.cal_freeze = scenarios{k,3};
    cfg.cal_gear_fast = true; cfg.mu_shift = 15;
    cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_amp = 3;
    st = adc_state_init(cfg);
    st.alpha_q16 = round(0.95 * 65536);
    w_true_q16 = round(cfg.w_s1_init_q8 * 256 * 1.015);
    s = cfg.dith_seed;
    %% Residual-only error in Q8 around the true coarse coefficient.
    err_pre = zeros(N, 1);
    err_post = zeros(N, 1);
    for n = 1:N
        [d_new, s] = local_dither(s, cfg);
        s1 = local_s1_seq(n);
        rel_w_true = local_w_residual(w_true_q16, st.w1_q16, s1);
        rel_d = floor(65536*d_new/1024) - floor(st.alpha_q16*d_new/1024);
        sub = rel_w_true + rel_d;           % what the LMS engine observes
        err_pre(n) = sub / 256;
        st = adc_b3_cal_sign_lms(st, sub, s1, d_new, cfg);
        err_post(n) = (local_w_residual(w_true_q16, st.w1_q16, s1) + ...
            floor(65536*d_new/1024) - floor(st.alpha_q16*d_new/1024)) / 256;
        if n == 5000, a5 = st.alpha_q16/65536; end
        if n == 50000, a50 = st.alpha_q16/65536; end
        if n == N, aN = st.alpha_q16/65536; end
    end
    pre_rms = sqrt(mean(err_pre.^2));
    tail_rms = sqrt(mean(err_post(end-16383:end).^2));
    rec = struct('name', scenarios{k,1}, ...
        'rms_error_before_lsb', pre_rms, ...
        'rms_error_tail_lsb', tail_rms, ...
        'residual_power_reduction_db', 20*log10(pre_rms/max(tail_rms, realmin)), ...
        'alpha_at_5k', a5, 'alpha_at_50k', a50, 'alpha_final', aN, ...
        'alpha_initial', round(0.95 * 65536) / 65536, ...
        'w_final_lsb', st.w1_q16/65536, ...
        'w_initial_lsb', cfg.w_s1_init_q8/256, ...
        'w_true_lsb', w_true_q16/65536, 'converged_flag', logical(st.cal_converged));
    out.joint{k} = rec;
    fprintf('[M2 %-15s] err %.4f -> %.5f LSB, reduction %.2f dB, alpha %.6f -> %.6f\n', ...
        rec.name, pre_rms, tail_rms, rec.residual_power_reduction_db, ...
        rec.alpha_at_5k, rec.alpha_final);
end
out.background_vs_foreground_gain_db = ...
    out.joint{1}.residual_power_reduction_db - out.joint{2}.residual_power_reduction_db;
out.gates = struct( ...
    'alpha_converges_all', all(cellfun(@(r) r.error_final < 1e-4, out.alpha)), ...
    'weight_converges_all', all(cellfun(@(r) abs(r.final_error_lsb) < 0.05, out.weight)), ...
    'joint_background_improves', out.joint{1}.residual_power_reduction_db > 20, ...
    'freeze_stops_adaptation', ...
        abs(out.joint{3}.alpha_final - out.joint{3}.alpha_initial) < 1e-9 && ...
        abs(out.joint{3}.w_final_lsb - out.joint{3}.w_initial_lsb) < 1e-9);
fprintf('[M2 GATES] alpha=%d weight=%d joint=%d freeze=%d\n', ...
    out.gates.alpha_converges_all, out.gates.weight_converges_all, ...
    out.gates.joint_background_improves, out.gates.freeze_stops_adaptation);
write_json(fullfile(root, 'results', 'm2_lms.json'), out);
end

function [d, s] = local_dither(s, cfg)
ua = bitand(bitshift(s, -24), 15);
ub = bitand(bitshift(s, -27), 15);
if cfg.dith_tpdf
    d = (2*ua - 15) + (2*ub - 15);
else
    d = 2*ua - 15;
end
d = fix(d / pow2(cfg.dith_amp));
for k = 1:8
    s = adc_lfsr31_next(s);
end
end

function s1 = local_s1_seq(n)
% Full odd Stage-1 code set, slowly cycling so every |s1| is exercised.
s1 = 2 * mod(floor(n/7), 16) - 15;
end

function sub = local_w_residual(w_true_q16, w_hat_q16, s1)
% Difference of the two exact B1 rounded Q16.8 products.
sub = floor((w_true_q16*s1 + 128)/256) - ...
      floor((w_hat_q16*s1 + 128)/256);
end

function write_json(path, value)
fid = fopen(path, 'w');
if fid < 0, error('cannot open %s', path); end
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end
