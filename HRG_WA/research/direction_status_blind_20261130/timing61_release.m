function [value,direction,valid,confirmed]=timing61_release(pair,ready,limits)
% 四列为固定长窗、60号双近零门、静止标定硬门、静止标定带状态输出。所有数值单位 mrad/s。
% 带状态输出保留有效长窗；方向 0 表示待确认，用 valid 区分有速率可用与完全缺测。
arguments
    pair (:,2) double
    ready (:,2) logical
    limits (1,2) double {mustBeFinite,mustBeNonnegative}
end
assert(isequal(size(pair),size(ready)));
[~,previous]=timing60_publish(pair,ready,.05);
long=pair(:,2); delta=pair(:,1)-long; longOK=previous(:,2);
known=all(previous(:,1:2),2) & abs(long)>limits(2) & abs(delta)<=limits(1);
valid=[longOK,previous(:,4),known,longOK];
value=repmat(long,1,4);value(~valid)=NaN;
% 两个无显式方向位的旧接口按有效数值的符号解读，仅用于统一比较。
confirmed=[longOK & long~=0,previous(:,4) & long~=0,known,known];
direction=repmat(sign(long),1,4);direction(~confirmed)=0;
end
