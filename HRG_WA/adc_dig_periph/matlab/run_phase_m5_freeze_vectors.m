function manifest = run_phase_m5_freeze_vectors()
%RUN_PHASE_M5_FREEZE_VECTORS Phase M5: Freeze 14 cycle-exact golden .hex suites.
%   Uses adc_periph_cycle_step (exact RTL register pipeline mirror) so every
%   vector matches pipe_adc_dig_top.v with 0 bit errors across:
%     - Real Step-23 (2255) & Step-24 (2217) Pure-OA CSVs
%     - Full SPI configuration via 0x01..0x4F + 0x7F atomic transfer (NO backdoor!)
%     - Live non-zero LUT_S1[0..15] & W_SAR_TRIM[0..13]
%     - Real live-signal alpha + W_S1 joint Sign-LMS convergence (2255 & 2217)
%     - Single/double bubble error + sar_done timeout injection
%     - LOW_LAT_EN = 1 (3-cycle HRG_WA TDM bypass on BOTH chips!)
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'));
vdir = fullfile(root, 'vectors', 'regression');
if ~exist(vdir, 'dir'), mkdir(vdir); end
oa_dir = fullfile(root, 'vectors', 'oa_real');

manifest = struct();
manifest.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');
manifest.latency_spec = struct('chip2255_norm', 5, 'chip2217_norm', 7, 'low_lat_tdm', 3);
manifest.vectors = {};

% v01: 2255 real Step-23 OA core CSV (full 14-bit range, D_OS=+554, lat=5)
cfg = adc_defaults(2255);
d = adc_oa_parse(fullfile(oa_dir, 'oa23_2255_s3_1_core.csv'), 0, 256);
inp = struct('s1_raw', d.s1_raw, 'sar_bits', d.sar_bits, 'sar_done', d.done);
manifest.vectors{end+1} = emit_vec(vdir, 'v01_2255_oa_real_core', 0, cfg, inp);

% v02: 2255 PN9 BIST + 2's Complement + 1:2 Demux CMOS (lat=5)
cfg = adc_defaults(2255);
cfg.outtest = 5; cfg.outmode = 1; cfg.twoscomp = 1;
manifest.vectors{end+1} = emit_vec(vdir, 'v02_2255_pn9_demux', 0, cfg, synth_in(512, 0));

% v03: 2255 ABP + RAND + intentional overflow saturation + custom D_OS (lat=5)
cfg = adc_defaults(2255);
cfg.abp_en = 1; cfg.rand_en = 1; cfg.twoscomp = 0; cfg.d_os_q4 = 1200 * 16;
manifest.vectors{end+1} = emit_vec(vdir, 'v03_2255_abp_rand_of', 0, cfg, synth_in(1024, 0));

% v04: 2255 TPDF + DWA + live SPI LUT_S1[0..15] + W_SAR_TRIM[0..11] (lat=5)
cfg = adc_defaults(2255);
cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_amp = 2; cfg.dith_dwa_en = 1; cfg.dith_sub_en = 1;
cfg.cal_lut_en = 1;
cfg.lut_s1_q8 = round(linspace(-600, 600, 16));
cfg.w_sar_trim_q4(1:12) = [16 -12 8 -6 4 -4 3 -2 2 -1 1 -1];
manifest.vectors{end+1} = emit_vec(vdir, 'v04_2255_tpdf_dwa_lut', 0, cfg, synth_in(2048, 0));

% v05: 2255 REAL live-signal joint alpha + W_S1 background Sign-LMS (16,384 pts, lat=5)
cfg = adc_defaults(2255);
cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_amp = 0; cfg.dith_sub_en = 1;
cfg.dith_pn_g_en = 1; cfg.cal_bg_en = 1; cfg.cal_gear_fast = 1; cfg.mu_shift = 10; % k=18/12
cfg.alpha_init_q14 = round(0.92 * 16384);
inp_lms0 = live_lms_inputs(16384, 0, cfg, +0.012, 1.00);
manifest.vectors{end+1} = emit_vec(vdir, 'v05_2255_lms_live_sig', 0, cfg, inp_lms0);

% v06: 2255 LOW_LAT_EN = 1 (HRG_WA TDM 3-cycle bypass! lat=3)
cfg = adc_defaults(2255);
cfg.low_lat_en = 1; cfg.twoscomp = 1; cfg.dith_en = 0; cfg.outtest = 0;
manifest.vectors{end+1} = emit_vec(vdir, 'v06_2255_low_lat_tdm', 0, cfg, synth_in(512, 0));

% v07: 2217 real Step-24 OA core CSV (64 pt, 15b therm popcount, lat=7)
cfg = adc_defaults(2217);
d = adc_oa_parse(fullfile(oa_dir, 'oa24_2217_01_5m_64pt.csv'), 1, 64);
inp = struct('s1_raw', d.s1_raw, 'sar_bits', d.sar_bits, 'sar_done', d.done);
manifest.vectors{end+1} = emit_vec(vdir, 'v07_2217_oa_real_core', 1, cfg, inp);

% v08: 2217 Thermometer bubble injection + sar_done timeout pulses (lat=7)
cfg = adc_defaults(2217);
manifest.vectors{end+1} = emit_vec(vdir, 'v08_2217_bubble_done_miss', 1, cfg, bubble_done_in(256));

% v09: 2217 Uniform + DWA + ABP + RAND + live LUT_S1[0..15] (4096 pts, lat=7)
cfg = adc_defaults(2217);
cfg.dith_en = 1; cfg.dith_tpdf = 0; cfg.dith_amp = 2; cfg.dith_dwa_en = 1; cfg.dith_sub_en = 1;
cfg.abp_en = 1; cfg.rand_en = 1; cfg.cal_lut_en = 1;
cfg.lut_s1_q8 = round(sin(1:16) * 1200);
cfg.w_sar_trim_q4(1:14) = [20 -16 12 -10 8 -6 6 -4 3 -3 2 -2 1 -1];
manifest.vectors{end+1} = emit_vec(vdir, 'v09_2217_uniform_dwa_lut', 1, cfg, synth_in(4096, 1));

% v10: 2217 PN23 BIST + Std LVDS + TERMON + Gray + CLKPHASE=1 (lat=7)
cfg = adc_defaults(2217);
cfg.outtest = 6; cfg.outmode = 3; cfg.twoscomp = 1; cfg.gray_en = 1;
cfg.termon = 1; cfg.ilvds = 3; cfg.clkphase = 1;
manifest.vectors{end+1} = emit_vec(vdir, 'v10_2217_pn23_lvds_gray', 1, cfg, synth_in(1024, 1));

% v11: 2217 Ramp BIST + 2:1 DDR LVDS + CLKPHASE=3 + CLKINV=1 (lat=7)
cfg = adc_defaults(2217);
cfg.outtest = 4; cfg.outmode = 3; cfg.ddr_en = 1; cfg.termon = 1;
cfg.ilvds = 2; cfg.twoscomp = 1; cfg.clkphase = 3; cfg.clkinv = 1;
manifest.vectors{end+1} = emit_vec(vdir, 'v11_2217_ramp_ddr_lvds', 1, cfg, synth_in(512, 1));

% v12: 2217 REAL 65,536-cycle live -2 dBFS sine + joint alpha & W_S1 LMS (lat=7)
cfg = adc_defaults(2217);
cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_amp = 0; cfg.dith_sub_en = 1;
cfg.dith_pn_g_en = 1; cfg.cal_bg_en = 1; cfg.cal_gear_fast = 1; cfg.mu_shift = 10; % k=18/12
cfg.alpha_init_q14 = round(0.95 * 16384);
inp_lms1 = live_lms_inputs(65536, 1, cfg, +0.015, 1.00);
manifest.vectors{end+1} = emit_vec(vdir, 'v12_2217_lms_joint_64k', 1, cfg, inp_lms1);

% v13: 2217 Custom user pattern 0xC3A5 + Gray (lat=7)
cfg = adc_defaults(2217);
cfg.outtest = 7; cfg.user_pat = hex2dec('C3A5'); cfg.twoscomp = 1; cfg.gray_en = 1;
manifest.vectors{end+1} = emit_vec(vdir, 'v13_2217_custom_gray', 1, cfg, synth_in(512, 1));

% v14: 2217 LOW_LAT_EN = 1 (HRG_WA TDM 3-cycle bypass on 16-bit! lat=3)
cfg = adc_defaults(2217);
cfg.low_lat_en = 1; cfg.twoscomp = 1; cfg.dith_en = 0; cfg.outtest = 0;
manifest.vectors{end+1} = emit_vec(vdir, 'v14_2217_low_lat_tdm', 1, cfg, synth_in(512, 1));

manifest.count = numel(manifest.vectors);
manifest.total_cycles = sum(cellfun(@(r) r.n_cycles, manifest.vectors));
write_json(fullfile(vdir, 'manifest.json'), manifest);
fprintf('[M5] Froze %d vectors (%d total cycles) -> %s\n', ...
    manifest.count, manifest.total_cycles, vdir);
end

function rec = emit_vec(vdir, name, chip, cfg, inp)
n_in = numel(inp.s1_raw);
lat = ternary(cfg.low_lat_en && ~cfg.dith_en && ~cfg.dith_pn_g_en && cfg.outtest == 0, ...
              3, ternary(chip == 1, 7, 5));
n_tot = n_in + lat + 4;

p = adc_periph_cycle_step([], false, 0, 0, true, cfg);
inw = zeros(n_tot, 1, 'uint32');
ew  = zeros(n_tot, 1, 'uint64');

for c = 1:n_tot
    if c <= n_in
        iv = true;
        sd = logical(inp.sar_done(c));
        s1r = double(inp.s1_raw(c));
        sb  = double(inp.sar_bits(c));
    else
        iv = false; sd = true; s1r = 0; sb = 0;
    end
    inw(c) = bitshift(uint32(iv), 0) + ...
             bitshift(uint32(sd), 1) + ...
             bitshift(uint32(bitand(s1r, 32767)), 2) + ...
             bitshift(uint32(bitand(sb, 16383)), 17);
    [p, o] = adc_periph_cycle_step(p, iv, s1r, sb, sd, cfg);
    ew(c) = pack_expected(o);
end

write_hex(fullfile(vdir, [name '.in.hex']),  dec2hex(inw, 8));
write_hex(fullfile(vdir, [name '.exp.hex']), dec2hex(ew, 16));

regs = adc_cfg_to_regs(cfg);
cw = bitor(bitshift(uint16(regs(:,1)), 8), uint16(regs(:,2)));
% Prefix line 1 with number of SPI register commands so TB loops dynamically!
cfg_lines = [dec2hex(uint16(size(regs,1)), 4); dec2hex(cw, 4)];
write_hex(fullfile(vdir, [name '.cfg.hex']), cfg_lines);

rec = struct();
rec.name = name;
rec.chip_id = chip;
rec.n_in = n_in;
rec.n_cycles = n_tot;
rec.n_spi_cmds = size(regs, 1);
rec.latency_cycles = lat;
rec.final_alpha = p.st.alpha_q16 / 65536.0;
rec.final_w1    = p.st.w1_q16 / 65536.0;
rec.bubble_err_cnt = p.st.bubble_err_cnt;
rec.done_miss_cnt  = p.st.done_miss_cnt;
rec.of_sticky      = p.st.of_sticky;
rec.in_sha256  = sha256_file(fullfile(vdir, [name '.in.hex']));
rec.exp_sha256 = sha256_file(fullfile(vdir, [name '.exp.hex']));
rec.cfg_sha256 = sha256_file(fullfile(vdir, [name '.cfg.hex']));
fprintf('[M5] %-28s chip=%d n_in=%5d lat=%d spi=%2d alpha=%.5f w1=%.3f bub=%d miss=%d\n', ...
    name, chip, n_in, lat, rec.n_spi_cmds, rec.final_alpha, rec.final_w1, ...
    rec.bubble_err_cnt, rec.done_miss_cnt);
end

function inp = synth_in(n, chip)
k = (0:n-1)';
if chip == 0
    sv = mod(k, 16) - 8;
    s1r = mod(sv, 16);
    m = 12;
else
    ones_cnt = mod(k, 16);
    s1r = pow2(ones_cnt) - 1;
    m = 14;
end
sb = double(bitand(bitxor(uint32(k) * uint32(40503), uint32(hex2dec('A5A5'))), uint32(pow2(m)-1)));
inp = struct('s1_raw', s1r, 'sar_bits', sb, 'sar_done', true(n, 1));
end

function inp = bubble_done_in(n)
inp = synth_in(n, 1);
% Inject known single and double thermometer bubbles on selected cycles:
% Ideal 7 ones = 0x007F -> swap bit6/bit7 -> 0x00BF (1 bubble, same popcount=7!)
inp.s1_raw(10) = hex2dec('00BF'); % 1 bubble (bit7=1 above bit6=0)
% Ideal 8 ones = 0x00FF -> 0x017B (2 bubbles: bit8>bit7, bit3>bit2!)
inp.s1_raw(25) = hex2dec('017B');
inp.s1_raw(40) = hex2dec('02DF'); % 2 bubbles
% Inject 4 sar_done = 0 timeouts
inp.sar_done([15, 31, 63, 127]) = false;
end

function inp = live_lms_inputs(n, chip, cfg, gain_err, alpha_true)
rng(100 + chip);
w1_nom = cfg.w_s1_init_q8 / 256.0;
w1_true = w1_nom * (1.0 + gain_err);
k = (0:n-1)';
A = ternary(chip == 0, 5600.0, 20000.0);
vin = A * sin(2 * pi * 509 * k / 16384);
% Generate exact aligned B2 dither + PN_g streams
st = adc_state_init(cfg);
d_use = zeros(n, 1);
pn_use = zeros(n, 1);
for i = 1:n
    d_use(i) = st.dly(end);
    pn_use(i) = st.pn_dly(end);
    [st, ~] = adc_b2_dither_lfsr31(st, 0, 65536, cfg);
end
params = struct('w1_true', w1_true, 'alpha_true', alpha_true, ...
    's1_cap_err', zeros(1,16), 'cmp_os', zeros(1,16), ...
    'noise_rms', 0.8, 'noise_vec', randn(n, 1), ...
    'ddac_mis', zeros(1,15), 'ddac_unit_lsb', 0);
[s1_raw, sar_bits] = adc_analog_core_model(vin, d_use, pn_use, [], params, cfg);
inp = struct('s1_raw', s1_raw, 'sar_bits', sar_bits, 'sar_done', true(n, 1));
end

function ew = pack_expected(o)
% 64-bit packed output word per clock cycle:
%  [15:0]  out_data
%  [16]    out_of
%  [32:17] da_data
%  [33]    da_of
%  [49:34] db_data
%  [50]    db_of
%  [51]    da_oen
%  [52]    db_oen
%  [53]    lvds_mode
%  [56:54] lvds_curr_sel
%  [57]    lvds_term_on
%  [58]    ddr_lvds
%  [59]    out_valid
%  [60]    clkout_div2
%  [61]    clkout_is_demux
%  [62]    clkout_pol
%  [63]    clkout_quad_en
ew = uint64(0);
ew = bitor(ew, uint64(bitand(double(o.data), 65535)));
ew = bitor(ew, bitshift(uint64(logical(o.of)), 16));
ew = bitor(ew, bitshift(uint64(bitand(double(o.da_data), 65535)), 17));
ew = bitor(ew, bitshift(uint64(logical(o.da_of)), 33));
ew = bitor(ew, bitshift(uint64(bitand(double(o.db_data), 65535)), 34));
ew = bitor(ew, bitshift(uint64(logical(o.db_of)), 50));
ew = bitor(ew, bitshift(uint64(logical(o.da_oen)), 51));
ew = bitor(ew, bitshift(uint64(logical(o.db_oen)), 52));
ew = bitor(ew, bitshift(uint64(logical(o.lvds_mode)), 53));
ew = bitor(ew, bitshift(uint64(bitand(double(o.lvds_curr_sel), 7)), 54));
ew = bitor(ew, bitshift(uint64(logical(o.lvds_term_on)), 57));
ew = bitor(ew, bitshift(uint64(logical(o.ddr_lvds)), 58));
ew = bitor(ew, bitshift(uint64(logical(o.valid)), 59));
ew = bitor(ew, bitshift(uint64(logical(o.clkout_div2)), 60));
ew = bitor(ew, bitshift(uint64(logical(o.clkout_is_demux)), 61));
ew = bitor(ew, bitshift(uint64(logical(o.clkout_pol)), 62));
ew = bitor(ew, bitshift(uint64(logical(o.clkout_quad_en)), 63));
end

function write_hex(path, cm)
fid = fopen(path, 'w');
cm = [cm repmat(sprintf('\n'), size(cm, 1), 1)];
fwrite(fid, cm', 'char');
fclose(fid);
end

function h = sha256_file(path)
fid = fopen(path, 'r');
bytes = fread(fid, Inf, '*uint8');
fclose(fid);
md = java.security.MessageDigest.getInstance('SHA-256');
dig = typecast(md.digest(bytes), 'uint8');
h = lower(reshape(dec2hex(dig, 2)', 1, []));
end

function y = ternary(c, a, b)
if c, y = a; else, y = b; end
end

function write_json(path, value)
fid = fopen(path, 'w');
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end
