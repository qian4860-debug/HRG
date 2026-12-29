function R = link94(dest, project, units)
% 第94号零外部见证口全通闭环导航 WA94_Nav_N200.slx 逐口精确核对（0 输入 / 76 纯标量输出）：
% 端口 1..30 & 69..76（载波30口 + 主链双音8口）与独立 WA94_M2_N200.slx 精确核对；
% 端口 31..68（#92 冻结 Guard + direction94 方向机 38 口）与 MATLAB replay94 精确核对。
if nargin < 1, dest = fileparts(mfilename('fullpath')); end
if nargin < 2, project = fileparts(fileparts(dest)); end
if nargin < 3, units = [50 100]; end

mNav = 'WA94_Nav_N200';
mCar = 'WA94_M2_N200';
assert(~bdIsLoaded(mNav) && ~bdIsLoaded(mCar));
load_system(which([mNav '.slx'])); clNav = onCleanup(@()close_system(mNav, 0));
load_system(which([mCar '.slx'])); clCar = onCleanup(@()close_system(mCar, 0));

navKeys = strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold bias probeCode cmValid common domain witnessCV witnessW3 reference_mHz qualified profileReason correction motion motionValid slow localDf');
contNav = strsplit('df angle_corr rate80 rate480 angle_rad bound_rad U86 residual86 bias common witnessCV witnessW3 reference_mHz correction slow localDf');
discCar = strsplit('clips cvValid thermalOK active');
mpKeys  = {'fitA', 'fitB', 'diff_mrad', 'tauA_ns', 'tauB_ns', 'pilotValid', 'delayAlarm', 'fastMode'};
discMp  = {'pilotValid', 'delayAlarm', 'fastMode'};

rows = {}; checks = {};
% 覆盖洁净盲测、g7极点翻转、g8/g9极点阶跃+温变、g10缺失/故障包、g11 8.6s 动态启停反转
plan = [
%  g   dacMode  track   j   scenarioIdx (1=clean, 2=missing, 3=packet)
   1      2       0    -1       1;
   1      2       0     1       1;
   7      2       1     0       1;
   8      2       1     0       1;
   9      2       1     1       1;
  10      2       1     0       2;
  10      2       1     0       3;
  11      2       0     1       1;
];
scenNames = ["clean", "missing", "packet"];

for unit = units
    for idx = 1:size(plan, 1)
        g = plan(idx, 1); dm = plan(idx, 2); trk = plan(idx, 3); j = plan(idx, 4);
        sc = scenNames(plan(idx, 5));
        [p, b] = case93(200, unit, g, j);
        opts = struct('dacBits', 16, 'dacMode', dm, 'adcBits', 20, 'adcNoiseV', 5.27e-6, ...
            'pilotAmp', 0.12, 'track', trk, 'scenario', sc);

        yNav = sim(input94(mNav, p, b, opts));
        vNav = yNav.yout; assert(vNav.numElements == 76);

        yCar = sim(input94(mCar, p, b, opts));
        [r, mp] = capture94(yCar, p.frames);
        o = replay94(r, p, b, project, sc);

        carNames = fieldnames(r); carNames = carNames(2:end); assert(numel(carNames) == 30);
        for k = 1:76
            if k <= 30
                key = carNames{k}; ref = r.(key); di = ismember(key, discCar);
            elseif k <= 68
                key = navKeys{k - 30}; ref = o.(key); di = ~ismember(key, contNav);
            else
                key = mpKeys{k - 68}; ref = mp.(key); di = ismember(key, discMp);
            end
            simVal = double(vNav.getElement(k).Values.Data(:));
            ref = double(ref(:));
            assert(numel(simVal) == p.frames + 1 && numel(ref) == p.frames + 1 && all(isfinite(simVal + ref)), key);
            maxAbs = max(abs(simVal - ref));
            neq = nnz(simVal ~= ref);
            ok = double((di && neq == 0) || (~di && maxAbs < 1e-7));
            if ~ok
                fprintf('LINK94 MISMATCH u=%d id=%d port=%d %s maxAbs=%.4g neq=%d\n', unit, idx, k, key, maxAbs, neq);
            end
            rows{end+1} = struct('unit', unit, 'id', idx, 'g', g, 'dacMode', dm, 'track', trk, ...
                'j', j, 'scenario', sc, 'port', k, 'key', string(key), 'frames', numel(ref), ...
                'discrete', double(di), 'maxAbs', maxAbs, 'diff', neq, 'pass', ok); %#ok<AGROW>
        end
        if sc == "missing", assert(~any(o.angleValid | o.motion)); end
        if sc == "packet",  assert(~any(o.angleValid(1488:2337) | o.motion(1488:2337))); end
        checks{end+1} = struct('unit', unit, 'id', idx, 'g', g, 'track', trk, 'scenario', sc, ...
            'qualified', o.qualified(end), 'angleValid', sum(o.angleValid), 'published', nnz(o.motion), ...
            'endValid', o.angleValid(end), 'epoch', o.epoch(end), 'pilotValid', sum(mp.pilotValid), ...
            'fastFrames', sum(mp.fastMode)); %#ok<AGROW>
        fprintf('  LINK94 u=%3d id=%d g=%2d sc=%-7s: valid=%d, pub=%d, ep=%d, 76/76 OK\n', ...
            unit, idx, g, sc, sum(o.angleValid), nnz(o.motion), o.epoch(end));
    end
end
D = struct2table([rows{:}]);
S = struct2table([checks{:}]);
writetable(D, fullfile(dest, 'linked94_200.csv'));
writetable(S, fullfile(dest, 'status94_200.csv'));
assert(all(D.pass == 1), 'link94 failed on %d ports!', nnz(D.pass ~= 1));
R = struct('portsChecked', height(D), 'maxContErr', max(D.maxAbs(D.discrete == 0)), ...
    'totalDiscDiff', sum(D.diff(D.discrete == 1)), 'status', S);
fprintf('LINK94 PASS: %d port-runs, discDiff=%d, maxContErr=%.3e\n', ...
    R.portsChecked, R.totalDiscDiff, R.maxContErr);
end
