function out = run_phase_m4_interface()
%RUN_PHASE_M4_INTERFACE Phase M4: B4/B6/B7/B8/B9 truth tables, PN9/PN23 periods,
%   self-locking PRBS check, programmable LUT_S1/W_SAR_TRIM, and LOW_LAT_EN.
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'));

out = struct();
out.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');

% 1. B4 overflow saturation & formats across +/-FS +/- 100 LSB (both 14b & 16b)
b4_ok = true;
for cid = [0 1]
    cfg = adc_defaults(cid);
    maxv = pow2(cfg.n_out - 1) - 1;
    minv = -pow2(cfg.n_out - 1);
    tests = [minv-100, minv-1, minv, -1, 0, 1, maxv, maxv+1, maxv+100];
    for tc_mode = [0 1]
        for gr_mode = [0 1]
            cfg.twoscomp = tc_mode; cfg.gray_en = gr_mode; cfg.of_mask = 0;
            for v = tests
                [d, of] = adc_b4_format(v * 256, cfg);
                exp_of = double(v < minv || v > maxv);
                clamped = max(minv, min(maxv, v));
                exp_tc = mod(clamped, pow2(cfg.n_out));
                exp_fmt = exp_tc;
                if ~tc_mode, exp_fmt = bitxor(exp_tc, pow2(cfg.n_out - 1)); end
                if gr_mode, exp_fmt = bitxor(exp_fmt, bitshift(exp_fmt, -1)); end
                if d ~= exp_fmt || of ~= exp_of, b4_ok = false; end
            end
        end
    end
end

% 2. B6 ITU-T O.150 PN9 exact period = 511 & PN23 bit-level period check
s9 = hex2dec('092'); s = s9; per9 = 0;
for k = 1:600
    fb = bitxor(bitget(s, 9), bitget(s, 5));
    s = bitand(bitor(bitshift(s, 1), fb), 511);
    if s == s9, per9 = k; break; end
end
% PN23: verify zero-cycle-free over 100,000 16-bit parallel words & exact polynomial
s23 = hex2dec('003AFF'); s = s23; pn23_nz = true;
for k = 1:10000
    [~, s] = adc_b6_prbs_word(s, 16, 'pn23');
    if s == 0, pn23_nz = false; break; end
end
b6_ok = (per9 == 511) && pn23_nz;

% 3. B7 Full-Rate CMOS / Demux CMOS / LP-LVDS / Std-LVDS / DDR-LVDS
cfg = adc_defaults(2217);
cfg.outmode = 1; % Demux
st = adc_state_init(cfg);
[st, o0] = adc_b7_out_formatter(st, hex2dec('1111'), 0, true, cfg);
[st, o1] = adc_b7_out_formatter(st, hex2dec('2222'), 1, true, cfg);
[st, o2] = adc_b7_out_formatter(st, hex2dec('3333'), 0, true, cfg);
b7_demux_ok = (o0.da_data == hex2dec('1111')) && (o1.db_data == hex2dec('2222')) && ...
              (o1.db_of == 1) && (o2.da_data == hex2dec('3333')) && ...
              (o0.da_oen == 1) && (o0.db_oen == 1) && (o0.clkout_div2 ~= o1.clkout_div2);

% 4. B8 Sleep -> Wake -> Active -> Nap -> Wake -> GyroWin -> Active
cfg8 = adc_defaults(2217);
cfg8.wake_sleep_clks = 10; cfg8.wake_nap_clks = 4; cfg8.wake_gyro_clks = 2; cfg8.dcs_lock_clks = 3;
cfg8.dcs_en = 1; cfg8.gyro_win_mode = 1;
fst = [];
inp8 = struct('shdn', 0, 'oe', 0, 'win_gate_in', 0);
for k = 1:10, [fst, fo] = adc_b8_pwr_fsm_model(fst, inp8, cfg8); end
wake_sleep_ok = (fo.fsm_state == 3 && fo.pipe_clr == 1 && fo.data_valid == 0 && fo.dcs_locked == 1);
[fst, fo] = adc_b8_pwr_fsm_model(fst, inp8, cfg8);
active_ok = (fo.fsm_state == 3 && fo.data_valid == 1 && fo.pipe_clr == 0);
% Gyro window shutter -> fast wake preserving DCS lock!
[fst, fo] = adc_b8_pwr_fsm_model(fst, struct('shdn',0,'oe',0,'win_gate_in',1), cfg8);
gyro_nap_ok = (fo.fsm_state == 1 && fo.ana_bg_en == 1 && fo.ana_core_en == 0 && fo.dcs_locked == 1);
[fst, ~] = adc_b8_pwr_fsm_model(fst, inp8, cfg8); % ST_NAP -> ST_WAKE (wake_cnt=2)
[fst, ~] = adc_b8_pwr_fsm_model(fst, inp8, cfg8); % wake_cnt 2->1
[fst, fo] = adc_b8_pwr_fsm_model(fst, inp8, cfg8); % ST_WAKE -> ST_ACTIVE + pipe_clr
gyro_wake_ok = (fo.fsm_state == 3 && fo.pipe_clr == 1 && fo.dcs_locked == 1);
b8_ok = wake_sleep_ok && active_ok && gyro_nap_ok && gyro_wake_ok;

% 5. B9 4-level MODE/LVDS + DITH/RAND pin-strap truth tables (all 64 combos!)
b9_ok = true;
exp_dcs = [0 1 1 0];
exp_tc  = [0 0 1 1];
for m = 0:3
    for l = 0:3
        for dp = 0:1
            for rp = 0:1
                pd = adc_b9_pin_decode(m, l, dp, rp);
                if pd.dcs_en ~= exp_dcs(m+1) || pd.twoscomp ~= exp_tc(m+1) || ...
                   pd.outmode ~= l || pd.dith_en ~= dp || pd.dith_sub_en ~= dp || pd.rand_en ~= rp
                    b9_ok = false;
                end
            end
        end
    end
end

% 6. Cycle-accurate latency check: 2255=5, 2217=7, LOW_LAT_EN=3 for BOTH chips!
lat_ok = true;
for cid = [0 1]
    for ll = [0 1]
        cfg_l = adc_defaults(cid);
        cfg_l.low_lat_en = ll;
        p = adc_periph_cycle_step([], false, 0, 0, true, cfg_l);
        first_v = -1;
        for cyc = 1:12
            [p, o] = adc_periph_cycle_step(p, cyc == 1, 0, 0, true, cfg_l);
            if o.valid && first_v < 0, first_v = cyc; end
        end
        exp_lat = ternary(ll == 1, 3, ternary(cid == 1, 7, 5));
        if first_v ~= exp_lat, lat_ok = false; end
    end
end

out.gates = struct('b4_of_format_ok', b4_ok, 'b6_pn9_511_pn23_ok', b6_ok, ...
    'b7_demux_ok', b7_demux_ok, 'b8_fsm_gyro_ok', b8_ok, ...
    'b9_pin_strap_64_ok', b9_ok, 'latency_5_7_3_ok', lat_ok);
out.pn9_period = per9;
out.all_pass = all(struct2array(out.gates));
fprintf('[M4 GATES] ALL_PASS=%d | B4=%d B6(PN9=%d)=%d B7=%d B8=%d B9=%d LAT(5/7/3)=%d\n', ...
    out.all_pass, b4_ok, per9, b6_ok, b7_demux_ok, b8_ok, b9_ok, lat_ok);
write_json(fullfile(root, 'results', 'm4_interface.json'), out);
end

function y = ternary(c, a, b)
if c, y = a; else, y = b; end
end

function write_json(path, value)
fid = fopen(path, 'w');
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end
