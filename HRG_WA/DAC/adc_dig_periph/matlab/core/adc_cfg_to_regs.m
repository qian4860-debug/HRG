function regs = adc_cfg_to_regs(cfg)
%ADC_CFG_TO_REGS Convert a cfg struct to the eight writable register bytes.
%   The returned Nx2 array is [address data], for addresses 0x01..0x08.
%   These are also the bytes driven on the synthesizable dbg_* maintenance
%   port by the vector testbench.  SPI writes the same bytes into shadow
%   and an 0xFF=0x01 transfer commits them atomically.
v = zeros(8, 1);
v(1) = double(cfg.pwroff) + 4*double(cfg.gyro_win_mode) + 8*double(cfg.low_lat_en);
v(2) = double(cfg.dcs_en) + 2*double(cfg.clkphase) + 8*double(cfg.clkinv) + ...
    16*double(cfg.dco_dly);
v(3) = double(cfg.outmode) + 4*double(cfg.outoff) + 8*double(cfg.termon) + ...
    16*double(cfg.ilvds) + 128*double(cfg.ddr_en);
v(4) = double(cfg.twoscomp) + 2*double(cfg.rand_en) + 4*double(cfg.abp_en) + ...
    8*double(cfg.outtest) + 64*double(cfg.gray_en) + 128*double(cfg.of_mask);
v(5) = double(cfg.dith_en) + 2*double(cfg.dith_tpdf) + 4*double(cfg.dith_dwa_en) + ...
    16*double(cfg.dith_amp) + 64*double(cfg.dith_sub_en);
v(6) = double(cfg.cal_bg_en) + 2*double(cfg.cal_freeze) + 4*double(cfg.cal_lut_en) + ...
    8*double(cfg.cal_gear_fast) + 16*double(cfg.mu_shift);
v(7) = bitand(double(cfg.user_pat), 255);
v(8) = bitand(floor(double(cfg.user_pat)/256), 255);
regs = [(1:8)' v];
end
