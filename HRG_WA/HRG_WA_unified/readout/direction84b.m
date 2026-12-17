function [valid,published,blank]=direction84b(direction,full,calibrated,edge,code,rate80,rate480)
% 第84号方向发布第二阶段。每帧输入候选方向、满窗、标定、边沿、类别、快慢速率。
% 所有端口均为标量序列，速率单位 mrad/s。输出方向仅在 valid 有效。
direction=double(direction(:)); t=(1:numel(direction))';
last=cummax(t.*(edge(:)~=0 & code(:)==1));
blank=last>0 & (t-last)<425;
candidate=direction.*(full(:)~=0 & calibrated(:)~=0 & ~blank);
% 用最近一窗的净同向帧数替代单个历史采样点确认。反向票抵消正向票。
% 短窗 204 帧滚动均速门为 2 µrad/s，用于加速停止后的释放。只在消隐解除且净票足够时参与发布。
votes=windowSum(candidate,425);
fast=windowSum(double(rate80(:)),204);
valid=(candidate.*votes>=272) & candidate.*fast>204*.002 & candidate.*double(rate480(:))>0;
% 历史毛刺回归出现孤立一拍。连续两拍资格及方向均一致才发布，失效立即停发。
eligible=candidate.*valid;
valid=valid & eligible==[0;eligible(1:end-1)];
published=candidate.*valid;
end

function y=windowSum(x,n)
% 因果延迟差分递推，初始历史按零填充。运算次序与原生图一致。
y=zeros(size(x));state=0;
for i=1:numel(x)
    state=state+x(i);
    if i>n,state=state-x(i-n);end
    y(i)=state;
end
end
