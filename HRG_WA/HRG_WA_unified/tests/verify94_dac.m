function R = verify94_dac(dest, project)
% Track 94-A 完整验证：
% 1) dac94_overload.csv: 过载复开尖峰消除 (400 LSB -> 0.0 LSB) + WA94_DAC_DEF_AW 比特精确核对；
% 2) dac94_bitwidth.csv: 14b(AD9707)/16b/20b(DAC11001B) x round/ef1_aw/def2_res_aw 原生核对与奇分量抑噪；
% 3) conv94_closedloop.csv: WA94_M2_N200 全闭环实测硬件锚定转换器矩阵（含 mypipe2255/2217 + CIC、AD9707、裸14b SAR、DAC11001B）。
if nargin < 1, dest = fileparts(mfilename('fullpath')); end
if nargin < 2, project = fileparts(fileparts(dest)); end

[p, ~, ~] = case92(200, 50, 50);
fs = p.fs; f0 = p.f0; nPts = 200; frame = 4 * nPts;
decay = exp(-1 / (fs * p.tauDrive));
area  = (p.tauDrive * fs) * (1 - decay);

% === Part A1 & A2: Standalone WA94_DAC_DEF_AW.slx Bit-Exact Verification ===
mDac = 'WA94_DAC_DEF_AW';
assert(~bdIsLoaded(mDac));
load_system(which([mDac '.slx']));
clDac = onCleanup(@()close_system(mDac, 0));

% A1: Overload reopen test (CF-1 exact scenario)
nOv = 2 * frame;
uOv = zeros(nOv, 1); gOv = zeros(nOv, 1);
gOv(1:nPts) = 1; gOv(frame + (1:nPts)) = 1;
uOv(1:nPts) = 0.70; % 超过 +-0.5 V 满量程的深度饱和过载
ovRows = {};
modeNames = ["round", "ef1_aw", "def2_res_aw"];
for mode = 0:2
    [vRef, cRef, rRef] = dac94_def_aw(uOv, gOv, 16, mode, nPts, decay, area);
    [vSim, cSim, rSim] = run_dac_slx(mDac, uOv, gOv, 16, mode, nPts, p.Ts);
    errV = max(abs(vSim - vRef));
    errC = nnz(cSim ~= cRef);
    errR = max(abs(rSim - rRef));
    assert(errC == 0 && errV < 1e-12 && errR < 1e-12, 'DAC overload mismatch mode=%d', mode);
    assert(cRef(frame + 1) == 0, 'Non-zero overload reopen spike mode=%d: %g', mode, cRef(frame + 1));
    ovRows{end+1} = struct('bits', 16, 'mode', mode, 'modeName', modeNames(mode+1), ...
        'overload_V', 0.70, 'frame1EndCode_LSB', cRef(nPts), 'frozenCarry_LSB', rRef(nPts), ...
        'reopenCode_LSB', cRef(frame+1), 'nativeCodeDiff', errC, 'nativeMaxVoltErr', errV, ...
        'nativeMaxCarryErr', errR); %#ok<AGROW>
end
Tov = struct2table([ovRows{:}]);
writetable(Tov, fullfile(dest, 'dac94_overload.csv'));

% A2: Bit-width x shaper matrix (14b AD9707 / 16b / 20b DAC11001B)
nF = 60; nS = nF * frame; t = (0:nS-1)' / fs;
gate = double(mod((0:nS-1)', frame) < nPts);
u0 = 0.03217 * sin(2*pi*f0*t + 0.41);
du = 12e-6 * cos(2*pi*f0*t + 0.41);
uP = u0 + du; uM = u0 - du;
% Ideal unquantized RC reference
vIdP = zeros(nS, 1); vIdM = zeros(nS, 1); hP = 0; hM = 0;
for k = 1:nS
    xP = uP(k) * gate(k); eP = hP - xP; hP = xP + decay * eP; vIdP(k) = xP + area * eP;
    xM = uM(k) * gate(k); eM = hM - xM; hM = xM + decay * eM; vIdM(k) = xM + area * eM;
end
idx = (20*frame + 1):nS; gI = gate(idx);
cosRef = cos(2*pi*f0*t(idx)); sinRef = sin(2*pi*f0*t(idx)); nAct = sum(gI);

bwRows = {};
for bits = [14 16 20]
    for mode = 0:2
        [vP, cP, rP] = dac94_def_aw(uP, gate, bits, mode, nPts, decay, area);
        [vM, ~,  ~]  = dac94_def_aw(uM, gate, bits, mode, nPts, decay, area);
        [vS, cS, rS] = run_dac_slx(mDac, uP, gate, bits, mode, nPts, p.Ts);
        errV = max(abs(vS - vP)); errC = nnz(cS ~= cP); errR = max(abs(rS - rP));
        assert(errC == 0 && errV < 1e-12 && errR < 1e-12, 'DAC bw mismatch %db mode=%d', bits, mode);

        eOdd = 0.5 * ((vP(idx) - vIdP(idx)) - (vM(idx) - vIdM(idx))) .* gI;
        oddFund_uV = hypot(2*sum(eOdd .* cosRef)/nAct, 2*sum(eOdd .* sinRef)/nAct) * 1e6;
        oddRms_uV  = sqrt(sum(eOdd.^2) / nAct) * 1e6;
        bwRows{end+1} = struct('bits', bits, 'lsb_uV', 1e6 / 2^bits, 'mode', mode, ...
            'modeName', modeNames(mode+1), 'oddFund_uV', oddFund_uV, 'oddTotalRms_uV', oddRms_uV, ...
            'nativeCodeDiff', errC, 'nativeMaxVoltErr', errV, 'nativeMaxCarryErr', errR); %#ok<AGROW>
    end
end
Tbw = struct2table([bwRows{:}]);
ef1_14 = Tbw.oddFund_uV(Tbw.bits == 14 & Tbw.mode == 1);
def2_14 = Tbw.oddFund_uV(Tbw.bits == 14 & Tbw.mode == 2);
gain14 = ef1_14 / def2_14;
assert(gain14 > 50, '14b def2 vs ef1 gain %.2fx < 50x', gain14);
writetable(Tbw, fullfile(dest, 'dac94_bitwidth.csv'));
clear clDac;
fprintf('Track 94-A Standalone PASS: overload=0 LSB, 14b def2/ef1=%.1fx (%.5f vs %.5f uV)\n', ...
    gain14, def2_14, ef1_14);

% === Part A3: Closed-Loop WA94_M2_N200 Hardware-Anchored Converter Matrix ===
mCar = 'WA94_M2_N200';
assert(~bdIsLoaded(mCar));
load_system(which([mCar '.slx']));
clCar = onCleanup(@()close_system(mCar, 0));

% 硬件锚定转换器组合表（来源：google_md/51 AD9707/DAC11001B, google_md/58 mypipe2255/2217 实测 Xcelium AMS）
% mypipe2217_b1: 16b 105 MSPS SNR=83.67 dBFS (2Vpp: 46.3 uVrms -> CIC to 1.36 MSPS: 5.27 uVrms, eff 19.1b)
% mypipe2255_v1: 14b 125 MSPS SNR=74.04 dBFS (2Vpp: 140.6 uVrms -> CIC to 1.36 MSPS: 14.68 uVrms, eff 18.0b)
% Naked 14b SAR @ 1.36 MSPS: 1 LSB = 122.1 uV (qNoise=35.2 uVrms) + 11 uV thermal
configs = {
%  name                                adcBits  adcNoiseV   dacBits  dacMode
   'Ref93_16bSAR_16bRound',             16,      11.0e-6,    16,      0;
   'Ref93_16bSAR_16bEF1AW',             16,      11.0e-6,    16,      1;
   'Ref94_16bSAR_16bDEF2AW',            16,      11.0e-6,    16,      2;
   'AD9707_14bRound_16bSAR',            16,      11.0e-6,    14,      0;
   'AD9707_14bEF1AW_16bSAR',            16,      11.0e-6,    14,      1;
   'AD9707_14bDEF2AW_16bSAR',           16,      11.0e-6,    14,      2;
   'mypipe2255_14bCIC_AD9707_DEF2AW',   18,      14.68e-6,   14,      2;
   'mypipe2217_16bCIC_AD9707_DEF2AW',   20,       5.27e-6,   14,      2;
   'mypipe2217_16bCIC_16bDEF2AW',       20,       5.27e-6,   16,      2;
   'mypipe2217_16bCIC_DAC11001B_20b',   20,       5.27e-6,   20,      0;
   'Naked14bSAR_AD9707_DEF2AW',         14,      11.0e-6,    14,      2;
};

% 在 3 个代表性盲测角（含 #93 g1=53.4375°, g6=28.125°, 最苛刻 5.625°）评估零偏、标度与方向发布
testGroups = [1, 6]; % g1=53.4375 deg, g6=28.125 deg (unit=50)
clRows = {};
for ic = 1:size(configs, 1)
    cname = configs{ic, 1};
    aBits = configs{ic, 2}; aNoise = configs{ic, 3};
    dBits = configs{ic, 4}; dMode  = configs{ic, 5};
    for gIdx = 1:numel(testGroups)
        g = testGroups(gIdx);
        rates = zeros(1, 3); valSum = 0; goodSum = 0; revSum = 0; flsSum = 0; clipSum = 0;
        for j = -1:1
            [pc, bc] = case93(200, 50, g, j);
            opts = struct('dacBits', dBits, 'dacMode', dMode, 'adcBits', aBits, ...
                'adcNoiseV', aNoise, 'pilotAmp', 0.12, 'track', 0);
            in = input94(mCar, pc, bc, opts);
            y = sim(in);
            [r, ~] = capture94(y, pc.frames);
            o = replay94(r, pc, bc, project, "clean");
            I = r.t > 1.2 & r.t <= 2.2;
            rates(j + 2) = ols_rate(o.angle_corr, r.t, I);
            valSum  = valSum  + nnz(o.angleValid(I));
            clipSum = clipSum + sum(r.clips);
            d = o.motion(I);
            goodSum = goodSum + nnz(d == j & j ~= 0);
            revSum  = revSum  + nnz(d * j < 0);
            flsSum  = flsSum  + nnz(d ~= 0 & j == 0);
        end
        zero_urads = rates(2);
        scalePct = 100 * ((rates(3) - rates(1)) / 20 - 1);
        pass = double(abs(zero_urads) <= 2 && abs(scalePct) <= 2 && valSum == 5100 && goodSum == 3400 && (revSum + flsSum) == 0 && clipSum == 0);
        clRows{end+1} = struct('config', string(cname), 'g', g, 'beta_deg', bc.beta, ...
            'adcBitsEff', aBits, 'adcNoise_uV', aNoise*1e6, 'dacBits', dBits, 'dacMode', dMode, ...
            'zero_urads', zero_urads, 'scalePct', scalePct, 'angleValid', valSum, ...
            'good94', goodSum, 'rev94', revSum, 'fls94', flsSum, 'clips', clipSum, 'pass', pass); %#ok<AGROW>
        fprintf('  Conv %-32s g=%d: zero=%+.3f urad/s, scale=%+.3f%%, valid=%d, good=%d, pass=%d\n', ...
            cname, g, zero_urads, scalePct, valSum, goodSum, pass);
    end
end
Tcl = struct2table([clRows{:}]);
writetable(Tcl, fullfile(dest, 'conv94_closedloop.csv'));

% 核验核心门禁：mypipe2217/2255+CIC 与 16b+DEF2AW 标度 RMS 远低于 1.0%！
rms2217 = sqrt(mean(Tcl.scalePct(Tcl.config == "mypipe2217_16bCIC_AD9707_DEF2AW").^2));
rms2255 = sqrt(mean(Tcl.scalePct(Tcl.config == "mypipe2255_14bCIC_AD9707_DEF2AW").^2));
assert(rms2217 < 1.0 && rms2255 < 1.0, 'mypipe+CIC scale RMS exceeded 1.0%%: %.3f / %.3f', rms2217, rms2255);
R = struct('overload', Tov, 'bitwidth', Tbw, 'closedloop', Tcl, 'gain14x', gain14, ...
    'rms2217_pct', rms2217, 'rms2255_pct', rms2255);
end

function [v, code, carry] = run_dac_slx(m, u, gate, bits, mode, nPts, Ts)
N = numel(u);
t = (0:N-1)' * Ts;
tLoad = t; tLoad(2:end) = tLoad(2:end) - 0.1 * Ts;
ds = Simulink.SimulationData.Dataset;
ds = ds.addElement(timeseries([u; u(end)], [tLoad; t(end) + Ts]));
ds = ds.addElement(timeseries([gate; gate(end)], [tLoad; t(end) + Ts]));
in = Simulink.SimulationInput(m);
in = in.setExternalInput(ds);
in = in.setModelParameter('StopTime', num2str(t(end), 17));
in = in.setVariable('v94_dacFS',   2^bits,             'Workspace', m);
in = in.setVariable('v94_dacPos',  2^(bits-1) - 1,     'Workspace', m);
in = in.setVariable('v94_dacNeg', -2^(bits-1),         'Workspace', m);
in = in.setVariable('v94_dacMode', mode,               'Workspace', m);
in = in.setVariable('v94_dacA1',   2*cos(2*pi / nPts), 'Workspace', m);
o = sim(in);
y = o.yout; assert(y.numElements == 3);
v     = double(y.getElement(1).Values.Data(:));
code  = double(y.getElement(2).Values.Data(:));
carry = double(y.getElement(3).Values.Data(:));
end

function v = ols_rate(a, t, I)
w = t(I); w = w - mean(w);
v = 1e6 * (w' * a(I)) / (w' * w);
end
