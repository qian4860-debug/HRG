function out = run_phase_m3_emi_abp_rand()
%RUN_PHASE_M3_EMI_ABP_RAND M3: exhaustive codec + first-order SSN surrogate.
%   The coupling model is v_fb[n]=sum_i(Z_i[n]-Z_i[n-1]) with unit pin
%   current.  It verifies algorithmic toggle/coherence behaviour, not package
%   inductance, IBIS, or measured LTC silicon.
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'), fullfile(here, 'metrics'));
out = struct();
out.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');
out.note = 'unit-current first-order toggle surrogate; no IBIS/package extraction';

% ---- Exhaustive 16-bit encoder -> decoder roundtrip ---------------------
cfg = adc_defaults(2217);
cfg.n_out = 16;
modes = [0 1; 1 0; 0 0; 1 1]; % [abp rand] -> last row is ABP+RAND
% order: RAND only, ABP only, off, ABP+RAND; reorder below for presentation
out.roundtrip = {};
for m = 1:size(modes, 1)
    cfg.abp_en = modes(m,1);
    cfg.rand_en = modes(m,2);
    err = 0;
    for code = 0:65535
        z = adc_b5_abp_rand(code, cfg, false);
        x = adc_b5_abp_rand(z, cfg, true);
        if x ~= code, err = err + 1; end
    end
    name = sprintf('ABP=%d_RAND=%d', cfg.abp_en, cfg.rand_en);
    rec = struct('name', name, 'codes', 65536, 'mismatches', err);
    out.roundtrip{end+1} = rec;
    fprintf('[M3 roundtrip] %-12s mismatches=%d\n', name, err);
end

% ---- Midrail worst transition: 0x7FFF -> 0x8000 -------------------------
cfg.abp_en = 0; cfg.rand_en = 0;
c0 = adc_b5_abp_rand(hex2dec('7FFF'), cfg, false);
c1 = adc_b5_abp_rand(hex2dec('8000'), cfg, false);
moff = toggle_pair(c0, c1, 16);
cfg.abp_en = 1;
c0 = adc_b5_abp_rand(hex2dec('7FFF'), cfg, false);
c1 = adc_b5_abp_rand(hex2dec('8000'), cfg, false);
mabp = toggle_pair(c0, c1, 16);
out.midrail = struct('off_flips', moff.flips, 'off_up', moff.up, ...
    'off_down', moff.down, 'off_imbalance', moff.imbalance, ...
    'abp_flips', mabp.flips, 'abp_up', mabp.up, 'abp_down', mabp.down, ...
    'abp_imbalance', mabp.imbalance, ...
    'imbalance_reduction_x', moff.imbalance / max(mabp.imbalance, 1));
fprintf('[M3 midrail] off up/down=%d/%d imbalance=%d ; ABP=%d/%d imbalance=%d -> %.2fx\n', ...
    moff.up, moff.down, moff.imbalance, mabp.up, mabp.down, ...
    mabp.imbalance, out.midrail.imbalance_reduction_x);

% ---- Coherent low-level and full-scale tone toggle spectra --------------
out.tone = {};
N = 65536; fk = 257;
for level = [-40 -1]
    A = 10^(level/20) * 32768;
    nn = (0:N-1)';
    code = max(0, min(65535, round(32768 + A * sin(2*pi*fk*nn/N))));
    cfg = adc_defaults(2217); cfg.n_out = 16;
    combos = [0 0; 1 0; 0 1; 1 1];
    names = {'off','ABP','RAND','ABP_RAND'};
    base = [];
    for ci = 1:4
        cfg.abp_en = combos(ci,1); cfg.rand_en = combos(ci,2);
        y = zeros(N,1);
        for k = 1:N
            y(k) = adc_b5_abp_rand(code(k), cfg, false);
        end
        v = toggle_wave(y, 16);
        p = abs(fft(v - mean(v))).^2;
        p(1) = 0;
        fpow = p(fk+1);
        p(fk+1) = 0;
        [sp, sb] = max(p);
        sb = sb - 1;
        m = struct();
        m.level_dbfs = level;
        m.name = names{ci};
        m.fund_bin = fk;
        m.worst_spur_bin = sb;
        m.max_bit_flips_per_sample = max(sum_bit_transitions(y, 16));
        m.max_common_mode_step = max(abs(v));
        m.mean_abs_feedback = mean(abs(v));
        m.rms_feedback = sqrt(mean(v.^2));
        m.fund_over_spur_db = 10*log10(max(fpow, realmin) / max(sp, realmin));
        if ci == 1
            base = m.fund_over_spur_db;
            m.spur_suppression_vs_off_db = 0;
        else
            % positive value means the worst spur fell relative to the tone
            m.spur_suppression_vs_off_db = base - m.fund_over_spur_db;
        end
        out.tone{end+1} = m;
        fprintf('[M3 %3d dBFS] %-8s maxCM=%2d meanT=%6.2f fund/spur=%7.2f dB (d=%+6.2f dB)\n', ...
            level, names{ci}, m.max_common_mode_step, m.mean_abs_feedback, ...
            m.fund_over_spur_db, m.spur_suppression_vs_off_db);
    end
end

% Simple gate summary required by the plan.
getr = @(level,name) out.tone{find(cellfun(@(r) r.level_dbfs==level && strcmp(r.name,name), out.tone),1)};
out.gates = struct( ...
    'roundtrip_zero_all', all(cellfun(@(r) r.mismatches == 0, out.roundtrip)), ...
    'midrail_abp_imbalance_reduction_ge_6x', out.midrail.imbalance_reduction_x >= 6, ...
    'lowlevel_abp_spur_suppression_ge_10db', ...
        getr(-40,'ABP').spur_suppression_vs_off_db >= 10, ...
    'lowlevel_rand_spur_suppression_ge_10db', ...
        getr(-40,'RAND').spur_suppression_vs_off_db >= 10);
write_json(fullfile(root, 'results', 'm3_emi.json'), out);
end

function v = toggle_wave(codes, nbits)
dx = bitxor(codes(2:end), codes(1:end-1));
newb = codes(2:end);
up = zeros(numel(dx),1); down = zeros(numel(dx),1);
for b = 0:(nbits-1)
    f = bitand(bitshift(dx, -b), 1);
    up = up + f .* bitand(bitshift(newb, -b), 1);
    down = down + f .* (1 - bitand(bitshift(newb, -b), 1));
end
v = up - down;
end

function t = sum_bit_transitions(codes, nbits)
dx = bitxor(codes(2:end), codes(1:end-1));
t = zeros(numel(dx),1);
for b = 0:(nbits-1)
    t = t + bitand(bitshift(dx, -b), 1);
end
end

function m = toggle_pair(a, b, nbits)
dx = bitxor(a, b);
m.flips = 0; m.up = 0; m.down = 0;
for k = 0:(nbits-1)
    f = bitand(bitshift(dx, -k), 1);
    if f
        m.flips = m.flips + 1;
        if bitand(bitshift(b, -k), 1)
            m.up = m.up + 1;
        else
            m.down = m.down + 1;
        end
    end
end
m.imbalance = abs(m.up - m.down);
end

function write_json(path, value)
fid = fopen(path, 'w');
if fid < 0, error('cannot open %s', path); end
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end
