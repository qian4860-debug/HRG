function [angle,bias,F]=bias85d(az,h,phase,temp86,uE86,thermalOK,k,gainScale,p)
% 第85D号全温(-40..+85 C)全Q(24k..30k)物理可观状态零偏与标度补偿器。
% 严格仅使用在线可观量(az, h, phase, temp86, uE86, thermalOK)，禁止传入真值温度/Q/角速率或时间。
if nargin<9,p=carrier85_params();end
if nargin<8 || isempty(gainScale),gainScale=1;end
if nargin<7 || isempty(k),k=zeros(15,1);end
h=max(-1,min(1,h(:)));az=az(:);phase=phase(:);
temp86=temp86(:);uE86=uE86(:);ok=double(thermalOK(:)>=0.5);
c=cos(az-2*p.modalAxis);d=sin(az-2*p.dampingAxis);
den=max(.2,sqrt(max(0,1-h.*h)));
base=(pi*p.splitHz*h.*c-p.dampingHalfDiff*d)./(2*p.B*den);
% 在线热观测与有效损耗状态（冷起振未就绪期间平滑保持0）
dT=ok.*max(-1.5,min(1.5,(temp86-25)/60));
dU=ok.*max(-1.5,min(1.5,(uE86-0.7156)/0.20));
v=h*(1e-6/.0053);sp=sin(phase);cp=cos(phase);x=c-.85;
u1=1e-6*ones(size(v));
F=[v, v.*sp, v.*cp, v.*dT, v.*dU, v.*x, v.*dT.*dT, v.*dT.*dU, ...
   v.*sp.*dT, v.*cp.*dT, v.*x.*dT, v.*x.*x, u1.*dT, u1.*dU, u1.*dT.*dT];
bias=base;
for i=1:numel(k),bias=bias+F(:,i)*k(i);end
delta=[0;diff(az)];
angle=cumsum((-atan2(sin(delta),cos(delta))/(4*p.B)-bias/1700)/gainScale);
end
