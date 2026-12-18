function [valid,published,blank]=direction84c(direction,full,calibrated,edge,code,rate80,rate480,small,independent,margin,p)
% 大边沿沿用 425 帧消隐。只有独立证据健康、短事件余量充分，才允许短窗提前恢复。
% 136 帧内至少 102 帧慢速同号且落入 5 至 18 µrad/s 的低速工作区，短窗均速同向。
% 消隐期间满足提前条件才允许重新累积净票。角度有效位由单独的历元逻辑控制。
n=numel(direction);k=(1:n)';
events=edge(:)~=0 & code(:)==1;
last=cummax(k.*events);age=k-last;
standard=last~=0 & age<425;
permitted=small(:)~=0 & independent(:)~=0 & margin(:)>.01 & p.earlyDir==1;
stable=abs(rate480)>=.005 & abs(rate480)<=.018;
fast=windowSum(double(rate80(:)),204);
recent=windowSum(sign(rate480).*double(stable),136);
early=age>=136 & permitted(max(1,last)) & stable & sign(rate480).*recent>=102 & sign(rate480).*fast>204*.002;
blank=standard & ~early;
candidate=direction(:).*(full(:)~=0 & calibrated(:)~=0 & ~blank);
votes=windowSum(candidate,425);
good=(candidate.*votes>=272) & candidate.*fast>204*.002 & candidate.*double(rate480(:))>0;
eligible=candidate.*good;valid=good & eligible==[0;eligible(1:end-1)];
published=candidate.*valid;
end
function y=windowSum(x,n)
% 与原生延迟、累加器运算顺序一致。
y=zeros(size(x));state=0;
for i=1:numel(x)
    state=state+x(i);
    if i>n,state=state-x(i-n);end
    y(i)=state;
end
end
