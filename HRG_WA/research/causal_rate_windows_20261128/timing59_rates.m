function [rate,ready]=timing59_rates(t,angle,valid,dt,width)
% 在每个发布时间计算各个尾窗的线性回归斜率，单位 mrad/s。窗口只含当帧及过去样本。
% 1700 Hz 下默认 136/408 点，也可显式加入 816 点的 480 ms 方向窗。
% 无效帧或时间戳跳变必须重新积满连续窗口，禁止跨缺口拟合。
arguments
    t (:,1) double {mustBeFinite}
    angle (:,1) double
    valid (:,1) logical
    dt (1,1) double {mustBeFinite,mustBePositive}
    width (1,:) double {mustBeFinite,mustBePositive}=[.08 .24]
end
assert(numel(t)==numel(valid) && numel(t)==numel(angle) && all(diff(t)>0));
% 默认双窗沿用原接口，显式窗长可在相同时间戳与质量位上并行比较更多方向观测窗。
n=round(width/dt);assert(~isempty(n) && all(diff(n)>0) && all(n>=2) && all(abs(n*dt-width)<1e-12));
valid=valid & isfinite(angle);
count=zeros(size(t)); goodTime=[false;abs(diff(t)-dt)<max(1e-12,1e-7*dt)];
for k=1:numel(t)
    if valid(k)
        count(k)=1;
        if goodTime(k),count(k)=count(k-1)+1;end
    end
end
ready=count>=n; rate=nan(numel(t),numel(n)); input=angle;input(~valid)=0;
for j=1:numel(n)
    % 权重按最老到最新样本排列；FIR 的第一个系数作用于当前帧。
    x=(0:n(j)-1)'-(n(j)-1)/2; h=1000*x/(dt*(x'*x));
    estimate=filter(flipud(h),1,input);
    rate(ready(:,j),j)=estimate(ready(:,j));
end
end
