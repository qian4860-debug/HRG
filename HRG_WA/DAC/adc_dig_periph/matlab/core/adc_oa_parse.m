function d = adc_oa_parse(csv_path, chip_id, tail_n)
%ADC_OA_PARSE Load an archived Step-23/24 Pure-OA CSV into raw B0/B1 inputs.
%   The archived observer already condensed the raw buses to s1_k/sar_w.  This
%   function performs the canonical inverse needed to replay through B0+B1.
if nargin < 3 || isempty(tail_n), tail_n = []; end
cfg = adc_defaults(chip_id);
if startsWith(csv_path, '~') || startsWith(csv_path, '.')
    csv_path = fullfile(pwd, csv_path);
end
t = readtable(csv_path, 'VariableNamingRule', 'preserve', 'TextType', 'char');
nrow = height(t);
if ~isempty(tail_n)
    start_row = max(1, nrow - tail_n + 1);
else
    start_row = 1;
end
idx = (start_row:nrow)';
if ismember('done', t.Properties.VariableNames)
    done = double(t.done(idx));
else
    done = ones(numel(idx), 1);
end
keep = done > 0.5;
idx = idx(keep);
done = done(keep);
n = numel(idx);
d = struct();
d.path = csv_path;
d.chip_id = cfg.chip_id;
d.csvinfo = t.Properties.VariableNames;
d.n_rows_total = nrow;
d.n = n;
d.done = done;
d.s1_raw = zeros(n, 1);
d.sar_bits = zeros(n, 1);
d.s1 = zeros(n, 1);
d.sar_signed = zeros(n, 1);
d.sar_bits_ok = false(n, 1);
d.vin = nan(n, 1);
for k = 1:n
    r = idx(k);
    if cfg.chip_id == 0
        if ismember('code_s1_now', t.Properties.VariableNames)
            cs = double(t.code_s1_now(r));
        else
            cs = double(t.code_s1(r));
        end
        s1 = cs - 8;
        d.s1(k) = s1;
        d.s1_raw(k) = mod(s1, 16);
        d.sar_signed(k) = round(double(t.sar_wsum2(r)));
        if ismember('vin_diff_V', t.Properties.VariableNames)
            d.vin(k) = double(t.vin_diff_V(r));
        end
    else
        s1k = double(t.s1_k(r));
        if mod(s1k + 15, 2) ~= 0 || s1k < -15 || s1k > 15
            error('adc_oa_parse:bad_s1', 'Invalid 2217 s1_k at row %d', r);
        end
        ones_cnt = (s1k + 15) / 2;
        d.s1(k) = s1k;
        d.s1_raw(k) = pow2(ones_cnt) - 1;
        d.sar_signed(k) = round(double(t.sar_w(r)));
        if ismember('vin_V', t.Properties.VariableNames)
            d.vin(k) = double(t.vin_V(r));
        end
    end
    [bits, ok] = adc_canonical_sar_bits(d.sar_signed(k), cfg);
    d.sar_bits(k) = bits;
    d.sar_bits_ok(k) = ok;
    if ~ok
        error('adc_oa_parse:bad_sar', 'sar_w out of canonical range at row %d', r);
    end
end
d.cfg = cfg;
end
