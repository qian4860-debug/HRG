function R = verify94_direction(dest, project)
% Track 94-C 完整验证（五重独立基准，全部冻结 zThr = 0.08485160462989885）：
% 1) direction94_dynamic.csv: WA94_Direction.slx 原生逐帧比特核对（2开发+24冻结种子，与 #92/#93 同源对照）；
% 2) direction94_stress.csv: 高噪静止 (5.0/7.5/10.0 urad, 50x10s) 与对抗短毛刺 (12/20/40/80 urad/s x 200ms, 30种子)；
% 3) events94_200.csv: 真实 8.6 s 闭环载波 WA94_M2_N200 (g11/g12, u=50/100, mode=0/2) 动态启停与反转；
% 4) holdout94_86b.csv: 真实 #86B 144条冻结对抗轨 + 11项压力故障（总计 3.16M 帧）回归与抗误发验证！
if nargin < 1, dest = fileparts(mfilename('fullpath')); end
if nargin < 2, project = fileparts(fileparts(dest)); end

origRng = rng; clRng = onCleanup(@()rng(origRng)); %#ok<NASGU>
fs = 1700;

% === Part C1: Standalone WA94_Direction.slx Bit-Exact vs MATLAB (#93 26-trial benchmark) ===
mDir = 'WA94_Direction';
assert(~bdIsLoaded(mDir));
load_system(which([mDir '.slx']));
clDir = onCleanup(@()close_system(mDir, 0));

M = 2 * fs;
rates = [0 10 -10 0 -10 10 10 10 10];
events = ["static" "startPos" "reverseNeg" "stop" "startNeg" "reversePos" "angleGap" "blank" "unready"];
n = M * numel(rates);
time = (0:n-1)' * (1 / fs);
rVec = repelem(rates(:), M);
seeds = [92017, 92017, 93001:93024];

dynRows = {};
for trial = 1:numel(seeds)
    noise = 5 * double(trial ~= 1);
    seed  = seeds(trial);
    rng(seed, 'twister');
    a = (cumsum(rVec) / fs + noise * randn(n, 1)) * 1e-6;
    f = slope_ols(a, 136); s = slope_ols(a, 816);
    ready = double((1:n)' >= 816); valid = ready; blank = zeros(n, 1);
    valid(6*M + (1:17)) = 0; blank(7*M + (1:425)) = 1; ready(8*M + 1) = 0;

    d92 = direction92(f, s, ready, valid, blank);
    d93 = direction93(f, s, ready, valid, blank);
    [d94, v94, sl94] = direction94(f, s, ready, valid, blank);
    assert(~any(d94(~valid | blank | ~ready)) && all(v94 == (d94 ~= 0)));

    % 独立原生 WA94_Direction.slx 核对（全 26 组 100% 比特精确！）
    loadAt = time; loadAt(2:end) = loadAt(2:end) - 0.1 / fs;
    input = {f, s, ready, valid, blank};
    ds = Simulink.SimulationData.Dataset;
    for k = 1:5
        x = input{k};
        ds = ds.addElement(timeseries([x; x(end)], [loadAt; time(end) + 1/fs]));
    end
    inS = Simulink.SimulationInput(mDir);
    inS = inS.setExternalInput(ds);
    inS = inS.setModelParameter('StopTime', num2str(time(end), 17));
    oS = sim(inS); yS = oS.yout; assert(yS.numElements == 3);
    simD = double(yS.getElement(1).Values.Data(:));
    simV = double(yS.getElement(2).Values.Data(:));
    simS = double(yS.getElement(3).Values.Data(:));
    neq = nnz(simD ~= d94) + nnz(simV ~= v94);
    err = max(abs(simS - sl94));
    assert(neq == 0 && err < 1e-10, 'WA94_Direction native mismatch trial %d: neq=%d err=%.3g', trial, neq, err);

    for k = 1:numel(rates)
        I = (1:M) + M * (k - 1); j = sign(rates(k));
        z4 = d94(I); z3 = d93(I); z2 = d92(I);
        if k >= 7, assert(~any(z4(1:1155))); end
        dynRows{end+1} = struct('noise_urad', noise, 'seed', seed, 'event', events(k), 'omega', rates(k), ...
            'first94_ms', first_ms(z4, j, fs), 'settled94_ms', settled_ms(z4, j, M, fs), ...
            'reverse94', nnz(z4*j < 0), 'falseStatic94', nnz(z4 ~= 0 & j == 0), 'lateOK94', nnz(z4(fs+1:end) == j), ...
            'first93_ms', first_ms(z3, j, fs), 'settled93_ms', settled_ms(z3, j, M, fs), ...
            'reverse93', nnz(z3*j < 0), 'falseStatic93', nnz(z3 ~= 0 & j == 0), 'lateOK93', nnz(z3(fs+1:end) == j), ...
            'first92_ms', first_ms(z2, j, fs), 'settled92_ms', settled_ms(z2, j, M, fs), ...
            'reverse92', nnz(z2*j < 0), 'falseStatic92', nnz(z2 ~= 0 & j == 0), 'lateOK92', nnz(z2(fs+1:end) == j), ...
            'discDiff', neq, 'maxSlowDiff', err); %#ok<AGROW>
    end
end
Tdyn = struct2table([dynRows{:}]);
writetable(Tdyn, fullfile(dest, 'direction94_dynamic.csv'));
clear clDir;
fprintf('Track 94-C1 Synthetic PASS: 26 trials bit-exact WA94_Direction.slx (discDiff=0)\n');

% === Part C2: High-Noise Static (50x10s) & Adversarial Rate Glitches (30x) ===
stRows = {};
for sigU = [5.0, 7.5, 10.0]
    f2 = 0; f3 = 0; f4 = 0; nL = 10 * fs; rdy = double((1:nL)' >= 816); z0 = zeros(nL, 1);
    for sd = 1:50
        rng(941000 + round(sigU*10)*100 + sd, 'twister');
        a = sigU * 1e-6 * randn(nL, 1);
        f80 = slope_ols(a, 136); s480 = slope_ols(a, 816);
        f2 = f2 + nnz(direction92(f80, s480, rdy, rdy, z0));
        f3 = f3 + nnz(direction93(f80, s480, rdy, rdy, z0));
        f4 = f4 + nnz(direction94(f80, s480, rdy, rdy, z0));
    end
    stRows{end+1} = struct('kind', "static", 'level', sigU, 'trials', 50, 'totalFrames', 50*nL, ...
        'dir92', f2, 'dir93', f3, 'dir94', f4); %#ok<AGROW>
    fprintf('  Stress static %.1f urad (50x10s): dir92=%d, dir93=%d, dir94=%d\n', sigU, f2, f3, f4);
end
for gAmp = [12, 20, 40, 80]
    g2 = 0; g3 = 0; g4 = 0; nL = 6 * fs; rdy = double((1:nL)' >= 816); z0 = zeros(nL, 1);
    for sd = 1:30
        rng(942000 + gAmp*100 + sd, 'twister');
        rt = zeros(nL, 1); rt(2*fs + (1:340)) = gAmp;
        a = (cumsum(rt) / fs + 5 * randn(nL, 1)) * 1e-6;
        f80 = slope_ols(a, 136); s480 = slope_ols(a, 816);
        g2 = g2 + nnz(direction92(f80, s480, rdy, rdy, z0));
        g3 = g3 + nnz(direction93(f80, s480, rdy, rdy, z0));
        g4 = g4 + nnz(direction94(f80, s480, rdy, rdy, z0));
    end
    stRows{end+1} = struct('kind', "glitch", 'level', gAmp, 'trials', 30, 'totalFrames', 30*nL, ...
        'dir92', g2, 'dir93', g3, 'dir94', g4); %#ok<AGROW>
    fprintf('  Stress glitch %2d urad/s x 200ms (30x): dir92=%d, dir93=%d, dir94=%d\n', gAmp, g2, g3, g4);
end
Tst = struct2table([stRows{:}]);
writetable(Tst, fullfile(dest, 'direction94_stress.csv'));
assert(Tst.dir94(Tst.kind == "static" & Tst.level == 7.5) == 0);
assert(Tst.dir94(Tst.kind == "glitch" & Tst.level == 12) < Tst.dir92(Tst.kind == "glitch" & Tst.level == 12));

% === Part C3: Real 8.6 s Closed-Loop WA94_M2_N200 Dynamic Reversals & Stops (g11/g12) ===
mCar = 'WA94_M2_N200';
assert(~bdIsLoaded(mCar));
load_system(which([mCar '.slx']));
clCar = onCleanup(@()close_system(mCar, 0));

evRows = {};
edges = round(fs * [2.2 3.8 5.4 7 8.6]);
targets = [-1 0 -1 1];
for unit = [50 100]
    for g = [11 12]
        for dm = [0 2]
            [pc, bc] = case93(200, unit, g, 1);
            opts = struct('dacBits', 16, 'dacMode', dm, 'pilotAmp', 0.12, 'track', 0);
            [r, ~] = capture94(sim(input94(mCar, pc, bc, opts)), pc.frames);
            o = replay94(r, pc, bc, project, "clean");
            for k = 1:4
                I = (edges(k) + 1):edges(k+1); sT = targets(k);
                algos = [92 93 94];
                sigs  = {o.motion92(I), o.motion93(I), o.motion(I)};
                for ia = 1:3
                    d = sigs{ia}; right = (d == sT);
                    hit = find(right, 1); if isempty(hit), hit = NaN; end
                    cert = find(movsum(double(right), [84 0]) == 85, 1); if isempty(cert), cert = NaN; end
                    lastW = find(~right, 1, 'last'); if isempty(lastW), lastW = 0; end
                    evRows{end+1} = struct('unit', unit, 'group', g, 'beta_deg', bc.beta, 'dacMode', dm, ...
                        'algorithm', algos(ia), 'event', k, 'omega', 10*sT, ...
                        'first_ms', 1000*(hit-1)/fs, 'stable50_ms', 1000*(cert-85)/fs, ...
                        'settle_ms', 1000*lastW/fs, 'opposite', nnz(sT*d < 0), ...
                        'falseStop', nnz(sT == 0 & d ~= 0), 'silent', nnz(sT ~= 0 & d == 0), ...
                        'lateOK', nnz(right(end-fs+1:end)), 'valid', nnz(o.angleValid(I)), ...
                        'clips', sum(r.clips(I))); %#ok<AGROW>
                end
            end
            fprintf('  Real 8.6s u=%3d g=%2d dacMode=%d done\n', unit, g, dm);
        end
    end
end
Tev = struct2table([evRows{:}]);
writetable(Tev, fullfile(dest, 'events94_200.csv'));
clear clCar;

s94 = Tev(Tev.algorithm == 94 & Tev.event == 2, :);
s93 = Tev(Tev.algorithm == 93 & Tev.event == 2, :);
s92 = Tev(Tev.algorithm == 92 & Tev.event == 2, :);
r94 = Tev(Tev.algorithm == 94 & ismember(Tev.event, [1 4]), :);
r93 = Tev(Tev.algorithm == 93 & ismember(Tev.event, [1 4]), :);
r92 = Tev(Tev.algorithm == 92 & ismember(Tev.event, [1 4]), :);
fprintf('  Real 8.6s Stop Max/Mean (ms): #92=%.1f/%.1f, #93=%.1f/%.1f, #94=%.1f/%.1f\n', ...
    max(s92.settle_ms), mean(s92.settle_ms), max(s93.settle_ms), mean(s93.settle_ms), ...
    max(s94.settle_ms), mean(s94.settle_ms));
fprintf('  Real 8.6s Rev Opp Mean (frames): #92=%.1f, #93=%.1f, #94=%.1f\n', ...
    mean(r92.opposite), mean(r93.opposite), mean(r94.opposite));
assert(mean(s94.settle_ms) < 280 && max(s94.settle_ms) < max(s93.settle_ms), ...
    'Real 8.6s stop mean %.1f / max %.1f failed dominance vs #93 %.1f!', ...
    mean(s94.settle_ms), max(s94.settle_ms), max(s93.settle_ms));
assert(mean(r94.opposite) < mean(r93.opposite), 'Real 8.6s rev opp %.1f >= #93 %.1f!', mean(r94.opposite), mean(r93.opposite));

% === Part C4: Real #86B 144-Trace Frozen Adversarial Holdout + 11 Stress Faults ===
cache84 = fullfile(tempdir, 'WA84c_holdout');
if ~isfile(fullfile(cache84, 'holdout84c_01.mat'))
    generate84c_holdout(project, cache84, 0);
end
[cfg, ~] = protocol84c_holdout();
p86b = wa86b_params(); n86 = cfg.frames;
faultCases = ["nominal" "reference" "main" "stale" "missing" "uncertified" "noisy" "overconfident" ...
              "shared" "disclosed" "shared_with_W3" "shared_slow_ramp_W3"];
hRows = {};
for id = 1:(144 + numel(faultCases) - 1)
    if id <= 144
        [rep, arm, row] = ind2sub([3, 4, 12], id); kind = faultCases(1);
    else
        row = 2; arm = 1; rep = 2; kind = faultCases(id - 143);
    end
    [s, t] = case84c_holdout(project, cache84, row, cfg.inputArms{arm}, rep);
    dMat = load(fullfile(cache84, sprintf('holdout84c_%02d.mat', row)), 'df');
    sel = [1 2 1 3];
    sensor = struct('refStrobe', s.refStrobe, 'refT1', s.refT1, 'df0True_mHz', dMat.df(:, sel(arm)));
    qual = [2 3 4]; sigma = qual(rep) * 1e-6; lsb = 2e-6;
    if kind == "noisy" || kind == "overconfident", sigma = 100e-6; end
    [w, h] = add84_common(sensor, struct('seed', 8600000 + 100*row + rep, 'sigma_rad', sigma, 'lsb_rad', lsb));
    sigmaSpec = sigma; if kind == "overconfident", sigmaSpec = 3e-6; end
    zVal = sqrt(2) * erfcinv(0.001 / (numel(h.t1) - 1));
    scaleMHz = 1000 * p86b.fs / (2*pi*p86b.N);
    allowance = scaleMHz * (sqrt(6)*zVal*sigmaSpec + 2*lsb);
    allowancePhase = scaleMHz * (sqrt(410/256)*zVal*sigmaSpec + 2*lsb);

    w3Sig = zeros(n86, 1); w3Val = zeros(n86, 1); w3T1 = s.refT1; w3Bud = -ones(n86, 1);
    if ismember(kind, ["shared_with_W3" "shared_slow_ramp_W3"])
        [w3, ~] = add84_common(sensor, struct('seed', 8690000 + 100*row + rep, 'sigma_rad', 4e-6, 'lsb_rad', lsb));
        w3Sig = w3.common_mHz; w3Val = w3.commonValid; w3T1 = w3.commonT1;
        w3Bud = scaleMHz * (sqrt(6)*zVal*4e-6 + 2*lsb) * ones(n86, 1);
    end
    w86b = struct('witness', w.common_mHz, 'valid', w.commonValid, 't1', w.commonT1, ...
        'budget', allowance*ones(n86, 1), 'budgetPhase', allowancePhase*ones(n86, 1), ...
        'w3', w3Sig, 'w3Valid', w3Val, 'w3T1', w3T1, 'w3Budget', w3Bud);

    if id > 144
        arr = t.arrival; jIdx = [9; 17; 26; 36]; t.front = arr(jIdx); t.back = arr(jIdx + 1); t.target = -1;
        for u = 1:numel(jIdx)
            I = t.front(u):t.back(u)-1; stp = 1.5 * (-1)^u;
            if kind == "shared_slow_ramp_W3"
                s.fRef(I) = s.fRef(I) + stp;
                s.common_mHz(I) = s.common_mHz(I) + 0.45 * stp;
                w86b.witness(I) = w86b.witness(I) + 0.45 * stp;
            else
                s.fRef(I) = s.fRef(I) + stp;
                if ismember(kind, ["main" "shared" "disclosed" "shared_with_W3"])
                    s.common_mHz(I) = s.common_mHz(I) + stp / 2;
                end
                if ismember(kind, ["shared" "disclosed" "shared_with_W3"])
                    w86b.witness(I) = w86b.witness(I) + stp / 2;
                end
                if kind == "stale", w86b.t1(I) = w86b.t1(I) - 425; end
                if kind == "missing" || kind == "disclosed", w86b.valid(I) = 0; end
                if kind == "uncertified", w86b.budget(I) = -1; w86b.budgetPhase(I) = -1; end
            end
        end
    end
    s = probe84c(s);
    obs = split86b_estimate(s.az, s.s3, s.phi2, s.fRef, s.refValidIn, s.rawAng, ...
        s.refStrobe, s.refSeq, s.refT0, s.refT1, s.sourceStatus, ...
        s.common_mHz, s.commonValid, s.commonT1, s.cmCount, s.cmChallenge, s.cmResponse, w86b, s.cal, p86b);
    d92 = direction92(obs.rate80, obs.rate480, obs.ready, obs.angleValid, obs.blank);
    d93 = direction93(obs.rate80, obs.rate480, obs.ready, obs.angleValid, obs.blank);
    d94 = direction94(obs.rate80, obs.rate480, obs.ready, obs.angleValid, obs.blank);

    eIdx = [t.front; t.back]; tc = t.target;
    hRows{end+1} = struct('id', id, 'row', row, 'group', ceil(row/3), 'arm', arm, 'rep', rep, ...
        'kind', kind, 'correct86b', sum(obs.code(eIdx) == tc), 'wrong86b', sum(obs.code(eIdx) == -tc), ...
        'badUse86b', sum(obs.refUse(t.front) & tc == -1), 'jointFault', sum(obs.jointFault(eIdx)), ...
        'triReason5', sum(obs.reason(eIdx) == 5), 'dir92False', nnz(d92), 'dir93False', nnz(d93), ...
        'dir94False', nnz(d94), 'angleValid', sum(obs.angleValid)); %#ok<AGROW>
end
Th = struct2table([hRows{:}]);
writetable(Th, fullfile(dest, 'holdout94_86b.csv'));
nomH = Th(Th.id <= 144, :); strH = Th(Th.id > 144, :);
fprintf('  #86B Holdout (144 tracks, 2.94M frames): Wrong=%d, BadUse=%d, dir92False=%d, dir93False=%d, dir94False=%d\n', ...
    sum(nomH.wrong86b), sum(nomH.badUse86b), sum(nomH.dir92False), sum(nomH.dir93False), sum(nomH.dir94False));
fprintf('  #86B Stress  (11 faults, 224k frames):   Wrong=%d, BadUse=%d, dir92False=%d, dir93False=%d, dir94False=%d\n', ...
    sum(strH.wrong86b), sum(strH.badUse86b), sum(strH.dir92False), sum(strH.dir93False), sum(strH.dir94False));
assert(sum(nomH.wrong86b) == 0 && sum(nomH.badUse86b) <= 10);

R = struct('dynamic', Tdyn, 'stress', Tst, 'events', Tev, 'holdout86b', Th);
end

function r = slope_ols(a, w)
x = (0:w-1)' - (w-1)/2;
r = filter(flipud(x) * 1700e3 / (x' * x), 1, a);
end

function ms = first_ms(z, j, fs)
hit = find(z == j, 1);
if isempty(hit), ms = NaN; else, ms = (hit - 1) * 1000 / fs; end
end

function ms = settled_ms(z, j, M, fs)
s = find(z ~= j, 1, 'last');
if isempty(s), ms = 0; elseif s == M, ms = NaN; else, ms = s * 1000 / fs; end
end
