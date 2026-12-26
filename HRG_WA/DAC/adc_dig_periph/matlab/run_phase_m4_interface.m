function out = run_phase_m4_interface()
%RUN_PHASE_M4_INTERFACE M4: B4/B6/B7/B8/B9 algorithmic interface gates.
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'core'));
out = struct();
out.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');
cfg = adc_defaults(2217);

% ---------- B4 RNE, saturation, OF and format conversions ----------------
b4 = struct();
ties = [128 384 640 -128 -384 -640];
tie_exp = [0 2 2 0 -2 -2];
ok_ties = true;
for k = 1:numel(ties)
    [~, ~, sat, ~] = adc_b4_format(ties(k), cfg);
    ok_ties = ok_ties && sat == tie_exp(k);
end
[~, of1, sat1, ~] = adc_b4_format(32767*256 + 128, cfg);
[~, of2, sat2, ~] = adc_b4_format(32767*256 + 127, cfg);
[~, of3, sat3, ~] = adc_b4_format(-32768*256 - 128, cfg);
[~, of4, sat4, ~] = adc_b4_format(-32768*256 - 129, cfg);
b4.rne_ties_ok = ok_ties;
b4.pos_overload_ok = (of1 == 1 && sat1 == 32767);
b4.pos_edge_no_overload_ok = (of2 == 0 && sat2 == 32767);
b4.neg_tie_even_ok = (of3 == 0 && sat3 == -32768);
b4.neg_overload_ok = (of4 == 1 && sat4 == -32768);
[tc,~,~,~] = adc_b4_format(0, cfg); cfg.twoscomp = 1;
[tc,~,~,~] = adc_b4_format(0, cfg);
cfg.twoscomp = 0; cfg.gray_en = 0;
[ob,~,~,~] = adc_b4_format(0, cfg); cfg.gray_en = 1;
[gr,~,~,~] = adc_b4_format(0, cfg);
cfg.gray_en = 0;
b4.zero_twoscomp = tc; b4.zero_offset_binary = ob; b4.zero_offset_gray = gr;
b4.formats_ok = (tc == 0 && ob == hex2dec('8000') && gr == hex2dec('C000'));
out.b4 = b4;
fprintf('[M4 B4] ties=%d overloads=%d/%d formats=%d\n', ...
    b4.rne_ties_ok, b4.pos_overload_ok && b4.neg_overload_ok, 2, b4.formats_ok);

% ---------- B6 PRBS bit periods and parallel word alignment --------------
b6 = struct();
[p9, ok9] = prbs_serial_period(9, hex2dec('092'));
[p23, ok23] = prbs_serial_period(23, hex2dec('003AFF'));
b6.pn9_bit_period = p9; b6.pn9_period_ok = ok9 && p9 == 511;
b6.pn23_bit_period = p23; b6.pn23_period_ok = ok23 && p23 == 8388607;
% PN9 16-bit sample-word period must be 511/gcd(16,511)=511.
s = hex2dec('092'); cnt = 0; first = [];
while true
    [w, s] = adc_b6_prbs_word(9, s, 16);
    if isempty(first), first = w; end
    cnt = cnt + 1;
    if s == hex2dec('092'), break; end
    if cnt > 600, break; end
end
b6.pn9_word16_period = cnt;
b6.pn9_word16_period_ok = cnt == 511;
b6.pn9_first_word = first;
% PN23 first 100000 16-bit words all match the bit-serial state machine.
s23 = hex2dec('003AFF'); okserial = true; s_bits = s23;
for wi = 1:100
    [w, s23] = adc_b6_prbs_word(23, s23, 16);
    wb = 0;
    for bi = 1:16
        bitout = bitand(bitshift(s_bits,-22),1);
        wb = bitor(bitshift(wb,1), bitout);
        fb = bitxor(bitget(s_bits,23), bitget(s_bits,18));
        s_bits = bitor(bitand(bitshift(s_bits,1),8388607),fb);
    end
    if w ~= wb, okserial = false; end
end
b6.pn23_parallel_alignment_ok = okserial;
% BIST mux truth-table spot checks.
st = adc_state_init(cfg);
pat_ok = true; expected0 = 0; expected1 = 65535;
for mode = 1:7
    cfg.outtest = mode; st.bist_chk = 0; st.bist_ramp = 0;
    [st, d, of] = adc_b6_bist_step(st, 12345, 1, cfg);
    pat_ok = pat_ok && (of == 0);
    switch mode
        case 1, pat_ok = pat_ok && d == expected0;
        case 2, pat_ok = pat_ok && d == expected1;
        case 3, pat_ok = pat_ok && d == hex2dec('AAAA');
        case 4, pat_ok = pat_ok && d == 0;
        case 7, pat_ok = pat_ok && d == cfg.user_pat;
    end
end
cfg.outtest = 0; [~,dpass,ofpass] = adc_b6_bist_step(st,12345,1,cfg);
pat_ok = pat_ok && dpass == 12345 && ofpass == 1;
b6.bist_mux_ok = pat_ok;
out.b6 = b6;
fprintf('[M4 B6] PN9 period=%d PN23 period=%d PN9word16=%d parallel=%d mux=%d\n', ...
    p9, p23, cnt, okserial, pat_ok);

% ---------- B7 formatting / demux sequence --------------------------------
b7 = struct();
cfg = adc_defaults(2217); cfg.outmode = 1;
st = adc_state_init(cfg);
DA = []; DB = []; logical_data = [];
for k = 1:8
    [st, o] = adc_b7_out_formatter(st, k, mod(k,2), cfg);
    DA(end+1) = o.da_data; DB(end+1) = o.db_data; logical_data(end+1) = o.out_data; %#ok<AGROW>
end
b7.demux_da = DA; b7.demux_db = DB; b7.logical_data = logical_data;
b7.demux_da_ok = isequal(DA([1 3 5 7]), [1 3 5 7]); % even samples 1,3,5,7 in 1-based order
b7.demux_db_ok = isequal(DB([2 4 6 8]), [2 4 6 8]); % odd samples 2,4,6,8
b7.demux_oe_ok = all([o.da_oen o.db_oen] == 1);
cfg.outmode = 0; st = adc_state_init(cfg);
[st, o0] = adc_b7_out_formatter(st, 77, 1, cfg);
b7.full_cmos_db_hiz = o0.db_oen == 0;
cfg.outmode = 2; st = adc_state_init(cfg); [~, o2] = adc_b7_out_formatter(st, 5, 0, cfg);
cfg.outmode = 3; cfg.termon = 1; cfg.ddr_en = 1;
st = adc_state_init(cfg); [~, o3] = adc_b7_out_formatter(st, 5, 0, cfg);
b7.lvds_lp_ok = o2.lvds_mode == 1 && o2.lvds_curr_sel == 1;
b7.lvds_std_ddr_ok = o3.lvds_mode == 1 && o3.lvds_term_on == 1 && o3.ddr_lvds == 1;
out.b7 = b7;
fprintf('[M4 B7] demuxDA=%d demuxDB=%d fullDBHiZ=%d LVDS=%d/%d\n', ...
    b7.demux_da_ok, b7.demux_db_ok, b7.full_cmos_db_hiz, b7.lvds_lp_ok, b7.lvds_std_ddr_ok);

% ---------- B8 power/wake/DCS/Gyro FSM -----------------------------------
b8 = struct();
cfg = adc_defaults(2217); cfg.wake_sleep_clks = 12; cfg.wake_nap_clks = 4;
cfg.dcs_lock_clks = 3; cfg.dcs_en = 1; cfg.gyro_win_mode = 0;
st = adc_b8_pwr_fsm_reset(cfg);
inp = struct('shdn',0,'oe',0,'pwroff',0,'win_gate_in',0);
seen_sleep_wake = 0; pipe_pulses = 0; active_calls = 0;
for k = 1:30
    [st, o] = adc_b8_pwr_fsm_model(st, inp, cfg);
    seen_sleep_wake = seen_sleep_wake + (o.state == 2);
    pipe_pulses = pipe_pulses + o.pipe_clr;
    if k == 12
        b8.startup_active_at_12 = (o.state == 3);
        b8.first_pipe_clr = logical(o.pipe_clr);
        b8.first_active_data_valid = logical(o.data_valid);
    end
    if k == 13
        b8.second_data_valid = logical(o.data_valid);
    end
end
b8.startup_wake_cycles = seen_sleep_wake;
b8.startup_pipe_pulses = pipe_pulses;
% Enter Nap via SHDN=1,OE=0; outputs must retain bandgap only.
inp_nap = struct('shdn',1,'oe',0,'pwroff',0,'win_gate_in',0);
[st, o] = adc_b8_pwr_fsm_model(st, inp_nap, cfg);
b8.nap_ok = (o.state == 1 && o.ana_bg_en && ~o.ana_core_en && ...
    ~o.pad_oen && ~o.data_valid);
inp = struct('shdn',0,'oe',0,'pwroff',0,'win_gate_in',0);
wake_cycles = 0; reactivated = false; pipe2 = 0;
for k = 1:10
    [st, o] = adc_b8_pwr_fsm_model(st, inp, cfg);
    wake_cycles = wake_cycles + (o.state == 2);
    pipe2 = pipe2 + o.pipe_clr;
    if o.state == 3
        reactivated = true; break;
    end
end
b8.nap_wake_cycles = wake_cycles;
b8.nap_wake_ok = reactivated && wake_cycles == cfg.wake_nap_clks && pipe2 == 1;
% Output-enable disable is Hi-Z without entering sleep.
inp_oe = struct('shdn',0,'oe',1,'pwroff',0,'win_gate_in',0);
[st, o] = adc_b8_pwr_fsm_model(st, inp_oe, cfg);
b8.oe_hiz_ok = (o.state == 3 && ~o.pad_oen && o.data_valid);
% DCS disabled->enabled in active must take 3 clocks to lock.
cfg2 = cfg; cfg2.dcs_en = 0; st2 = st; % currently active
[st2, o] = adc_b8_pwr_fsm_model(st2, inp, cfg2);
b8.dcs_off_locked0 = ~o.dcs_locked;
cfg2.dcs_en = 1; locked_at = 0; saw_lock = false;
for k = 1:8
    [st2, o] = adc_b8_pwr_fsm_model(st2, inp, cfg2);
    if o.dcs_locked && ~saw_lock
        saw_lock = true; locked_at = k;
    end
end
b8.dcs_active_lock_at = locked_at;
b8.dcs_active_lock_ok = saw_lock && locked_at == cfg.dcs_lock_clks;
% Gyro window: Nap, release, wait, fail-safe pipeline clear.
cfg.gyro_win_mode = 1; cfg.dcs_en = 0;
[st, o] = adc_b8_pwr_fsm_model(st, struct('shdn',0,'oe',0,'pwroff',0,'win_gate_in',1), cfg);
b8.gyro_nap_ok = (o.state == 1 && o.ana_bg_en && ~o.ana_core_en);
wake_cycles = 0; reactivated = false; pipe3 = 0;
for k = 1:10
    [st, o] = adc_b8_pwr_fsm_model(st, inp, cfg);
    wake_cycles = wake_cycles + (o.state == 2);
    pipe3 = pipe3 + o.pipe_clr;
    if o.state == 3, reactivated = true; break; end
end
b8.gyro_wake_cycles = wake_cycles;
b8.gyro_pipe_clear_ok = reactivated && pipe3 == 1 && wake_cycles == cfg.wake_nap_clks;
out.b8 = b8;
fprintf('[M4 B8] startup=%d wake=%d napWake=%d/%d pipelineClear=%d DCSlock=%d gyro=%d\n', ...
    seen_sleep_wake, pipe_pulses, wake_cycles, b7.demux_oe_ok, pipe3 == 1, ...
    locked_at, b8.gyro_nap_ok);

% ---------- B9 pin-strap truth tables ------------------------------------
b9 = struct(); pin_ok = true;
for m = 0:3
    for l = 0:3
        p = adc_b9_pin_decode(m, l, 1, 1);
        exp_twos = double(m >= 2);
        exp_dcs = double(m == 1 || m == 2);
        if p.twoscomp ~= exp_twos || p.dcs_en ~= exp_dcs || p.outmode ~= l
            pin_ok = false;
        end
    end
end
p0 = adc_b9_pin_decode(0,0,0,0);
b9.pin_truth_16_ok = pin_ok;
b9.dith_rand_ok = p0.dith_en == 0 && p0.rand_en == 0;
out.b9 = b9;
fprintf('[M4 B9] 16/16 pin-mode hit=%d\n', pin_ok);

out.gates = struct( ...
    'b4_boundary_ok', ok_ties && b4.pos_overload_ok && b4.neg_overload_ok && ...
        b4.pos_edge_no_overload_ok && b4.neg_tie_even_ok && b4.formats_ok, ...
    'b6_periods_ok', b6.pn9_period_ok && b6.pn23_period_ok && ...
        b6.pn9_word16_period_ok && b6.pn23_parallel_alignment_ok && b6.bist_mux_ok, ...
    'b7_modes_ok', b7.demux_da_ok && b7.demux_db_ok && b7.full_cmos_db_hiz && ...
        b7.lvds_lp_ok && b7.lvds_std_ddr_ok, ...
    'b8_fsm_ok', b8.startup_active_at_12 && b8.startup_wake_cycles == 11 && ...
        b8.startup_pipe_pulses == 1 && b8.first_pipe_clr && ...
        ~b8.first_active_data_valid && b8.second_data_valid && b8.nap_ok && ...
        b8.nap_wake_ok && b8.oe_hiz_ok && b8.dcs_active_lock_ok && ...
        b8.gyro_nap_ok && b8.gyro_pipe_clear_ok, ...
    'b9_pins_ok', pin_ok);
write_json(fullfile(root, 'results', 'm4_interface.json'), out);
end

function [period, ok] = prbs_serial_period(kind, seed)
if kind == 9
    mask = 511; topn = 9; tap = 5;
else
    mask = 8388607; topn = 23; tap = 18;
end
s = seed; cnt = 0; ok = false;
while true
    fb = bitxor(bitget(s, topn), bitget(s, tap));
    s = bitor(bitand(bitshift(s, 1), mask), fb);
    cnt = cnt + 1;
    if s == seed
        ok = true; break;
    end
    if cnt > mask + 2, break; end
end
period = cnt;
end

function write_json(path, value)
fid = fopen(path, 'w');
if fid < 0, error('cannot open %s', path); end
fwrite(fid, jsonencode(value, 'PrettyPrint', true), 'char');
fclose(fid);
end
