function [rate,ready]=timing59_rates(t,angle,valid,dt)
% 每个发布时间输出两档线性回归斜率，单位 mrad/s。窗口只含当帧及过去样本。
% 均匀帧时钟上的最近 136/408 点分别覆盖 (t−80 ms,t]、(t−240 ms,t]。
% 无效帧或时间戳跳变必须重新积满连续窗口，禁止跨缺口拟合。
arguments
    t (:,1) double {mustBeFinite}
    angle (:,1) double
    valid (:,1) logical
    dt (1,1) double {mustBeFinite,mustBePositive}
end
assert(numel(t)==numel(valid) && numel(t)==numel(angle) && all(diff(t)>0));
width=[.08 .24]; n=round(width/dt);assert(all(n>=2) && all(abs(n*dt-width)<1e-12));
valid=valid & isfinite(angle);
count=zeros(size(t)); goodTime=[false;abs(diff(t)-dt)<max(1e-12,1e-7*dt)];
for k=1:numel(t)
    if valid(k)
        count(k)=1;
        if goodTime(k),count(k)=count(k-1)+1;end
    end
end
ready=count>=n; rate=nan(numel(t),2); input=angle;input(~valid)=0;
for j=1:2
    % 权重按最老到最新样本排列；FIR 的第一个系数作用于当前帧。
    x=(0:n(j)-1)'-(n(j)-1)/2; h=1000*x/(dt*(x'*x));
    estimate=filter(flipud(h),1,input);
    rate(ready(:,j),j)=estimate(ready(:,j));
end
end
