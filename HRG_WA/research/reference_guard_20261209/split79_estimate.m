function [held,ready,bias,ripple,angle,lead,blocked,delta,confirmed,fast,slow,direction] = ...
    split79_estimate(az,s3,phi,ref,valid,raw,cal,mode,threshold,agree)
% 六路输入各为一条标量时间序列。模式、标定及两项门限是参数，所有输出独立传递。
% 模式0保留固定权重，1首段隔离，2需下一段反号才隔离。单位 mHz、rad、mrad/s。
arguments
    az (:,1) double
    s3 (:,1) double
    phi (:,1) double
    ref (:,1) double
    valid (:,1) double
    raw (:,1) double
    cal (1,1) struct
    mode (1,1) double {mustBeMember(mode,[0 1 2])}=0
    threshold (1,1) double=0.006774163644984639
    agree (1,1) double=0.08485160462989885
end
n=numel(ref);
assert(numel(az)==n && numel(s3)==n && numel(phi)==n && numel(valid)==n && numel(raw)==n)
good=valid>.5 & isfinite(ref) & abs(ref-50)<=6;
delta=zeros(n,1);confirmed=false(n,1);suspect=false(n,1);
% 零基1062帧前没有两个真实区间。缺测或越界后不跨越失效区间比较。
for k=1063:n
    if good(k) && good(k-425)
        delta(k)=ref(k)-ref(k-425);
        suspect(k)=abs(delta(k))>.65;
        confirmed(k)=suspect(k) && suspect(k-425) && delta(k)*delta(k-425)<0;
    end
end
blocked=(mode==1 & suspect) | (mode==2 & confirmed);
% 只切断参考有效线。I/Q可继续工作，失去所有观测才重新积满816帧。
[held,ready,bias,ripple,angle,lead]=split76_estimate(az,s3,phi,ref,double(good & ~blocked),raw,cal,true,1.2);
fast=slope79(angle,136);
slow=slope79(angle,816);
direction=zeros(n,1);
publish=ready>.5 & abs(slow)>threshold & abs(fast-slow)<=agree;
direction(publish)=sign(slow(publish));
end

function y=slope79(x,w)
% 以最新帧为正方向的尾窗回归。启动前零填充，只在完整保护窗就绪时发布方向。
t=(0:w-1)'-(w-1)/2;
y=filter(flipud(t)*(1700e3/(t'*t)),1,x);
end
