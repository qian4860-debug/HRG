function [c,r]=cal95_pipe(chip)
% 用独立合成扫幅估计三项逆补偿，系数按伏特 Q24 存储。
% Additional converter fixture, not the AD9707 internal calibration algorithm.
% One sweep of 65 input points, 256 effective reads/point; no angle truth.
a=pipe95(chip);seed=RandStream('mt19937ar','Seed',951000+chip);
v=linspace(-.975,.975,65)';d=round(.5*v*16384)/16384;
data=v+a.p95_inl*cos(3*acos(v))+a.p95_spur*cos(5*acos(v))+...
    a.p95_noise*randn(seed,numel(v),256);
data=round(data*2^(a.p95_eff-1))/2^(a.p95_eff-1);
yd=d+a.p95_dac*cos(3*acos(2*d))+2e-6*randn(seed,numel(d),256);
% Fit the inverse directly against measured means. Q24 coefficients in V.
x=mean(data,2);z=mean(yd,2);
b=[cos(3*acos(x)),cos(5*acos(x))]\(v-x);
q=cos(3*acos(2*z))\(d-z);
w=round([b;q]*2^24)/2^24;
c=struct('p95_trim3',w(1),'p95_trim5',w(2),'p95_pre',w(3));
r=table(chip,v(1),w(1),w(2),w(3),'VariableNames',{'chip','start','trim3','trim5','pre'});
end
