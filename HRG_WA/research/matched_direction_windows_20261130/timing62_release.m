function [numeric,direction,readyDir]=timing62_release(rates,ready,D,Z)
% 从同一候选帧构造独立数值与方向输出。数值始终取 240 ms 窗，方向读取其自身窗口的符号。
% 方向四列依次为 5% 的 240/480 ms 和 2.5% 的 240/480 ms，零表示方向待确认。
arguments
    rates (:,3) double
    ready (:,3) logical
    D (1,2) double {mustBeFinite,mustBeNonnegative}
    Z (2,2) double {mustBeFinite,mustBeNonnegative}
end
assert(isequal(size(rates),size(ready)));
valid=ready & isfinite(rates);numeric=rates(:,2);numeric(~valid(:,2))=NaN;
direction=zeros(size(rates,1),4);readyDir=false(size(direction));
for budget=1:2
    for w=1:2
        port=2*(budget-1)+w; candidate=rates(:,w+1);
        readyDir(:,port)=valid(:,2)&valid(:,1)&valid(:,w+1) & abs(candidate)>Z(w,budget) ...
            & abs(rates(:,1)-candidate)<=D(w);
        direction(readyDir(:,port),port)=sign(candidate(readyDir(:,port)));
    end
end
end
