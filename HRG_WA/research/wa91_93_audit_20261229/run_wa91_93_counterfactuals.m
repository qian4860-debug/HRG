function res = run_wa91_93_counterfactuals(outJson)
% Independent read-only forensic & counterfactual verification of #91-#93.
% Does NOT modify any file under HRG_WA_unified/.
if nargin < 1
    outJson = fullfile(fileparts(mfilename('fullpath')), 'matlab_counterfactuals.json');
end
proj = 'G:/学习资料/HRG/HRG_WA';
unified = fullfile(proj, 'HRG_WA_unified');
addpath(genpath(unified));

res = struct();
res.timestamp = char(datetime('now','Format','yyyy-MM-dd HH:mm:ss'));
res.matlab_version = version;

%% CF-1: Decompose the 2.5%-3.8% linear-DAC scale error at N=200 vs N=800
fprintf('=== CF-1: Scale-Floor & Noise-PSD / ADC16 Attribution ===\n');
cf1 = struct();
cf1.cases = {};

% Test exact failing pairs from dac93_pairs.csv:
% (1) unit=50, beta=5.625, seed=63001 (dac93 linPct=-2.951%, carry=-2.926%)
% (2) unit=100, beta=5.625, seed=63001 (dac93 linPct=+3.760%, carry=+3.753%)
units = [50, 100];
arms = { ...
    'n200_ef1_unscaled',   200, 1, 1.0,  1.0,  0; ...
    'n200_ef0_unscaled',   200, 0, 1.0,  1.0,  0; ...
    'n200_ef1_matchedPSD', 200, 1, 0.5,  0.5,  0; ...
    'n200_ef1_adcOnly',    200, 1, 1.0,  0.0,  0; ...
    'n200_ef1_thermOnly',  200, 1, 0.0,  1.0,  0; ...
    'n200_ef1_zeroNoise',  200, 1, 0.0,  0.0,  0; ...
    'n200_ef0_zeroNoise',  200, 0, 0.0,  0.0,  0; ...
    'n800_ref_nominal',    800, 0, 1.0,  1.0,  0 ...
};

load_system(which('WA92_EF_N200.slx'));
c1 = onCleanup(@()close_system('WA92_EF_N200', 0));
load_system(which('WA91_M2_N200.slx'));
c2 = onCleanup(@()close_system('WA91_M2_N200', 0));
load_system(which('WA91_M2_N800.slx'));
c3 = onCleanup(@()close_system('WA91_M2_N800', 0));

for u = units
    f200 = frozen92(200, u);
    for ai = 1:size(arms, 1)
        armName = arms{ai, 1};
        nRate   = arms{ai, 2};
        useEf   = arms{ai, 3};
        adcMul  = arms{ai, 4};
        thMul   = arms{ai, 5};
        if nRate == 800 && u == 100
            % also run u=100 at N800 for direct comparison
        end
        if nRate == 200
            [p, ~, b] = case92(200, u, 50);
            p.betaDeg = 5.625;
            p.tempRate = 0; p.tempC = 25;
            p.seedOffset = 63001;
            p.adcRms = p.adcRms * adcMul;
            p.thermalRMS = p.thermalRMS * thMul;
            if useEf, mdl = 'WA92_EF_N200'; else, mdl = 'WA91_M2_N200'; end
        else
            ix = 2; if u == 100, ix = 29; end
            p = case91(800, ix, 0);
            p.lead = 1; p.eqLead = 1; p.apLead = 1;
            p.betaDeg = 5.625; p.tempRate = 0; p.tempC = 25;
            p.seedOffset = 63001;
            p.adcRms = p.adcRms * adcMul;
            p.thermalRMS = p.thermalRMS * thMul;
            mdl = 'WA91_M2_N800';
        end

        ratesNav  = zeros(1, 3);
        ratesMech = zeros(1, 3);
        stdAng    = zeros(1, 3);
        omegas    = [-10, 0, 10];
        for ji = 1:3
            pj = p;
            pj.omega = omegas(ji) * 1e-6;
            r = capture91(sim(input91(mdl, pj, 2)), pj.frames);
            idx = (r.t > 1.2 & r.t <= 2.2);
            tW = r.t(idx);
            % Mechanical angle from true (x,y,vx,vy) via unwrap/atan2? Use r.az directly and also check true atan2
            % Compute true mechanical azimuth from x,y,vx,vy exactly as dac93_score does
            [mechRate, navRate, angStd] = eval_trace_cf1(r, proj, f200, pj, nRate);
            ratesMech(ji) = mechRate;
            ratesNav(ji)  = navRate;
            stdAng(ji)    = angStd;
        end
        mechScalePct = ((ratesMech(3) - ratesMech(1)) / 20 - 1) * 100;
        navScalePct  = ((ratesNav(3)  - ratesNav(1))  / 20 - 1) * 100;
        row = struct( ...
            'unit', u, 'arm', armName, 'N', nRate, 'ef', useEf, ...
            'adcMul', adcMul, 'thermMul', thMul, ...
            'mechMinus', ratesMech(1), 'mechZero', ratesMech(2), 'mechPlus', ratesMech(3), ...
            'mechScalePct', mechScalePct, ...
            'navMinus', ratesNav(1), 'navZero', ratesNav(2), 'navPlus', ratesNav(3), ...
            'navScalePct', navScalePct, ...
            'stdAngle_urad_zero', stdAng(2) ...
        );
        cf1.cases{end+1} = row;
        fprintf('  u=%3d %-20s | stdAng=%5.3f urad | mechScale=%+6.3f%% | navScale=%+6.3f%% | navZero=%+6.3f\n', ...
            u, armName, stdAng(2), mechScalePct, navScalePct, ratesNav(2));
    end
end
clear c1 c2 c3;
res.cf1 = cf1;

%% CF-2A: Exact Frame-by-Frame Forensics of #93 g7, g8, g9 Failures
fprintf('\n=== CF-2A: #93 g7 / g8 / g9 Pole-Step Root-Cause Trace ===\n');
cf2a = struct();
cf2a.cases = {};
load_system(which('WA93_M2_N200.slx'));
c93 = onCleanup(@()close_system('WA93_M2_N200', 0));
specs = [ ...
    50, 7, 0,  1; ...
    50, 7, -1, 1; ...
    50, 8, -1, 1; ...
    50, 9, 1,  1; ...
    100, 7, 0, 1; ...
    100, 8, -1, 1; ...
    100, 9, 1, 1 ...
];
for si = 1:size(specs, 1)
    u = specs(si, 1); gId = specs(si, 2); jVal = specs(si, 3); trk = specs(si, 4);
    [p, b] = case93(200, u, gId, jVal);
    % Match run93.m exact seed and witness setup
    p.seedOffset = 93000 + u + gId;
    b.seed = p.seedOffset;
    d = zeros(p.frames+1, 1);
    t = (0:p.frames)' / 1700;
    step93 = 0; flip93 = 0;
    if gId == 7
        step93 = 1; flip93 = 1;
        d(t < 1.7) = 0.0006; d(t >= 1.7) = -0.0006;
    elseif gId == 8 || gId == 9
        step93 = 1; flip93 = 0;
        d(t >= 0.65) = 0.0006;
    end
    [ia, qa, ib, qb] = witness93_phase(p, d, -d, p.seedOffset + 5000);
    in = input91('WA93_M2_N200', p, 2);
    in = in.setVariable('ef93', 0, 'Workspace', 'WA93_M2_N200');
    in = in.setVariable('step93', step93, 'Workspace', 'WA93_M2_N200');
    in = in.setVariable('flip93', flip93, 'Workspace', 'WA93_M2_N200');
    in = in.setVariable('motion93', 0, 'Workspace', 'WA93_M2_N200');
    in = in.setVariable('track93', trk, 'Workspace', 'WA93_M2_N200');
    ts = 1/1700; loadAt = t; loadAt(2:end) = loadAt(2:end) - 0.1*ts;
    ds = Simulink.SimulationData.Dataset;
    for arr = {ia, qa, ib, qb}
        z = arr{1};
        ds = ds.addElement(timeseries([z; z(end)], [loadAt; t(end)+ts]));
    end
    in = in.setExternalInput(ds);
    y = sim(in);
    zst = struct('ia', ia, 'qa', qa, 'ib', ib, 'qb', qb, 'd', d);
    [r, ~] = probe93(y, p, zst);
    x = struct('r', r, 'p', p, 'b', b);
    o = replay93(x, proj, "clean");
    idxEval = (r.t > 1.2 & r.t <= 2.2);
    gate = (o.ready(:) == 1) & (o.angleValid(:) == 1) & (o.blank(:) == 0);
    dropIdx = find(~gate);
    firstDropAfter05 = find(~gate & (r.t >= 0.5), 1);
    lastDropAfter05  = find(~gate & (r.t >= 0.5), 1, 'last');
    % Check why gate dropped: ready vs angleValid vs blank vs domain vs trusted
    notDomain = find(o.domain(:) < 0.5 & r.t >= 0.5);
    notReady  = find(~o.ready(:) & r.t >= 0.5);
    notAngVal = find(~o.angleValid(:) & r.t >= 0.5);
    isBlank   = find(o.blank(:) == 1 & r.t >= 0.5);
    % Compute run & history exactly as direction93
    histFlag = false; runCnt = 0; histStartFrame = NaN;
    for k = 1:numel(gate)
        if ~gate(k) && runCnt > 0 && ~histFlag
            histFlag = true; histStartFrame = k;
        end
        if gate(k), runCnt = min(1155, runCnt + 1); else, runCnt = 0; end
    end
    rec = struct( ...
        'unit', u, 'g', gId, 'j', jVal, 'track', trk, ...
        'eval_valid', nnz(o.angleValid(idxEval)), ...
        'eval_ready', nnz(o.ready(idxEval)), ...
        'eval_good', nnz(o.motion(idxEval) == sign(jVal) & jVal ~= 0), ...
        'eval_fls', nnz(o.motion(idxEval) ~= 0 & jVal == 0), ...
        'firstDrop_s', safe_t(r.t, firstDropAfter05), ...
        'lastDrop_s', safe_t(r.t, lastDropAfter05), ...
        'notDomain_cnt_after05', numel(notDomain), ...
        'notReady_cnt_after05', numel(notReady), ...
        'notAngVal_cnt_after05', numel(notAngVal), ...
        'blank_cnt_after05', numel(isBlank), ...
        'maxAbsS3_after05', max(abs(r.s3(r.t >= 0.5))), ...
        'maxAbsEventCode_after05', max(abs(o.eventCode(r.t >= 0.5))), ...
        'historyTrippedFrame', histStartFrame, ...
        'historyTripped_s', safe_t(r.t, histStartFrame), ...
        'firstMotionInEval_s', safe_t(r.t, find(idxEval & o.motion == sign(jVal), 1)) ...
    );
    cf2a.cases{end+1} = rec;
    fprintf('  u=%3d g=%d j=%+d | valid=%d good=%d | drop=[%.3f..%.3f]s (notDom=%d,notRdy=%d,notAV=%d,blk=%d) | hist@%.3fs | firstMot@%.3fs\n', ...
        u, gId, jVal, rec.eval_valid, rec.eval_good, rec.firstDrop_s, rec.lastDrop_s, ...
        rec.notDomain_cnt_after05, rec.notReady_cnt_after05, rec.notAngVal_cnt_after05, rec.blank_cnt_after05, ...
        rec.historyTripped_s, rec.firstMotionInEval_s);
end
clear c93;
res.cf2a = cf2a;

%% CF-2B: Adversarial & Noise-Floor Stress Test on direction93 vs direction92
fprintf('\n=== CF-2B: direction93 vs direction92 Adversarial & Noise Stress Test ===\n');
cf2b = struct();
fs = 1700;
% (1) Static false-alarm stress across angle noise std = 3, 5, 6, 7.5, 10 urad (50 seeds x 10 s each)
noiseGrid = [3.0, 5.0, 6.0, 7.5, 10.0];
nSeeds = 50;
nStat = 10 * fs;
statRows = {};
for ni = 1:numel(noiseGrid)
    sig = noiseGrid(ni);
    fls92 = 0; fls93 = 0; fls93_z84 = 0;
    flsRuns92 = 0; flsRuns93 = 0;
    for sd = 1:nSeeds
        rng(94000 + ni*100 + sd, 'twister');
        ang = sig * 1e-6 * randn(nStat, 1);
        f = ols_rate(ang, 136); s = ols_rate(ang, 816);
        rdy = double((1:nStat)' >= 816); val = rdy; blk = zeros(nStat, 1);
        d92 = direction92(f, s, rdy, val, blk);
        d93 = direction93(f, s, rdy, val, blk);
        % Also check direction93 with original zThr = 0.0848516
        d93z = direction93_zthr(f, s, rdy, val, blk, 0.08485160462989885);
        fls92 = fls92 + nnz(d92 ~= 0);
        fls93 = fls93 + nnz(d93 ~= 0);
        fls93_z84 = fls93_z84 + nnz(d93z ~= 0);
        flsRuns92 = flsRuns92 + double(any(d92 ~= 0));
        flsRuns93 = flsRuns93 + double(any(d93 ~= 0));
    end
    statRows{end+1} = struct('noise_urad', sig, 'seeds', nSeeds, ...
        'fls92_frames', fls92, 'fls93_frames', fls93, 'fls93_z84_frames', fls93_z84, ...
        'fls92_runs', flsRuns92, 'fls93_runs', flsRuns93);
    fprintf('  Static noise=%.1f urad (50x10s): fls92=%d (%d runs) | fls93=%d (%d runs) | fls93(z84)=%d\n', ...
        sig, fls92, flsRuns92, fls93, flsRuns93, fls93_z84);
end
cf2b.static_noise_sweep = statRows;

% (2) Adversarial transient bias pulse (mimicking uncompensated ref glitch / thermal spike)
% Static 0 urad/s for 6 s, inject pulse of amplitude A_urad/s for duration D_ms at t=2.5 s
pulseSpecs = [ ...
    12, 200; ...
    15, 250; ...
    20, 200; ...
    25, 150; ...
    40, 100; ...
    80, 100 ...
];
nGlitch = 6 * fs;
pulseRows = {};
for pi = 1:size(pulseSpecs, 1)
    amp = pulseSpecs(pi, 1); durMs = pulseSpecs(pi, 2);
    durF = round(durMs * fs / 1000);
    fls92 = 0; fls93 = 0; fls93z = 0;
    for sd = 1:30
        rng(95000 + pi*100 + sd, 'twister');
        rateTrue = zeros(nGlitch, 1);
        t0 = round(2.5 * fs);
        rateTrue(t0:(t0+durF-1)) = amp;
        ang = (cumsum(rateTrue)/fs + 5.0 * randn(nGlitch, 1)) * 1e-6;
        f = ols_rate(ang, 136); s = ols_rate(ang, 816);
        rdy = double((1:nGlitch)' >= 816); val = rdy; blk = zeros(nGlitch, 1);
        d92 = direction92(f, s, rdy, val, blk);
        d93 = direction93(f, s, rdy, val, blk);
        d93z = direction93_zthr(f, s, rdy, val, blk, 0.08485160462989885);
        fls92 = fls92 + nnz(d92 ~= 0);
        fls93 = fls93 + nnz(d93 ~= 0);
        fls93z = fls93z + nnz(d93z ~= 0);
    end
    pulseRows{end+1} = struct('amp_urad_s', amp, 'dur_ms', durMs, 'seeds', 30, ...
        'fls92_frames', fls92, 'fls93_frames', fls93, 'fls93_z84_frames', fls93z);
    fprintf('  Glitch %2d urad/s x %3d ms (30 seeds): fls92=%4d | fls93=%4d | fls93(z84)=%4d\n', ...
        amp, durMs, fls92, fls93, fls93z);
end
cf2b.adversarial_glitch_sweep = pulseRows;

% (3) Dynamic stop & reversal 200-seed benchmark: direction92 vs direction93 vs decoupled fast-revoke prototype
M = 2 * fs;
rates = [0 10 -10 0 -10 10];
nDyn = M * numel(rates);
rVec = repelem(rates(:), M);
nDynSeeds = 100;
stop92 = zeros(nDynSeeds,1); stop93 = zeros(nDynSeeds,1); stop94 = zeros(nDynSeeds,1);
rev92  = zeros(nDynSeeds,2); rev93  = zeros(nDynSeeds,2); rev94  = zeros(nDynSeeds,2);
opp92  = zeros(nDynSeeds,2); opp93  = zeros(nDynSeeds,2); opp94  = zeros(nDynSeeds,2);
statF92 = 0; statF93 = 0; statF94 = 0;
for sd = 1:nDynSeeds
    rng(96000 + sd, 'twister');
    ang = (cumsum(rVec)/fs + 5.0 * randn(nDyn, 1)) * 1e-6;
    f = ols_rate(ang, 136); s = ols_rate(ang, 816);
    rdy = double((1:nDyn)' >= 816); val = rdy; blk = zeros(nDyn, 1);
    d92 = direction92(f, s, rdy, val, blk);
    d93 = direction93(f, s, rdy, val, blk);
    d94 = direction94_proto(f, s, rdy, val, blk);
    statF92 = statF92 + nnz(d92(1:M) ~= 0);
    statF93 = statF93 + nnz(d93(1:M) ~= 0);
    statF94 = statF94 + nnz(d94(1:M) ~= 0);
    % Stop is segment 4
    I4 = (3*M+1):(4*M);
    stop92(sd) = last_nonzero_ms(d92(I4), fs);
    stop93(sd) = last_nonzero_ms(d93(I4), fs);
    stop94(sd) = last_nonzero_ms(d94(I4), fs);
    % Reversals are segments 3 (-10) and 6 (+10)
    segIdx = [3, 6]; segSgn = [-1, 1];
    for k = 1:2
        Ik = ((segIdx(k)-1)*M+1):(segIdx(k)*M);
        rev92(sd,k) = settled_ms(d92(Ik), segSgn(k), fs);
        rev93(sd,k) = settled_ms(d93(Ik), segSgn(k), fs);
        rev94(sd,k) = settled_ms(d94(Ik), segSgn(k), fs);
        opp92(sd,k) = nnz(d92(Ik) == -segSgn(k));
        opp93(sd,k) = nnz(d93(Ik) == -segSgn(k));
        opp94(sd,k) = nnz(d94(Ik) == -segSgn(k));
    end
end
cf2b.dynamic_100seed = struct( ...
    'static_fls_92', statF92, 'static_fls_93', statF93, 'static_fls_94proto', statF94, ...
    'stop_mean_ms', [mean(stop92), mean(stop93), mean(stop94)], ...
    'stop_max_ms',  [max(stop92),  max(stop93),  max(stop94)], ...
    'rev_mean_ms',  [mean(rev92(:)), mean(rev93(:)), mean(rev94(:))], ...
    'rev_max_ms',   [max(rev92(:)),  max(rev93(:)),  max(rev94(:))], ...
    'opp_mean_frames', [mean(opp92(:)), mean(opp93(:)), mean(opp94(:))], ...
    'opp_max_frames',  [max(opp92(:)),  max(opp93(:)),  max(opp94(:))] ...
);
fprintf('  100-seed Dynamic: Stop mean/max(ms): 92=%.1f/%.1f | 93=%.1f/%.1f | 94proto=%.1f/%.1f\n', ...
    mean(stop92), max(stop92), mean(stop93), max(stop93), mean(stop94), max(stop94));
fprintf('                    Rev  mean/max(ms): 92=%.1f/%.1f | 93=%.1f/%.1f | 94proto=%.1f/%.1f | Opp mean: %.1f / %.1f / %.1f | StatFls: %d/%d/%d\n', ...
    mean(rev92(:)), max(rev92(:)), mean(rev93(:)), max(rev93(:)), mean(rev94(:)), max(rev94(:)), ...
    mean(opp92(:)), mean(opp93(:)), mean(opp94(:)), statF92, statF93, statF94);
res.cf2b = cf2b;

%% CF-3: Dual-Tone PhasePair Nonlinearity, 2-Pole AAF Dispersion & Main-Chain Out-of-Band Pilot
fprintf('\n=== CF-3: Dual-Tone Pole/Delay Identifiability Boundary ===\n');
cf3 = struct();
f0 = 6800; fs200 = 200 * f0; fcv = 20000;
% (a) Linearization error of track93_phasepair across pole drift d = 0.06%, 0.5%, 2%, 5%, 10%
drifts = [0.0006, 0.005, 0.02, 0.05, 0.10];
linRows = {};
[K1, K3] = pole_sens(fcv, f0, fs200, 1, 3);
det13 = K3 - 3*K1;
for dVal = drifts
    p1_0 = discrete_pole_phase(fcv, f0, fs200, 1);
    p3_0 = discrete_pole_phase(fcv, f0, fs200, 3);
    p1_1 = discrete_pole_phase(fcv*(1+dVal), f0, fs200, 1);
    p3_1 = discrete_pole_phase(fcv*(1+dVal), f0, fs200, 3);
    e1 = p1_1 - p1_0; e3 = p3_1 - p3_0;
    xHat = (e3 - 3*e1) / det13;
    tauHat_ns = (K1*e3 - K3*e1) / (det13 * 2*pi*f0) * 1e9;
    phiTrue_mrad = e1 * 1e3;
    phiEst_mrad  = (K1 * xHat) * 1e3; % linearized pole phase estimate
    linRows{end+1} = struct('drift_pct', dVal*100, 'true_pole_mrad', phiTrue_mrad, ...
        'lin_err_mrad', phiEst_mrad - phiTrue_mrad, 'false_delay_ns', tauHat_ns);
    fprintf('  Drift=%5.2f%%: true=%.4f mrad, linErr=%+.5f mrad, falseDelay=%+.3f ns\n', ...
        dVal*100, phiTrue_mrad, phiEst_mrad - phiTrue_mrad, tauHat_ns);
end
cf3.linearization_sweep = linRows;

% (b) Unmodeled 2nd-order AAF pole drift (realistic analog AAF before 1.36 MSPS ADC)
aafRows = {};
aafSpecs = [80e3, 0.01; 120e3, 0.01; 200e3, 0.01; 200e3, 0.05];
for ai = 1:size(aafSpecs, 1)
    faaf = aafSpecs(ai, 1); daaf = aafSpecs(ai, 2);
    % Additional phase from 1st-order AAF pole at faaf shifting by daaf
    dp1 = -atan(f0/(faaf*(1+daaf))) + atan(f0/faaf);
    dp3 = -atan(3*f0/(faaf*(1+daaf))) + atan(3*f0/faaf);
    xHat = (dp3 - 3*dp1) / det13;
    tauHat_ns = (K1*dp3 - K3*dp1) / (det13 * 2*pi*f0) * 1e9;
    % Main gyro phase error = dp1 - K1*xHat (if only K1*xHat is compensated)
    rem_mrad = (dp1 - K1*xHat) * 1e3;
    aafRows{end+1} = struct('f_aaf_kHz', faaf/1e3, 'aaf_drift_pct', daaf*100, ...
        'true_aaf_mrad', dp1*1e3, 'misattributed_pole_mrad', K1*xHat*1e3, ...
        'residual_gyro_mrad', rem_mrad, 'false_delay_ns', tauHat_ns);
    fprintf('  AAF %.0fkHz +%g%% drift: trueAAF=%.4f mrad -> poleEst=%+.4f, resid=%+.4f mrad, falseDelay=%+.3f ns\n', ...
        faaf/1e3, daaf*100, dp1*1e3, K1*xHat*1e3, rem_mrad, tauHat_ns);
end
cf3.aaf_second_pole = aafRows;

% (c) Main-chain out-of-band orthogonal pilot pairs (h1, h2) avoiding 1*f0 gyro carrier!
pairsH = [1, 3; 2, 5; 3, 5; 3, 7; 4, 7; 5, 9];
pairRows = {};
for pi = 1:size(pairsH, 1)
    h1 = pairsH(pi, 1); h2 = pairsH(pi, 2);
    [Ka, Kb] = pole_sens(fcv, f0, fs200, h1, h2);
    detH = h1*Kb - h2*Ka;
    % Noise amplification on pole phase K1*xHat assuming equal phase std sigma_phi on both tones
    % Wait: higher harmonic attenuated by C/V gain |H(h*f0)| = 1/sqrt(1+(h*f0/fcv)^2), so sigma_phi(h) ~ 1/|H(h)|
    g1 = 1 / sqrt(1 + (h1*f0/fcv)^2);
    g2 = 1 / sqrt(1 + (h2*f0/fcv)^2);
    % xHat = (h1*e2 - h2*e1) / detH -> std(K1*xHat)/sigma_base = |K1/detH| * sqrt((h1/g2)^2 + (h2/g1)^2)
    noiseAmp = abs(K1 / detH) * sqrt((h1/g2)^2 + (h2/g1)^2);
    delayAmp = (1 / abs(detH)) * sqrt((Ka/g2)^2 + (Kb/g1)^2);
    pairRows{end+1} = struct('h1', h1, 'h2', h2, 'f1_kHz', h1*f0/1e3, 'f2_kHz', h2*f0/1e3, ...
        'avoids_carrier', double(h1 > 1), 'abs_det', abs(detH), ...
        'pole_noise_amp', noiseAmp, 'delay_noise_amp', delayAmp);
    fprintf('  Pilot (%d,%d) = (%.1f, %.1f) kHz | avoids1f0=%d | |det|=%.4f | poleNoiseAmp=%.2fx | delayAmp=%.2fx\n', ...
        h1, h2, h1*f0/1e3, h2*f0/1e3, double(h1>1), abs(detH), noiseAmp, delayAmp);
end
cf3.main_chain_pilot_pairs = pairRows;
res.cf3 = cf3;

%% CF-4: build92_ef Anti-Windup Fix & DAC Bit-Width (14b / 16b / 20b) Coherent Quantization Comparison
fprintf('\n=== CF-4: Gated EF Anti-Windup & 14b/16b/20b Coherent Quantization ===\n');
cf4 = struct();
% (a) Overload windup: original build92_ef vs clamped anti-windup (|r| <= 0.5 LSB)
overLsbs = [0.03125, 0.125, 1.0, 2.0];
awRows = {};
for ov = overLsbs
    % Simulate 200 active ticks at fullscale + ov LSB, 600 gap ticks, then reopen at 0
    lim = 32767;
    uAct = (lim + ov) * ones(200, 1);
    uSeq = [uAct; zeros(600, 1); zeros(200, 1)];
    gateSeq = [ones(200,1); zeros(600,1); ones(200,1)];
    [endOrig, reopenOrig, peakOrig] = sim_gated_ef(uSeq, gateSeq, lim, false);
    [endFix,  reopenFix,  peakFix]  = sim_gated_ef(uSeq, gateSeq, lim, true);
    awRows{end+1} = struct('overLsb', ov, 'orig_endCarry', endOrig, 'orig_firstReopen', reopenOrig, ...
        'orig_peak', peakOrig, 'fixed_endCarry', endFix, 'fixed_firstReopen', reopenFix, 'fixed_peak', peakFix);
    fprintf('  Overload +%.5g LSB: orig reopen=%+6.1f LSB (peak=%5.1f) -> anti-windup reopen=%+4.1f LSB (peak=%.2f)\n', ...
        ov, reopenOrig, peakOrig, reopenFix, peakFix);
end
cf4.anti_windup = awRows;

% (b) Coherent odd-fundamental residual across 14b (AD9707), 16b (N200), 20b (DAC11001B)
% Maintain drive amplitude ~ 0.04 V on 1 Vpp (±0.5 V -> fullscale 2^(B-1) = 0.5 V)
bitsList = [14, 16, 20];
nPts = 200;
nFrames = 200;
bitRows = {};
for B = bitsList
    fsCode = 2^(B-1); % 0.5 V fullscale (matches dac91 32768 for 16b, ±0.48 V clamp)
    ampV = 0.035; % typical small sustain drive amplitude
    % Simulate slight +/- 10 urad/s asymmetry (phase shift delta = 1e-4 rad)
    oddRnd = measure_odd_fund(B, nPts, nFrames, ampV, 'round');
    oddEf1 = measure_odd_fund(B, nPts, nFrames, ampV, 'ef1');
    oddDef2 = measure_odd_fund(B, nPts, nFrames, ampV, 'def2');
    lsb_uV = 1e6 / 2^B;
    bitRows{end+1} = struct('bits', B, 'lsb_uV', lsb_uV, ...
        'round_odd_uV', oddRnd * lsb_uV, 'round_odd_lsb', oddRnd, ...
        'ef1_odd_uV',   oddEf1 * lsb_uV, 'ef1_odd_lsb',   oddEf1, ...
        'def2_odd_uV',  oddDef2 * lsb_uV,'def2_odd_lsb',  oddDef2);
    fprintf('  DAC %2d-bit (LSB=%6.2f uV): oddFund round=%.4f uV (%.4f LSB) | ef1=%.5f uV | def2_res=%.5f uV\n', ...
        B, lsb_uV, oddRnd*lsb_uV, oddRnd, oddEf1*lsb_uV, oddDef2*lsb_uV);
end
cf4.dac_bitwidth_comparison = bitRows;
res.cf4 = cf4;

% Write JSON
txt = jsonencode(res, 'PrettyPrint', true);
fid = fopen(outJson, 'w', 'n', 'UTF-8');
fwrite(fid, txt, 'char');
fclose(fid);
fprintf('\nSaved MATLAB counterfactual results to %s\n', outJson);
end

function [mechRate, navRate, angStd] = eval_trace_cf1(r, proj, f, p, nRate)
% Compute mechanical azimuth rate (from true plant x,y,vx,vy) and compensated nav rate
w = 2*pi*p.f0;
X = r.x; Y = r.y; VX = r.vx / w; VY = r.vy / w;
E  = X.^2 + Y.^2 + VX.^2 + VY.^2;
C2 = X.^2 - Y.^2 + VX.^2 - VY.^2;
S2 = 2*(X.*Y + VX.*VY);
azMech = 0.5 * unwrap(atan2(S2, C2));
idx = (r.t > 1.2 & r.t <= 2.2);
tW = r.t(idx); tW = tW - mean(tW);
mechRate = (tW' * (azMech(idx) - mean(azMech(idx)))) / (tW' * tW) * 1e6;
if nRate == 200
    [angNav, ~] = bias92(r, 0, f, 4);
    navRate = (tW' * (angNav(idx) - mean(angNav(idx)))) / (tW' * tW) * 1e6;
else
    % At N=800 use raw measured azimuth detrended std and raw rate
    angNav = r.az;
    navRate = (tW' * (angNav(idx) - mean(angNav(idx)))) / (tW' * tW) * 1e6;
end
% Angle noise std (high-pass detrended residual on measured r.az)
aW = r.az(idx);
pFit = polyfit(tW, aW, 1);
angStd = std(aW - polyval(pFit, tW)) * 1e6;
end

function v = safe_t(t, idx)
if isempty(idx) || isnan(idx), v = NaN; else, v = t(idx); end
end

function r = ols_rate(a, w)
x = (0:w-1)' - (w-1)/2;
r = filter(flipud(x) * 1700e3 / (x'*x), 1, a);
end

function [direction, valid, slow] = direction93_zthr(rate80, rate480, ready, angleValid, blank, zThr)
% Exact copy of direction93.m with configurable zThr (0.100 vs 0.0848516)
f = double(rate80(:)); s = double(rate480(:)); n = numel(f);
gate = ready(:)==1 & angleValid(:)==1 & blank(:)==0 & abs(f)<1e3 & abs(s)<1e3;
f(~gate) = 0; s(~gate) = 0;
slow = rolling_m(s, 170); near = rolling_m(s, 51);
fast = rolling_m(rolling_m(f, 255), 255);
forecast = .4*fast + .6*near + .5*(near - slow);
prior = [zeros(425,1); slow(1:end-425)];
direction = zeros(n,1); history = false; run = 0; prev = 0; spike = 0; q = zeros(230,1);
for k = 1:n
    history = history || (~gate(k) && run > 0);
    if gate(k), run = min(1155, run + 1); else, run = 0; end
    hot = double(gate(k) && run <= 300 && abs(s(k)) > .020);
    j = mod(k-1, 230) + 1; spike = spike + hot - q(j); q(j) = hot;
    readyNow = run >= 1155 || (~history && run >= 300 && spike == 0);
    a = sign(near(k)); jmag = abs(near(k));
    u = a*fast(k); l = a*slow(k); h = a*forecast(k);
    steady = l > .006 && u > 0;
    turn = run > 680 && a*prior(k) < -.006 && u > .006 && h > .0065;
    enter = jmag > .004 && (steady || turn);
    hold = jmag > .002 && (h > .003 || (l > .006 && jmag > .0055 && u > 0));
    ok = readyNow && abs(f(k) - s(k)) < zThr && hold && (enter || prev == a);
    c = a * double(ok);
    if c == prev, direction(k) = c; end
    prev = c;
end
valid = double(direction ~= 0);
end

function [direction, valid] = direction94_proto(rate80, rate480, ready, angleValid, blank)
% Clean principled 2-stage decoupled prototype:
% - Frozen zThr = 0.0848516 (NO silent relaxation!)
% - Strict slow confirmation (same anti-false-alarm bar as direction92)
% - Fast independent GLRT/CUSUM-like revocation: drops old direction immediately when
%   fast 200-frame MA of r80 falls below +2.0 urad/s in current direction for 40 frames
f = double(rate80(:)); s = double(rate480(:)); n = numel(f);
gate = ready(:)==1 & angleValid(:)==1 & blank(:)==0 & abs(f)<1e3 & abs(s)<1e3;
f(~gate) = 0; s(~gate) = 0;
slow = rolling_m(s, 170);
near = rolling_m(s, 51);
fast200 = rolling_m(f, 200);
fastTri = rolling_m(rolling_m(f, 200), 200);
zThr = 0.08485160462989885;
direction = zeros(n,1); history = false; run = 0; state = 0; revCnt = 0;
for k = 1:n
    history = history || (~gate(k) && run > 0);
    if gate(k), run = min(1155, run + 1); else, run = 0; end
    readyNow = run >= 1155 || (~history && run >= 340);
    agree = abs(f(k) - s(k)) <= zThr;
    if ~readyNow || ~agree
        state = 0; revCnt = 0;
    else
        if state == 0
            % Strict confirmation: both slow/near AND fastTri agree clearly above threshold
            a = sign(near(k));
            if a ~= 0 && a*near(k) > 0.0062 && a*fastTri(k) > 0.0055 && a*slow(k) > 0.0040
                state = a; revCnt = 0;
            end
        else
            % Decoupled fast revocation: fast200 drops below +2.5 urad/s for 25 consecutive frames
            % OR immediate flip if fast200 crosses -4.5 urad/s
            if state * fast200(k) < 0.0025
                revCnt = revCnt + 1;
            else
                revCnt = 0;
            end
            if revCnt >= 25 || (state * fast200(k) < -0.0045)
                state = 0; revCnt = 0;
            end
        end
    end
    direction(k) = state;
end
valid = double(direction ~= 0);
end

function v = rolling_m(x, w)
v = zeros(size(x)); z = 0;
for k = 1:numel(x)
    z = z + x(k);
    if k > w, z = z - x(k-w); end
    v(k) = z / w;
end
end

function ms = last_nonzero_ms(z, fs)
idx = find(z ~= 0, 1, 'last');
if isempty(idx), ms = 0; else, ms = idx * 1000 / fs; end
end

function ms = settled_ms(z, target, fs)
idx = find(z ~= target, 1, 'last');
if isempty(idx), ms = 0; elseif idx == numel(z), ms = NaN; else, ms = idx * 1000 / fs; end
end

function phi = discrete_pole_phase(fc, f0, fs, h)
z = exp(-2*pi*fc/fs);
w = 2*pi*h*f0/fs;
phi = atan2(-z*sin(w), 1 - z*cos(w));
end

function [K1, K2] = pole_sens(fc, f0, fs, h1, h2)
epsd = 1e-6;
K1 = (discrete_pole_phase(fc*(1+epsd), f0, fs, h1) - discrete_pole_phase(fc*(1-epsd), f0, fs, h1)) / (2*epsd);
K2 = (discrete_pole_phase(fc*(1+epsd), f0, fs, h2) - discrete_pole_phase(fc*(1-epsd), f0, fs, h2)) / (2*epsd);
end

function [endCarry, firstReopen, peakCum] = sim_gated_ef(uSeq, gateSeq, lim, clampAW)
r = 0; cum = 0; peakCum = 0; firstReopen = NaN; endCarry = 0;
reopenIdx = 801;
for k = 1:numel(uSeq)
    if gateSeq(k) > 0.5
        u = uSeq(k);
        if clampAW
            u = max(-lim, min(lim, u));
        end
        tot = u + r;
        q = max(-lim, min(lim, round(tot)));
        rNew = tot - q;
        if clampAW
            rNew = max(-0.5, min(0.5, rNew));
        end
        err = q - min(lim, max(-lim, uSeq(k)));
        if k == reopenIdx, firstReopen = q - uSeq(k); end
        r = rNew;
    else
        q = 0;
        err = 0;
    end
    if k == 200, endCarry = r; end
    cum = cum + err;
    peakCum = max(peakCum, abs(r));
end
end

function oddLsb = measure_odd_fund(B, nPts, nFrames, ampV, mode)
fsCode = 2^(B-1);
w0 = 2*pi/nPts;
n = (0:nPts-1)';
% Compare +delta vs -delta carrier phase (simulating +/- omega perturbation)
qPos = run_dac_mode(fsCode, ampV, w0, n, nFrames, +1e-4, mode);
qNeg = run_dac_mode(fsCode, ampV, w0, n, nFrames, -1e-4, mode);
% Odd fundamental component (projection onto exp(i*w0*n), RMS over frames)
ref = exp(1i * w0 * n) / (nPts / 2);
errOdd = 0.5 * ((qPos - qNeg) - (ampV*fsCode*(sin(w0*n + 1e-4) - sin(w0*n - 1e-4))));
oddLsb = abs(mean(errOdd' * ref));
end

function yLast = run_dac_mode(fsCode, ampV, w0, n, nFrames, dphi, mode)
lim = fsCode - 1;
a1 = 2*cos(w0); a2 = -1;
r1 = 0; r2 = 0;
acc = zeros(numel(n), 1);
for fr = 1:nFrames
    u = ampV * fsCode * sin(w0 * n + dphi);
    y = zeros(numel(n), 1);
    for k = 1:numel(n)
        if strcmp(mode, 'round')
            q = max(-lim, min(lim, round(u(k))));
        elseif strcmp(mode, 'ef1')
            tot = u(k) + r1;
            q = max(-lim, min(lim, round(tot)));
            r1 = max(-0.5, min(0.5, tot - q));
        else % 2nd-order resonant D-EF12 centered at f0 (zeros at exp(+/-j*w0))
            pred = a1 * r1 + a2 * r2;
            tot = u(k) + pred;
            q = max(-lim, min(lim, round(tot)));
            e = max(-1.5, min(1.5, tot - q));
            r2 = r1; r1 = e;
        end
        y(k) = q;
    end
    % Freeze states across 3*nPts off-window (gated)
    if fr > 20, acc = acc + y; end
end
yLast = acc / (nFrames - 20);
end
