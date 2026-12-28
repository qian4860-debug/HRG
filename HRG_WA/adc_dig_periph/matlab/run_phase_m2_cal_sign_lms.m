function out = run_phase_m2_cal_sign_lms()
%RUN_PHASE_M2_CAL_SIGN_LMS Phase M2: Unbiased Huber-Clipped Sign-LMS on LIVE signals!
%   Exercises EXACT B0->B1->B2->B3->B4 hardware loop on REAL non-zero signals:
%     1) -2 dBFS sine + +1.5% Stage-1 gain error + -5% alpha error
%     2) -2 dBFS sine + -1.5% Stage-1 gain error + +5% alpha error
%     3) Two-tone IMD3 (-7 dBFS each) + +1.5% gain error + -5% alpha error
%     4) HRG_WA 6.8 kHz gyro carrier + DC offset + +1.5% gain error
%     5) CAL_FREEZE = 1 (zero drift check)
%     6) Foreground LUT_S1[0..15] capacitor mismatch correction
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'), fullfile(here, 'metrics'));

N = 200000;
N_fft = 16384;
rng(20261228);
noise_vec = randn(N, 1);

out = struct();
out.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');
out.N = N;
out.cases = {};

out.cases{end+1} = run_live_lms_case('sine_m2dbfs_p1p5pct', 'sine', N, N_fft, +0.015, 0.95, 1.00, noise_vec, false);
out.cases{end+1} = run_live_lms_case('sine_m2dbfs_m1p5pct', 'sine', N, N_fft, -0.015, 1.05, 1.00, noise_vec, false);
out.cases{end+1} = run_live_lms_case('twotone_imd3_p1p5pct', 'twotone', N, N_fft, +0.015, 0.95, 1.00, noise_vec, false);
out.cases{end+1} = run_live_lms_case('hrg_wa_carrier_dc', 'gyro', N, N_fft, +0.015, 0.95, 1.00, noise_vec, false);
out.cases{end+1} = run_live_lms_case('cal_freeze_check', 'sine', 32768, N_fft, +0.015, 0.95, 1.00, noise_vec(1:32768), true);
out.foreground_lut = run_foreground_lut_case(N_fft, noise_vec(1:N_fft));

% Dedicated alpha-gain convergence check (alpha0 = 0.75, 0.90, 1.10 -> 1.000)
alpha_only = {};
for a0 = [0.75 0.90 1.10]
    cfg_a = adc_defaults(2217);
    cfg_a.dith_en = 1; cfg_a.dith_tpdf = 1; cfg_a.dith_amp = 0; cfg_a.dith_sub_en = 1;
    cfg_a.cal_bg_en = 1; cfg_a.cal_gear_fast = 1; cfg_a.mu_shift = 9;
    cfg_a.alpha_init_q14 = round(a0 * 16384);
    Na = 160000;
    st_g = adc_state_init(cfg_a); du_a = zeros(Na, 1);
    for kk = 1:Na
        du_a(kk) = st_g.dly(end);
        [st_g, ~] = adc_b2_dither_lfsr31(st_g, 0, 65536, cfg_a);
    end
    st_a = adc_state_init(cfg_a);
    for kk = 1:Na
        raw_q = round((32 * sin(2*pi*37*kk/16384) + 1.15 * noise_vec(kk)) * 256) + floor(65536 * du_a(kk) / 1024);
        sub_q = raw_q - floor(st_a.alpha_q16 * du_a(kk) / 1024);
        st_a = adc_b3_cal_sign_lms(st_a, sub_q, 0, du_a(kk), cfg_a);
    end
    af = st_a.alpha_q16 / 65536.0;
    alpha_only{end+1} = struct('alpha0', a0, 'alpha_final', af, 'err', abs(af - 1.0)); %#ok<AGROW>
    fprintf('[M2 ALPHA_ONLY a0=%.2f] final=%.6f err=%.2e\n', a0, af, abs(af - 1.0));
end
out.alpha_only = alpha_only;

s1 = out.cases{1}; s2 = out.cases{2}; s3 = out.cases{3}; s4 = out.cases{4}; sf = out.cases{5};
out.gates = struct( ...
    'sine_p1p5_sinad_recovered_ge_79db', s1.post_sinad_db >= 79.0 && s1.pre_sinad_db < 68.0, ...
    'sine_m1p5_sinad_recovered_ge_79db', s2.post_sinad_db >= 79.0 && s2.pre_sinad_db < 68.0, ...
    'sine_p1p5_sfdr_ge_92dbc', s1.post_sfdr_dbc >= 92.0, ...
    'twotone_sinad_gain_ge_15db', (s3.post_sinad_db - s3.pre_sinad_db) >= 15.0 && abs(s3.w1_err_final_lsb) < 4.0, ...
    'gyro_w1_converges', abs(s4.w1_err_final_lsb) < 0.5 && s4.post_sfdr_dbc >= 95.0, ...
    'alpha_only_converges_all', all(cellfun(@(r) r.err < 5e-3, alpha_only)), ...
    'freeze_zero_drift', abs(sf.w1_final - sf.w1_init) == 0 && abs(sf.alpha_final - sf.alpha_init) == 0, ...
    'foreground_lut_improves_sfdr', out.foreground_lut.sfdr_gain_db > 15.0);
out.all_pass = all(struct2array(out.gates));
fprintf('[M2 GATES] ALL_PASS=%d | sine+1.5%%: SINAD %.2f->%.2f dB SFDR %.2f->%.2f dBc W1_err %+.2f->%+.3f LSB alpha %.3f->%.4f\n', ...
    out.all_pass, s1.pre_sinad_db, s1.post_sinad_db, s1.pre_sfdr_dbc, s1.post_sfdr_dbc, ...
    s1.w1_err_init_lsb, s1.w1_err_final_lsb, s1.alpha_init, s1.alpha_final);
write_json(fullfile(root, 'results', 'm2_lms.json'), out);
end

function rec = run_live_lms_case(name, sig_kind, N, N_fft, gain_err, alpha0, alpha_true, noise_vec, do_freeze)
cfg = adc_defaults(2217);
cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_amp = 0; cfg.dith_sub_en = 1;
cfg.dith_pn_g_en = 1;
cfg.cal_bg_en = 1; cfg.cal_freeze = double(do_freeze);
cfg.cal_gear_fast = 1;
if strcmp(sig_kind, 'twotone')
    cfg.mu_shift = 11; % slightly finer step for higher-slope 2-tone signal
else
    cfg.mu_shift = 10; % k_base = 18 (fine 2^-18), 6-bit gear_fast = 12 (4 time constants in 16k!)
end
cfg.alpha_init_q14 = round(alpha0 * 16384);

w1_nom  = cfg.w_s1_init_q8 / 256.0;
w1_true = w1_nom * (1.0 + gain_err);

n = (0:N-1)';
switch sig_kind
    case 'sine'
        A = 19000.0; % safely leaves room for Stage-1 +/-2 PN shift inside SAR range
        vin = A * sin(2*pi*509*n/N_fft);
    case 'twotone'
        A = 9000.0;
        vin = A * (sin(2*pi*509*n/N_fft) + sin(2*pi*631*n/N_fft));
    case 'gyro'
        A = 14000.0;
        vin = 1200.0 + A * sin(2*pi*37*n/N_fft);
end

st_gen = adc_state_init(cfg);
d_use_v = zeros(N, 1); pn_use_v = zeros(N, 1);
for k = 1:N
    d_use_v(k)  = st_gen.dly(end);
    pn_use_v(k) = st_gen.pn_dly(end);
    [st_gen, ~] = adc_b2_dither_lfsr31(st_gen, 0, 65536, cfg);
end

params = struct('w1_true', w1_true, 'alpha_true', alpha_true, ...
    's1_cap_err', zeros(1,16), 'cmp_os', zeros(1,16), ...
    'noise_rms', 1.15, 'noise_vec', noise_vec, ...
    'ddac_mis', zeros(1,15), 'ddac_unit_lsb', 0);
[s1_raw, sar_bits] = adc_analog_core_model(vin, d_use_v, pn_use_v, [], params, cfg);

% Pre-cal baseline
cfg_off = cfg; cfg_off.cal_bg_en = 0;
st_off = adc_state_init(cfg_off);
y_pre = zeros(N_fft, 1);
for k = 1:N_fft
    [st_off, o] = adc_periph_bittrue_step(st_off, ...
        struct('s1_raw', s1_raw(k), 'sar_bits', sar_bits(k), 'sar_done', true), cfg_off);
    y_pre(k) = o.data - 32768;
end

% Live Background Huber-Clipped Sign-LMS
st = adc_state_init(cfg);
y_all = zeros(N, 1);
marks = [2000 10000 25000 50000 100000 200000];
w1_traj = nan(1, numel(marks)); al_traj = nan(1, numel(marks));
for k = 1:N
    [st, o] = adc_periph_bittrue_step(st, ...
        struct('s1_raw', s1_raw(k), 'sar_bits', sar_bits(k), 'sar_done', true), cfg);
    y_all(k) = o.data - 32768;
    for mi = 1:numel(marks)
        if k == marks(mi)
            w1_traj(mi) = st.w1_q16 / 65536.0;
            al_traj(mi) = st.alpha_q16 / 65536.0;
        end
    end
end

if strcmp(sig_kind, 'twotone')
    % Evaluate residual RMS vs ideal vin for two-tone
    m_pre  = struct('sinad_db', 20*log10(std(vin(1:N_fft))/std(y_pre - vin(1:N_fft))), 'sfdr_dbc', NaN);
    m_post = struct('sinad_db', 20*log10(std(vin(end-N_fft+1:end))/std(y_all(end-N_fft+1:end) - vin(end-N_fft+1:end))), 'sfdr_dbc', NaN);
else
    m_pre  = eval_adc_fft_ieee1241(y_pre, 1, 16);
    m_post = eval_adc_fft_ieee1241(y_all(end-N_fft+1:end), 1, 16);
end

rec = struct();
rec.name = name; rec.N = N;
rec.w1_init = w1_nom; rec.w1_true = w1_true; rec.w1_final = st.w1_q16 / 65536.0;
rec.w1_err_init_lsb = w1_nom - w1_true; rec.w1_err_final_lsb = rec.w1_final - w1_true;
rec.alpha_init = cfg.alpha_init_q14 / 16384.0; rec.alpha_true = alpha_true; rec.alpha_final = st.alpha_q16 / 65536.0;
rec.pre_sinad_db = m_pre.sinad_db; rec.post_sinad_db = m_post.sinad_db;
rec.pre_sfdr_dbc = m_pre.sfdr_dbc; rec.post_sfdr_dbc = m_post.sfdr_dbc;
rec.w1_traj = w1_traj; rec.alpha_traj = al_traj;
fprintf('[M2 %-22s] SINAD: %5.2f -> %5.2f dB | SFDR: %5.2f -> %5.2f dBc | W1_err: %+6.2f -> %+6.3f LSB | alpha: %.3f -> %.4f\n', ...
    name, rec.pre_sinad_db, rec.post_sinad_db, rec.pre_sfdr_dbc, rec.post_sfdr_dbc, ...
    rec.w1_err_init_lsb, rec.w1_err_final_lsb, rec.alpha_init, rec.alpha_final);
end

function res = run_foreground_lut_case(N, noise_vec)
cfg = adc_defaults(2217);
w1_nom = cfg.w_s1_init_q8 / 256.0;
cap_err = [-3.2 2.8 -2.1 1.7 -2.6 3.5 -4.0 5.1 -4.8 3.9 -2.7 2.0 -1.5 2.4 -3.0 3.6];
n = (0:N-1)';
vin = 22000 * sin(2*pi*509*n/N);
params = struct('w1_true', w1_nom, 'alpha_true', 1.0, 's1_cap_err', cap_err, ...
    'cmp_os', zeros(1,16), 'noise_rms', 1.15, 'noise_vec', noise_vec, ...
    'ddac_mis', zeros(1,15), 'ddac_unit_lsb', 0);
[s1_raw, sar_bits] = adc_analog_core_model(vin, zeros(N,1), zeros(N,1), [], params, cfg);

st0 = adc_state_init(cfg); y0 = zeros(N,1);
for k = 1:N
    [st0, o] = adc_periph_bittrue_step(st0, struct('s1_raw',s1_raw(k),'sar_bits',sar_bits(k),'sar_done',true), cfg);
    y0(k) = o.data - 32768;
end
m0 = eval_adc_fft_ieee1241(y0, 1, 16);

cfg1 = cfg; cfg1.cal_lut_en = 1;
cfg1.lut_s1_q8 = max(-2048, min(2047, round(cap_err * 256)));
st1 = adc_state_init(cfg1); y1 = zeros(N,1);
for k = 1:N
    [st1, o] = adc_periph_bittrue_step(st1, struct('s1_raw',s1_raw(k),'sar_bits',sar_bits(k),'sar_done',true), cfg1);
    y1(k) = o.data - 32768;
end
m1 = eval_adc_fft_ieee1241(y1, 1, 16);
res = struct('sinad_off_db', m0.sinad_db, 'sinad_on_db', m1.sinad_db, ...
    'sfdr_off_dbc', m0.sfdr_dbc, 'sfdr_on_dbc', m1.sfdr_dbc, ...
    'sfdr_gain_db', m1.sfdr_dbc - m0.sfdr_dbc);
fprintf('[M2 FG_LUT_S1] SINAD: %.2f -> %.2f dB | SFDR: %.2f -> %.2f dBc (+%.2f dB)\n', ...
    m0.sinad_db, m1.sinad_db, m0.sfdr_dbc, m1.sfdr_dbc, res.sfdr_gain_db);
end

function write_json(path, value)
fid = fopen(path, 'w');
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end
