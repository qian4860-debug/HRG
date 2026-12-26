function m = eval_adc_fft_ieee1241(x, fs, n_bits)
%EVAL_ADC_FFT_IEEE1241 Coherent-sine FFT metrics (IEEE Std 1241 conventions).
%   Returns SNR, SINAD, SFDR, THD, ENOB and the dominant bin.  The input is
%   mean-removed and a rectangular window is used, matching the 64/256-point
%   Pure-OA signoff audits.  Harmonics 2..9 are excluded from the SNR noise.
if nargin < 2 || isempty(fs), fs = 1; end
if nargin < 3 || isempty(n_bits), n_bits = 16; end
x = double(x(:));
n = numel(x);
xc = x - mean(x);
X = fft(xc, n);
p = abs(X).^2;
half = floor(n / 2);
if n > 2 && rem(n, 2) == 0
    bin_limit = half;                      % keep Nyquist as in the OA auditor
else
    bin_limit = half;
end
[pk, fb] = max(p(2:bin_limit));
fb = fb + 1;
ps = pk;
pnd = sum(p(2:bin_limit)) - ps;
sinad = 10 * log10(ps / max(pnd, realmin));

harm = zeros(1, 9);
for h = 2:9
    hb = mod(h * fb, n);
    if hb == 0, hb = n; end
    if hb <= bin_limit
        harm(h) = p(hb);
    elseif (n - hb) >= 1 && (n - hb) <= bin_limit
        harm(h) = p(n - hb + 1);
    end
end
ph = sum(harm);
snr = 10 * log10(ps / max(pnd - ph, realmin));
spur = 0;
sbin = 0;
for kk = 2:bin_limit
    if kk == fb
        continue;
    end
    if p(kk) > spur
        spur = p(kk);
        sbin = kk;
    end
end
sfdr = 10 * log10(ps / max(spur, realmin));
thd = 10 * log10(max(ph, realmin) / max(ps, realmin));
enob = (sinad - 1.76) / 6.02;
a_peak = 2 * sqrt(ps) / n;
full_peak = pow2(n_bits - 1);
sinad_dbfs = sinad + 20 * log10(max(a_peak, realmin) / full_peak);
m = struct();
m.n = n;
m.fs_hz = fs;
m.fund_bin = fb;
m.snr_db = snr;
m.sinad_db = sinad;
m.sinad_dbfs = sinad_dbfs;
m.sfdr_dbc = sfdr;
m.thd_db = thd;
m.enob_b = enob;
m.sfdr_spur_bin = sbin;
m.rms_centered = sqrt(mean(xc.^2));
m.peak_abs = max(abs(x));
end
