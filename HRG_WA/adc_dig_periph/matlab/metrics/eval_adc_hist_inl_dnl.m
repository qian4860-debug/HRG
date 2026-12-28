function h = eval_adc_hist_inl_dnl(codes, n_bits)
%EVAL_ADC_HIST_INL_DNL Histogram INL/DNL and missing-code check (sine/ramp).
codes = double(codes(:));
n_codes = pow2(n_bits);
cmin = min(codes);
cmax = max(codes);
% Shift signed codes to 0..n_codes-1 if negative present
if cmin < 0
    u = round(codes + pow2(n_bits - 1));
else
    u = round(codes);
end
u = max(0, min(n_codes - 1, u));
cnt = accumarray(u + 1, 1, [n_codes, 1]);

% Evaluate interior populated range
lo = find(cnt > 0, 1, 'first') + 1;
hi = find(cnt > 0, 1, 'last') - 1;
if isempty(lo) || isempty(hi) || hi <= lo
    h = struct('max_abs_dnl', NaN, 'max_abs_inl', NaN, 'missing_codes', n_codes);
    return;
end
inner = cnt(lo:hi);
avg_cnt = mean(inner);
dnl = inner / max(avg_cnt, realmin) - 1;
inl = cumsum(dnl);
inl = inl - linspace(inl(1), inl(end), numel(inl))';

h = struct();
h.n_samples = numel(codes);
h.active_bins = numel(inner);
h.missing_codes = sum(inner == 0);
h.max_abs_dnl = max(abs(dnl));
h.max_abs_inl = max(abs(inl));
h.min_code = cmin;
h.max_code = cmax;
end
