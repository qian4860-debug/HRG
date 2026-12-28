function s = eval_ssn_toggle_model(words, n_bits, fund_bin, gamma_lsb)
%EVAL_SSN_TOGGLE_MODEL Quantitative bus-toggle dI/dt ground-bounce coupling.
%   v_fb[n] = gamma * sum_i (Z_i[n] - Z_i[n-1]) (net common-mode current step)
if nargin < 4, gamma_lsb = 1.0; end
N = numel(words);
bits = zeros(N, n_bits);
for b = 1:n_bits
    bits(:, b) = bitget(words(:), b);
end
db = diff(bits, 1, 1);
net_step = sum(db, 2);              % signed common-mode toggle imbalance
total_flips = sum(abs(db), 2);
v_fb = [0; gamma_lsb * net_step];

X = fft(v_fb - mean(v_fb));
P = abs(X(1:floor(N/2)+1)).^2;
P(1) = 0;
[worst_p, widx] = max(P(2:end-1));
worst_bin = widx; % 0-based

% Reference full-scale fundamental bin power for dBFS-normalized spur comparison
fs_tone_p = (N * pow2(n_bits - 1) / 2)^2;
spur_dbfs = 10 * log10(max(worst_p, realmin) / fs_tone_p);

s = struct();
s.max_bit_flips = max(total_flips);
s.max_cm_step = max(abs(net_step));
s.rms_cm_step = sqrt(mean(net_step.^2));
s.mean_abs_cm_step = mean(abs(net_step));
s.worst_spur_bin = worst_bin;
s.worst_spur_dbfs = spur_dbfs;
s.fund_bin = fund_bin;
end
