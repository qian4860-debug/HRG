function manifest = run_phase_m5_freeze_vectors()
%RUN_PHASE_M5_FREEZE_VECTORS M5: emit 12 locked input/golden .hex vectors.
%   The golden stream is generated only from adc_periph_bittrue_step (no
%   floating point enters the expected bits).  RTL latency is 5 cycles
%   (2255) or 7 cycles (2217), checked by tb_pipe_adc_dig_top.
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'));
vdir = fullfile(root, 'vectors', 'regression');
if ~exist(vdir, 'dir'), mkdir(vdir); end
manifest = struct();
manifest.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');
manifest.chip_latency = struct('mypipe2255_v1', 5, 'mypipe2217_b1', 7);
manifest.vectors = {};

real_dir = fullfile(root, 'vectors', 'oa_real');

% 1. 2255 archived OA vector, default offset binary / full CMOS.
cfg = adc_defaults(2255);
d = adc_oa_parse(fullfile(real_dir,'oa23_2255_s3_1_core.csv'), 0, 256);
inp = struct('s1_raw', d.s1_raw, 'sar_bits', d.sar_bits, 'sar_done', d.done);
manifest.vectors{end+1} = emit(vdir, 'v01_2255_oa_real_core', 0, cfg, inp);

% 2. PN9 BIST, two's complement, 1:2 Demux CMOS.
cfg = adc_defaults(2255);
cfg.outtest = 5; cfg.outmode = 1; cfg.twoscomp = 1;
inp = synthetic_inputs(512, 0, 'mixed');
manifest.vectors{end+1} = emit(vdir, 'v02_2255_pn9_demux', 0, cfg, inp);

% 3. ABP + RAND, full-rate offset binary, real B4 output path.
cfg = adc_defaults(2255);
cfg.abp_en = 1; cfg.rand_en = 1; cfg.twoscomp = 0;
inp = synthetic_inputs(1024, 0, 'mixed');
manifest.vectors{end+1} = emit(vdir, 'v03_2255_abp_rand', 0, cfg, inp);

% 4. TPDF + DWA + 31-bit dither subtraction (background cal off).
cfg = adc_defaults(2255);
cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_amp = 3;
cfg.dith_dwa_en = 1; cfg.dith_sub_en = 1;
inp = synthetic_inputs(2048, 0, 'mixed');
manifest.vectors{end+1} = emit(vdir, 'v04_2255_tpdf_dwa', 0, cfg, inp);

% 5. 2255 background alpha LMS, real-time B2/B3 loop.
cfg = adc_defaults(2255);
cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_amp = 0;
cfg.dith_dwa_en = 0; cfg.dith_sub_en = 1;
cfg.cal_bg_en = 1; cfg.cal_gear_fast = 1; cfg.mu_shift = 15;
inp = lms_inputs(8192, 0);
manifest.vectors{end+1} = emit(vdir, 'v05_2255_lms_alpha', 0, cfg, inp);

% 6. PN23 BIST through two's complement + Gray + standard LVDS + terminal.
cfg = adc_defaults(2255);
cfg.outtest = 6; cfg.outmode = 3; cfg.twoscomp = 1; cfg.gray_en = 1;
cfg.termon = 1; cfg.ilvds = 2;
inp = synthetic_inputs(1024, 0, 'mixed');
manifest.vectors{end+1} = emit(vdir, 'v06_2255_pn23_lvds_gray', 0, cfg, inp);

% 7. 2217 archived OA vector, default full-rate offset binary.
cfg = adc_defaults(2217);
d = adc_oa_parse(fullfile(real_dir,'oa24_2217_01_5m_64pt.csv'), 1, 64);
inp = struct('s1_raw', d.s1_raw, 'sar_bits', d.sar_bits, 'sar_done', d.done);
manifest.vectors{end+1} = emit(vdir, 'v07_2217_oa_real_core', 1, cfg, inp);

% 8. PN23 BIST through std LVDS (ILVDS=3) with termination.
cfg = adc_defaults(2217);
cfg.outtest = 6; cfg.outmode = 3; cfg.twoscomp = 1;
cfg.termon = 1; cfg.ilvds = 3;
inp = synthetic_inputs(1024, 1, 'mixed');
manifest.vectors{end+1} = emit(vdir, 'v08_2217_pn23_lvds', 1, cfg, inp);

% 9. Uniform dither + DWA, ABP+RAND, background calibration off.
cfg = adc_defaults(2217);
cfg.dith_en = 1; cfg.dith_tpdf = 0; cfg.dith_amp = 2;
cfg.dith_dwa_en = 1; cfg.dith_sub_en = 1;
cfg.abp_en = 1; cfg.rand_en = 1; cfg.twoscomp = 0;
inp = synthetic_inputs(4096, 1, 'mixed');
manifest.vectors{end+1} = emit(vdir, 'v09_2217_uniform_dwa_abp_rand', 1, cfg, inp);

% 10. Ramp BIST through 2:1 DDR LVDS predriver mode.
cfg = adc_defaults(2217);
cfg.outtest = 4; cfg.outmode = 3; cfg.ddr_en = 1; cfg.termon = 1;
cfg.ilvds = 2; cfg.twoscomp = 1;
inp = synthetic_inputs(512, 1, 'mixed');
manifest.vectors{end+1} = emit(vdir, 'v10_2217_ramp_ddr_lvds', 1, cfg, inp);

% 11. 200,000-cycle background alpha LMS (16-bit, guarded Q16.16 weight).
cfg = adc_defaults(2217);
cfg.dith_en = 1; cfg.dith_tpdf = 1; cfg.dith_amp = 0;
cfg.dith_sub_en = 1; cfg.dith_dwa_en = 0;
cfg.cal_bg_en = 1; cfg.cal_gear_fast = 1; cfg.mu_shift = 15;
inp = lms_inputs(200000, 1);
manifest.vectors{end+1} = emit(vdir, 'v11_2217_lms_alpha_200k', 1, cfg, inp);

% 12. Custom user pattern BIST + Gray + two's complement.
cfg = adc_defaults(2217);
cfg.outtest = 7; cfg.user_pat = hex2dec('C3A5');
cfg.twoscomp = 1; cfg.gray_en = 1; cfg.outmode = 0;
inp = synthetic_inputs(512, 1, 'mixed');
manifest.vectors{end+1} = emit(vdir, 'v12_2217_custom_gray', 1, cfg, inp);

manifest.count = numel(manifest.vectors);
manifest.total_cycles = sum(cellfun(@(r) r.n, manifest.vectors));
write_json(fullfile(vdir, 'manifest.json'), manifest);
fprintf('[M5] %d vectors, %d total accepted samples -> %s\n', ...
    manifest.count, manifest.total_cycles, vdir);
end

function rec = emit(vdir, name, chip, cfg, inp)
n = numel(inp.s1_raw);
st = adc_state_init(cfg);
inw = zeros(n, 1, 'uint32');
ew = zeros(n, 1, 'uint64');
for k = 1:n
    s1r = double(inp.s1_raw(k));
    sb = double(inp.sar_bits(k));
    inw(k) = bitshift(uint32(1),0) + ...
        bitshift(uint32(double(logical(inp.sar_done(k)))),1) + ...
        bitshift(uint32(bitand(s1r,32767)),2) + ...
        bitshift(uint32(bitand(sb,16383)),17); % in_valid=1 at bit0
    in2 = struct('s1_raw', s1r, 'sar_bits', sb, ...
        'sar_done', logical(inp.sar_done(k)));
    [st, o] = adc_periph_bittrue_step(st, in2, cfg);
    if ~o.valid
        error('M5 vector %s expected valid but got invalid at %d', name, k);
    end
    ew(k) = pack_expected(o);
end
fid = fopen(fullfile(vdir, [name '.in.hex']), 'w');
write_char_matrix(fid, dec2hex(inw, 8));
fclose(fid);
fid = fopen(fullfile(vdir, [name '.exp.hex']), 'w');
write_char_matrix(fid, dec2hex(ew, 15));
fclose(fid);
regs = adc_cfg_to_regs(cfg);
fid = fopen(fullfile(vdir, [name '.cfg.hex']), 'w');
% one 16-bit word per line: {address[7:0], data[7:0]}
cw = bitor(bitshift(uint16(regs(:,1)),8), uint16(regs(:,2)));
write_char_matrix(fid, dec2hex(cw,4));
fclose(fid);
rec = struct('name', name, 'chip_id', chip, 'n', n, ...
    'latency_cycles', ternary(chip == 1, 7, 5), ...
    'cfg', cfg, 'input_file', [name '.in.hex'], ...
    'expected_file', [name '.exp.hex'], ...
    'cfg_file', [name '.cfg.hex'], ...
    'final_alpha_q16', st.alpha_q16, 'final_w1_q16', st.w1_q16, ...
    'final_cal_converged', logical(st.cal_converged));
for suffix = {'.in.hex','.exp.hex','.cfg.hex'}
    rec.([ternary(strcmp(suffix{1},'.in.hex'),'input', ...
        ternary(strcmp(suffix{1},'.exp.hex'),'expected','cfg')) '_sha256']) = ...
        sha256_file(fullfile(vdir, [name suffix{1}]));
end
fprintf('[M5 %02d] %-34s chip=%d n=%d alpha=%.6f w=%.4f conv=%d\n', ...
    -1+1, name, chip, n, st.alpha_q16/65536, st.w1_q16/65536, ...
    st.cal_converged);
end

function inp = synthetic_inputs(n, chip, kind)
inp = struct();
inp.s1_raw = zeros(n,1); inp.sar_bits = zeros(n,1);
inp.sar_done = true(n,1);
if ~strcmp(kind, 'mixed'), error('unknown kind'); end
k = (0:n-1)';
if chip == 0
    sv = mod(k,16) - 8;
    inp.s1_raw = mod(sv,16);
else
    ones = mod(k,16);
    inp.s1_raw = pow2(ones) - 1;
end
inp.sar_bits = double(bitand(bitxor(uint32(k)*uint32(40503), ...
    uint32(hex2dec('A5A5'))), uint32(2^ternary(chip==0,12,14)-1)));
end

function inp = lms_inputs(n, chip)
cfg = adc_defaults(ternary(chip==1,2217,2255));
[bits, ok] = adc_canonical_sar_bits(1, cfg);
if ~ok, error('lms canonical bits failed'); end
inp = struct('s1_raw', zeros(n,1), 'sar_bits', repmat(bits,n,1), ...
    'sar_done', true(n,1));
if chip == 0
    inp.s1_raw = zeros(n,1);                 % s1=0: freeze weight gradient
else
    % 2217 cannot encode s1=0.  Alternate +1/-1 and use the redundant SAR
    % bits to cancel the large W1*s1 term to a tiny +/-104 Q8 residual, so
    % the dither-gain LMS is not masked by a 1702-LSB DC term.  The |s1|<=1
    % guard in B3 skips the weight gradient as designed.
    idx = (1:n)';
    inp.s1_raw = 127 * ones(n,1);
    inp.s1_raw(mod(idx,2)==1) = 255;         % 8 ones => s1=+1
    for k = 1:n
        if inp.s1_raw(k) == 255
            sv = 1;
            S = -3403;
        else
            sv = -1;
            S = 3403;
        end
        wterm = floor((cfg.w_s1_init_q8*256*sv + 128)/256);
        if wterm + 128*S ~= 104*sv
            error('lms_inputs: residual cancellation mismatch');
        end
        [bits, ok] = adc_canonical_sar_bits(S, cfg);
        if ~ok, error('lms bits canonical failed'); end
        inp.sar_bits(k) = bits;
    end
end
end

function ew = pack_expected(o)
ew = uint64(0);
ew = bitor(ew, uint64(bitand(double(o.data),65535)));
ew = bitor(ew, bitshift(uint64(bitand(double(o.of),1)),16));
ew = bitor(ew, bitshift(uint64(bitand(double(o.da_data),65535)),17));
ew = bitor(ew, bitshift(uint64(bitand(double(o.da_of),1)),33));
ew = bitor(ew, bitshift(uint64(bitand(double(o.db_data),65535)),34));
ew = bitor(ew, bitshift(uint64(bitand(double(o.db_of),1)),50));
ew = bitor(ew, bitshift(uint64(bitand(double(o.da_oen),1)),51));
ew = bitor(ew, bitshift(uint64(bitand(double(o.db_oen),1)),52));
ew = bitor(ew, bitshift(uint64(bitand(double(o.lvds_mode),1)),53));
ew = bitor(ew, bitshift(uint64(bitand(double(o.lvds_curr_sel),7)),54));
ew = bitor(ew, bitshift(uint64(bitand(double(o.lvds_term_on),1)),57));
ew = bitor(ew, bitshift(uint64(bitand(double(o.ddr_lvds),1)),58));
ew = bitor(ew, bitshift(uint64(1),59));
end

function write_char_matrix(fid, cm)
if isempty(cm), return; end
cm = [cm repmat(sprintf('\n'), size(cm,1), 1)];
fwrite(fid, cm', 'char');
end

function h = sha256_file(path)
fid = fopen(path, 'r');
if fid < 0, error('cannot open %s', path); end
bytes = fread(fid, Inf, '*uint8');
fclose(fid);
md = java.security.MessageDigest.getInstance('SHA-256');
dig = typecast(md.digest(bytes), 'uint8');
h = lower(reshape(dec2hex(dig, 2)', 1, []));
end

function y = ternary(c,a,b)
if c, y=a; else, y=b; end
end

function write_json(path, value)
fid = fopen(path, 'w');
if fid < 0, error('cannot open %s', path); end
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end
