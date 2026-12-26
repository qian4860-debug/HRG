function [r,a]=probe93(y,p,z)
% Compare the phase estimator using the identical measured temperature history.
v=y.yout;assert(v.numElements==34 || v.numElements==72);
fields=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86 predC active');
r=struct('t',(0:p.frames)'/1700);
for k=1:30
    value=double(v.getElement(k).Values.Data(:));assert(numel(value)==p.frames+1 && all(isfinite(value)));
    r.(fields{k})=value;
end
[a.A,a.B,a.phase,a.ok]=track93_phase(p,z.ia,z.qa,z.ib,z.qb,r.predC,r.thermalOK);
a.d=z.d;
a.err=zeros(1,4);keys={'A','B','phase','ok'};
for k=1:4
    a.err(k)=max(abs(double(v.getElement(v.numElements-4+k).Values.Data(:))-a.(keys{k})));
end
assert(max(a.err)<1e-7 && a.err(4)==0,'Tracker mismatch %.5g %.5g %.5g %.5g',a.err);
end
