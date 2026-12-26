function out = replay_spectre_oa_csv(run_all)
%REPLAY_SPECTRE_OA_CSV Phase M0: replay archived Step-23/24 transistor data.
%   M0 compares the fixed Q16.8 -> RNE/offset-binary chain against the
%   archived live floating reconstruction using the same fitted weights.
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
    'oa23_2255_s3_1_core.csv', 0, 256;
    'oa24_2217_01_5m_64pt.csv', 1, 64
};
for p = 1:size(prim, 1)
    d = adc_oa_parse(fullfile(oa_dir, prim{p,1}), prim{p,2}, prim{p,3});
    out.primary{end+1} = replay_one(d); %#ok<AGROW>
end
if run_all
    files = dir(fullfile(oa_dir, '*.csv'));
    for k = 1:numel(files)
        fn = files(k).name;
        if startsWith(fn, 'oa23_2255'), cid = 0; else, cid = 1; end
        d = adc_oa_parse(fullfile(oa_dir, fn), cid, 256);
        if d.n == 0, continue; end
        r = replay_one(d);
        r.file = fn;
        r.is_primary = any(strcmp(fn, prim(:,1)));
        out.all_files{end+1} = r; %#ok<AGROW>
    end
end
out.n_primary = numel(out.primary);
out.thresholds = struct('sinad_db', 0.02, 'sfdr_db', 0.1, 'max_code_lsb', 1.0);
for k = 1:numel(out.primary)
    r = out.primary{k};
    r.gate_pass = r.sinad_delta_db <= 0.02 && r.sfdr_delta_db <= 0.10 && ...
        r.max_abs_code_diff_lsb <= 1.0 && r.max_abs_code_diff_lsb > -1;
    out.primary{k} = r;
    fprintf('[M0] %-28s fixed SINAD=%.4f dB SFDR=%.4f dBc | float SINAD=%.4f SFDR=%.4f | dSINAD=%.4f dSFDR=%.4f maxdiff=%.4f LSB -> %s\n', ...
        r.file, r.fixed.sinad_db, r.fixed.sfdr_dbc, r.float.sinad_db, ...
        r.float.sfdr_dbc, r.sinad_delta_db, r.sfdr_delta_db, ...
        r.max_abs_code_diff_lsb, ternary(r.gate_pass, 'PASS', 'FAIL'));
end
out.all_pass = all(cellfun(@(r) r.gate_pass, out.primary));
write_json(fullfile(root, 'results', 'm0_oa_replay.json'), out);
end

function r = replay_one(d)
cfg = d.cfg;
st = adc_state_init(cfg);
n = d.n;
fixed_code = zeros(n, 1);
fixed_q8 = zeros(n, 1);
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
    fixed_q8(k) = o.raw_q / 256;
    float_code(k) = (cfg.w_s1_oa_float * d.s1(k) + d.sar_signed(k)) / 2;
    of(k) = o.of;
end
diff = fixed_q8 - float_code;
diff_rounded = fixed_code - float_code;
r = struct();
[~, fn, ext] = fileparts(d.path);
r.file = [fn ext];
r.chip_id = d.chip_id;
r.n = n;
r.done = sum(d.done);
r.all_sar_decomposed = all(d.sar_bits_ok);
r.fixed = eval_adc_fft_ieee1241(fixed_q8, 1, cfg.n_out);
r.float = eval_adc_fft_ieee1241(float_code, 1, cfg.n_out);
r.sinad_delta_db = abs(r.fixed.sinad_db - r.float.sinad_db);
r.sfdr_delta_db = abs(r.fixed.sfdr_dbc - r.float.sfdr_dbc);
r.max_abs_code_diff_lsb = max(abs(diff));
r.rms_code_diff_lsb = sqrt(mean(diff.^2));
r.rounded_sinad_db = eval_adc_fft_ieee1241(fixed_code, 1, cfg.n_out).sinad_db;
r.rounded_sfdr_dbc = eval_adc_fft_ieee1241(fixed_code, 1, cfg.n_out).sfdr_dbc;
r.rounded_sinad_delta_db = abs(r.rounded_sinad_db - r.float.sinad_db);
r.rounded_max_abs_code_diff_lsb = max(abs(diff_rounded));
r.fixed_sat_events = sum(of);
r.fixed_min_q8 = min(fixed_q8);
r.fixed_max_q8 = max(fixed_q8);
r.rounded_min = min(fixed_code);
r.rounded_max = max(fixed_code);
r.diff_lsb = diff;
end

function write_json(path, value)
txt = jsonencode(value, 'PrettyPrint', true);
fid = fopen(path, 'w');
if fid < 0, error('cannot open %s', path); end
fwrite(fid, txt, 'char');
fclose(fid);
end

function y = ternary(c, a, b)
if c, y = a; else, y = b; end
end
