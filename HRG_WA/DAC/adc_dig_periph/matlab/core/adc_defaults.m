function cfg = adc_defaults(chip)
%ADC_DEFAULTS Fixed-point contract for the LTC2255 / LTC2217 digital periphery.
%   chip = 0 or 2255 -> 14-bit mypipe2255_v1; chip = 1 or 2217 -> 16-bit
%   mypipe2217_b1. All weights are integers in the stated Q format.

if nargin < 1
    chip = 0;
end
if isequal(chip, 2217) || isequal(chip, 1)
    chip_id = 1;
else
    chip_id = 0;
end

cfg = struct();
cfg.chip_id = chip_id;
if chip_id == 0
    cfg.name = 'mypipe2255_v1_LTC2255';
    cfg.n_out = 14;
    cfg.m = 12;
    % Signed SAR weights captured from the Pure-OA core (b11 ... b0).
    weights = [1024 512 256 128 64 64 32 16 8 4 2 1];
    % Real-OA raw fit from report 53 / r23 expressed before the shared /2:
    % (1107*s1 + sar_wsum2)/2 = 553.5*s1 + 0.5*sar_wsum2.
    cfg.w_s1_oa_float = 1107.0;
    cfg.w_s1_init_q8 = 141696;              % round(553.5 * 256)
    weights_hw = weights / 2;                % output-LSB units
else
    cfg.name = 'mypipe2217_b1_LTC2217';
    cfg.n_out = 16;
    cfg.m = 14;
    weights = [4096 2048 1024 512 256 128 128 64 32 16 8 4 2 1];
    % (3403.8126*s1_k + sar_w)/2.  r_opt is the Step-24 live fit.
    cfg.w_s1_oa_float = 3403.8126;
    cfg.w_s1_init_q8 = 435688;              % round(1701.9063 * 256)
    weights_hw = weights / 2;
end
cfg.sar_weights = weights;
cfg.w_sar_q8 = round(weights_hw * 256);     % Q16.8, half-scaled for output
cfg.lut_s1_q8 = zeros(1, 16);               % 12-bit signed Q4.8 addends
cfg.offset_q8 = 0;
cfg.alpha_init_q16 = 65536;                 % 1.0 in Q16

% B2 / B3
cfg.dith_en = 0;
cfg.dith_tpdf = 1;
cfg.dith_dwa_en = 0;
cfg.dith_amp = 0;
cfg.dith_sub_en = 1;
cfg.dith_delay = 2;
cfg.dith_seed = hex2dec('5A3C96E1');
cfg.alpha_true_q16 = 65536;
cfg.cal_bg_en = 0;
cfg.cal_freeze = 0;
cfg.cal_lut_en = 0;
cfg.cal_gear_fast = 0;
cfg.mu_shift = 15;                          % empirical dead-zone-safe steady step
cfg.cal_clip_q8 = pow2(cfg.n_out - 2) * 256; % quarter-FS gate / clip

% B4 / B5
cfg.twoscomp = 0;                           % 0 = offset binary, 1 = 2's comp
cfg.rand_en = 0;
cfg.abp_en = 0;
cfg.gray_en = 0;
cfg.of_mask = 0;                            % 1 suppresses OF pin

% B6
cfg.outtest = 0;
cfg.user_pat = hex2dec('A55A');

% B7
cfg.outmode = 0;                            % 0 full CMOS, 1 demux CMOS, 2 LP-LVDS, 3 Std LVDS
cfg.outoff = 0;
cfg.termon = 0;
cfg.ilvds = 0;
cfg.ddr_en = 0;
cfg.clkphase = 0;
cfg.clkinv = 0;
cfg.dco_dly = 0;

% B8 (also default values for vector/directed checks)
cfg.pwroff = 0;
cfg.gyro_win_mode = 0;
cfg.low_lat_en = 0;
cfg.dcs_en = 0;
cfg.wake_sleep_clks = 100000;
cfg.wake_nap_clks = 100;
cfg.dcs_lock_clks = 100;
end
