function x=capture96(y,p,b)
% 从两种 76 口模型读取实际公开量，保留诊断用的无效帧。禁止补点。
[x.r,x.mp]=capture94(y,p.frames);x.p=p;x.b=b;
keys=strsplit('ready angle_corr rate80 rate480 angleValid epoch blank domain motion motionValid');
ports=[32 33 34 35 37 39 45 58 65 66];
assert(y.yout.numElements==76);
for k=1:76
 a=y.yout.getElement(k).Values;
 assert(numel(a.Data)==numel(x.r.t) && max(abs(a.Time(:)-x.r.t))<1e-8 && all(isfinite(a.Data(:))),'Port %d',k);
 n=find(ports==k,1);if ~isempty(n),x.(keys{n})=double(a.Data(:));end
end
end
