function m = eval_adc_fft_ieee1241(x, fs_hz, n_bits)
%EVAL_ADC_FFT_IEEE1241 Coherent IEEE Std 1241 SNR/SINAD/SFDR/THD/ENOB metrics.
if nargin < 2 || isempty(fs_hz), fs_hz = 1; end
if nargin < 3 || isempty(n_bits), n_bits = 16; end
x = double(x(:));
N = numel(x);
xc = x - mean(x);
X = fft(xc);
half = floor(N / 2);
P = abs(X(1:half+1)).^2;
P(1) = 0; % exclude DC

[pfund, fbin] = max(P(2:half));
fbin = fbin + 1; % 1-based MATLAB index (bin k = fbin-1)

% Fundamental power (coherent single bin)
Psig = P(fbin);

% Harmonics H2..H5 (aliased into 1st Nyquist zone)
k0 = fbin - 1;
h_bins = [];
for h = 2:5
    hk = mod(h * k0, N);
    if hk > half, hk = N - hk; end
    if hk >= 1 && hk < half && (hk + 1) ~= fbin
        h_bins(end+1) = hk + 1; %#ok<AGROW>
    end
end
h_bins = unique(h_bins);
Phd = sum(P(h_bins));

% Total noise+distortion excluding DC and fundamental
Pnd_vec = P;
Pnd_vec(1) = 0;
Pnd_vec(fbin) = 0;
Pnd = sum(Pnd_vec);
Pnoise = max(Pnd - Phd, realmin);

[pspur, sidx] = max(Pnd_vec(2:half));
spur_bin = sidx + 1;

sinad_db = 10 * log10(Psig / max(Pnd, realmin));
snr_db   = 10 * log10(Psig / Pnoise);
sfdr_dbc = 10 * log10(Psig / max(pspur, realmin));
thd_db   = 10 * log10(max(Phd, realmin) / Psig);
enob_b   = (sinad_db - 1.76) / 6.02;

fs_amp = pow2(n_bits - 1);
fs_rms = fs_amp / sqrt(2);
sig_rms = sqrt(Psig) / (N / sqrt(2));
dbfs_off = 20 * log10(max(sig_rms, realmin) / fs_rms);

m = struct();
m.n = N;
m.fs_hz = fs_hz;
m.fund_bin = k0;
m.snr_db = snr_db;
m.sinad_db = sinad_db;
m.sinad_dbfs = sinad_db - dbfs_off;
m.sfdr_dbc = sfdr_dbc;
m.sfdr_dbfs = sfdr_dbc - dbfs_off;
m.thd_db = thd_db;
m.enob_b = enob_b;
m.sfdr_spur_bin = spur_bin - 1;
m.dbfs_level = dbfs_off;
m.rms_centered = std(xc, 1);
m.peak_abs = max(abs(x));
end
