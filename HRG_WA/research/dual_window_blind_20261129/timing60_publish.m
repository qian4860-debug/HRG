function [rate,issued]=timing60_publish(pair,ready,neutral)
% 输入为同一帧的短窗、长窗速率（mrad/s）和有效位；输出四列依次为短、长、同号、同号或近零。
% 两种门控均发布原长窗值。缺测、异号拒发时输出 NaN，禁止保持旧值或将小信号钳零。
arguments
    pair (:,2) double
    ready (:,2) logical
    neutral (1,1) double {mustBeFinite,mustBeNonnegative}
end
assert(isequal(size(pair),size(ready)));
valid=ready & isfinite(pair);both=all(valid,2);
same=sign(pair(:,1))==sign(pair(:,2));quiet=all(abs(pair)<=neutral,2);
issued=[valid,both & same,both & (same | quiet)];
rate=[pair,pair(:,2),pair(:,2)];rate(~issued)=NaN;
end
