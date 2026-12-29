function [r, mp] = capture94(y, frames)
% 提取 WA94_M2_N200 (38口) 或 WA94_Nav_N200 (76口) 的基础载波 30 口与主链双音 8 口遥测。
v = y.yout;
assert(v.numElements == 38 || v.numElements == 76, 'Unexpected port count %d', v.numElements);
fields = strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86 predC active');
r = struct('t', (0:frames)' / 1700);
for k = 1:30
    val = double(v.getElement(k).Values.Data(:));
    assert(numel(val) == frames + 1 && all(isfinite(val)), 'Bad data on port %d', k);
    r.(fields{k}) = val;
end
mpFields = {'fitA', 'fitB', 'diff_mrad', 'tauA_ns', 'tauB_ns', 'pilotValid', 'delayAlarm', 'fastMode'};
base = 30;
if v.numElements == 76, base = 68; end
mp = struct();
for k = 1:8
    val = double(v.getElement(base + k).Values.Data(:));
    assert(numel(val) == frames + 1 && all(isfinite(val)), 'Bad pilot port %d', k);
    mp.(mpFields{k}) = val;
end
end
