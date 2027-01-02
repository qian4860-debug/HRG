function x=capture97(y,p,b)
% 读取 WA97_Nav_N200 全部 78 路公开标量端口（前 76 路与 #94/#96 完全同序同量纲，77=fixedSatTotal，78=fixedPeakWord）。
v=y.yout;
assert(v.numElements==78,'Expected 78 ports, got %d',v.numElements);
frames=p.frames;
rFields=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86 predC active');
r=struct('t',(0:frames)'/1700);
for k=1:30
    a=v.getElement(k).Values;
    val=double(a.Data(:));
    assert(numel(val)==frames+1 && max(abs(a.Time(:)-r.t))<1e-8 && all(isfinite(val)),'Port %d',k);
    r.(rFields{k})=val;
end
mpFields={'fitA','fitB','diff_mrad','tauA_ns','tauB_ns','pilotValid','delayAlarm','fastMode'};
mp=struct();
for k=1:8
    a=v.getElement(68+k).Values;
    val=double(a.Data(:));
    assert(numel(val)==frames+1 && max(abs(a.Time(:)-r.t))<1e-8 && all(isfinite(val)),'Port %d',68+k);
    mp.(mpFields{k})=val;
end
x=struct('r',r,'mp',mp,'p',p,'b',b);
keys=strsplit('ready angle_corr rate80 rate480 angleValid epoch blank domain motion motionValid fixedSatTotal fixedPeakWord');
ports=[32 33 34 35 37 39 45 58 65 66 77 78];
for k=1:78
    a=v.getElement(k).Values;
    assert(numel(a.Data)==frames+1 && max(abs(a.Time(:)-r.t))<1e-8 && all(isfinite(a.Data(:))),'Port %d',k);
    n=find(ports==k,1);
    if ~isempty(n)
        x.(keys{n})=double(a.Data(:));
    end
end
end
