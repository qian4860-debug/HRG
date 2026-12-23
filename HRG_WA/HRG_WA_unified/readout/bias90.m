function [angle,bias,F,R]=bias90(az,h,phase,temp86,uE86,thermalOK,k,gainScale,r2phi,p)
% 第90号全周周期正交物理零偏与2phi角度纹波直接抑制补偿器（彻底消除 bias85d 的 (c-0.85)^2 多项式外推漏洞）。
% 严格仅使用在线可观量 (az, h, phase, temp86, uE86, thermalOK)，不传入真值温度/Q/角速率/时间。
% 1. 速率偏置基 F (19项，全部在 [-pi,pi] 全周有界周期正交，彻底剔除共线 v*h):
%    [v, v*c, v*s, v*c2, v*s2, v*cp, v*sp, v*dT, v*dU, v*dT^2, v*dT*dU, v*c*dT, v*s*dT,
%     u1, u1*dT, u1*dU, u1*dT^2, u1*c, u1*s]
%    其中 (v*c2, v*s2) 捕获 Mode 1 连续驱动 12*beta 谐波；(v*cp, v*sp) 捕获 Mode 3 同电极泄放 2*phi 参数进动波。
% 2. 直接2phi角度纹波抑制项 R (4项，直接从累积角度扣除，不改直流斜率与标度，压低宽温 rate80 噪峰 3.5x-4.5x):
%    deltaAng2phi = 1e-6 * h .* ((r1 + r3*dT)*cos(phase) + (r2 + r4*dT)*sin(phase))
if nargin<10,p=carrier85_params();end
if nargin<9 || isempty(r2phi),r2phi=zeros(4,1);end
if nargin<8 || isempty(gainScale),gainScale=1;end
if nargin<7 || isempty(k),k=zeros(19,1);end
h=max(-1,min(1,h(:)));az=az(:);phase=phase(:);
temp86=temp86(:);uE86=uE86(:);ok=double(thermalOK(:)>=0.5);
modeAng=az-2*p.modalAxis;
c=cos(modeAng);s=sin(modeAng);
c2=cos(2*modeAng);s2=sin(2*modeAng);
cp=cos(phase);sp=sin(phase);
d=sin(az-2*p.dampingAxis);
den=max(.2,sqrt(max(0,1-h.*h)));
base=(pi*p.splitHz*h.*c-p.dampingHalfDiff*d)./(2*p.B*den);
dT=ok.*max(-1.5,min(1.5,(temp86-25)/60));
dU=ok.*max(-1.5,min(1.5,(uE86-0.7156)/0.20));
v=h*(1e-6/.0053);u1=1e-6*ones(size(v));
F=[v, v.*c, v.*s, v.*c2, v.*s2, v.*cp, v.*sp, ...
   v.*dT, v.*dU, v.*dT.*dT, v.*dT.*dU, v.*c.*dT, v.*s.*dT, ...
   u1, u1.*dT, u1.*dU, u1.*dT.*dT, u1.*c, u1.*s];
bias=base;
for i=1:numel(k),bias=bias+F(:,i)*k(i);end

% 宽温 2phi 载波镜像角度纹波直接扣除（单位 rad）：仅在角度输出扣除，保持直流斜率严格不变
R=[h.*cp, h.*sp, h.*dT.*cp, h.*dT.*sp]*1e-6;
rip=R*r2phi(:);

delta=[0;diff(az)];
angleRaw=cumsum((-atan2(sin(delta),cos(delta))/(4*p.B)-bias/1700)/gainScale);
angle=angleRaw-rip/gainScale;
end
