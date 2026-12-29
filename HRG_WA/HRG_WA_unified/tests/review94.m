function S = review94(dest)
% 第94号实验只读门禁复核器：不运行仿真，直接校验 protocol94.json 全部门禁与磁盘 CSV/JSON 证据一致。
if nargin < 1, dest = fileparts(mfilename('fullpath')); end
proto = jsondecode(fileread(fullfile(dest, 'protocol94.json')));

% 1) Track 94-A 门禁
Tov = readtable(fullfile(dest, 'dac94_overload.csv'));
Tbw = readtable(fullfile(dest, 'dac94_bitwidth.csv'));
Tcl = readtable(fullfile(dest, 'conv94_closedloop.csv'));
assert(max(abs(Tov.reopenCode_LSB)) <= proto.tracks.Track_94A_ADC_DAC_Joint_Floor.gates.overload_reopen_max_lsb);
assert(all(Tov.nativeCodeDiff == 0) && max(Tov.nativeMaxVoltErr) < 1e-10);
assert(all(Tbw.nativeCodeDiff == 0) && max(Tbw.nativeMaxVoltErr) < 1e-10);
g14 = Tbw.oddFund_uV(Tbw.bits == 14 & Tbw.mode == 1) / Tbw.oddFund_uV(Tbw.bits == 14 & Tbw.mode == 2);
assert(g14 >= proto.tracks.Track_94A_ADC_DAC_Joint_Floor.gates.def2_vs_ef1_14b_improvement_min_x);
rms2217 = sqrt(mean(Tcl.scalePct(strcmp(Tcl.config, 'mypipe2217_16bCIC_AD9707_DEF2AW')).^2));
rms2255 = sqrt(mean(Tcl.scalePct(strcmp(Tcl.config, 'mypipe2255_14bCIC_AD9707_DEF2AW')).^2));
assert(rms2217 < proto.tracks.Track_94A_ADC_DAC_Joint_Floor.gates.matched_psd_and_mypipe_cic_scale_rms_pct_max);
assert(rms2255 < proto.tracks.Track_94A_ADC_DAC_Joint_Floor.gates.matched_psd_and_mypipe_cic_scale_rms_pct_max);

% 2) Track 94-B 门禁
Tp  = readtable(fullfile(dest, 'pilot94_standalone.csv'));
Td  = readtable(fullfile(dest, 'diff94_closedloop.csv'));
assert(all(Tp.nativeDiscDiff == 0) && max(Tp.nativeMaxContErr) < 1e-9);
assert(Tp.diffErrEnd_mrad(strcmp(Tp.scenario, 'pole_5pct')) < proto.tracks.Track_94B_MainChain_DualTone_Adaptive.gates.nonlinear_5pct_pole_err_mrad_max);
assert(Tp.tauErrEnd_ns(strcmp(Tp.scenario, 'pole_5pct'))    < proto.tracks.Track_94B_MainChain_DualTone_Adaptive.gates.nonlinear_5pct_false_delay_ns_max);
assert(Tp.t90_ms(strcmp(Tp.scenario, 'step_600ppm_10urad')) < proto.tracks.Track_94B_MainChain_DualTone_Adaptive.gates.step_t90_ms_max);
assert(Tp.t90_ms(strcmp(Tp.scenario, 'step_600ppm_35urad')) < proto.tracks.Track_94B_MainChain_DualTone_Adaptive.gates.step_t90_ms_max);
subG = Td(Td.g >= 7 & Td.g <= 9 & Td.track == 1, :);
assert(min(subG.angleValid) / 5100 >= proto.tracks.Track_94B_MainChain_DualTone_Adaptive.gates.g7_g9_angleValid_ratio_min);
assert(max(subG.epochMax)          <= proto.tracks.Track_94B_MainChain_DualTone_Adaptive.gates.g7_g9_epoch_max);
assert(max(subG.rev94 + subG.fls94) <= proto.tracks.Track_94B_MainChain_DualTone_Adaptive.gates.g7_g9_rev_fls_max);

% 3) Track 94-C 门禁
Tdy = readtable(fullfile(dest, 'direction94_dynamic.csv'));
Tst = readtable(fullfile(dest, 'direction94_stress.csv'));
Tev = readtable(fullfile(dest, 'events94_200.csv'));
Th  = readtable(fullfile(dest, 'holdout94_86b.csv'));
assert(all(Tdy.discDiff == 0) && max(Tdy.maxSlowDiff) < 1e-9);
r75 = Tst(strcmp(Tst.kind, 'static') & abs(Tst.level - 7.5) < 1e-6, :);
assert(r75.dir94 == 0);
r12 = Tst(strcmp(Tst.kind, 'glitch') & abs(Tst.level - 12.0) < 1e-6, :);
assert(r12.dir94 < r12.dir92 && r12.dir94 < r12.dir93);
stop94 = Tev(Tev.algorithm == 94 & Tev.event == 2, :);
stop93 = Tev(Tev.algorithm == 93 & Tev.event == 2, :);
stop92 = Tev(Tev.algorithm == 92 & Tev.event == 2, :);
rev94  = Tev(Tev.algorithm == 94 & ismember(Tev.event, [1 4]), :);
rev93  = Tev(Tev.algorithm == 93 & ismember(Tev.event, [1 4]), :);
assert(mean(stop94.settle_ms) < proto.tracks.Track_94C_Decoupled_CUSUM_Direction.gates.dynamic_8p6s_stop_max_ms_max);
assert(max(stop94.settle_ms)  < max(stop93.settle_ms) && max(stop94.settle_ms) < max(stop92.settle_ms));
assert(mean(rev94.opposite)   < mean(rev93.opposite));
nomH = Th(Th.id <= 144, :);
assert(sum(nomH.wrong86b) <= proto.tracks.Track_94C_Decoupled_CUSUM_Direction.gates.holdout86b_144_wrong_max);
assert(sum(nomH.badUse86b) <= proto.tracks.Track_94C_Decoupled_CUSUM_Direction.gates.holdout86b_144_baduse_max);

% 4) Linked 76-port & Strict 105-SLX 门禁
Tlk = readtable(fullfile(dest, 'linked94_200.csv'));
assert(all(Tlk.pass == 1) && sum(Tlk.diff(Tlk.discrete == 1)) == 0 && max(Tlk.maxAbs(Tlk.discrete == 0)) < 1e-7);
sAll = jsondecode(fileread(fullfile(dest, 'strictAll94.json')));
s94  = jsondecode(fileread(fullfile(dest, 'strict94.json')));
assert(sAll.count == 105 && sAll.forbidden == 0 && sAll.matrix_gains == 0 && sAll.non_scalar == 0);
assert(s94.count == 5 && s94.forbidden == 0 && s94.matrix_gains == 0 && s94.non_scalar == 0);
% 确认 WA94_M2_N200 与 WA94_Nav_N200 均为 0 个外部输入端口
for k = 1:numel(s94.models)
    if ismember(s94.models(k).name, {'WA94_M2_N200', 'WA94_Nav_N200'})
        assert(s94.models(k).inputs == 0, '%s has %d external inputs!', s94.models(k).name, s94.models(k).inputs);
    end
end

S = struct('overloadReopenMax_LSB', max(abs(Tov.reopenCode_LSB)), 'dac14_def2_vs_ef1_x', g14, ...
    'mypipe2217_scaleRMS_pct', rms2217, 'mypipe2255_scaleRMS_pct', rms2255, ...
    'pole5pct_err_mrad', Tp.diffErrEnd_mrad(strcmp(Tp.scenario, 'pole_5pct')), ...
    'step_t90_10urad_ms', Tp.t90_ms(strcmp(Tp.scenario, 'step_600ppm_10urad')), ...
    'g7_g9_minValid', min(subG.angleValid), 'g7_g9_maxEpoch', max(subG.epochMax), ...
    'g7_g9_passCount', sum(subG.pass94), 'g7_g9_total', height(subG), ...
    'static7p5_false94', r75.dir94, 'glitch12_dir94', r12.dir94, 'glitch12_dir92', r12.dir92, ...
    'realStopMean94_ms', mean(stop94.settle_ms), 'realStopMax94_ms', max(stop94.settle_ms), ...
    'realStopMax93_ms', max(stop93.settle_ms), 'realStopMax92_ms', max(stop92.settle_ms), ...
    'realStopMaxStretch280Pass', double(max(stop94.settle_ms) < 280), ...
    'realRevOpp94', mean(rev94.opposite), 'realRevOpp93', mean(rev93.opposite), ...
    'holdout86b_wrong', sum(nomH.wrong86b), 'holdout86b_badUse', sum(nomH.badUse86b), ...
    'holdout86b_dir94_false', sum(nomH.dir94False), 'holdout86b_dir93_false', sum(nomH.dir93False), ...
    'linkedPorts', height(Tlk), 'linkedMaxCont', max(Tlk.maxAbs(Tlk.discrete == 0)), ...
    'strictTotalSLX', sAll.count, 'strictTotalBlocks', sAll.blocks, 'strictTotalPorts', sAll.ports);

f = fopen(fullfile(dest, 'summary94.json'), 'w', 'n', 'UTF-8'); assert(f >= 0);
cl = onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f, '%s\n', jsonencode(S, 'PrettyPrint', true));
fprintf('\n=== REVIEW94 ALL PROTOCOL GATES PASSED ===\n');
disp(S);
end
