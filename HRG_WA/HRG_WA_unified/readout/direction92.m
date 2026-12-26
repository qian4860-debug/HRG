function [direction,valid,slow]=direction92(rate80,rate480,ready,angleValid,blank)
% 仅用于稳态低速方向。输入 mrad/s、就绪、角资格、消隐，输出 -1/0/1、有效、慢均值 mrad/s。
% 80 ms 和 480 ms 由原有 OLS 生成。快、慢均值覆盖的角样本分别为 560、1155。
% 原 guard 首次 ready 至少有 816 帧可信，后续 ready 至少 680 帧。
% 首次连续资格 475 帧可补齐 1155 帧。首次有效后失效再等完整窗口，不跨断点保持方向。
f=double(rate80(:));s=double(rate480(:));n=numel(f);
assert(numel(s)==n && numel(ready)==n && numel(angleValid)==n && numel(blank)==n);
finite=abs(f)<1e3 & abs(s)<1e3;
gate=ready(:)==1 & angleValid(:)==1 & blank(:)==0 & finite;
f(~gate)=0;s(~gate)=0;
fast=rolling(f,425);slow=rolling(s,340);
direction=zeros(n,1);history=false;run=0;previous=0;
for k=1:n
    history=history || (~gate(k) && run>0);
    if gate(k),run=min(1155,run+1);else,run=0;end
    filled=run>=1155 || (~history && run>=475);
    a=sign(slow(k));sf=a*fast(k);
    enter=abs(slow(k))>.006774163644984639 && sf>.002;
    hold=abs(slow(k))>.005 && sf>-.002 && previous==a;
    agree=abs(f(k)-s(k))<=.08485160462989885 && a*s(k)>0;
    q=a*double(filled && agree && (enter || hold));
    if q==previous,direction(k)=q;end
    previous=q;
end
valid=double(direction~=0);
end

function v=rolling(x,w)
v=zeros(size(x));z=0;
for k=1:numel(x)
    z=z+x(k);
    if k>w,z=z-x(k-w);end
    v(k)=z*(1/w);
end
end
