function [tau,av,adev,pairs]=waAllanVar(rate,fs,m)
% 均匀采样角速度的重叠 Allan 方差。输入单位为 rad/s 时，偏差单位也是 rad/s。
% m 是平均窗口点数，tau 单位 s。缺失观测需分段处理，不用零值填充。
validateattributes(rate,{'numeric'},{'real','finite','vector','nonempty'});
validateattributes(fs,{'numeric'},{'positive','scalar','real','finite'});
if nargin<3,m=2.^(0:floor(log2(numel(rate)/2)));end
validateattributes(m,{'numeric'},{'vector','nonempty','positive','integer','<=',floor(numel(rate)/2)});
z=double(rate(:));s=[0;cumsum(z-mean(z))];m=double(m(:));
tau=m/fs;av=zeros(size(tau));pairs=numel(z)-2*m+1;
for j=1:numel(m)
    k=m(j);d=(s(2*k+1:end)-2*s(k+1:end-k)+s(1:end-2*k))/k;
    av(j)=.5*mean(d.^2);
end
adev=sqrt(av);
end
