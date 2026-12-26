function out = run_phase_m1_dither()
%RUN_PHASE_M1_DITHER M1: behavioural dither/SFDR/noise/DWA/LFSR study.
%   The quantizer here is a transparent 16-bit ideal rounding surrogate.  It
%   is deliberately NOT presented as transistor-level OA mismatch evidence;
%   it isolates the exact LFSR/TPDF/subtraction arithmetic used by B2.
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'), fullfile(here, 'metrics'));
N = 65536;
fb = 1001;
levels = [-25 -20 -1];
names = {'off', 'uniform_amp3', 'tpdf_amp3', 'tpdf_dwa_amp3'};
out = struct();
out.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');
out.quantizer = 'ideal 16-bit RNE surrogate, no BSIM/OA mismatch claimed';
out.N = N;
out.fbin = fb;
out.levels = struct();

for li = 1:numel(levels)
    lev = levels(li);
    A = 10^(lev/20) * 32768;
    lname = sprintf('m%d', abs(lev));
    level_res = struct('level_dbfs', lev, 'amplitude_lsb', A, 'cases', {{}});
    base_sndr = [];
    for ci = 1:numel(names)
        cfg = adc_defaults(2217);
        cfg.cal_bg_en = 0;
        cfg.dith_amp = 3;                        % /8; lowest coherent leakage
        switch names{ci}
            case 'off'
                cfg.dith_en = 0;
            case 'uniform_amp3'
                cfg.dith_en = 1; cfg.dith_tpdf = 0;
            case 'tpdf_amp3'
                cfg.dith_en = 1; cfg.dith_tpdf = 1;
            case 'tpdf_dwa_amp3'
                cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_dwa_en = 1;
        end
        [m, extra] = simulate_case(cfg, A, fb, N);
        rec = struct('name', names{ci}, 'sinad_db', m.sinad_db, ...
            'sfdr_dbc', m.sfdr_dbc, 'enob_b', m.enob_b, ...
            'dither_rms_lsb', extra.dither_rms_lsb, ...
            'dwa_ok', extra.dwa_ok, 'dwa_used', extra.dwa_used, ...
            'lfsr_unique', extra.lfsr_unique);
        if ci == 1
            base_sndr = m.sinad_db;
        end
        rec.sfdr_gain_db = m.sfdr_dbc - 0;       % filled below
        level_res.cases{ci} = rec;
    end
    off_sfdr = level_res.cases{1}.sfdr_dbc;
    for ci = 1:numel(level_res.cases)
        level_res.cases{ci}.sfdr_gain_db = ...
            level_res.cases{ci}.sfdr_dbc - off_sfdr;
        level_res.cases{ci}.noise_floor_delta_db = ...
            base_sndr - level_res.cases{ci}.sinad_db; % positive = rise
    end
    out.levels.(lname) = level_res;
    for ci = 1:numel(level_res.cases)
        r = level_res.cases{ci};
        fprintf('[M1 %4d dBFS] %-16s SNDR=%7.3f SFDR=%7.3f dBc gain=%+6.2f dB floorDelta=%+6.3f dB\n', ...
            lev, r.name, r.sinad_db, r.sfdr_dbc, r.sfdr_gain_db, ...
            r.noise_floor_delta_db);
    end
end

% Dither-gain mismatch sensitivity at -25 dBFS (TPDF amp3, alpha_true=1).
cfg = adc_defaults(2217);
cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_amp = 3;
A = 10^(-25/20) * 32768;
alphas = [0.980 0.995 0.999 1.000 1.001 1.005 1.020];
out.alpha_scan = struct('alpha_hat', {}, 'sinad_db', {}, 'sfdr_dbc', {}, ...
    'noise_floor_delta_db', {});
offref = out.levels.m25.cases{1}.sinad_db;
for k = 1:numel(alphas)
    m = simulate_case_alpha(cfg, A, fb, N, alphas(k));
    out.alpha_scan(k).alpha_hat = alphas(k);
    out.alpha_scan(k).sinad_db = m.sinad_db;
    out.alpha_scan(k).sfdr_dbc = m.sfdr_dbc;
    out.alpha_scan(k).noise_floor_delta_db = offref - m.sinad_db;
    fprintf('[M1 alpha %.4f] SNDR=%.3f SFDR=%.3f floorDelta=%+.3f dB\n', ...
        alphas(k), m.sinad_db, m.sfdr_dbc, offref - m.sinad_db);
end

% LFSR spectral flatness (TPDF code stream after amp3).
m = simulate_case(cfg, A, fb, N);
lfsr_stat = m.lfsr_stat;
out.lfsr = struct('states_checked', lfsr_stat.unique_count, ...
    'max_bin_over_mean', lfsr_stat.max_bin_over_mean, ...
    'max_single_bin_rel_total_db', lfsr_stat.max_single_bin_rel_total_db, ...
    'mean_dither_after_amp', lfsr_stat.mean_d, 'std_dither_after_amp', lfsr_stat.std_d);
fprintf('[M1 LFSR] %d unique states, max FFT bin/mean=%.3f (%.2f dBc)\n', ...
    lfsr_stat.unique_count, lfsr_stat.max_bin_over_mean, lfsr_stat.max_single_bin_rel_total_db);
out.primary_gates = struct( ...
    'tpdf_sfdr_gain_db', out.levels.m25.cases{3}.sfdr_gain_db, ...
    'tpdf_noise_floor_delta_db', out.levels.m25.cases{3}.noise_floor_delta_db, ...
    'sfdr_gain_ge_8db', out.levels.m25.cases{3}.sfdr_gain_db >= 8, ...
    'noise_rise_lt_0p5db', out.levels.m25.cases{3}.noise_floor_delta_db < 0.5);
write_json(fullfile(root, 'results', 'm1_dither.json'), out);
end

function [m, ex] = simulate_case(cfg, A, fb, N)
n = (0:N-1)';
x = A * sin(2*pi*fb*n/N);
st = adc_state_init(cfg);
cfg.alpha_true_q16 = 65536;
sub = zeros(N, 1);
dwa_used = false;
dwa_ok = true;
prev_ptr = st.dwa_ptr;
states = zeros(min(N,65536), 1);
dcode = zeros(N, 1);
for k = 1:N
    d_use = st.dly(end);
    inj_code = floor(cfg.alpha_true_q16 * d_use / 1024) / 256; % output LSB
    q = max(-32768, min(32767, round(x(k) + inj_code)));
    raw_q = q * 256;
    [st, d_new, ~, sub_q, ~, dwa_code, dwa_therm] = ...
        adc_b2_dither_lfsr31(st, raw_q, 65536, cfg);
    sub(k) = sub_q / 256;
    dcode(k) = d_new;
    if k <= numel(states), states(k) = st.lfsr31; end
    if cfg.dith_en && cfg.dith_dwa_en
        dwa_used = true;
        if sum(bitget(dwa_therm, 1:15)) ~= dwa_code
            dwa_ok = false;
        end
        expected_ptr = mod(prev_ptr + dwa_code, 15);
        if st.dwa_ptr ~= expected_ptr
            dwa_ok = false;
        end
        prev_ptr = st.dwa_ptr;
    end
end
m = eval_adc_fft_ieee1241(sub, 1, 16);
ex = struct();
if cfg.dith_en
    ex.dither_rms_lsb = std(dcode) / 4;         % d_new is in quarter-LSB units
else
    ex.dither_rms_lsb = 0;
end
ex.dwa_used = dwa_used;
ex.dwa_ok = dwa_ok;
ex.lfsr_unique = numel(unique(states(states~=0)));
flat = abs(fft(dcode - mean(dcode))).^2;
flat(1) = 0;
[pk, ~] = max(flat);
ex.lfsr_stat = struct('unique_count', ex.lfsr_unique, ...
    'max_bin_over_mean', pk / mean(flat(2:end)), ...
    'max_single_bin_rel_total_db', 10*log10(pk / sum(flat(2:end))), ...
    'mean_d', mean(dcode), 'std_d', std(dcode));
m.lfsr_stat = ex.lfsr_stat;
end

function m = simulate_case_alpha(cfg, A, fb, N, alpha_hat)
n = (0:N-1)';
x = A * sin(2*pi*fb*n/N);
st = adc_state_init(cfg);
sub = zeros(N, 1);
for k = 1:N
    d_use = st.dly(end);
    inj_code = floor(65536 * d_use / 1024) / 256;
    q = max(-32768, min(32767, round(x(k) + inj_code)));
    raw_q = q * 256;
    [st, ~, ~, sub_q] = adc_b2_dither_lfsr31(st, raw_q, round(alpha_hat*65536), cfg);
    sub(k) = sub_q / 256;
end
m = eval_adc_fft_ieee1241(sub, 1, 16);
end

function write_json(path, value)
fid = fopen(path, 'w');
if fid < 0, error('cannot open %s', path); end
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end
