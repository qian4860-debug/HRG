function o = replay94(r, p, b, project, scenario)
% 第94号导航离线复演：保持 #92 标定与 Guard 冻结不变，对比 direction92 / direction93 / direction94。
if nargin < 5, scenario = "clean"; end
o = replay92(r, project, frozen92(b.n, b.unit), p, b.phase, scenario);
o.motion92 = o.motion;
[o.motion93, ~, ~] = direction93(o.rate80, o.rate480, o.ready, o.angleValid, o.blank);
[o.motion, o.motionValid, o.slow] = direction94(o.rate80, o.rate480, o.ready, o.angleValid, o.blank);
assert(all(o.motionValid == double(o.motion ~= 0)));
assert(~any(o.motion(~o.ready | ~o.angleValid | o.blank)));
end
