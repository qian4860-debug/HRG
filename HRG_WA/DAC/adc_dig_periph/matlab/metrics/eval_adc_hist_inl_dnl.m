function m = eval_adc_hist_inl_dnl(codes, n_bits, min_code, max_code)
%EVAL_ADC_HIST_INL_DNL Code-density histogram INL/DNL and missing-code check.
if nargin < 3 || isempty(min_code), min_code = 0; end
if nargin < 4 || isempty(max_code), max_code = pow2(n_bits) - 1; end
codes = double(codes(:));
codes = codes(codes >= min_code & codes <= max_code);
lo = min(codes);
hi = max(codes);
hist = accumarray(codes - lo + 1, 1, [hi - lo + 1, 1]);
mean_cnt = mean(hist);
dnl = hist / max(mean_cnt, realmin) - 1;
inl = cumsum(dnl - mean(dnl));
m = struct();
m.n_samples = numel(codes);
m.code_lo = lo;
m.code_hi = hi;
m.missing_codes = sum(hist == 0);
m.dnl_min_lsb = min(dnl);
m.dnl_max_lsb = max(dnl);
m.inl_min_lsb = min(inl);
m.inl_max_lsb = max(inl);
m.dnl_hist = dnl;
m.inl_hist = inl;
end
