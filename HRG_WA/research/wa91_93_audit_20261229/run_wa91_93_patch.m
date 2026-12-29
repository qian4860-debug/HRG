function run_wa91_93_patch()
% Fast ~30s patch to refine CF-2A with exact input93() (+/-600 ppm),
% verify exact mech_angle (dac93_score convention) on CF-1 matchedPSD vs unscaled,
% and refine direction94_proto (zero NaN, frozen zThr=0.0848516).
dirPath = fileparts(mfilename('fullpath'));
jsonPath = fullfile(dirPath, 'matlab_counterfactuals.json');
res = jsondecode(fileread(jsonPath));

proj = 'G:/学习资料/HRG/HRG_WA';
unified = fullfile(proj, 'HRG_WA_unified');
addpath(genpath(unified));

%% 1. Exact CF-2A with input93() (reproducing exact traces93_200.csv numbers!)
fprintf('=== CF-2A (Exact input93 +/-600 ppm) ===\n');
load_system(which('WA93_M2_N200.slx'));
c93 = onCleanup(@()close_system('WA93_M2_N200', 0));
specs = [ ...
    50,  7, -1, 1; ...
    50,  7,  0, 1; ...
    50,  7,  1, 1; ...
    50,  8, -1, 1; ...
    50,  9,  1, 1; ...
    100, 7,  0, 1; ...
    100, 8, -1, 1; ...
    100, 9,  1, 1 ...
];
cf2a = struct(); cf2a.cases = {};
for si = 1:size(specs, 1)
    u = specs(si, 1); gId = specs(si, 2); jVal = specs(si, 3); trk = specs(si, 4);
    [p, b] = case93(200, u, gId, jVal);
    [in, z] = input93('WA93_M2_N200', p, b, 0, trk, "clean");
    [r, ~] = probe93(sim(in), p, z);
    x = struct('r', r, 'p', p, 'b', b);
    o = replay93(x, proj, "clean");
    idxEval = (r.t > 1.2 & r.t <= 2.2);
    gate = (o.ready(:) == 1) & (o.angleValid(:) == 1) & (o.blank(:) == 0);

    % Inspect exact reasons for angleValid / ready / domain loss AFTER t=0.60 s
    post = (r.t >= 0.60);
    s3Limit = max(0.025, (u + 6)*0.00026 + 0.001);
    s3Exceed = post & (abs(r.s3(:)) > s3Limit);
    cvBad    = post & (r.cvValid(:) < 0.5);
    thBad    = post & (r.thermalOK(:) < 0.5);
    notDom   = post & (o.domain(:) < 0.5);
    notRdy   = post & (~o.ready(:));
    notAV    = post & (~o.angleValid(:));
    isBlk    = post & (o.blank(:) == 1);

    % Exact direction93 run/history trace
    histFlag = false; runCnt = 0; histFrame = NaN;
    firstReadyNow = NaN;
    for k = 1:numel(gate)
        if ~gate(k) && runCnt > 0 && ~histFlag
            histFlag = true; histFrame = k;
        end
        if gate(k), runCnt = min(1155, runCnt + 1); else, runCnt = 0; end
        if isnan(firstReadyNow) && ((~histFlag && runCnt >= 300) || runCnt >= 1155)
            firstReadyNow = k;
        end
    end
    firstAV = find(o.angleValid(:), 1);
    dropAfterAV = find(~gate & (1:numel(gate))' > firstAV);
    rec = struct( ...
        'unit', u, 'g', gId, 'j', jVal, 'track', trk, ...
        'eval_valid', nnz(o.angleValid(idxEval)), ...
        'eval_ready', nnz(o.ready(idxEval)), ...
        'eval_good', nnz(o.motion(idxEval) == sign(jVal) & jVal ~= 0), ...
        'eval_fls', nnz(o.motion(idxEval) ~= 0 & jVal == 0), ...
        'eval_epoch_max', max(o.epoch(idxEval)), ...
        'firstAV_s', safe_t(r.t, firstAV), ...
        'firstDropAfterAV_s', safe_t(r.t, first_or_nan(dropAfterAV)), ...
        'lastDropAfterAV_s', safe_t(r.t, last_or_nan(dropAfterAV)), ...
        'post06_s3Exceed', nnz(s3Exceed), ...
        'post06_cvBad', nnz(cvBad), ...
        'post06_thBad', nnz(thBad), ...
        'post06_notDom', nnz(notDom), ...
        'post06_notRdy', nnz(notRdy), ...
        'post06_notAV', nnz(notAV), ...
        'post06_blank', nnz(isBlk), ...
        'maxAbsS3_post06', max(abs(r.s3(post))), ...
        's3Limit', s3Limit, ...
        'historyTripped_s', safe_t(r.t, histFrame), ...
        'firstReadyNow_s', safe_t(r.t, firstReadyNow), ...
        'firstMotionInEval_s', safe_t(r.t, find(idxEval & o.motion == sign(jVal), 1)) ...
    );
    cf2a.cases{end+1} = rec;
    fprintf('  u=%3d g=%d j=%+d | valid=%4d good=%4d ep=%d | 1stAV=%.3fs | dropAfterAV=[%.3f..%.3f]s | post06(s3Ex=%d,cvBad=%d,thBad=%d,notDom=%d,notRdy=%d,blk=%d) | hist@%.3fs | 1stMot=%.3fs\n', ...
        u, gId, jVal, rec.eval_valid, rec.eval_good, rec.eval_epoch_max, rec.firstAV_s, ...
        rec.firstDropAfterAV_s, rec.lastDropAfterAV_s, rec.post06_s3Exceed, rec.post06_cvBad, ...
        rec.post06_thBad, rec.post06_notDom, rec.post06_notRdy, rec.post06_blank, ...
        rec.historyTripped_s, rec.firstMotionInEval_s);
end
clear c93;
res.cf2a_exact = cf2a;

%% 2. Exact mech_angle verification (dac93_score convention) on CF-1 key arms
fprintf('\n=== CF-1 Exact mech_angle Check (u=50 & u=100, unscaled vs matchedPSD vs zeroNoise) ===\n');
load_system(which('WA92_EF_N200.slx'));
c2 = onCleanup(@()close_system('WA92_EF_N200', 0));
cf1m = {};
for u = [50, 100]
    f200 = frozen92(200, u);
    for modeTag = {'unscaled', 'matchedPSD', 'zeroNoise'}
        tag = modeTag{1};
        [p, ~, ~] = case92(200, u, 50);
        p.betaDeg = 5.625; p.tempRate = 0; p.tempC = 25; p.seedOffset = 63001;
        if strcmp(tag, 'matchedPSD'), p.adcRms = p.adcRms*0.5; p.thermalRMS = p.thermalRMS*0.5;
        elseif strcmp(tag, 'zeroNoise'), p.adcRms = 0; p.thermalRMS = 0; end
        rM = zeros(1,2); rN = zeros(1,2); om = [-10, 10];
        for ji = 1:2
            pj = p; pj.omega = om(ji)*1e-6;
            r = capture91(sim(input91('WA92_EF_N200', pj, 2)), pj.frames);
            idx = (r.t > 1.2 & r.t <= 2.2);
            tW = r.t(idx); tW = tW - mean(tW);
            X = [r.x r.vx r.y r.vy]';
            R = X(1,:).^2 + X(2,:).^2 - X(3,:).^2 - X(4,:).^2;
            S = 2*(X(1,:).*X(3,:) + X(2,:).*X(4,:));
            aMech = -unwrap(atan2(S, R))' / (4 * pj.B);
            rM(ji) = 1e6 * (tW' * aMech(idx)) / (tW' * tW);
            aNav = bias92(r, 0, f200, 4);
            rN(ji) = 1e6 * (tW' * aNav(idx)) / (tW' * tW);
        end
        mPct = ((rM(2)-rM(1))/20 - 1)*100;
        nPct = ((rN(2)-rN(1))/20 - 1)*100;
        cf1m{end+1} = struct('unit', u, 'arm', tag, 'mechScalePct', mPct, 'navScalePct', nPct, 'readoutDeltaPct', nPct - mPct);
        fprintf('  u=%3d %-10s | mechScale=%+6.3f%% | navScale=%+6.3f%% | readout+comp delta=%+6.3f pp\n', ...
            u, tag, mPct, nPct, nPct - mPct);
    end
end
clear c2;
res.cf1_exact_mech = cf1m;

%% 3. Refined direction94_proto (zero NaN, frozen zThr=0.0848516, noise + glitch + dynamic check)
fprintf('\n=== CF-2B Refined direction94_proto Check ===\n');
fs = 1700;
% Static noise 7.5 & 10 urad
stRows = {};
for sig = [5.0, 7.5, 10.0]
    fls94 = 0; runs94 = 0;
    for sd = 1:50
        rng(94000 + round(sig*10)*100 + sd, 'twister');
        ang = sig * 1e-6 * randn(10*fs, 1);
        f = ols_rate(ang, 136); s = ols_rate(ang, 816);
        rdy = double((1:10*fs)' >= 816); val = rdy; blk = zeros(10*fs, 1);
        d94 = direction94_clean(f, s, rdy, val, blk);
        fls94 = fls94 + nnz(d94 ~= 0);
        runs94 = runs94 + double(any(d94 ~= 0));
    end
    stRows{end+1} = struct('noise_urad', sig, 'fls94_frames', fls94, 'fls94_runs', runs94);
    fprintf('  94clean Static noise=%.1f urad (50x10s): fls=%d (%d runs)\n', sig, fls94, runs94);
end
% Glitch 12 urad/s x 200 ms (30 seeds)
flsG94 = 0;
for sd = 1:30
    rng(95100 + sd, 'twister');
    rt = zeros(6*fs, 1); rt(round(2.5*fs):(round(2.5*fs)+340-1)) = 12;
    ang = (cumsum(rt)/fs + 5.0*randn(6*fs, 1))*1e-6;
    f = ols_rate(ang, 136); s = ols_rate(ang, 816);
    rdy = double((1:6*fs)' >= 816); val = rdy; blk = zeros(6*fs, 1);
    d94 = direction94_clean(f, s, rdy, val, blk);
    flsG94 = flsG94 + nnz(d94 ~= 0);
end
fprintf('  94clean Glitch 12 urad/s x 200 ms (30 seeds): fls=%d (vs 92=3735, 93=8194)\n', flsG94);

% 100-seed Dynamic
M = 2*fs; rates = [0 10 -10 0 -10 10]; rVec = repelem(rates(:), M); nDyn = numel(rVec);
stop94 = zeros(100,1); rev94 = zeros(100,2); opp94 = zeros(100,2); flsS94 = 0;
for sd = 1:100
    rng(96000 + sd, 'twister');
    ang = (cumsum(rVec)/fs + 5.0*randn(nDyn, 1))*1e-6;
    f = ols_rate(ang, 136); s = ols_rate(ang, 816);
    rdy = double((1:nDyn)' >= 816); val = rdy; blk = zeros(nDyn, 1);
    d94 = direction94_clean(f, s, rdy, val, blk);
    flsS94 = flsS94 + nnz(d94(1:M) ~= 0);
    I4 = (3*M+1):(4*M);
    stop94(sd) = last_nonzero_ms(d94(I4), fs);
    segIdx = [3, 6]; segSgn = [-1, 1];
    for k = 1:2
        Ik = ((segIdx(k)-1)*M+1):(segIdx(k)*M);
        rev94(sd,k) = settled_ms(d94(Ik), segSgn(k), fs);
        opp94(sd,k) = nnz(d94(Ik) == -segSgn(k));
    end
end
fprintf('  94clean 100-seed Dynamic: Stop mean/max=%.1f/%.1f ms | Rev mean/max=%.1f/%.1f ms | Opp mean/max=%.1f/%d | StatFls=%d\n', ...
    mean(stop94), max(stop94), mean(rev94(:)), max(rev94(:)), mean(opp94(:)), max(opp94(:)), flsS94);
res.cf2b_94clean = struct( ...
    'static_sweep', {stRows}, 'glitch12_fls', flsG94, ...
    'stop_mean_ms', mean(stop94), 'stop_max_ms', max(stop94), ...
    'rev_mean_ms', mean(rev94(:)), 'rev_max_ms', max(rev94(:)), ...
    'opp_mean_frames', mean(opp94(:)), 'opp_max_frames', max(opp94(:)), ...
    'static_fls', flsS94 ...
);

txt = jsonencode(res, 'PrettyPrint', true);
fid = fopen(jsonPath, 'w', 'n', 'UTF-8');
fwrite(fid, txt, 'char');
fclose(fid);
fprintf('Updated %s\n', jsonPath);
end

function v = safe_t(t, idx)
if isempty(idx) || isnan(idx), v = NaN; else, v = t(idx); end
end
function v = first_or_nan(x)
if isempty(x), v = NaN; else, v = x(1); end
end
function v = last_or_nan(x)
if isempty(x), v = NaN; else, v = x(end); end
end
function r = ols_rate(a, w)
x = (0:w-1)' - (w-1)/2;
r = filter(flipud(x) * 1700e3 / (x'*x), 1, a);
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

function [direction, valid] = direction94_clean(rate80, rate480, ready, angleValid, blank)
% Clean 2-stage decoupled prototype:
% - Preserves frozen zThr = 0.08485160462989885 (NO relaxation!)
% - Confirmer: identical anti-false-alarm stringency to direction92 (slow340 > 0.00677)
% - Fast Revoker: CUSUM on fast 255-frame MA of r80 detecting drop below +2.5 urad/s
%   (integrates deficit = max(0, 0.0045 - state*fast255), revokes when cusum > 0.45)
f = double(rate80(:)); s = double(rate480(:)); n = numel(f);
gate = ready(:)==1 & angleValid(:)==1 & blank(:)==0 & abs(f)<1e3 & abs(s)<1e3;
f(~gate) = 0; s(~gate) = 0;
slow = rolling_m(s, 340);
near = rolling_m(s, 85);
fast = rolling_m(f, 255);
fast425 = rolling_m(f, 425);
zThr = 0.08485160462989885;
direction = zeros(n,1); history = false; run = 0; state = 0; cusum = 0;
for k = 1:n
    history = history || (~gate(k) && run > 0);
    if gate(k), run = min(1155, run + 1); else, run = 0; end
    readyNow = run >= 1155 || (~history && run >= 475);
    agree = abs(f(k) - s(k)) <= zThr;
    if ~readyNow || ~agree
        state = 0; cusum = 0;
    else
        if state == 0
            a = sign(slow(k));
            if a ~= 0 && abs(slow(k)) > 0.006774163644984639 && a*fast425(k) > 0.002 && a*s(k) > 0
                state = a; cusum = 0;
            end
        else
            % One-sided Page CUSUM for drop/reversal of current direction
            % Under steady 10 urad/s, state*fast ~ 0.010 >> 0.004 -> cusum stays 0
            % Under stop (0) or reversal (-10), deficit accumulates rapidly!
            deficit = 0.0035 - state * fast(k);
            cusum = max(0, cusum + deficit);
            if cusum > 0.30 || (state * near(k) < 0.001)
                state = 0; cusum = 0;
            end
        end
    end
    direction(k) = state;
end
valid = double(direction ~= 0);
end
