function [direction,valid,slow]=direction93(rate80,rate480,ready,angleValid,blank)
% #93 低速方向判别。输入输出速率为 mrad/s。决策只读两个 OLS 斜率和资格位。
% 原守卫首次 ready 已有 816 拍，遇断点后仍给 1155 拍完整隔离。
f=double(rate80(:));s=double(rate480(:));n=numel(f);
assert(numel(s)==n && numel(ready)==n && numel(angleValid)==n && numel(blank)==n);
gate=ready(:)==1 & angleValid(:)==1 & blank(:)==0 & abs(f)<1e3 & abs(s)<1e3;
f(~gate)=0;s(~gate)=0;
slow=rolling(s,170);near=rolling(s,51);
% 首锁前无资格速率按零累积，三角窗未满时只提供保守确认。
fast=rolling(rolling(f,255),255);
forecast=.4*fast+.6*near+.5*(near-slow);
idx=(1:n)';run=idx-cummax(idx.*(~gate));
% 已经出现首锁后若任何资格丢失，整窗重置。
history=cummax(~gate & cummax(gate))>0;
spike=double(run<=300 & abs(s)>.020);
settled=rolling(spike,230)==0;
filled=run>=1155 | (~history & run>=300 & settled);
prior=slow(max(1,idx-425));prior(idx<=425)=0;
a=sign(near);u=a.*fast;h=a.*forecast;j=abs(near);l=a.*slow;
% 稳态以慢速置信分量启动，反向要求过去相反的强证据及近端双路重新确认。
steady=l>.006 & u>0;
turn=run>680 & a.*prior<-.006 & u>.006 & h>.0065;
start=j>.004 & (steady | turn);
hold=j>.002 & (h>.003 | (l>.006 & j>.0055 & u>0));
allow=filled & abs(f-s)<.100 & hold;
direction=zeros(n,1);previous=0;
for k=1:n
    q=a(k)*double(allow(k) && (start(k) || previous==a(k)));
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
