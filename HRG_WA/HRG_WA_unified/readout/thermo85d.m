function [temp,qest,cm,valid,ap24,ue,lag,ap90]=thermo85d(phi2,az,s3,E,mode)
% 第85D号双源内生测温、有效Q与快速收敛一阶全通(-24 deg)系数在线计算器。
% 相比 #86 (-90 deg, a=-0.989, 群延迟121拍，在TDM_Mux突发读出窗产生1.49%幅值畸变),
% 目标总相移 -24 deg 令 a in [-0.89, -0.77]、群延迟 <= 11 拍(2 us)，
% 在全部三种模式(-40..+85 C, Q=24k..30k)实现 <0.001 deg 闭环全通残相与零突发畸变。
c=thermo86_params(mode);
phi2=phi2(:);az=az(:);s3=s3(:);E=E(:);n=numel(E);
assert(n>0 && all([numel(phi2),numel(az),numel(s3)]==n));
delta=diff([0;phi2]);
fc=c.fs/(4*pi)*atan2(sin(delta),cos(delta)) ...
    + c.split/2*cos(az-2*c.axis)./sqrt(max(.5,1-s3.^2));
A=sqrt(max(0,E));den=max(.5,A);
cap=min(c.capture,max(-c.capture,c.nominalLoss+c.agc*(1-A)));
radial=cap./den;
growth=c.fs*diff([0;log(den)]);
fbar=smooth2(fc,c.N);ue=smooth2(radial,c.N);
qest=pi*c.f0./max(.1,ue-smooth2(growth,c.N)-c.extraLoss);
z=ue/c.radialNom;
f=(fbar-(c.pull0-c.df25*c.pull1)*z)./(1+c.pull1*z);
cm=1e3*f;temp=25+(f-c.df25)/c.slope;
ok=A>=.96 & A<=1.04 & abs(s3)<=.08 & abs(fc)<=15;
k=(1:n)';run=k-cummax(k.*~ok);
valid=double(run>=2*c.N & qest>=18000 & qest<=38000 & temp>=-41 & temp<=86);
r=1+c.rtc*min(70,max(-75,temp-25));
pole=exp((-2*pi*c.fcv/c.fsADC)./r);
w=(2*pi/c.fsADC)*(c.f0+f);
lag=atan2(-pole.*sin(w),1-pole.*cos(w));
% 目标总相移 -24 deg (0.418879 rad) 的快速收敛一阶全通系数，未就绪时保持25C标称值
apNom=ap_coeff_at(25,c.df25,24*pi/180,c);
t24=(24*pi/180)+lag;
g24=sin(t24)./(1+cos(t24)).*(1+cos(w))./sin(w);
ap24raw=(1-g24)./(1+g24);
ap24=apNom*ones(n,1);
ap24(valid==1)=ap24raw(valid==1);
% 同步输出原 -90 deg 全通系数供对照
t90=(pi/2)+lag;
g90=sin(t90)./(1+cos(t90)).*(1+cos(w))./sin(w);
ap90=(1-g90)./(1+g90);
end

function a=ap_coeff_at(T,fHz,targetRad,c)
r=1+c.rtc*(T-25);pole=exp((-2*pi*c.fcv/c.fsADC)/r);
w=(2*pi/c.fsADC)*(c.f0+fHz);
lag=atan2(-pole*sin(w),1-pole*cos(w));
targ=targetRad+lag;
g=sin(targ)/(1+cos(targ))*(1+cos(w))/sin(w);
a=(1-g)/(1+g);
end

function y=smooth2(x,N)
y=x;L=min(numel(x),N);
for j=1:2
    z=[zeros(L,1);y(1:end-L)];
    y=cumsum(y-z)/N;
end
end
