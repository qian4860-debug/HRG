function out = replay_spectre_oa_csv(run_all)
%REPLAY_SPECTRE_OA_CSV Phase M0: replay all 16 Step-23/24 Pure-OA CSVs.
%   Evaluates BOTH Q18.8 pre-rounding AND actual rounded 14b/16b integer chip
%   outputs against the archived floating-point OA reference.
if nargin < 1, run_all = true; end
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'), fullfile(here, 'metrics'));
oa_dir = fullfile(root, 'vectors', 'oa_real');

out = struct();
out.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');
out.primary = {};
out.all_files = {};

prim = {
    'oa23_2255_s3_1_core.csv',  0, 256;
    'oa24_2217_01_5m_64pt.csv', 1, 64
};
for p = 1:size(prim, 1)
    d = adc_oa_parse(fullfile(oa_dir, prim{p,1}), prim{p,2}, prim{p,3});
    out.primary{end+1} = replay_one(d); %#ok<AGROW>
end

if run_all
    files = dir(fullfile(oa_dir, '*.csv'));
    [~, ord] = sort({files.name});
    files = files(ord);
    for k = 1:numel(files)
        fn = files(k).name;
        if startsWith(fn, 'oa23_2255')
            cid = 0; tn = 256;
        else
            cid = 1; tn = 64;
        end
        d = adc_oa_parse(fullfile(oa_dir, fn), cid, tn);
        if d.n == 0, continue; end
        r = replay_one(d);
        r.is_primary = any(strcmp(fn, prim(:,1)));
        out.all_files{end+1} = r; %#ok<AGROW>
    end
end

out.thresholds = struct('q8_sinad_db', 0.02, 'q8_sfdr_db', 0.10, ...
    'max_code_lsb', 1.0, 'rounded_sinad_db', 0.35);
all_ok = true;
for k = 1:numel(out.primary)
    r = out.primary{k};
    r.gate_pass = (r.sinad_delta_db <= 0.02) && (r.sfdr_delta_db <= 0.10) && ...
        (r.max_abs_code_diff_lsb <= 1.0) && (r.fixed_sat_events == 0) && ...
        (r.rounded_max_abs_code_diff_lsb <= 0.501) && (r.rounded_sinad_delta_db <= 0.35);
    out.primary{k} = r;
    all_ok = all_ok && r.gate_pass;
    fprintf('[M0] %-26s Q8: SINAD=%.4f (d=%.2e) SFDR=%.4f | INT%2db: SINAD=%.4f (d=%.4f) SFDR=%.4f maxDiff=%.4f sat=%d -> %s\n', ...
        r.file, r.fixed_q8.sinad_db, r.sinad_delta_db, r.fixed_q8.sfdr_dbc, ...
        r.n_out, r.rounded.sinad_db, r.rounded_sinad_delta_db, r.rounded.sfdr_dbc, ...
        r.rounded_max_abs_code_diff_lsb, r.fixed_sat_events, ternary(r.gate_pass, 'PASS', 'FAIL'));
end
out.all_pass = all_ok;
out.n_files_replayed = numel(out.all_files);
write_json(fullfile(root, 'results', 'm0_oa_replay.json'), out);
end

function r = replay_one(d)
cfg = d.cfg;
st = adc_state_init(cfg);
n = d.n;
fixed_code = zeros(n, 1);
fixed_q8   = zeros(n, 1);
float_code = zeros(n, 1);
of = zeros(n, 1);

for k = 1:n
    inp = struct('s1_raw', d.s1_raw(k), 'sar_bits', d.sar_bits(k), ...
        'sar_done', logical(d.done(k)));
    [st, o] = adc_periph_bittrue_step(st, inp, cfg);
    if cfg.twoscomp
        fixed_code(k) = mod(o.data + pow2(cfg.n_out-1), pow2(cfg.n_out)) - pow2(cfg.n_out-1);
    else
        fixed_code(k) = o.data - pow2(cfg.n_out-1);
    end
    fixed_q8(k) = o.raw_q / 256.0;
    float_code(k) = (cfg.w_s1_oa_float * d.s1(k) + d.sar_signed(k)) / cfg.oa_scale_div + ...
                    (cfg.d_os_q4 / 16.0);
    of(k) = o.of;
end

diff_q8 = fixed_q8 - float_code;
diff_int = fixed_code - float_code;

r = struct();
[~, fn, ext] = fileparts(d.path);
r.file = [fn ext];
r.chip_id = d.chip_id;
r.n_out = cfg.n_out;
r.n = n;
r.done = sum(d.done);
r.all_sar_decomposed = all(d.sar_bits_ok);
r.fixed_q8 = eval_adc_fft_ieee1241(fixed_q8, 1, cfg.n_out);
r.rounded  = eval_adc_fft_ieee1241(fixed_code, 1, cfg.n_out);
r.float    = eval_adc_fft_ieee1241(float_code, 1, cfg.n_out);
r.sinad_delta_db = abs(r.fixed_q8.sinad_db - r.float.sinad_db);
r.sfdr_delta_db  = abs(r.fixed_q8.sfdr_dbc - r.float.sfdr_dbc);
r.max_abs_code_diff_lsb = max(abs(diff_q8));
r.rms_code_diff_lsb     = sqrt(mean(diff_q8.^2));
r.rounded_sinad_delta_db = abs(r.rounded.sinad_db - r.float.sinad_db);
r.rounded_sfdr_delta_db  = abs(r.rounded.sfdr_dbc - r.float.sfdr_dbc);
r.rounded_max_abs_code_diff_lsb = max(abs(diff_int));
r.fixed_sat_events = sum(of);
r.rounded_min = min(fixed_code);
r.rounded_max = max(fixed_code);
end

function write_json(path, value)
fid = fopen(path, 'w');
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end

function y = ternary(c, a, b)
if c, y = a; else, y = b; end
end
