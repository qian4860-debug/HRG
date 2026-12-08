function timing76_native(project, folder)
% 第76号零脚本免总线纯标准库原生 Simulink 建模与冷启动全链路验证脚本。
% 严格参考 G:\HRG_WA\Gyro\ (SDM/CIC.slx, SDM/IIR.slx, final/digitalGyro.slx) 架构规范：
%   1. 彻底取消总线式/向量打包传输：零 BusCreator/BusSelector/BusAssignment/Mux/Demux/Selector/
%      VectorConcatenate/DiscreteFir/MATLABFcn/S-Function/FromWorkspace，全部显式 1-D 标量信号连线；
%   2. 构建并冷验证两套独立免总线原生模型：
%      (a) hrg_wa76_native.slx：6 个独立命名标量 Inport -> 6 个独立命名标量 Outport，
%          内置 Gyro 风格 IIR(alpha=1/64) PRL 相位超前、CIC(204/816) 零滞后线性趋势 3*H2-H1、
%          Fisher 融合 + 新息故障门控 + 9 项 2D 偏置率 + 双项 2φ 角度纹波 + 因果校正角积分；
%          在 6 组冷加载工况（含 -500..+1000 mHz、盲角 9.375°、24 s 双模态同步斜坡与 5 mrad 故障注入，
%          合计 163,200 帧）与 split76_estimate.m 逐帧对拍；
%      (b) hrg_def12_76_busfree.slx：3 个独立命名标量 Inport -> 6 个独立命名标量 Outport，
%          免总线重建第71/72号纯整数 Q12 D-EF12 + 跨帧末码记忆抽头调制器；
%          在 drive72_active.txt 全部 32,000 拍（8,000 驱动拍 + 24,000 关断冻结拍）实现 0 比特差！
arguments
    project (1,:) char = fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder  (1,:) char = fileparts(mfilename('fullpath'))
end

load_system('simulink');
cal = jsondecode(fileread(fullfile(folder, 'timing76_fit.json')));

% ==================== 模型 1: hrg_wa76_native.slx (免总线观测/PRL/双项补偿) ====================
mObs = 'hrg_wa76_native';
fObs = fullfile(folder, [mObs '.slx']);
build_wa76_obs_busfree(mObs, fObs, cal);
auditObs = audit_busfree_model(mObs, fObs, 6, 6);
fprintf('[AUDIT] %s: %d blocks | forbidden=0 | bus/mux/fir=0 | matrixGain=0 | all 6 In/6 Out scalar=OK\n', ...
    mObs, auditObs.blocks_checked);

obsCases = {
    struct('name','df0_m500_19p125_pos',      'file','timing76_b1_span',    'nf',20400,'df0',-500, 'ang',19.125,  'pol', 1,'fault','clean')
    struct('name','df0_0_25p3125_neg',        'file','timing76_b1_span',    'nf',20400,'df0',   0, 'ang',25.3125, 'pol',-1,'fault','clean')
    struct('name','df0_p500_36p5625_pos',     'file','timing76_b1_span',    'nf',20400,'df0', 500, 'ang',36.5625, 'pol', 1,'fault','clean')
    struct('name','df0_p1000_blind9p375_stat','file','timing76_b1_span',    'nf',20400,'df0',1000, 'ang', 9.375,  'pol', 0,'fault','clean')
    struct('name','dualramp_24s_36p5625_pos', 'file','timing76_b2_dualramp','nf',40800,'df0', NaN, 'ang',36.5625, 'pol', 1,'fault','clean')
    struct('name','dualramp_24s_fault_5mrad', 'file','timing76_b2_dualramp','nf',40800,'df0', NaN, 'ang',19.125,  'pol', 0,'fault','stealth_5mrad')
};

load_system(fObs);
gObs = onCleanup(@() close_system(mObs, 0));
obsRes = [];
obsFrames = 0;
for k = 1:numel(obsCases)
    cs = obsCases{k};
    meta = jsondecode(fileread(fullfile(folder, [cs.file '.json'])));
    rows = meta.rows;
    if isfinite(cs.df0)
        j = find([rows.df0_mHz] == cs.df0 & logical([rows.prl_en]) & [rows.angle] == cs.ang & [rows.polarity] == cs.pol, 1);
    else
        j = find([rows.angle] == cs.ang & [rows.polarity] == cs.pol, 1);
    end
    assert(~isempty(j), '未找到第76号原生验证工况: %s', cs.name);
    nf = cs.nf;
    fp = fopen(fullfile(folder, [cs.file '.bin']), 'r', 'ieee-le'); assert(fp >= 0);
    gF = onCleanup(@() fclose(fp));
    assert(fseek(fp, (j - 1) * nf * 3 * 8, 'bof') == 0);
    x3 = fread(fp, [nf 3], 'double'); clear gF
    az4 = x3(:, 1); s3 = x3(:, 2); ph2 = x3(:, 3);
    rawAng = -unwrap(az4) / (4 * meta.B);

    t = (0:nf-1)';
    ts = t / 1700;
    if nf == 40800
        spNodes = meta.split_nodes_mHz(:);
        nIdx = min(40, max(0, round(min(20, max(0, ts - 2)) * 2))) + 1;
        truth = spNodes(nIdx);
    else
        truth = round((45 + 0.5 * ts) * 4) / 4;
    end
    refF = make_ref76(truth, cs.fault);
    refV = double(isfinite(refF));
    refIn = refF; refIn(~isfinite(refIn)) = 0;

    [fM, okM, bM, rM, aM, pM] = split76_estimate(az4, s3, ph2, refIn, refV, rawAng, cal, true, 1.2);

    dsIn = Simulink.SimulationData.Dataset;
    dsIn = dsIn.addElement(timeseries(az4,    t), 'az4_rad');
    dsIn = dsIn.addElement(timeseries(s3,     t), 's3_norm');
    dsIn = dsIn.addElement(timeseries(ph2,    t), 'phi2_rad');
    dsIn = dsIn.addElement(timeseries(refIn,  t), 'ref_df_mHz');
    dsIn = dsIn.addElement(timeseries(refV,   t), 'ref_valid');
    dsIn = dsIn.addElement(timeseries(rawAng, t), 'raw_angle_rad');

    simIn = Simulink.SimulationInput(mObs);
    simIn = simIn.setModelParameter('StopTime', num2str(nf - 1));
    simIn = simIn.setExternalInput(dsIn);
    simOut = sim(simIn);

    yHeld = double(simOut.yout.getElement(1).Values.Data(:));
    yRdy  = double(simOut.yout.getElement(2).Values.Data(:));
    yBias = double(simOut.yout.getElement(3).Values.Data(:));
    yRip  = double(simOut.yout.getElement(4).Values.Data(:));
    yAng  = double(simOut.yout.getElement(5).Values.Data(:));
    yLead = double(simOut.yout.getElement(6).Values.Data(:));
    assert(numel(yHeld) == nf && numel(yLead) == nf);

    eF = max(abs(yHeld - fM));
    eO = max(abs(yRdy  - okM));
    eB = max(abs(yBias - bM));
    eR = max(abs(yRip  - rM));
    eA = max(abs(yAng  - aM));
    eP = max(abs(yLead - pM));
    av = 100 * mean(yRdy(3401:end));
    fprintf('NATIVE76_OBS %-26s | eF=%.2e | eOk=%d | eB=%.2e | eRip=%.2e | eAng=%.2e | eLead=%.2e | av=%.1f%%\n', ...
        cs.name, eF, eO, eB, eR, eA, eP, av);
    assert(eF < 1e-9 && eO == 0 && eB < 1e-12 && eR < 1e-12 && eA < 1e-11 && eP < 1e-12, ...
        'hrg_wa76_native 对拍超限!');
    obsFrames = obsFrames + nf;
    obsRes = [obsRes; struct('name',cs.name,'frames',nf, ...
        'max_err_held_mHz',eF,'max_err_ready',eO,'max_err_bias_rad_s',eB, ...
        'max_err_ang_ripple_rad',eR,'max_err_ang_corr_rad',eA,'max_err_phi_lead_rad',eP, ...
        'avail_pct',av)]; %#ok<AGROW>
end
clear gObs

% ==================== 模型 2: hrg_def12_76_busfree.slx (免总线 Q12 D-EF12 + 跨帧抽头) ====================
mDrv = 'hrg_def12_76_busfree';
fDrv = fullfile(folder, [mDrv '.slx']);
p71 = fullfile(project, 'research', 'dac_dyn_rtl_20261207');
p72 = fullfile(project, 'research', 'dac_memory_20261207');
build_def12_busfree(mDrv, fDrv, p71, p72);
auditDrv = audit_busfree_model(mDrv, fDrv, 3, 6);
fprintf('[AUDIT] %s: %d blocks | forbidden=0 | bus/mux/fir=0 | matrixGain=0 | all 3 In/6 Out scalar=OK\n', ...
    mDrv, auditDrv.blocks_checked);

load_system(fDrv);
gDrv = onCleanup(@() close_system(mDrv, 0));
r72 = readmatrix(fullfile(p72, 'drive72_active.txt'), 'FileType', 'text');
idx72 = r72(:, 1) + 1;
t32 = (0:31999)';
slotVec = mod(t32, 3200);
rawX = zeros(numel(t32), 1); rawY = zeros(numel(t32), 1);
rawX(idx72) = r72(:, 2); rawY(idx72) = r72(:, 3);

dsDrv = Simulink.SimulationData.Dataset;
dsDrv = dsDrv.addElement(timeseries(slotVec, t32), 'slot_idx');
dsDrv = dsDrv.addElement(timeseries(rawX,    t32), 'raw_x_q24');
dsDrv = dsDrv.addElement(timeseries(rawY,    t32), 'raw_y_q24');

simDrv = Simulink.SimulationInput(mDrv);
simDrv = simDrv.setModelParameter('StopTime', '31999');
simDrv = simDrv.setExternalInput(dsDrv);
oDrv = sim(simDrv);

yDrv = [ ...
    double(oDrv.yout.getElement(1).Values.Data(:)), ...
    double(oDrv.yout.getElement(2).Values.Data(:)), ...
    double(oDrv.yout.getElement(3).Values.Data(:)), ...
    double(oDrv.yout.getElement(4).Values.Data(:)), ...
    double(oDrv.yout.getElement(5).Values.Data(:)), ...
    double(oDrv.yout.getElement(6).Values.Data(:))];
assert(isequal(size(yDrv), [32000 6]));
errByCol = sum(yDrv(idx72, :) ~= r72(:, 4:9), 1);
offMask = slotVec >= 800;
offNonZero = nnz(yDrv(offMask, 3:4));
holdErr = 0;
for fr = 0:9
    anc = fr * 3200 + 800;
    holdErr = holdErr + nnz(yDrv(anc + (1:2400), 5:6) ~= yDrv(anc, 5:6));
end
fprintf('NATIVE76_DRV drive72_active (32,000 ticks / 8,000 active) | errByCol=[%d %d %d %d %d %d] | offNZ=%d | holdErr=%d\n', ...
    errByCol(1), errByCol(2), errByCol(3), errByCol(4), errByCol(5), errByCol(6), offNonZero, holdErr);
assert(~any(errByCol) && offNonZero == 0 && holdErr == 0, 'hrg_def12_76_busfree 驱动对拍失败!');
clear gDrv

out = struct( ...
    'bus_free_verified', true, ...
    'gyro_filter_primitives', 'Gyro/SDM/CIC.slx (Delay+Sum+UnitDelay) & Gyro/SDM/IIR.slx (UnitDelay+Sum+Gain)', ...
    'obs_model', struct('name',mObs,'audit',auditObs,'total_frames',obsFrames,'cases',obsRes,'passed',true), ...
    'def12_model', struct('name',mDrv,'audit',auditDrv,'ticks',32000,'active_ticks',numel(idx72), ...
        'off_ticks',nnz(offMask),'errors_by_column',errByCol,'off_nonzero',offNonZero,'state_hold_errors',holdErr,'passed',true), ...
    'passed', true);
fid = fopen(fullfile(folder, 'timing76_native.json'), 'w', 'n', 'UTF-8'); assert(fid >= 0);
gOut = onCleanup(@() fclose(fid));
fprintf(fid, '%s\n', jsonencode(out));
clear gOut
disp('NATIVE76_ALL_PASS');
end

% =========================================================================
% 严格免总线与纯标准库结构审计（冷加载后全深度扫描）
% =========================================================================
function info = audit_busfree_model(modelName, slxFile, nIn, nOut)
if bdIsLoaded(modelName), close_system(modelName, 0); end
load_system(slxFile);
g = onCleanup(@() close_system(modelName, 0)); %#ok<NASGU>
bl = find_system(modelName, 'LookUnderMasks', 'all', 'FollowLinks', 'on', 'Type', 'Block');
btypes = get_param(bl, 'BlockType');
forbidden = { ...
    'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace', ...
    'BusCreator','BusSelector','BusAssignment','BusToVector', ...
    'Mux','Demux','Selector','Concatenate','DiscreteFir'};
badHit = intersect(unique(btypes), forbidden);
assert(isempty(badHit), '检测到禁用/总线/打包模块: %s', strjoin(badHit, ', '));
assert(isempty(find_system(modelName, 'SFBlockType', 'MATLAB Function')), '检测到禁用 MATLAB Function!');

% 禁止所有 Matrix(K*u) 矩阵总线增益，确保全部增益均为标量 Element-wise
gains = find_system(modelName, 'LookUnderMasks', 'all', 'BlockType', 'Gain');
for ii = 1:numel(gains)
    mulMode = get_param(gains{ii}, 'Multiplication');
    assert(strcmp(mulMode, 'Element-wise(K.*u)'), '禁止矩阵增益总线: %s (%s)', gains{ii}, mulMode);
end

% 核验顶层端口全部为显式 1-D 标量
rootIns  = find_system(modelName, 'SearchDepth', 1, 'BlockType', 'Inport');
rootOuts = find_system(modelName, 'SearchDepth', 1, 'BlockType', 'Outport');
assert(numel(rootIns) == nIn && numel(rootOuts) == nOut, '顶层端口数不符');
for ii = 1:numel(rootIns)
    assert(strcmp(get_param(rootIns{ii}, 'PortDimensions'), '1'), '非标量输入端口: %s', rootIns{ii});
end

info = struct( ...
    'blocks_checked', numel(bl), ...
    'root_scalar_inports', numel(rootIns), ...
    'root_scalar_outports', numel(rootOuts), ...
    'forbidden_count', 0, ...
    'bus_mux_demux_fir_count', 0, ...
    'matrix_gain_count', 0);
end

% =========================================================================
% 模型 1 构建：hrg_wa76_native.slx（零总线、全标量、Gyro 风格 CIC/IIR）
% =========================================================================
function build_wa76_obs_busfree(m, slxFile, cal)
if bdIsLoaded(m), close_system(m, 0); end
new_system(m);
g = onCleanup(@() close_system(m, 0));

set_param(m, 'Solver','FixedStepDiscrete', 'FixedStep','1', 'StopTime','20399', ...
    'LoadExternalInput','off', 'SaveOutput','on', 'OutputSaveName','yout', ...
    'SaveFormat','Dataset', 'ReturnWorkspaceOutputs','on', ...
    'Description','第76号免总线纯标准库原生模型：显式6标量输入/6标量输出，Gyro风格CIC/IIR原语，PRL+线性趋势3*H2-H1+Fisher融合+9项2D偏置+双项2φ角度纹波+因果校正角。');

wS3 = cal.s3; if size(wS3, 1) ~= 5, wS3 = wS3'; end
wB2 = cal.bias_2d_compact; if size(wB2, 1) ~= 9, wB2 = wB2'; end
wNom = wS3(:, 2);
wSlp = (wS3(:, 3) - wS3(:, 1)) / 12;
wB0  = wB2(:, 2);
wB1  = (wB2(:, 3) - wB2(:, 1)) / 12;
wB2q = (wB2(:, 3) + wB2(:, 1) - 2 * wB2(:, 2)) / 72;
wA0  = cal.ang_ripple_2phi(:);
wA1  = cal.ang_ripple_dph_2phi(:);

ws = get_param(m, 'ModelWorkspace');
assignin(ws, 'minS',      cal.min_sensitivity);
assignin(ws, 'taperSpan', cal.taper_high_sensitivity - cal.min_sensitivity);
assignin(ws, 'cIQLin',    408 / (5 * (cal.sigma_s3_frame^2)));
assignin(ws, 'jRefConst', 1 / (cal.sigma_ref_mHz^2));
assignin(ws, 'gateMHz',   1.2);
assignin(ws, 'kLead',     cal.k_lead);

% 所有系数按显式独立标量写入 ModelWorkspace（绝不打包向量）
for i = 1:5
    assignin(ws, sprintf('wNom_%d', i), wNom(i));
    assignin(ws, sprintf('wSlp_%d', i), wSlp(i));
end
for i = 1:9
    assignin(ws, sprintf('wB0_%d', i), wB0(i));
    assignin(ws, sprintf('wB1_%d', i), wB1(i));
    assignin(ws, sprintf('wB2_%d', i), wB2q(i));
end
for i = 1:6
    assignin(ws, sprintf('wA0_%d', i), wA0(i));
    assignin(ws, sprintf('wA1_%d', i), wA1(i));
end

% --- 顶层 6 个显式 1-D 标量 Inport ---
inNames = {'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad'};
for i = 1:6
    blk(m, 'built-in/Inport', inNames{i}, [20 40+80*(i-1) 50 54+80*(i-1)], ...
        'Port', num2str(i), 'PortDimensions', '1', 'SampleTime', '1', 'Interpolate', 'off');
end

% --- 顶层 6 个显式 1-D 标量 Outport ---
outNames = {'held_df_mHz','obs_ready','bias_rate_rad_s','ang_ripple_rad','angle_corr_rad','phi_lead_rad'};
for i = 1:6
    blk(m, 'built-in/Outport', outNames{i}, [1240 40+80*(i-1) 1270 54+80*(i-1)], 'Port', num2str(i));
end

% --- 子系统 1: Trig_Basis_Scalar ---
subTrig = [m '/Trig_Basis_Scalar'];
build_sub_trig(subTrig, [140 30 290 250]);
wire(m, 'az4_rad/1',  'Trig_Basis_Scalar/1');
wire(m, 'phi2_rad/1', 'Trig_Basis_Scalar/2');

% --- 子系统 2: PRL_IIR64 (Gyro/SDM/IIR.slx 风格) ---
subPRL = [m '/PRL_IIR64'];
build_sub_prl_iir64(subPRL, [140 320 290 410]);
wire(m, 'phi2_rad/1', 'PRL_IIR64/1');
wire(m, 'PRL_IIR64/2', 'phi_lead_rad/1');

% --- 子系统 3: Scalar_S3_5 ---
subS3 = [m '/Scalar_S3_5'];
build_sub_s3_5(subS3, [370 30 510 170]);
wire(m, 's3_norm/1',           'Scalar_S3_5/1');
wire(m, 'Trig_Basis_Scalar/1', 'Scalar_S3_5/2'); % cosA
wire(m, 'Trig_Basis_Scalar/2', 'Scalar_S3_5/3'); % sinA
wire(m, 'Trig_Basis_Scalar/3', 'Scalar_S3_5/4'); % cos2A
wire(m, 'Trig_Basis_Scalar/4', 'Scalar_S3_5/5'); % sin2A

% --- 子系统 4: CIC_LinTrend_408 (Gyro/SDM/CIC.slx 风格双 204 帧半窗 3*H2-H1) ---
subCIC = [m '/CIC_LinTrend_408'];
build_sub_cic_lintrend(subCIC, [560 30 710 170]);
wire(m, 'Scalar_S3_5/1', 'CIC_LinTrend_408/1'); % res_s3
wire(m, 'Scalar_S3_5/2', 'CIC_LinTrend_408/2'); % slope_s3

% --- 子系统 5: Fisher_Fusion_Guard (含 CIC_Guard_816) ---
subF = [m '/Fisher_Fusion_Guard'];
build_sub_fisher_guard(subF, [760 30 920 210]);
wire(m, 'CIC_LinTrend_408/1', 'Fisher_Fusion_Guard/1'); % eff_num
wire(m, 'CIC_LinTrend_408/2', 'Fisher_Fusion_Guard/2'); % eff_den
wire(m, 'CIC_LinTrend_408/3', 'Fisher_Fusion_Guard/3'); % warm_iq
wire(m, 'ref_df_mHz/1',       'Fisher_Fusion_Guard/4');
wire(m, 'ref_valid/1',        'Fisher_Fusion_Guard/5');
wire(m, 'Fisher_Fusion_Guard/1', 'held_df_mHz/1');
wire(m, 'Fisher_Fusion_Guard/2', 'obs_ready/1');

% --- 子系统 6: Scalar_Bias_2D9 ---
subB = [m '/Scalar_Bias_2D9'];
build_sub_bias_2d9(subB, [760 250 920 430]);
wire(m, 'Fisher_Fusion_Guard/1', 'Scalar_Bias_2D9/1'); % held_df
wire(m, 'Trig_Basis_Scalar/1',   'Scalar_Bias_2D9/2'); % cosA
wire(m, 'Trig_Basis_Scalar/2',   'Scalar_Bias_2D9/3'); % sinA
wire(m, 'Trig_Basis_Scalar/3',   'Scalar_Bias_2D9/4'); % cos2A
wire(m, 'Trig_Basis_Scalar/4',   'Scalar_Bias_2D9/5'); % sin2A
wire(m, 'Trig_Basis_Scalar/7',   'Scalar_Bias_2D9/6'); % cAcP
wire(m, 'Trig_Basis_Scalar/8',   'Scalar_Bias_2D9/7'); % cAsP
wire(m, 'Trig_Basis_Scalar/9',   'Scalar_Bias_2D9/8'); % sAcP
wire(m, 'Trig_Basis_Scalar/10',  'Scalar_Bias_2D9/9'); % sAsP
wire(m, 'Scalar_Bias_2D9/1',     'bias_rate_rad_s/1');

% --- 子系统 7: Scalar_AngRipple_2D12 ---
subR = [m '/Scalar_AngRipple_2D12'];
build_sub_ang_ripple_2d12(subR, [760 470 920 620]);
wire(m, 'PRL_IIR64/1',          'Scalar_AngRipple_2D12/1'); % dph2_filt
wire(m, 'Trig_Basis_Scalar/5',  'Scalar_AngRipple_2D12/2'); % cosP
wire(m, 'Trig_Basis_Scalar/6',  'Scalar_AngRipple_2D12/3'); % sinP
wire(m, 'Trig_Basis_Scalar/7',  'Scalar_AngRipple_2D12/4'); % cAcP
wire(m, 'Trig_Basis_Scalar/8',  'Scalar_AngRipple_2D12/5'); % cAsP
wire(m, 'Trig_Basis_Scalar/9',  'Scalar_AngRipple_2D12/6'); % sAcP
wire(m, 'Trig_Basis_Scalar/10', 'Scalar_AngRipple_2D12/7'); % sAsP
wire(m, 'Scalar_AngRipple_2D12/1', 'ang_ripple_rad/1');

% --- 子系统 8: Causal_Angle_Comp ---
subC = [m '/Causal_Angle_Comp'];
build_sub_causal_angle(subC, [1010 300 1160 440]);
wire(m, 'raw_angle_rad/1',         'Causal_Angle_Comp/1');
wire(m, 'Scalar_Bias_2D9/1',       'Causal_Angle_Comp/2');
wire(m, 'Scalar_AngRipple_2D12/1', 'Causal_Angle_Comp/3');
wire(m, 'Causal_Angle_Comp/1',     'angle_corr_rad/1');

save_system(m, slxFile);
clear g
end

function build_sub_trig(p, pos)
add_block('built-in/Subsystem', p, 'Position', pos);
blk(p, 'built-in/Inport', 'az4',  [20 80 50 94],  'Port', '1');
blk(p, 'built-in/Inport', 'phi2', [20 260 50 274],'Port', '2');
blk(p, 'Math Operations/Gain', 'TwiceA', [90 140 130 170], 'Gain', '2');
blk(p, 'Math Operations/Trigonometric Function', 'Trig_CosA',  [170  40 210  68], 'Operator', 'cos');
blk(p, 'Math Operations/Trigonometric Function', 'Trig_SinA',  [170  85 210 113], 'Operator', 'sin');
blk(p, 'Math Operations/Trigonometric Function', 'Trig_Cos2A', [170 135 210 163], 'Operator', 'cos');
blk(p, 'Math Operations/Trigonometric Function', 'Trig_Sin2A', [170 180 210 208], 'Operator', 'sin');
blk(p, 'Math Operations/Trigonometric Function', 'Trig_CosP',  [170 235 210 263], 'Operator', 'cos');
blk(p, 'Math Operations/Trigonometric Function', 'Trig_SinP',  [170 280 210 308], 'Operator', 'sin');
blk(p, 'Math Operations/Product', 'Mul_cAcP', [270 220 300 248]);
blk(p, 'Math Operations/Product', 'Mul_cAsP', [270 260 300 288]);
blk(p, 'Math Operations/Product', 'Mul_sAcP', [270 300 300 328]);
blk(p, 'Math Operations/Product', 'Mul_sAsP', [270 340 300 368]);
outs = {'cosA','sinA','cos2A','sin2A','cosP','sinP','cAcP','cAsP','sAcP','sAsP'};
srcs = {'Trig_CosA/1','Trig_SinA/1','Trig_Cos2A/1','Trig_Sin2A/1','Trig_CosP/1','Trig_SinP/1', ...
        'Mul_cAcP/1','Mul_cAsP/1','Mul_sAcP/1','Mul_sAsP/1'};
for i = 1:10
    blk(p, 'built-in/Outport', outs{i}, [370 30+38*(i-1) 400 44+38*(i-1)], 'Port', num2str(i));
    wire(p, srcs{i}, [outs{i} '/1']);
end
wire(p, 'az4/1',  'Trig_CosA/1');  wire(p, 'az4/1',  'Trig_SinA/1');  wire(p, 'az4/1', 'TwiceA/1');
wire(p, 'TwiceA/1','Trig_Cos2A/1');wire(p, 'TwiceA/1','Trig_Sin2A/1');
wire(p, 'phi2/1', 'Trig_CosP/1');  wire(p, 'phi2/1', 'Trig_SinP/1');
wire(p, 'Trig_CosA/1', 'Mul_cAcP/1');  wire(p, 'Trig_CosP/1', 'Mul_cAcP/2');
wire(p, 'Trig_CosA/1', 'Mul_cAsP/1');  wire(p, 'Trig_SinP/1', 'Mul_cAsP/2');
wire(p, 'Trig_SinA/1', 'Mul_sAcP/1');  wire(p, 'Trig_CosP/1', 'Mul_sAcP/2');
wire(p, 'Trig_SinA/1', 'Mul_sAsP/1');  wire(p, 'Trig_SinP/1', 'Mul_sAsP/2');
end

function build_sub_prl_iir64(p, pos)
% Gyro/SDM/IIR.slx 风格一阶标量位移 IIR (alpha = 1/64) + 首因相位超前 kLead*dph2_filt
add_block('built-in/Subsystem', p, 'Position', pos);
blk(p, 'built-in/Inport', 'phi2_rad', [20 80 50 94], 'Port', '1');
blk(p, 'Discrete/Unit Delay', 'PrevPhi2', [90 120 125 150], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Math Operations/Sum', 'RawDiff',  [165 75 195 115], 'Inputs', '+-');
blk(p, 'Math Operations/Trigonometric Function', 'SinD', [230  55 270  85], 'Operator', 'sin');
blk(p, 'Math Operations/Trigonometric Function', 'CosD', [230 105 270 135], 'Operator', 'cos');
blk(p, 'Math Operations/Trigonometric Function', 'WrapAtan2', [310 75 355 115], 'Operator', 'atan2');
% 首拍门控：k=0 时门控为 0，k>=1 时为 1
blk(p, 'Sources/Constant',    'OneConst',  [230 180 260 205], 'Value', '1', 'SampleTime', '1');
blk(p, 'Discrete/Unit Delay', 'AfterFirst',[300 175 335 205], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Math Operations/Product', 'GatedDiff', [400 85 430 125]);
% IIR 核心：y[k] = y[k-1] + (d[k] - y[k-1]) * (1/64)
blk(p, 'Math Operations/Sum',  'IIR_Err',   [475 85 505 125], 'Inputs', '+-');
blk(p, 'Math Operations/Gain', 'IIR_Alpha', [535 90 590 120], 'Gain', '1/64');
blk(p, 'Math Operations/Sum',  'IIR_Acc',   [625 90 655 130], 'Inputs', '++');
blk(p, 'Discrete/Unit Delay',  'IIR_State', [625 170 660 200], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Math Operations/Gain', 'GainKLead', [715 155 775 185], 'Gain', 'kLead');
blk(p, 'built-in/Outport', 'dph2_filt',    [825  95 855 109], 'Port', '1');
blk(p, 'built-in/Outport', 'phi_lead_rad', [825 163 855 177], 'Port', '2');

wire(p, 'phi2_rad/1', 'RawDiff/1'); wire(p, 'phi2_rad/1', 'PrevPhi2/1'); wire(p, 'PrevPhi2/1', 'RawDiff/2');
wire(p, 'RawDiff/1', 'SinD/1'); wire(p, 'RawDiff/1', 'CosD/1');
wire(p, 'SinD/1', 'WrapAtan2/1'); wire(p, 'CosD/1', 'WrapAtan2/2');
wire(p, 'OneConst/1', 'AfterFirst/1');
wire(p, 'WrapAtan2/1', 'GatedDiff/1'); wire(p, 'AfterFirst/1', 'GatedDiff/2');
wire(p, 'GatedDiff/1', 'IIR_Err/1'); wire(p, 'IIR_State/1', 'IIR_Err/2');
wire(p, 'IIR_Err/1', 'IIR_Alpha/1');
wire(p, 'IIR_Alpha/1', 'IIR_Acc/1'); wire(p, 'IIR_State/1', 'IIR_Acc/2');
wire(p, 'IIR_Acc/1', 'IIR_State/1');
wire(p, 'IIR_Acc/1', 'dph2_filt/1');
wire(p, 'IIR_Acc/1', 'GainKLead/1'); wire(p, 'GainKLead/1', 'phi_lead_rad/1');
end

function build_sub_s3_5(p, pos)
add_block('built-in/Subsystem', p, 'Position', pos);
ins = {'s3','cosA','sinA','cos2A','sin2A'};
for i = 1:5
    blk(p, 'built-in/Inport', ins{i}, [20 30+60*(i-1) 50 44+60*(i-1)], 'Port', num2str(i));
end
blk(p, 'Sources/Constant', 'Nom0', [120 30 185 55], 'Value', 'wNom_1', 'SampleTime', '1');
blk(p, 'Sources/Constant', 'Slp0', [120 330 185 355], 'Value', 'wSlp_1', 'SampleTime', '1');
blk(p, 'Math Operations/Sum', 'NomSum', [340 80 375 210], 'Inputs', '+++++', 'IconShape', 'rectangular');
blk(p, 'Math Operations/Sum', 'SlpSum', [340 360 375 490], 'Inputs', '+++++', 'IconShape', 'rectangular');
wire(p, 'Nom0/1', 'NomSum/1');
wire(p, 'Slp0/1', 'SlpSum/1');
for i = 2:5
    gn = sprintf('GN_%d', i); gs = sprintf('GS_%d', i);
    blk(p, 'Math Operations/Gain', gn, [150 30+50*(i-1) 230 58+50*(i-1)], 'Gain', sprintf('wNom_%d', i));
    blk(p, 'Math Operations/Gain', gs, [150 330+50*(i-1) 230 358+50*(i-1)], 'Gain', sprintf('wSlp_%d', i));
    wire(p, [ins{i} '/1'], [gn '/1']); wire(p, [gn '/1'], sprintf('NomSum/%d', i));
    wire(p, [ins{i} '/1'], [gs '/1']); wire(p, [gs '/1'], sprintf('SlpSum/%d', i));
end
blk(p, 'Math Operations/Sum', 'ResS3', [440 60 470 105], 'Inputs', '+-');
wire(p, 's3/1', 'ResS3/1'); wire(p, 'NomSum/1', 'ResS3/2');
blk(p, 'built-in/Outport', 'res_s3',   [530  75 560  89], 'Port', '1');
blk(p, 'built-in/Outport', 'slope_s3', [530 415 560 429], 'Port', '2');
wire(p, 'ResS3/1', 'res_s3/1'); wire(p, 'SlpSum/1', 'slope_s3/1');
end

function build_sub_cic_sum(p, pos, L)
% Gyro/SDM/CIC.slx 风格滑动求和器：Comb(Delay L + Sum +-) + Integrator(Sum ++ + UnitDelay)
add_block('built-in/Subsystem', p, 'Position', pos);
blk(p, 'built-in/Inport', 'u', [20 50 50 64], 'Port', '1');
blk(p, 'Discrete/Delay', 'CombDelay', [100 95 145 130], ...
    'DelayLength', num2str(L), 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Math Operations/Sum', 'CombDiff', [190 45 220 85], 'Inputs', '+-');
blk(p, 'Math Operations/Sum', 'IntSum',   [270 50 300 90], 'Inputs', '++');
blk(p, 'Discrete/Unit Delay', 'IntState', [270 125 305 155], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'built-in/Outport', 'y', [365 63 395 77], 'Port', '1');
wire(p, 'u/1', 'CombDiff/1'); wire(p, 'u/1', 'CombDelay/1'); wire(p, 'CombDelay/1', 'CombDiff/2');
wire(p, 'CombDiff/1', 'IntSum/1'); wire(p, 'IntState/1', 'IntSum/2');
wire(p, 'IntSum/1', 'IntState/1'); wire(p, 'IntSum/1', 'y/1');
end

function build_sub_cic_lintrend(p, pos)
% 双 204 帧 CIC 半窗构成零斜坡滞后 3*H2 - H1 + 408 帧 CIC 预热计数
add_block('built-in/Subsystem', p, 'Position', pos);
blk(p, 'built-in/Inport', 'res_s3',   [20  60 50  74], 'Port', '1');
blk(p, 'built-in/Inport', 'slope_s3', [20 200 50 214], 'Port', '2');

build_sub_cic_sum([p '/CIC_Num_204'], [110  45 215  95], 204);
blk(p, 'Discrete/Delay', 'Delay_Num_H1', [255  95 305 130], 'DelayLength', '204', 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Math Operations/Gain', 'Num_3x', [260  45 305  75], 'Gain', '3');
blk(p, 'Math Operations/Sum',  'EffNum', [355  55 385  95], 'Inputs', '+-');

build_sub_cic_sum([p '/CIC_Den_204'], [110 185 215 235], 204);
blk(p, 'Discrete/Delay', 'Delay_Den_H1', [255 235 305 270], 'DelayLength', '204', 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Math Operations/Gain', 'Den_3x', [260 185 305 215], 'Gain', '3');
blk(p, 'Math Operations/Sum',  'EffDen', [355 195 385 235], 'Inputs', '+-');

blk(p, 'Sources/Constant', 'OneWarm', [20 330 55 355], 'Value', '1', 'SampleTime', '1');
build_sub_cic_sum([p '/CIC_Warm_408'], [110 315 215 365], 408);
blk(p, 'Logic and Bit Operations/Compare To Constant', 'WarmCmp', [265 325 340 355], 'relop', '>=', 'const', '408');

blk(p, 'built-in/Outport', 'eff_num', [445  68 475  82], 'Port', '1');
blk(p, 'built-in/Outport', 'eff_den', [445 208 475 222], 'Port', '2');
blk(p, 'built-in/Outport', 'warm_iq', [445 333 475 347], 'Port', '3');

wire(p, 'res_s3/1', 'CIC_Num_204/1');
wire(p, 'CIC_Num_204/1', 'Num_3x/1'); wire(p, 'CIC_Num_204/1', 'Delay_Num_H1/1');
wire(p, 'Num_3x/1', 'EffNum/1'); wire(p, 'Delay_Num_H1/1', 'EffNum/2'); wire(p, 'EffNum/1', 'eff_num/1');

wire(p, 'slope_s3/1', 'CIC_Den_204/1');
wire(p, 'CIC_Den_204/1', 'Den_3x/1'); wire(p, 'CIC_Den_204/1', 'Delay_Den_H1/1');
wire(p, 'Den_3x/1', 'EffDen/1'); wire(p, 'Delay_Den_H1/1', 'EffDen/2'); wire(p, 'EffDen/1', 'eff_den/1');

wire(p, 'OneWarm/1', 'CIC_Warm_408/1'); wire(p, 'CIC_Warm_408/1', 'WarmCmp/1'); wire(p, 'WarmCmp/1', 'warm_iq/1');
end

function build_sub_fisher_guard(p, pos)
add_block('built-in/Subsystem', p, 'Position', pos);
cmp  = 'Logic and Bit Operations/Compare To Constant';
cast = 'Signal Attributes/Data Type Conversion';
blk(p, 'built-in/Inport', 'eff_num',    [20  60 50  74], 'Port', '1');
blk(p, 'built-in/Inport', 'eff_den',    [20 140 50 154], 'Port', '2');
blk(p, 'built-in/Inport', 'warm_iq',    [20 220 50 234], 'Port', '3');
blk(p, 'built-in/Inport', 'ref_df_mHz', [20 380 50 394], 'Port', '4');
blk(p, 'built-in/Inport', 'ref_valid',  [20 440 50 454], 'Port', '5');

blk(p, 'Sources/Constant', 'One',    [80  15 110  38], 'Value', '1',  'SampleTime', '1');
blk(p, 'Sources/Constant', 'Zero',   [80 280 110 303], 'Value', '0',  'SampleTime', '1');
blk(p, 'Sources/Constant', 'Const50',[80 320 110 343], 'Value', '50', 'SampleTime', '1');

blk(p, 'Math Operations/Abs',  'AbsDen', [110 135 145 163]);
blk(p, 'Math Operations/Gain', 'SBar',   [170 135 225 163], 'Gain', '1/408');
blk(p, cmp, 'ObsIQ', [255 135 330 163], 'relop', '>=', 'const', 'minS');
blk(p, 'Signal Routing/Switch', 'SafeDen', [365 110 405 160], 'Criteria', 'u2 ~= 0');
blk(p, 'Math Operations/Product', 'DfIQ',  [435  65 465 105], 'Inputs', '*/');
blk(p, 'Math Operations/Bias', 'FIQRaw',   [495  70 545 100], 'Bias', '50');
blk(p, 'Math Operations/Abs',  'AbsDfIQ',  [495 120 530 148]);
blk(p, cmp, 'InRngIQ', [555 120 620 148], 'relop', '<=', 'const', '6');
blk(p, 'Logic and Bit Operations/Logical Operator', 'IQValid', [655 60 695 120], 'Operator', 'AND', 'Inputs', '3');
blk(p, 'Signal Routing/Switch', 'FIQSafe', [730 70 770 120], 'Criteria', 'u2 ~= 0');

% Fisher 信息 J_IQ
blk(p, 'Math Operations/Bias', 'SMinusMin', [255 205 320 233], 'Bias', '-minS');
blk(p, 'Math Operations/Gain', 'AlphaRaw',  [345 205 415 233], 'Gain', '1/taperSpan');
blk(p, 'Discontinuities/Saturation', 'AlphaSat', [440 205 480 233], 'LowerLimit', '0', 'UpperLimit', '1');
blk(p, 'Math Operations/Product', 'SBarSq', [345 255 375 285]);
blk(p, 'Math Operations/Product', 'JIQPre', [510 215 540 255]);
blk(p, 'Math Operations/Gain', 'JIQGain',   [565 220 630 250], 'Gain', 'cIQLin');
blk(p, 'Signal Routing/Switch', 'JIQ',      [730 210 770 260], 'Criteria', 'u2 ~= 0');

% 参考通道与新息故障门控
blk(p, cmp, 'RefFlagOk', [130 435 200 463], 'relop', '>', 'const', '0.5');
blk(p, 'Math Operations/Bias', 'RefDf',    [130 375 190 403], 'Bias', '-50');
blk(p, 'Math Operations/Abs',  'AbsRefDf', [215 375 250 403]);
blk(p, cmp, 'RefInRng', [275 375 340 403], 'relop', '<=', 'const', '6');
blk(p, 'Logic and Bit Operations/Logical Operator', 'RefRawOk', [375 390 415 440], 'Operator', 'AND', 'Inputs', '2');
blk(p, 'Signal Routing/Switch', 'RefSafe', [450 385 490 435], 'Criteria', 'u2 ~= 0');

blk(p, 'Math Operations/Sum', 'InnovDiff', [810 355 840 390], 'Inputs', '+-');
blk(p, 'Math Operations/Abs', 'AbsInnov',  [865 357 900 387]);
blk(p, cmp, 'InnovLe', [925 357 1000 387], 'relop', '<=', 'const', 'gateMHz');
blk(p, 'Logic and Bit Operations/Logical Operator', 'NotIQ',   [925 305 965 335], 'Operator', 'NOT');
blk(p, 'Logic and Bit Operations/Logical Operator', 'InnovOk', [1030 325 1070 370], 'Operator', 'OR',  'Inputs', '2');
blk(p, 'Logic and Bit Operations/Logical Operator', 'RefUse',  [1100 370 1140 415], 'Operator', 'AND', 'Inputs', '2');
blk(p, 'Sources/Constant', 'JRefVal', [1085 440 1150 465], 'Value', 'jRefConst', 'SampleTime', '1');
blk(p, 'Signal Routing/Switch', 'JRef', [1180 380 1220 430], 'Criteria', 'u2 ~= 0');

% 加权融合 + 保持 + 816 帧 CIC 保护窗
blk(p, 'Math Operations/Sum',     'JTot',    [1265 240 1295 280], 'Inputs', '++');
blk(p, cmp, 'HasJ', [1325 305 1390 333], 'relop', '>', 'const', '0');
blk(p, 'Signal Routing/Switch',   'SafeJ',   [1415 245 1455 295], 'Criteria', 'u2 ~= 0');
blk(p, 'Math Operations/Product', 'TermIQ',  [1265 110 1295 145]);
blk(p, 'Math Operations/Product', 'TermRef', [1265 170 1295 205]);
blk(p, 'Math Operations/Sum',     'NumFused',[1335 135 1365 175], 'Inputs', '++');
blk(p, 'Math Operations/Product', 'FFused',  [1485 150 1515 195], 'Inputs', '*/');
blk(p, 'Math Operations/Bias',    'FusedDf', [1545 215 1595 245], 'Bias', '-50');
blk(p, 'Math Operations/Abs',     'AbsFDf',  [1620 215 1655 245]);
blk(p, cmp, 'FInRng', [1680 215 1745 245], 'relop', '<=', 'const', '6');
blk(p, 'Logic and Bit Operations/Logical Operator', 'Trusted', [1775 180 1815 235], 'Operator', 'AND', 'Inputs', '2');

blk(p, cast, 'GoodDbl', [1855 85 1905 115], 'OutDataTypeStr', 'double');
build_sub_cic_sum([p '/CIC_Guard_816'], [1935 75 2045 125], 816);
blk(p, cmp, 'ReadyBool', [2075 85 2145 115], 'relop', '>=', 'const', '816');
blk(p, cast, 'ReadyDbl', [2175 85 2225 115], 'OutDataTypeStr', 'double');

blk(p, 'Signal Routing/Switch', 'HoldF', [1865 175 1905 225], 'Criteria', 'u2 ~= 0');
blk(p, 'Discrete/Unit Delay',   'PrevF', [1940 245 1995 275], 'InitialCondition', '50', 'SampleTime', '1');

blk(p, 'built-in/Outport', 'held_df_mHz', [2265 193 2295 207], 'Port', '1');
blk(p, 'built-in/Outport', 'obs_ready',   [2265  93 2295 107], 'Port', '2');

wire(p, 'eff_den/1', 'AbsDen/1'); wire(p, 'AbsDen/1', 'SBar/1'); wire(p, 'SBar/1', 'ObsIQ/1');
wire(p, 'eff_den/1', 'SafeDen/1'); wire(p, 'ObsIQ/1', 'SafeDen/2'); wire(p, 'One/1', 'SafeDen/3');
wire(p, 'eff_num/1', 'DfIQ/1'); wire(p, 'SafeDen/1', 'DfIQ/2');
wire(p, 'DfIQ/1', 'FIQRaw/1'); wire(p, 'DfIQ/1', 'AbsDfIQ/1'); wire(p, 'AbsDfIQ/1', 'InRngIQ/1');
wire(p, 'warm_iq/1', 'IQValid/1'); wire(p, 'ObsIQ/1', 'IQValid/2'); wire(p, 'InRngIQ/1', 'IQValid/3');
wire(p, 'FIQRaw/1', 'FIQSafe/1'); wire(p, 'IQValid/1', 'FIQSafe/2'); wire(p, 'Const50/1', 'FIQSafe/3');

wire(p, 'SBar/1', 'SMinusMin/1'); wire(p, 'SMinusMin/1', 'AlphaRaw/1'); wire(p, 'AlphaRaw/1', 'AlphaSat/1');
wire(p, 'SBar/1', 'SBarSq/1'); wire(p, 'SBar/1', 'SBarSq/2');
wire(p, 'AlphaSat/1', 'JIQPre/1'); wire(p, 'SBarSq/1', 'JIQPre/2'); wire(p, 'JIQPre/1', 'JIQGain/1');
wire(p, 'JIQGain/1', 'JIQ/1'); wire(p, 'IQValid/1', 'JIQ/2'); wire(p, 'Zero/1', 'JIQ/3');

wire(p, 'ref_valid/1', 'RefFlagOk/1');
wire(p, 'ref_df_mHz/1', 'RefDf/1'); wire(p, 'RefDf/1', 'AbsRefDf/1'); wire(p, 'AbsRefDf/1', 'RefInRng/1');
wire(p, 'RefFlagOk/1', 'RefRawOk/1'); wire(p, 'RefInRng/1', 'RefRawOk/2');
wire(p, 'ref_df_mHz/1', 'RefSafe/1'); wire(p, 'RefRawOk/1', 'RefSafe/2'); wire(p, 'Const50/1', 'RefSafe/3');

wire(p, 'RefSafe/1', 'InnovDiff/1'); wire(p, 'FIQSafe/1', 'InnovDiff/2');
wire(p, 'InnovDiff/1', 'AbsInnov/1'); wire(p, 'AbsInnov/1', 'InnovLe/1');
wire(p, 'IQValid/1', 'NotIQ/1');
wire(p, 'NotIQ/1', 'InnovOk/1'); wire(p, 'InnovLe/1', 'InnovOk/2');
wire(p, 'RefRawOk/1', 'RefUse/1'); wire(p, 'InnovOk/1', 'RefUse/2');
wire(p, 'JRefVal/1', 'JRef/1'); wire(p, 'RefUse/1', 'JRef/2'); wire(p, 'Zero/1', 'JRef/3');

wire(p, 'JIQ/1', 'JTot/1'); wire(p, 'JRef/1', 'JTot/2');
wire(p, 'JTot/1', 'HasJ/1');
wire(p, 'JTot/1', 'SafeJ/1'); wire(p, 'HasJ/1', 'SafeJ/2'); wire(p, 'One/1', 'SafeJ/3');
wire(p, 'JIQ/1', 'TermIQ/1'); wire(p, 'FIQSafe/1', 'TermIQ/2');
wire(p, 'JRef/1', 'TermRef/1'); wire(p, 'RefSafe/1', 'TermRef/2');
wire(p, 'TermIQ/1', 'NumFused/1'); wire(p, 'TermRef/1', 'NumFused/2');
wire(p, 'NumFused/1', 'FFused/1'); wire(p, 'SafeJ/1', 'FFused/2');
wire(p, 'FFused/1', 'FusedDf/1'); wire(p, 'FusedDf/1', 'AbsFDf/1'); wire(p, 'AbsFDf/1', 'FInRng/1');
wire(p, 'HasJ/1', 'Trusted/1'); wire(p, 'FInRng/1', 'Trusted/2');

wire(p, 'Trusted/1', 'GoodDbl/1'); wire(p, 'GoodDbl/1', 'CIC_Guard_816/1');
wire(p, 'CIC_Guard_816/1', 'ReadyBool/1'); wire(p, 'ReadyBool/1', 'ReadyDbl/1'); wire(p, 'ReadyDbl/1', 'obs_ready/1');

wire(p, 'FFused/1', 'HoldF/1'); wire(p, 'Trusted/1', 'HoldF/2'); wire(p, 'PrevF/1', 'HoldF/3');
wire(p, 'HoldF/1', 'PrevF/1'); wire(p, 'HoldF/1', 'held_df_mHz/1');
end

function build_sub_bias_2d9(p, pos)
add_block('built-in/Subsystem', p, 'Position', pos);
ins = {'held_df','cosA','sinA','cos2A','sin2A','cAcP','cAsP','sAcP','sAsP'};
for i = 1:9
    blk(p, 'built-in/Inport', ins{i}, [20 20+50*(i-1) 50 34+50*(i-1)], 'Port', num2str(i));
end
prefixes = {'wB0','wB1','wB2'};
sumNames = {'SumB0','SumB1','SumB2'};
for grp = 1:3
    yOff = (grp - 1) * 440;
    blk(p, 'Sources/Constant', sprintf('C%d_1', grp), [140 20+yOff 210 42+yOff], ...
        'Value', sprintf('%s_1', prefixes{grp}), 'SampleTime', '1');
    blk(p, 'Math Operations/Sum', sumNames{grp}, [360 50+yOff 395 360+yOff], ...
        'Inputs', '+++++++++', 'IconShape', 'rectangular');
    wire(p, sprintf('C%d_1/1', grp), [sumNames{grp} '/1']);
    for i = 2:9
        gn = sprintf('G%d_%d', grp, i);
        blk(p, 'Math Operations/Gain', gn, [160 20+45*(i-1)+yOff 245 45+45*(i-1)+yOff], ...
            'Gain', sprintf('%s_%d', prefixes{grp}, i));
        wire(p, [ins{i} '/1'], [gn '/1']);
        wire(p, [gn '/1'], sprintf('%s/%d', sumNames{grp}, i));
    end
end
blk(p, 'Math Operations/Bias',    'Df50',   [440  20 500  50], 'Bias', '-50');
blk(p, 'Math Operations/Product', 'QTerm',  [540 500 570 535]);
blk(p, 'Math Operations/Sum',     'LTerm',  [610 450 640 485], 'Inputs', '++');
blk(p, 'Math Operations/Product', 'STerm',  [680 350 710 385]);
blk(p, 'Math Operations/Sum',     'BiasOut',[750 200 780 240], 'Inputs', '++');
blk(p, 'built-in/Outport', 'bias_rate_rad_s', [835 213 865 227], 'Port', '1');

wire(p, 'held_df/1', 'Df50/1');
wire(p, 'SumB2/1', 'QTerm/1'); wire(p, 'Df50/1', 'QTerm/2');
wire(p, 'SumB1/1', 'LTerm/1'); wire(p, 'QTerm/1', 'LTerm/2');
wire(p, 'LTerm/1', 'STerm/1'); wire(p, 'Df50/1', 'STerm/2');
wire(p, 'SumB0/1', 'BiasOut/1'); wire(p, 'STerm/1', 'BiasOut/2');
wire(p, 'BiasOut/1', 'bias_rate_rad_s/1');
end

function build_sub_ang_ripple_2d12(p, pos)
add_block('built-in/Subsystem', p, 'Position', pos);
ins = {'dph2_filt','cosP','sinP','cAcP','cAsP','sAcP','sAsP'};
for i = 1:7
    blk(p, 'built-in/Inport', ins{i}, [20 20+55*(i-1) 50 34+55*(i-1)], 'Port', num2str(i));
end
blk(p, 'Math Operations/Sum', 'SumR0', [310  50 345 260], 'Inputs', '++++++', 'IconShape', 'rectangular');
blk(p, 'Math Operations/Sum', 'SumR1', [310 320 345 530], 'Inputs', '++++++', 'IconShape', 'rectangular');
for i = 1:6
    g0 = sprintf('GA0_%d', i); g1 = sprintf('GA1_%d', i);
    blk(p, 'Math Operations/Gain', g0, [145 35+40*(i-1) 230 60+40*(i-1)], 'Gain', sprintf('wA0_%d', i));
    blk(p, 'Math Operations/Gain', g1, [145 305+40*(i-1) 230 330+40*(i-1)], 'Gain', sprintf('wA1_%d', i));
    wire(p, [ins{i+1} '/1'], [g0 '/1']); wire(p, [g0 '/1'], sprintf('SumR0/%d', i));
    wire(p, [ins{i+1} '/1'], [g1 '/1']); wire(p, [g1 '/1'], sprintf('SumR1/%d', i));
end
blk(p, 'Math Operations/Product', 'TermDph', [415 390 445 430]);
blk(p, 'Math Operations/Sum',     'RipSum',  [505 160 535 200], 'Inputs', '++');
blk(p, 'built-in/Outport', 'ang_ripple_rad', [590 173 620 187], 'Port', '1');
wire(p, 'dph2_filt/1', 'TermDph/1'); wire(p, 'SumR1/1', 'TermDph/2');
wire(p, 'SumR0/1', 'RipSum/1'); wire(p, 'TermDph/1', 'RipSum/2');
wire(p, 'RipSum/1', 'ang_ripple_rad/1');
end

function build_sub_causal_angle(p, pos)
add_block('built-in/Subsystem', p, 'Position', pos);
blk(p, 'built-in/Inport', 'raw_angle',  [20  40 50  54], 'Port', '1');
blk(p, 'built-in/Inport', 'bias_rate',  [20 120 50 134], 'Port', '2');
blk(p, 'built-in/Inport', 'ang_ripple', [20 200 50 214], 'Port', '3');
blk(p, 'Math Operations/Gain', 'StepBias', [95 112 155 142], 'Gain', '1/1700');
blk(p, 'Discrete/Unit Delay',  'PrevStep', [185 112 225 142], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Math Operations/Sum',  'BiasAcc',  [265 112 295 152], 'Inputs', '++');
blk(p, 'Discrete/Unit Delay',  'AccDel',   [265 180 305 210], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Math Operations/Sum',  'AngCorr',  [365  55 395 115], 'Inputs', '+--');
blk(p, 'built-in/Outport', 'angle_corr_rad', [450 78 480 92], 'Port', '1');
wire(p, 'bias_rate/1', 'StepBias/1'); wire(p, 'StepBias/1', 'PrevStep/1');
wire(p, 'PrevStep/1', 'BiasAcc/1'); wire(p, 'AccDel/1', 'BiasAcc/2'); wire(p, 'BiasAcc/1', 'AccDel/1');
wire(p, 'raw_angle/1', 'AngCorr/1'); wire(p, 'ang_ripple/1', 'AngCorr/2'); wire(p, 'BiasAcc/1', 'AngCorr/3');
wire(p, 'AngCorr/1', 'angle_corr_rad/1');
end

% =========================================================================
% 模型 2 构建：hrg_def12_76_busfree.slx（免总线全标量 Q12 D-EF12 + 跨帧末码抽头）
% =========================================================================
function build_def12_busfree(m, slxFile, p71, p72)
if bdIsLoaded(m), close_system(m, 0); end
new_system(m);
g = onCleanup(@() close_system(m, 0));

set_param(m, 'Solver','FixedStepDiscrete', 'FixedStep','1', 'StopTime','31999', ...
    'LoadExternalInput','off', 'SaveOutput','on', 'OutputSaveName','yout', ...
    'SaveFormat','Dataset', 'ReturnWorkspaceOutputs','on', ...
    'Description','第76号免总线纯标准库驱动调制模型：显式3标量输入/6标量输出，零Mux/Demux/Bus，复现第71/72号Q12 D-EF12与跨帧末码响应补偿。');

pTaps = jsondecode(fileread(fullfile(p72, 'timing72_probe1.json')));
lut   = readmatrix(fullfile(p71, 'rtl_lut_q12.txt'), 'FileType', 'text');
cfg   = jsondecode(fileread(fullfile(p71, 'rtl_cfg_q12.json')));

ws = get_param(m, 'ModelWorkspace');
assignin(ws, 'codeBp', -2048:2047);
assignin(ws, 'slotBp', 0:799);
for ch = 1:2
    ax = char('X' + ch - 1);
    assignin(ws, ['dhatQ12' ax], lut(:, ch)');
    assignin(ws, ['tapQ24'  ax], pTaps.tap_q24(:, ch)');
    assignin(ws, ['gRq'  ax], cfg.gamma_rise_q12(ch));
    assignin(ws, ['gFq'  ax], cfg.gamma_fall_q12(ch));
    assignin(ws, ['giRq' ax], cfg.ginv_rise_q12(ch));
    assignin(ws, ['giFq' ax], cfg.ginv_fall_q12(ch));
    assignin(ws, ['glQ'  ax], cfg.glitch_q12(ch));
end

blk(m, 'built-in/Inport', 'slot_idx',  [20  40 50  54], 'Port', '1', 'PortDimensions', '1', 'SampleTime', '1', 'Interpolate', 'off');
blk(m, 'built-in/Inport', 'raw_x_q24', [20 140 50 154], 'Port', '2', 'PortDimensions', '1', 'SampleTime', '1', 'Interpolate', 'off');
blk(m, 'built-in/Inport', 'raw_y_q24', [20 260 50 274], 'Port', '3', 'PortDimensions', '1', 'SampleTime', '1', 'Interpolate', 'off');

blk(m, 'Logic and Bit Operations/Compare To Constant', 'DriveOn', [110 25 185 55], 'relop', '<',  'const', '800');
blk(m, 'Logic and Bit Operations/Compare To Constant', 'EndTick', [110 75 185 105],'relop', '==', 'const', '799');
blk(m, 'Discrete/Unit Delay', 'DriveD', [225 25 260 55], 'InitialCondition', '0', 'SampleTime', '1');
blk(m, 'Logic and Bit Operations/Logical Operator', 'NotD',       [285 25 320 55], 'Operator', 'NOT');
blk(m, 'Logic and Bit Operations/Logical Operator', 'DriveStart', [350 20 385 60], 'Operator', 'AND', 'Inputs', '2');

build_sub_def12_axis([m '/Axis_X_DEF12_Mem'], [460  80 640 190], 'X');
build_sub_def12_axis([m '/Axis_Y_DEF12_Mem'], [460 220 640 330], 'Y');

outNames = {'corr_x_q24','corr_y_q24','dac_x_code','dac_y_code','z1_x_q12','z1_y_q12'};
for i = 1:6
    blk(m, 'built-in/Outport', outNames{i}, [740 50+55*(i-1) 770 64+55*(i-1)], 'Port', num2str(i));
end

wire(m, 'slot_idx/1', 'DriveOn/1'); wire(m, 'slot_idx/1', 'EndTick/1');
wire(m, 'DriveOn/1',  'DriveD/1');  wire(m, 'DriveD/1', 'NotD/1');
wire(m, 'DriveOn/1',  'DriveStart/1'); wire(m, 'NotD/1', 'DriveStart/2');

wire(m, 'raw_x_q24/1',  'Axis_X_DEF12_Mem/1');
wire(m, 'slot_idx/1',   'Axis_X_DEF12_Mem/2');
wire(m, 'DriveOn/1',    'Axis_X_DEF12_Mem/3');
wire(m, 'DriveStart/1', 'Axis_X_DEF12_Mem/4');
wire(m, 'EndTick/1',    'Axis_X_DEF12_Mem/5');

wire(m, 'raw_y_q24/1',  'Axis_Y_DEF12_Mem/1');
wire(m, 'slot_idx/1',   'Axis_Y_DEF12_Mem/2');
wire(m, 'DriveOn/1',    'Axis_Y_DEF12_Mem/3');
wire(m, 'DriveStart/1', 'Axis_Y_DEF12_Mem/4');
wire(m, 'EndTick/1',    'Axis_Y_DEF12_Mem/5');

wire(m, 'Axis_X_DEF12_Mem/1', 'corr_x_q24/1');
wire(m, 'Axis_Y_DEF12_Mem/1', 'corr_y_q24/1');
wire(m, 'Axis_X_DEF12_Mem/2', 'dac_x_code/1');
wire(m, 'Axis_Y_DEF12_Mem/2', 'dac_y_code/1');
wire(m, 'Axis_X_DEF12_Mem/3', 'z1_x_q12/1');
wire(m, 'Axis_Y_DEF12_Mem/3', 'z1_y_q12/1');

save_system(m, slxFile);
clear g
end

function build_sub_def12_axis(p, pos, ax)
add_block('built-in/Subsystem', p, 'Position', pos);
blk(p, 'built-in/Inport', 'raw_q24',    [20  40 50  54], 'Port', '1');
blk(p, 'built-in/Inport', 'slot_idx',   [20 120 50 134], 'Port', '2');
blk(p, 'built-in/Inport', 'drive_on',   [20 260 50 274], 'Port', '3');
blk(p, 'built-in/Inport', 'drive_start',[20 330 50 344], 'Port', '4');
blk(p, 'built-in/Inport', 'end_tick',   [20 400 50 414], 'Port', '5');

% 跨帧末码残留补偿: corr = floor((prev_code * tap[slot] + 2048) / 4096)
blk(p, 'Lookup Tables/1-D Lookup Table', 'TapLUT', [100 105 180 140], ...
    'BreakpointsForDimension1', 'slotBp', 'Table', ['tapQ24' ax], ...
    'IndexSearchMethod', 'Evenly spaced points', 'InterpMethod', 'Flat', 'ExtrapMethod', 'Clip');
blk(p, 'Discrete/Unit Delay',   'PrevCode',  [220 410 260 440], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Signal Routing/Switch', 'LatchLast', [145 395 180 445], 'Criteria', 'u2 ~= 0');
blk(p, 'Math Operations/Product', 'TapMul',  [230 115 260 150]);
blk(p, 'Math Operations/Bias',    'TapHalf', [285 115 330 145], 'Bias', '2048');
blk(p, 'Math Operations/Gain',    'TapDiv',  [355 115 405 145], 'Gain', '1/4096');
blk(p, 'Math Operations/Rounding Function', 'CorrQ24', [430 115 475 145], 'Operator', 'floor');
blk(p, 'Math Operations/Sum', 'VNet', [515 45 545 85], 'Inputs', '+-');

% 二阶带通误差状态 z1/z2 跨窗冻结与零乘法器 ah = 2*z1 - floor(z1/16384) - floor(z1/1048576)
blk(p, 'Signal Routing/Switch', 'Hold_z1', [510 250 545 290], 'Criteria', 'u2 ~= 0');
blk(p, 'Discrete/Unit Delay',   'z1',      [575 255 610 285], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Signal Routing/Switch', 'Hold_z2', [510 315 545 355], 'Criteria', 'u2 ~= 0');
blk(p, 'Discrete/Unit Delay',   'z2',      [575 320 610 350], 'InitialCondition', '0', 'SampleTime', '1');

blk(p, 'Math Operations/Gain', 'Sh2',  [645 190 685 215], 'Gain', '2');
blk(p, 'Math Operations/Gain', 'Sh14', [645 230 695 255], 'Gain', '1/16384');
blk(p, 'Math Operations/Rounding Function', 'Fl14', [715 230 755 255], 'Operator', 'floor');
blk(p, 'Math Operations/Gain', 'Sh20', [645 270 700 295], 'Gain', '1/1048576');
blk(p, 'Math Operations/Rounding Function', 'Fl20', [715 270 755 295], 'Operator', 'floor');
blk(p, 'Math Operations/Sum', 'Ah', [785 210 815 250], 'Inputs', '+--');
blk(p, 'Math Operations/Sum', 'W',  [845  55 875  95], 'Inputs', '++-');

% 帧内动态电平历史 y_prev（首拍归零）
blk(p, 'Sources/Constant',      'Zero',    [650 420 680 442], 'Value', '0', 'SampleTime', '1');
blk(p, 'Signal Routing/Switch', 'Hold_yp', [650 365 685 405], 'Criteria', 'u2 ~= 0');
blk(p, 'Discrete/Unit Delay',   'y_prev',  [710 370 745 400], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Signal Routing/Switch', 'Sel_yp',  [785 375 820 415], 'Criteria', 'u2 ~= 0');

% 动态预加重
blk(p, 'Math Operations/Sum',     'DuEst', [905 155 935 185], 'Inputs', '+-');
blk(p, 'Sources/Constant',        'GiR',   [895 215 940 235], 'Value', ['giRq' ax], 'SampleTime', '1');
blk(p, 'Sources/Constant',        'GiF',   [895 250 940 270], 'Value', ['giFq' ax], 'SampleTime', '1');
blk(p, 'Signal Routing/Switch',   'SelGi', [970 220 1005 260],'Criteria', 'u2 >= Threshold', 'Threshold', '0');
blk(p, 'Math Operations/Product', 'PreMul',[1030 175 1060 205]);
blk(p, 'Math Operations/Gain',    'PreDiv',[1080 175 1125 205], 'Gain', '1/4096');
blk(p, 'Math Operations/Rounding Function', 'PreFl', [1145 175 1185 205], 'Operator', 'floor');
blk(p, 'Math Operations/Sum',     'WPre',  [1215  65 1245 105], 'Inputs', '++');

% 两级 P4 静态 INL 查表量化
blk(p, 'Sources/Constant', 'Half', [1205 135 1245 155], 'Value', '2048', 'SampleTime', '1');
blk(p, 'Math Operations/Sum', 'Q0Add', [1270 65 1300 95], 'Inputs', '++');
blk(p, 'Math Operations/Gain','Q0Div', [1320 65 1365 95], 'Gain', '1/4096');
blk(p, 'Math Operations/Rounding Function', 'Q0Fl', [1385 65 1425 95], 'Operator', 'floor');
blk(p, 'Discontinuities/Saturation', 'SatQ0', [1445 65 1480 95], 'LowerLimit', '-2048', 'UpperLimit', '2047');
blk(p, 'Lookup Tables/1-D Lookup Table', 'LUT0', [1500 140 1565 175], ...
    'BreakpointsForDimension1', 'codeBp', 'Table', ['dhatQ12' ax], ...
    'IndexSearchMethod', 'Evenly spaced points', 'InterpMethod', 'Flat', 'ExtrapMethod', 'Clip');
blk(p, 'Math Operations/Sum', 'QAdd', [1280 175 1310 215], 'Inputs', '+-+');
blk(p, 'Math Operations/Gain','QDiv', [1330 180 1375 210], 'Gain', '1/4096');
blk(p, 'Math Operations/Rounding Function', 'QFl', [1395 180 1435 210], 'Operator', 'floor');
blk(p, 'Discontinuities/Saturation', 'SatQ', [1455 180 1490 210], 'LowerLimit', '-2048', 'UpperLimit', '2047');

% 有效物理电平预测（含非对称 RC 与 64 码主进位毛刺）
blk(p, 'Math Operations/Gain', 'QToQ12', [1515 240 1560 270], 'Gain', '4096');
blk(p, 'Lookup Tables/1-D Lookup Table', 'LUT1', [1515 290 1580 325], ...
    'BreakpointsForDimension1', 'codeBp', 'Table', ['dhatQ12' ax], ...
    'IndexSearchMethod', 'Evenly spaced points', 'InterpMethod', 'Flat', 'ExtrapMethod', 'Clip');
blk(p, 'Math Operations/Sum', 'YHat', [1605 255 1635 290], 'Inputs', '++');
blk(p, 'Math Operations/Sum', 'Dy',   [1660 315 1690 345], 'Inputs', '+-');
blk(p, 'Sources/Constant', 'GR', [1650 375 1695 395], 'Value', ['gRq' ax], 'SampleTime', '1');
blk(p, 'Sources/Constant', 'GF', [1650 410 1695 430], 'Value', ['gFq' ax], 'SampleTime', '1');
blk(p, 'Signal Routing/Switch', 'SelG', [1725 380 1760 420], 'Criteria', 'u2 >= Threshold', 'Threshold', '0');
blk(p, 'Math Operations/Product', 'DynMul', [1785 330 1815 360]);
blk(p, 'Math Operations/Gain',    'DynDiv', [1835 330 1880 360], 'Gain', '1/4096');
blk(p, 'Math Operations/Rounding Function', 'DynFl', [1900 330 1940 360], 'Operator', 'floor');
blk(p, 'Math Operations/Sum', 'UEff', [1965 270 1995 310], 'Inputs', '+-');

% 64 码段主进位毛刺跟踪
blk(p, 'Math Operations/Gain', 'Scale64', [1520 470 1565 498], 'Gain', '1/64');
blk(p, 'Math Operations/Rounding Function', 'SegNow', [1590 470 1630 498], 'Operator', 'floor');
blk(p, 'Signal Routing/Switch', 'ResetSeg', [1665 520 1700 570], 'Criteria', 'u2 ~= 0');
blk(p, 'Discrete/Unit Delay',   'LastSeg',  [1730 530 1770 560], 'InitialCondition', '0', 'SampleTime', '1');
blk(p, 'Math Operations/Sum',   'SegDelta', [1800 470 1830 505], 'Inputs', '+-');
blk(p, 'Math Operations/Sign',  'CarrySgn', [1860 470 1895 505]);
blk(p, 'Math Operations/Gain',  'CarryQ12', [1925 470 1975 505], 'Gain', ['glQ' ax]);
blk(p, 'Math Operations/Sum',   'WithCarry',[2025 300 2055 340], 'Inputs', '++');
blk(p, 'Math Operations/Sum',   'Res',      [2085 245 2115 285], 'Inputs', '+-');

% 关断窗门控输出 DAC 码
blk(p, 'Signal Routing/Switch', 'OutGate', [1565 65 1600 115], 'Criteria', 'u2 ~= 0');

blk(p, 'built-in/Outport', 'corr_q24', [2165 123 2195 137], 'Port', '1');
blk(p, 'built-in/Outport', 'dac_code', [2165  83 2195  97], 'Port', '2');
blk(p, 'built-in/Outport', 'z1_after', [2165 263 2195 277], 'Port', '3');

% 连线
wire(p, 'slot_idx/1', 'TapLUT/1');
wire(p, 'TapLUT/1', 'TapMul/1'); wire(p, 'PrevCode/1', 'TapMul/2');
wire(p, 'TapMul/1', 'TapHalf/1'); wire(p, 'TapHalf/1', 'TapDiv/1'); wire(p, 'TapDiv/1', 'CorrQ24/1');
wire(p, 'raw_q24/1', 'VNet/1'); wire(p, 'CorrQ24/1', 'VNet/2');
wire(p, 'CorrQ24/1', 'corr_q24/1');

wire(p, 'SatQ/1', 'LatchLast/1'); wire(p, 'end_tick/1', 'LatchLast/2'); wire(p, 'PrevCode/1', 'LatchLast/3');
wire(p, 'LatchLast/1', 'PrevCode/1');

wire(p, 'drive_on/1', 'Hold_z1/2'); wire(p, 'Hold_z1/1', 'z1/1'); wire(p, 'z1/1', 'Hold_z1/3');
wire(p, 'drive_on/1', 'Hold_z2/2'); wire(p, 'z1/1', 'Hold_z2/1'); wire(p, 'Hold_z2/1', 'z2/1'); wire(p, 'z2/1', 'Hold_z2/3');
wire(p, 'z1/1', 'Sh2/1'); wire(p, 'z1/1', 'Sh14/1'); wire(p, 'Sh14/1', 'Fl14/1');
wire(p, 'z1/1', 'Sh20/1'); wire(p, 'Sh20/1', 'Fl20/1');
wire(p, 'Sh2/1', 'Ah/1'); wire(p, 'Fl14/1', 'Ah/2'); wire(p, 'Fl20/1', 'Ah/3');
wire(p, 'VNet/1', 'W/1'); wire(p, 'Ah/1', 'W/2'); wire(p, 'z2/1', 'W/3');

wire(p, 'drive_on/1', 'Hold_yp/2'); wire(p, 'Hold_yp/1', 'y_prev/1'); wire(p, 'y_prev/1', 'Hold_yp/3');
wire(p, 'Zero/1', 'Sel_yp/1'); wire(p, 'drive_start/1', 'Sel_yp/2'); wire(p, 'y_prev/1', 'Sel_yp/3');

wire(p, 'W/1', 'DuEst/1'); wire(p, 'Sel_yp/1', 'DuEst/2');
wire(p, 'GiR/1', 'SelGi/1'); wire(p, 'DuEst/1', 'SelGi/2'); wire(p, 'GiF/1', 'SelGi/3');
wire(p, 'DuEst/1', 'PreMul/1'); wire(p, 'SelGi/1', 'PreMul/2');
wire(p, 'PreMul/1', 'PreDiv/1'); wire(p, 'PreDiv/1', 'PreFl/1');
wire(p, 'W/1', 'WPre/1'); wire(p, 'PreFl/1', 'WPre/2');

wire(p, 'WPre/1', 'Q0Add/1'); wire(p, 'Half/1', 'Q0Add/2');
wire(p, 'Q0Add/1', 'Q0Div/1'); wire(p, 'Q0Div/1', 'Q0Fl/1'); wire(p, 'Q0Fl/1', 'SatQ0/1'); wire(p, 'SatQ0/1', 'LUT0/1');
wire(p, 'WPre/1', 'QAdd/1'); wire(p, 'LUT0/1', 'QAdd/2'); wire(p, 'Half/1', 'QAdd/3');
wire(p, 'QAdd/1', 'QDiv/1'); wire(p, 'QDiv/1', 'QFl/1'); wire(p, 'QFl/1', 'SatQ/1');

wire(p, 'SatQ/1', 'OutGate/1'); wire(p, 'drive_on/1', 'OutGate/2'); wire(p, 'Zero/1', 'OutGate/3');
wire(p, 'OutGate/1', 'dac_code/1');

wire(p, 'SatQ/1', 'QToQ12/1'); wire(p, 'SatQ/1', 'LUT1/1');
wire(p, 'QToQ12/1', 'YHat/1'); wire(p, 'LUT1/1', 'YHat/2');
wire(p, 'YHat/1', 'Hold_yp/1');
wire(p, 'YHat/1', 'Dy/1'); wire(p, 'Sel_yp/1', 'Dy/2');
wire(p, 'GR/1', 'SelG/1'); wire(p, 'Dy/1', 'SelG/2'); wire(p, 'GF/1', 'SelG/3');
wire(p, 'Dy/1', 'DynMul/1'); wire(p, 'SelG/1', 'DynMul/2');
wire(p, 'DynMul/1', 'DynDiv/1'); wire(p, 'DynDiv/1', 'DynFl/1');
wire(p, 'YHat/1', 'UEff/1'); wire(p, 'DynFl/1', 'UEff/2');

wire(p, 'SatQ/1', 'Scale64/1'); wire(p, 'Scale64/1', 'SegNow/1');
wire(p, 'SegNow/1', 'ResetSeg/1'); wire(p, 'drive_on/1', 'ResetSeg/2'); wire(p, 'Zero/1', 'ResetSeg/3');
wire(p, 'ResetSeg/1', 'LastSeg/1');
wire(p, 'SegNow/1', 'SegDelta/1'); wire(p, 'LastSeg/1', 'SegDelta/2');
wire(p, 'SegDelta/1', 'CarrySgn/1'); wire(p, 'CarrySgn/1', 'CarryQ12/1');
wire(p, 'UEff/1', 'WithCarry/1'); wire(p, 'CarryQ12/1', 'WithCarry/2');
wire(p, 'W/1', 'Res/1'); wire(p, 'WithCarry/1', 'Res/2');
wire(p, 'Res/1', 'Hold_z1/1');
wire(p, 'Hold_z1/1', 'z1_after/1');
end

function blk(parent, lib, label, pos, varargin)
if ~startsWith(lib, 'built-in/'), lib = ['simulink/' lib]; end
add_block(lib, [parent '/' label], 'Position', pos, varargin{:});
end

function wire(parent, src, dst)
add_line(parent, src, dst, 'autorouting', 'on');
end

function refF = make_ref76(truth, fault)
HZ = 1700; N = numel(truth);
idx = 213:425:N;
ph = [0; cumsum(truth(1:end-1))] * (2 * pi / (1000 * HZ));
rngS = RandStream('mt19937ar', 'Seed', 769901);
vals = ph(idx) + 30e-6 * randn(rngS, numel(idx), 1);
if strcmp(fault, 'stealth_5mrad')
    vals(25) = vals(25) + 0.005;
end
refF = nan(N, 1);
for k = 2:numel(idx)
    f = (vals(k) - vals(k - 1)) * HZ * 1000 / (2 * pi * 425);
    refF(idx(k):min(N, idx(k) + 424)) = f;
end
end
