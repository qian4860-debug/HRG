function [o,guard]=replay93(x,project,scenario)
% Calibrations and angle path are frozen. Only the decision stage is changed.
if nargin<3,scenario="clean";end
o=replay92(x.r,project,frozen92(x.b.n,x.b.unit),x.p,x.b.phase,scenario);
o.previous=o.motion;
[priorD,priorV,priorS]=direction93(o.rate80,o.rate480,o.ready,o.angleValid,o.blank);
% #92 order (sum + new) - expired vs SLX (new - expired) + sum.
% The decision parameters and the underlying angles stay frozen.
[o.rate80,guard.fastDirect]=rates93(o.angle_corr,136);
[o.rate480,guard.slowDirect]=rates93(o.angle_corr,816);
[o.motion,o.motionValid,o.slow]=direction93(o.rate80,o.rate480,o.ready,o.angleValid,o.blank);
guard.changed=nnz(priorD~=o.motion)+nnz(priorV~=o.motionValid);
guard.slowDelta=max(abs(o.slow-priorS));
assert(guard.changed==0);
assert(all(o.motionValid==double(o.motion~=0)));
assert(~any(o.motion(~o.ready | ~o.angleValid | o.blank)));
end
