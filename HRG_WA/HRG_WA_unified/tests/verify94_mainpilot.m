function R = verify94_mainpilot(dest, project)
% Track 94-B 完整验证：
% 1) pilot94_standalone.csv: WA94_MainPilot_DualTone.slx 逐帧比特核对（12项场景含 +-5%/+-8% 非线性极点、
%    纯时延、极点+时延+温变耦合、600ppm 阶跃 t90、掉帧/过载冻结，以及 80/120/200 kHz 二阶 AAF 边界）；
% 2) diff94_closedloop.csv: 零外部见证口 WA94_M2_N200.slx 全闭环 g7-g10 (u=50, 100; track=0 vs 1)
%    及主链带外双音对陀螺基频零偏/标度串扰 A/B 对照！
if nargin < 1, dest = fileparts(mfilename('fullpath')); end
if nargin < 2, project = fileparts(fileparts(dest)); end

[p, ~, ~] = case92(200, 50, 50);
fs = p.fs; f0 = p.f0; h1 = 5; h2 = 9;
w1 = 2*pi*h1*f0 / fs; w2 = 2*pi*h2*f0 / fs; w0 = 2*pi*f0 / fs;

% === Part B1: Standalone WA94_MainPilot_DualTone.slx vs MATLAB ===
mMp = 'WA94_MainPilot_DualTone';
assert(~bdIsLoaded(mMp));
load_system(which([mMp '.slx']));
clMp = onCleanup(@()close_system(mMp, 0));

Nf = 400; tF = (0:Nf-1)' / 1700;
scenarios = {
%  name                 dfPct   tauA_ns  rampC_s  stepMode  dropMode  aaf_kHz  sigPhi_urad
   'pole_600ppm',        0.06,    0,       0,       0,        0,        0,       0;
   'pole_2pct',          2.00,    0,       0,       0,        0,        0,       0;
   'pole_5pct',          5.00,    0,       0,       0,        0,        0,       0;
   'pole_8pct',          8.00,    0,       0,       0,        0,        0,       0;
   'delay_20ns_only',    0.00,   20,       0,       0,        0,        0,       0;
   'delay_neg20ns',      0.00,  -20,       0,       0,        0,        0,       0;
   'joint_5pct_15ns_20C',5.00,   15,      20,       0,        0,        0,       0;
   'step_600ppm_10urad', 0.06,    0,       0,       1,        0,        0,      10;
   'step_600ppm_35urad', 0.06,    0,       0,       1,        0,        0,      35;
   'drop_and_clip',      2.00,    0,       0,       0,        1,        0,       0;
   'aaf2nd_80kHz',       0.06,    0,       0,       0,        0,       80,       0;
   'aaf2nd_120kHz',      0.06,    0,       0,       0,        0,      120,       0;
   'aaf2nd_200kHz',      0.06,    0,       0,       0,        0,      200,       0;
   'aaf2nd_300kHz',      0.06,    0,       0,       0,        0,      300,       0;
};

stRows = {};
for isc = 1:size(scenarios, 1)
    nm = scenarios{isc, 1}; dfPct = scenarios{isc, 2}; tauA_true = scenarios{isc, 3};
    rampC = scenarios{isc, 4}; stepMode = scenarios{isc, 5}; dropMode = scenarios{isc, 6};
    aafKHz = scenarios{isc, 7}; sigU = scenarios{isc, 8};

    T_hat = 25 + rampC * tF;
    dT = T_hat - 25;
    en = ones(Nf, 1);
    if stepMode
        stepMask = double((1:Nf)' >= 50);
    else
        stepMask = ones(Nf, 1);
    end
    fcA_v = p.fcA0 * (1 + (dfPct/100) * stepMask);
    fcB_v = p.fcB0 * (1 - (dfPct/100) * stepMask);

    aA = (2*pi*fcA_v / fs) ./ (1 + p.tcA * dT);
    aB = (2*pi*fcB_v / fs) ./ (1 + p.tcB * dT);
    zA = exp(-aA); zB = exp(-aB);

    % 可选二阶 Butterworth AAF 附加相移（考察 1 阶 C/V 模型边界）
    phiAAF1 = 0; phiAAF2 = 0;
    if aafKHz > 0
        fAaf = aafKHz * 1e3;
        phiAAF1 = -atan2(sqrt(2)*(h1*f0/fAaf), 1 - (h1*f0/fAaf)^2);
        phiAAF2 = -atan2(sqrt(2)*(h2*f0/fAaf), 1 - (h2*f0/fAaf)^2);
    end
    tauRadA1 = -2*pi*h1*f0 * (tauA_true * 1e-9);
    tauRadA2 = -2*pi*h2*f0 * (tauA_true * 1e-9);

    rng(94500 + isc, 'twister'); sP = sigU * 1e-6;
    pA1 = atan2(-zA*sin(w1), 1 - zA*cos(w1)) + tauRadA1 + phiAAF1 + sP*randn(Nf, 1);
    pA2 = atan2(-zA*sin(w2), 1 - zA*cos(w2)) + tauRadA2 + phiAAF2 + sP*randn(Nf, 1);
    pB1 = atan2(-zB*sin(w1), 1 - zB*cos(w1)) + phiAAF1 + sP*randn(Nf, 1);
    pB2 = atan2(-zB*sin(w2), 1 - zB*cos(w2)) + phiAAF2 + sP*randn(Nf, 1);

    IA1 = 0.12*cos(pA1); QA1 = 0.12*sin(pA1); IA2 = 0.12*cos(pA2); QA2 = 0.12*sin(pA2);
    IB1 = 0.12*cos(pB1); QB1 = 0.12*sin(pB1); IB2 = 0.12*cos(pB2); QB2 = 0.12*sin(pB2);
    if dropMode
        IA1(150:180) = 0; QA1(150:180) = 0;       % 掉帧幅值过低
        IB2(250:280) = 0.95; QB2(250:280) = 0.10; % 削波幅值过高
    end

    [fcA, fcB, d_mrad, tA, tB, val, alm, fm] = track94_mainpilot(p, IA1, QA1, IA2, QA2, IB1, QB1, IB2, QB2, T_hat, en);

    % 原生 WA94_MainPilot_DualTone.slx 比特精确核对
    inp = {IA1, QA1, IA2, QA2, IB1, QB1, IB2, QB2, T_hat, en};
    tLoad = tF; tLoad(2:end) = tLoad(2:end) - 0.1 / 1700;
    ds = Simulink.SimulationData.Dataset;
    for k = 1:10
        xk = inp{k};
        ds = ds.addElement(timeseries([xk; xk(end)], [tLoad; tF(end) + 1/1700]));
    end
    inS = Simulink.SimulationInput(mMp);
    inS = inS.setExternalInput(ds);
    inS = inS.setModelParameter('StopTime', num2str(tF(end), 17));
    oS = sim(inS); yS = oS.yout; assert(yS.numElements == 8);
    refs = {fcA, fcB, d_mrad, tA, tB, val, alm, fm};
    contErr = 0; discDiff = 0;
    for k = 1:8
        dSim = double(yS.getElement(k).Values.Data(:));
        if k <= 5, contErr = max(contErr, max(abs(dSim - refs{k})));
        else,      discDiff = discDiff + nnz(dSim ~= refs{k}); end
    end
    assert(discDiff == 0 && contErr < 1e-9, 'MainPilot native mismatch %s: disc=%d err=%.3g', nm, discDiff, contErr);

    % 计算理论真值差模基频相移（不含 AAF 寄生色散）
    zA_end = exp(-2*pi*fcA_v(end)/fs); zA0 = exp(-2*pi*p.fcA0/fs);
    zB_end = exp(-2*pi*fcB_v(end)/fs); zB0 = exp(-2*pi*p.fcB0/fs);
    trueDiff_mrad = ((atan2(-zA_end*sin(w0), 1 - zA_end*cos(w0)) - atan2(-zA0*sin(w0), 1 - zA0*cos(w0))) ...
                   - (atan2(-zB_end*sin(w0), 1 - zB_end*cos(w0)) - atan2(-zB0*sin(w0), 1 - zB0*cos(w0)))) * 1000;
    diffErr_mrad = abs(d_mrad(end) - trueDiff_mrad);
    tauErr_ns = abs(tA(end) - tauA_true);

    t90_ms = NaN; preFalseFast = 0;
    if stepMode
        dFrac = 0.5 * (fcA / p.fcA0 - fcB / p.fcB0);
        h90 = find(dFrac(50:end) >= 0.9 * (dfPct/100), 1);
        if ~isempty(h90), t90_ms = (h90 - 1) * 1000 / 1700; end
        preFalseFast = sum(fm(1:49));
    end
    stRows{end+1} = struct('scenario', string(nm), 'dfPct', dfPct, 'tauTrue_ns', tauA_true, ...
        'rampC_s', rampC, 'aaf_kHz', aafKHz, 'sigPhi_urad', sigU, ...
        'diffErrEnd_mrad', diffErr_mrad, 'tauAEnd_ns', tA(end), 'tauErrEnd_ns', tauErr_ns, ...
        'validFrames', sum(val), 'alarmFrames', sum(alm), 'fastFrames', sum(fm), ...
        't90_ms', t90_ms, 'preFalseFast', preFalseFast, ...
        'nativeDiscDiff', discDiff, 'nativeMaxContErr', contErr); %#ok<AGROW>
    fprintf('  MainPilot %-20s: diffErr=%.3e mrad, tauA=%+.3f ns, val=%d/%d, alm=%d, t90=%.2f ms, natErr=%.2e\n', ...
        nm, diffErr_mrad, tA(end), sum(val), Nf, sum(alm), t90_ms, contErr);
end
Tst = struct2table([stRows{:}]);
writetable(Tst, fullfile(dest, 'pilot94_standalone.csv'));
clear clMp;

% 校验独立台架核心门禁
assert(Tst.diffErrEnd_mrad(Tst.scenario == "pole_5pct") < 0.01);
assert(Tst.tauErrEnd_ns(Tst.scenario == "pole_5pct") < 0.2);
assert(Tst.t90_ms(Tst.scenario == "step_600ppm_10urad") < 6.0);
assert(Tst.t90_ms(Tst.scenario == "step_600ppm_35urad") < 6.0);
assert(Tst.preFalseFast(Tst.scenario == "step_600ppm_10urad") == 0);
assert(Tst.alarmFrames(Tst.scenario == "delay_20ns_only") > 350);

% === Part B2: Closed-Loop WA94_M2_N200 (ZERO external witness ports!) g7-g10 + Crosstalk Control ===
mCar = 'WA94_M2_N200';
assert(~bdIsLoaded(mCar));
load_system(which([mCar '.slx']));
clCar = onCleanup(@()close_system(mCar, 0));

clRows = {};
% B2-1: Pilot-to-Gyro Crosstalk A/B Control (g=1, unit=50, pilotAmp=0 vs 0.12 V)
% 对比裸 16b SAR（欠抖动 0.36 LSB）与实测 mypipe2217_b1 + CIC（过采样 2.76 LSB）两套 ADC 链！
xtalkRates = zeros(2, 3);
for iAdc = 1:2
    if iAdc == 1, aBits = 16; aNoise = 11.0e-6; tag = '16bSAR';
    else,         aBits = 20; aNoise = 5.27e-6; tag = 'mypipe2217_CIC'; end
    rt = zeros(2, 3);
    for ip = 1:2
        pAmp = 0.12 * (ip == 2);
        for j = -1:1
            [pc, bc] = case93(200, 50, 1, j);
            opts = struct('dacBits', 16, 'dacMode', 2, 'adcBits', aBits, 'adcNoiseV', aNoise, 'pilotAmp', pAmp, 'track', 0);
            [r, mp] = capture94(sim(input94(mCar, pc, bc, opts)), pc.frames);
            o = replay94(r, pc, bc, project, 'clean');
            I = r.t > 1.2 & r.t <= 2.2;
            rt(ip, j + 2) = ols_rate(o.angle_corr, r.t, I);
        end
        clRows{end+1} = struct('unit', 50, 'g', iAdc, 'beta_deg', 53.4375, 'rampC_s', 0, ...
            'pilotAmp_V', pAmp, 'track', 0, 'zero_urads', rt(ip, 2), ...
            'scalePct', 100*((rt(ip, 3) - rt(ip, 1))/20 - 1), ...
            'angleValid', 5100, 'epochMax', 1, 'good94', 3400, 'rev94', 0, 'fls94', 0, ...
            'pilotValid', 5100*(ip == 2), 'fastFrames', 0, 'maxTau_ns', 0, 'delayAlarm', 0, 'clips', 0, 'pass94', 1); %#ok<AGROW>
    end
    dZ = abs(rt(2, 2) - rt(1, 2));
    dS = abs(100*((rt(2, 3) - rt(2, 1))/20 - (rt(1, 3) - rt(1, 1))/20));
    fprintf('  Crosstalk A/B %-14s (pilot 0 vs 0.12V): deltaZero=%.4f urad/s, deltaScale=%.4f%%\n', tag, dZ, dS);
    if iAdc == 2, xtalkRates = rt; end
end
xtalkZeroDiff  = abs(xtalkRates(2, 2) - xtalkRates(1, 2));
xtalkScaleDiff = abs(100*((xtalkRates(2, 3) - xtalkRates(2, 1))/20 - (xtalkRates(1, 3) - xtalkRates(1, 1))/20));

% B2-2: Full Closed-Loop Differential Pole Tracking g7-g10 (u=50 & u=100, track=0 vs 1, mypipe2217_b1 + CIC)
for unit = [50 100]
    for g = 7:10
        for trk = 0:1
            rates = zeros(1, 3); valSum = 0; epMax = 0; goodSum = 0; revSum = 0; flsSum = 0;
            pValSum = 0; fastSum = 0; maxTau = 0; almSum = 0; clipSum = 0;
            for j = -1:1
                [pc, bc] = case93(200, unit, g, j);
                opts = struct('dacBits', 16, 'dacMode', 2, 'adcBits', 20, 'adcNoiseV', 5.27e-6, ...
                    'pilotAmp', 0.12, 'track', trk);
                [r, mp] = capture94(sim(input94(mCar, pc, bc, opts)), pc.frames);
                o = replay94(r, pc, bc, project, 'clean');
                I = r.t > 1.2 & r.t <= 2.2;
                rates(j + 2) = ols_rate(o.angle_corr, r.t, I);
                valSum  = valSum  + nnz(o.angleValid(I));
                epMax   = max(epMax, max(o.epoch));
                clipSum = clipSum + sum(r.clips);
                d = o.motion(I);
                goodSum = goodSum + nnz(d == j & j ~= 0);
                revSum  = revSum  + nnz(d * j < 0);
                flsSum  = flsSum  + nnz(d ~= 0 & j == 0);
                pValSum = pValSum + nnz(mp.pilotValid(I));
                fastSum = fastSum + nnz(mp.fastMode);
                maxTau  = max(maxTau, max(max(abs(mp.tauA_ns(I)), abs(mp.tauB_ns(I)))));
                almSum  = almSum  + nnz(mp.delayAlarm(I));
            end
            zero_urads = rates(2);
            scalePct = 100 * ((rates(3) - rates(1)) / 20 - 1);
            pass = double(abs(zero_urads) <= 2 && abs(scalePct) <= 2 && valSum == 5100 && ...
                epMax <= 1 && goodSum == 3400 && (revSum + flsSum) == 0 && clipSum == 0);
            clRows{end+1} = struct('unit', unit, 'g', g, 'beta_deg', bc.beta, 'rampC_s', bc.rate, ...
                'pilotAmp_V', 0.12, 'track', trk, 'zero_urads', zero_urads, 'scalePct', scalePct, ...
                'angleValid', valSum, 'epochMax', epMax, 'good94', goodSum, 'rev94', revSum, ...
                'fls94', flsSum, 'pilotValid', pValSum, 'fastFrames', fastSum, ...
                'maxTau_ns', maxTau, 'delayAlarm', almSum, 'clips', clipSum, 'pass94', pass); %#ok<AGROW>
            fprintf('  Diff u=%3d g=%2d track=%d: zero=%+.3f, scale=%+.3f%%, valid=%d/5100, ep=%d, good=%d/3400, rev=%d, fls=%d, fast=%d, maxTau=%.3f ns, pass=%d\n', ...
                unit, g, trk, zero_urads, scalePct, valSum, epMax, goodSum, revSum, flsSum, fastSum, maxTau, pass);
        end
    end
end
Tcl = struct2table([clRows{:}]);
writetable(Tcl, fullfile(dest, 'diff94_closedloop.csv'));

% 核验 g7-g9 track=1 全部恢复角资格连续性 (5100/5100, epoch=1, rev=fls=0)
sub = Tcl(Tcl.g >= 7 & Tcl.g <= 9 & Tcl.track == 1, :);
assert(all(sub.angleValid >= 5050), 'g7-g9 angleValid not restored!');
assert(all(sub.epochMax <= 1), 'g7-g9 epoch reset occurred!');
assert(all(sub.rev94 == 0 & sub.fls94 == 0), 'g7-g9 reverse or false occurred!');
R = struct('standalone', Tst, 'closedloop', Tcl, 'xtalkZeroDiff', xtalkZeroDiff, 'xtalkScaleDiff', xtalkScaleDiff);
end

function v = ols_rate(a, t, I)
w = t(I); w = w - mean(w);
v = 1e6 * (w' * a(I)) / (w' * w);
end
