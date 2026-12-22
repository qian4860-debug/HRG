function [temp,qest,cm,valid,ap,ue,lag,cap]=thermo86(phi2,az,s3,E,mode)
% #86 双观测器，输入 #85B 的原始 4 路标量序列，含 k=0 空窗。
% cm 是带中心时延的表头共模估计值，与相位同源。禁止把它当作独立见证。
c=thermo86_params(mode);
phi2=phi2(:);az=az(:);s3=s3(:);E=E(:);n=numel(E);
assert(n>0 && all([numel(phi2),numel(az),numel(s3)]==n));
assert(all(isfinite(phi2) & isfinite(az) & isfinite(s3) & isfinite(E)));
delta=diff([0;phi2]);fc=c.fs/(4*pi)*atan2(sin(delta),cos(delta)) ...
    + c.split/2*cos(az-2*c.axis)./sqrt(max(.5,1-s3.^2));
A=sqrt(max(0,E));den=max(.5,A);
cap=min(c.capture,max(-c.capture,c.nominalLoss+c.agc*(1-A)));
radial=cap./den; % 有效区与 #85B ColdStartup_PRL/Radial 完全等价
growth=c.fs*diff([0;log(den)]);
fbar=smooth2(fc,c.N);ue=smooth2(radial,c.N);
qest=pi*c.f0./max(.1,ue-smooth2(growth,c.N)-c.extraLoss);
z=ue/c.radialNom;
f=(fbar-(c.pull0-c.df25*c.pull1)*z)./(1+c.pull1*z);
cm=1e3*f;temp=25+(f-c.df25)/c.slope;
ok=A>=.96 & A<=1.04 & abs(s3)<=.08 & abs(fc)<=15;
k=(1:n)';run=k-cummax(k.*~ok);
valid=double(run>=2*c.N & qest>=18000 & qest<=38000 & temp>=-41 & temp<=86);
% 仅在 valid=1 时允许下游采用系数。限幅保障冷起振期间的数值稳定性。
r=1+c.rtc*min(70,max(-75,temp-25));pole=exp((-2*pi*c.fcv/c.fsADC)./r);
w=(2*pi/c.fsADC)*(c.f0+f);
lag=atan2(-pole.*sin(w),1-pole.*cos(w));
target=pi/2+lag;
g=sin(target)./(1+cos(target)).*(1+cos(w))./sin(w);
ap=(1-g)./(1+g);
end

function y=smooth2(x,N)
% 两级 100 ms 滑动均值。仅用当前帧及历史帧。
y=x;L=min(numel(x),N);
for j=1:2
    z=[zeros(L,1);y(1:end-L)];
    y=cumsum(y-z)/N;
end
end
