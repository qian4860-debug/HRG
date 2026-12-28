function cfg = adc_defaults(chip)
%ADC_DEFAULTS Unified fixed-point contract for LTC2255 (14b) & LTC2217 (16b).
%   chip = 0 or 2255 -> mypipe2255_v1 (N_OUT=14, M=12, lat=5)
%   chip = 1 or 2217 -> mypipe2217_b1 (N_OUT=16, M=14, lat=7)
%   All weights, trims, and offsets are exact integers matching RTL bit widths.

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
    cfg.lat_norm = 5;
    cfg.lat_low  = 3;
    % Raw redundant SAR weights [b11..b0] (1 LSB = 1 output LSB, no /2 loss!)
    cfg.sar_weights = [1024 512 256 128 64 64 32 16 8 4 2 1];
    cfg.w_sar_nom_q8 = cfg.sar_weights * 256;       % Q18.8
    % Step-23 Pure-OA fit: 1107.0 * (code_s1 - 8) + sar_wsum2 + 554.0
    % Centers asymmetric [-8..+7] Stage-1 around 0 -> [-7777, +7778] inside [-8192,+8191]
    cfg.w_s1_oa_float = 1107.0;
    cfg.oa_scale_div = 1.0;
    cfg.w_s1_init_q8 = 1107 * 256;                  % 283392 (0x045300)
    cfg.d_os_q4 = 554 * 16;                         % +554.0 LSB in Q12.4 (0x22A0)
else
    cfg.name = 'mypipe2217_b1_LTC2217';
    cfg.n_out = 16;
    cfg.m = 14;
    cfg.lat_norm = 7;
    cfg.lat_low  = 3;
    % Raw redundant SAR weights [b13..b0] (shared /2 scales 2*24186 to 16b range)
    cfg.sar_weights = [4096 2048 1024 512 256 128 128 64 32 16 8 4 2 1];
    cfg.w_sar_nom_q8 = cfg.sar_weights * 128;       % (w/2) * 256 in Q18.8
    % Step-24 Pure-OA fit: (3403.8126 * s1_k + sar_w) / 2
    cfg.w_s1_oa_float = 3403.8126;
    cfg.oa_scale_div = 2.0;
    cfg.w_s1_init_q8 = round((3403.8126 / 2) * 256); % 435688 (0x06A5E8)
    cfg.d_os_q4 = 0;                                 % 0.0 LSB in Q12.4
end

% SPI-programmable fine trims (all live in B1!)
cfg.w_sar_trim_q4 = zeros(1, 14);                   % 14 x signed 8-bit Q4.4
cfg.lut_s1_q8 = zeros(1, 16);                       % 16 x signed 12-bit Q4.8
cfg.alpha_init_q14 = 16384;                         % 1.0 in Q2.14 (0x4000)

% B2 Dither
cfg.dith_en = 0;
cfg.dith_tpdf = 1;
cfg.dith_dwa_en = 0;
cfg.dith_pn_g_en = 0;                               % Stage-1 PN injection for W1 LMS
cfg.dith_amp = 0;                                   % 0..3 -> /1,/2,/4,/8
cfg.dith_sub_en = 1;
cfg.dith_delay = 2;                                 % matches B0+B1 latency
cfg.dith_seed = hex2dec('5A3C96E1');

% B3 Sign-LMS
cfg.cal_bg_en = 0;
cfg.cal_freeze = 0;
cfg.cal_lut_en = 0;
cfg.cal_gear_fast = 0;
cfg.mu_shift = 8;                                   % k_eff = 8 + mu_shift (8..23)
cfg.cal_clip_q8 = pow2(cfg.n_out - 2) * 256;        % quarter-FS gate/clip

% B4 / B5
cfg.twoscomp = 0;                                   % 0=Offset Binary, 1=2's Comp
cfg.rand_en = 0;
cfg.abp_en = 0;
cfg.gray_en = 0;
cfg.of_mask = 0;

% B6 BIST
cfg.outtest = 0;                                    % 0..7
cfg.user_pat = hex2dec('A55A');

% B7 Output Interface
cfg.outmode = 0;                                    % 0=Full CMOS,1=Demux,2=LP-LVDS,3=Std-LVDS
cfg.outoff = 0;
cfg.termon = 0;
cfg.ilvds = 0;
cfg.ddr_en = 0;
cfg.clkphase = 0;                                   % 0..3 -> 0/90/180/270 deg
cfg.clkinv = 0;
cfg.dco_dly = 0;

% B8 Power / Clock / Gyro TDM FSM
cfg.pwroff = 0;
cfg.gyro_win_mode = 0;
cfg.low_lat_en = 0;
cfg.dcs_en = 0;
cfg.wake_sleep_clks = 100000;
cfg.wake_nap_clks = 100;
cfg.wake_gyro_clks = 4;
cfg.dcs_lock_clks = 100;
end
