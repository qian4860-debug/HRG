function [angle,bias,F]=bias85b(az,h,phase,gain,k,p)
% 载波原始符号。先算分裂与阻尼各向异性的方位漂移，再补偿正交环的相移残差。
% k 仅含固定静止标定，禁止传入时刻、实际运动、温度和机械状态。
if nargin<6,p=carrier85_params();end
if nargin<5,k=zeros(12,1);end
h=max(-1,min(1,h(:)));az=az(:);phase=phase(:);
c=cos(az-2*p.modalAxis);d=sin(az-2*p.dampingAxis);
den=max(.2,sqrt(max(0,1-h.*h)));
base=(pi*p.splitHz*h.*c-p.dampingHalfDiff*d)./(2*p.B*den);
% 低频相位增量和温漂决定正交力的剩余相移。限幅只保护失锁时的数值，不扩展标定域。
v=h*(1e-6/.0053);sp=sin(phase);cp=cos(phase);x=c-.85;
T=max(-5,min(5,(gain(:)-1)*1250));
step=[0;diff(phase)];dp=atan2(sin(step),cos(step));y=filter(1/64,[1 -63/64],dp);
w=max(-5,min(5,1000*y-1.32));
F=[v v.*sp v.*cp v.*T v.*w v.*x v.*sp.*T v.*cp.*T v.*sp.*x v.*cp.*x v.*x.*x v.*w.*x];
bias=base;
for i=1:numel(k),bias=bias+F(:,i)*k(i);end
delta=[0;diff(az)];
angle=cumsum(-atan2(sin(delta),cos(delta))/(4*p.B)-bias/1700);
end
