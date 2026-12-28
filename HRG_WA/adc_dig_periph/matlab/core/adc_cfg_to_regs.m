function regs = adc_cfg_to_regs(cfg)
%ADC_CFG_TO_REGS Emit complete [addr, data] SPI programming list (0x01..0x7F).
rows = [];
add = @(a, d) [a, bitand(round(double(d)), 255)];
b   = @(x) double(logical(x));

r1 = bitand(double(cfg.pwroff), 3) + bitshift(b(cfg.gyro_win_mode), 2) + ...
     bitshift(b(cfg.low_lat_en), 3);
r2 = b(cfg.dcs_en) + bitshift(bitand(double(cfg.clkphase), 3), 1) + ...
     bitshift(b(cfg.clkinv), 3) + bitshift(bitand(double(cfg.dco_dly), 15), 4);
r3 = bitand(double(cfg.outmode), 3) + bitshift(b(cfg.outoff), 2) + ...
     bitshift(b(cfg.termon), 3) + bitshift(bitand(double(cfg.ilvds), 7), 4) + ...
     bitshift(b(cfg.ddr_en), 7);
r4 = b(cfg.twoscomp) + bitshift(b(cfg.rand_en), 1) + ...
     bitshift(b(cfg.abp_en), 2) + bitshift(bitand(double(cfg.outtest), 7), 3) + ...
     bitshift(b(cfg.gray_en), 6) + bitshift(b(cfg.of_mask), 7);
r5 = b(cfg.dith_en) + bitshift(b(cfg.dith_tpdf), 1) + ...
     bitshift(b(cfg.dith_dwa_en), 2) + bitshift(b(cfg.dith_pn_g_en), 3) + ...
     bitshift(bitand(double(cfg.dith_amp), 3), 4) + bitshift(b(cfg.dith_sub_en), 6);
r6 = b(cfg.cal_bg_en) + bitshift(b(cfg.cal_freeze), 1) + ...
     bitshift(b(cfg.cal_lut_en), 2) + bitshift(b(cfg.cal_gear_fast), 3) + ...
     bitshift(bitand(double(cfg.mu_shift), 15), 4);
r7 = bitand(double(cfg.user_pat), 255);
r8 = bitand(bitshift(double(cfg.user_pat), -8), 255);

rows = [rows; add(1,r1); add(2,r2); add(3,r3); add(4,r4); ...
              add(5,r5); add(6,r6); add(7,r7); add(8,r8)];

% W_S1_INIT (0x10..0x12, 24-bit signed Q16.8)
w1u = mod(round(double(cfg.w_s1_init_q8)), pow2(24));
rows = [rows; add(hex2dec('10'), bitand(w1u, 255)); ...
              add(hex2dec('11'), bitand(bitshift(w1u, -8), 255)); ...
              add(hex2dec('12'), bitand(bitshift(w1u, -16), 255))];

% D_OS (0x13..0x14, 16-bit signed Q12.4)
dosu = mod(round(double(cfg.d_os_q4)), 65536);
rows = [rows; add(hex2dec('13'), bitand(dosu, 255)); ...
              add(hex2dec('14'), bitand(bitshift(dosu, -8), 255))];

% ALPHA_INIT (0x15..0x16, 16-bit signed Q2.14)
alpu = mod(round(double(cfg.alpha_init_q14)), 65536);
rows = [rows; add(hex2dec('15'), bitand(alpu, 255)); ...
              add(hex2dec('16'), bitand(bitshift(alpu, -8), 255))];

% CAL_LOAD_MASK (0x17): reload both W_S1 and ALPHA on atomic transfer
rows = [rows; add(hex2dec('17'), 3)];

% W_SAR_TRIM[0..13] (0x18..0x25)
for j = 1:14
    if cfg.w_sar_trim_q4(j) ~= 0
        v8 = mod(round(double(cfg.w_sar_trim_q4(j))), 256);
        rows = [rows; add(hex2dec('18') + (j - 1), v8)]; %#ok<AGROW>
    end
end

% LUT_S1[0..15] (0x30..0x4F)
for i = 1:16
    if cfg.lut_s1_q8(i) ~= 0
        v12 = mod(round(double(cfg.lut_s1_q8(i))), 4096);
        rows = [rows; add(hex2dec('30') + 2*(i-1), bitand(v12, 255)); ...
                      add(hex2dec('31') + 2*(i-1), bitand(bitshift(v12, -8), 15))]; %#ok<AGROW>
    end
end

% Atomic shadow transfer (0x7F = 0x01)
rows = [rows; add(hex2dec('7F'), 1)];
regs = rows;
end
