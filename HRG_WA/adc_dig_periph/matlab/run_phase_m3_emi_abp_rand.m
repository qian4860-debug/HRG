function out = run_phase_m3_emi_abp_rand()
%RUN_PHASE_M3_EMI_ABP_RAND Phase M3: Exhaustive ABP+RAND codec & SSN ground-bounce.
%   Includes realistic LTC2217 1.15 LSB thermal noise so LSB D0 is genuinely
%   uncorrelated per LTC2217.pdf p.24 Fig.13/14!
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'), fullfile(here, 'metrics'));

out = struct();
out.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');

% 1. Exhaustive 65,536-code roundtrip (all 4 ABP x RAND modes)
modes = [0 0; 1 0; 0 1; 1 1];
rt = {}; rt_ok = true;
for mi = 1:4
    abp = modes(mi, 1); rnd = modes(mi, 2); errs = 0;
    for c = 0:65535
        [tx, ~] = adc_b5_abp_rand(c, 0, abp, rnd, 16, 'tx');
        [rx, ~] = adc_b5_abp_rand(tx, 0, abp, rnd, 16, 'rx');
        if rx ~= c, errs = errs + 1; end
    end
    rt{mi} = struct('abp', abp, 'rand', rnd, 'codes', 65536, 'mismatches', errs); %#ok<AGROW>
    rt_ok = rt_ok && (errs == 0);
end
out.roundtrip = rt;

% 2. Midrail 0x8000 <-> 0x7FFF simultaneous switching net current imbalance
c_lo = hex2dec('7FFF'); c_hi = hex2dec('8000');
b_off = bitget(c_hi, 1:16) - bitget(c_lo, 1:16);
[tx_lo, ~] = adc_b5_abp_rand(c_lo, 0, 1, 0, 16, 'tx');
[tx_hi, ~] = adc_b5_abp_rand(c_hi, 0, 1, 0, 16, 'tx');
b_abp = bitget(tx_hi, 1:16) - bitget(tx_lo, 1:16);
out.midrail = struct( ...
    'off_up', sum(b_off > 0), 'off_down', sum(b_off < 0), 'off_net_imbalance', abs(sum(b_off)), ...
    'abp_up', sum(b_abp > 0), 'abp_down', sum(b_abp < 0), 'abp_net_imbalance', abs(sum(b_abp)), ...
    'reduction_x', abs(sum(b_off)) / max(abs(sum(b_abp)), 1e-9));

% 3. Coherent -40 dBFS and -1 dBFS SSN feedback spur suppression (with realistic 1.15 LSB noise!)
rng(20261228);
N = 65536; fb = 257;
n = (0:N-1)';
nz = 1.15 * randn(N, 1);
tones = [-40, -1];
mnames = {'off', 'ABP', 'RAND', 'ABP_RAND'};
tone_res = {};
for ti = 1:numel(tones)
    lev = tones(ti);
    A = 10^(lev / 20) * 32768;
    q = max(-32768, min(32767, round(A * sin(2*pi*fb*n/N) + nz)));
    ob = q + 32768;
    ref_spur = 0;
    for mi = 1:4
        abp = modes(mi, 1); rnd = modes(mi, 2);
        w = zeros(N, 1);
        for k = 1:N
            [w(k), ~] = adc_b5_abp_rand(ob(k), 0, abp, rnd, 16, 'tx');
        end
        s = eval_ssn_toggle_model(w, 16, fb, 1.0);
        if mi == 1, ref_spur = s.worst_spur_dbfs; end
        rec = struct('level_dbfs', lev, 'mode', mnames{mi}, ...
            'max_cm_step', s.max_cm_step, 'rms_cm_step', s.rms_cm_step, ...
            'worst_spur_dbfs', s.worst_spur_dbfs, ...
            'spur_suppression_db', ref_spur - s.worst_spur_dbfs);
        tone_res{end+1} = rec; %#ok<AGROW>
        fprintf('[M3 %3d dBFS] %-8s maxCM=%2d rmsCM=%.2f worstSpur=%6.2f dBFS (suppress=%+6.2f dB)\n', ...
            lev, rec.mode, rec.max_cm_step, rec.rms_cm_step, rec.worst_spur_dbfs, rec.spur_suppression_db);
    end
end
out.tones = tone_res;

m40_off_cm = tone_res{1}.max_cm_step;
m40_abp_cm = tone_res{2}.max_cm_step;
m40_rnd    = tone_res{3}.spur_suppression_db;
m40_both   = tone_res{4}.spur_suppression_db;
m1_rnd     = tone_res{7}.spur_suppression_db;
m1_both    = tone_res{8}.spur_suppression_db;
out.gates = struct( ...
    'roundtrip_zero_all', rt_ok, ...
    'midrail_reduction_ge_6x', out.midrail.reduction_x >= 6.0, ...
    'lowlevel_abp_cm_cut_ge_2p5x', (m40_off_cm / max(m40_abp_cm, 1)) >= 2.5, ...
    'lowlevel_abp_rand_ge_10db', m40_both >= 10.0, ...
    'fullscale_rand_ge_12db', m1_rnd >= 12.0 && m1_both >= 12.0);
out.all_pass = all(struct2array(out.gates));
fprintf('[M3 GATES] ALL_PASS=%d | midrail %dx->%d (%.1fx) | -40dBFS maxCM %d->%d, BOTH=+%.1fdB | -1dBFS RAND=+%.1fdB BOTH=+%.1fdB\n', ...
    out.all_pass, out.midrail.off_net_imbalance, out.midrail.abp_net_imbalance, ...
    out.midrail.reduction_x, m40_off_cm, m40_abp_cm, m40_both, m1_rnd, m1_both);
write_json(fullfile(root, 'results', 'm3_emi.json'), out);
end

function write_json(path, value)
fid = fopen(path, 'w');
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end
