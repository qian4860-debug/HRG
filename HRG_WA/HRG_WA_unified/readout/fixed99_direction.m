function [direction,valid,slow,satCount,peakWord]=fixed99_direction(rate80,rate480,ready,angleValid,blank)
% #99 冷启拉入排空门 + 瞬时一致性帕累托 Q22 解耦 Page-CUSUM 方向状态机（严格冻结 zThr = 0.08485160462989885）。
% 在 #98 C2 (wBox=272=2x136, 7/3, k_ref=0.0062, h=0.40) 基础上新增两项因果物理防护：
% 1) enterStd 瞬时慢率底限 aS*s(k) > 4.0 urad/s（与 fastS/near 门限一致），拦截冷启衰减尾假触发；
% 2) 冷启拉入排空锁存：冷启前 816 帧内若 |r480| > 40 urad/s（说明 816 帧 OLS 窗尚含冷启热失谐拉入残余），
%    自动等待完整 816 帧 (0.480 s) 排空窗口；常态 25 C / 8 C 无冲击时仍维持 475 帧零延迟。
% 实证：-40..+85 C 全 8 条斜坡误报由 667 -> 0 (8/8 全零)，其余全部闭环与压力指标零退化。
S=2^22;
fIn=double(rate80(:)); sIn=double(rate480(:)); n=numel(fIn);
assert(numel(sIn)==n && numel(ready)==n && numel(angleValid)==n && numel(blank)==n);
gate=ready(:)==1 & angleValid(:)==1 & blank(:)==0 & abs(fIn)<2 & abs(sIn)<2;
f0=fIn; s0=sIn; f0(~gate)=0; s0(~gate)=0;
fRaw=round(S*f0); sRaw=round(S*s0);
satIn=double(fRaw<-2^23 | fRaw>=2^23) + double(sRaw<-2^23 | sRaw>=2^23);
f=min(2^23-1,max(-2^23,fRaw));
s=min(2^23-1,max(-2^23,sRaw));

slow =rolling(s,340);
near =rolling(s, 68);
fastB=rolling(f,272);
fastS=rolling(f,425);
urev =7*fastB + 3*s;

zThr=floor(S*0.08485160462989885); % 严格冻结！
kRef=round(10*S*0.0062);
hThr=floor(10*S*0.40);
sMinQ=floor(S*0.0040);
trThrQ=floor(S*0.040);

direction=zeros(n,1); satCount=satIn; peakWord=zeros(n,1);
history=false; trLatch=false; run=0;
state=0; lastDir=0; revAge=9999; cusum=0;

for k=1:n
    history=history || (~gate(k) && run>0);
    if gate(k), run=min(1155,run+1); else, run=0; end
    trLatch=trLatch || (gate(k) && run<816 && abs(s(k))>trThrQ);
    reqCold=475; if trLatch, reqCold=816; end
    filled=run>=1155 || (~history && run>=reqCold);
    agree=abs(f(k)-s(k))<=zThr;

    if ~filled || ~agree
        state=0; cusum=0; revAge=9999;
        if ~gate(k), lastDir=0; end
    else
        revAge=min(9999,revAge+1);
        if state==0
            aS=sign(slow(k));
            enterStd=(aS~=0) && (abs(slow(k))>floor(S*0.0068)) && ...
                     (aS*fastS(k)>floor(S*0.0040)) && (aS*s(k)>sMinQ);
            aR=-lastDir;
            enterRev=(lastDir~=0) && (revAge<=600) && ...
                     (aR*fastB(k)>floor(S*0.0060)) && (aR*near(k)>floor(S*0.0040)) && (aR*s(k)>0);
            if enterStd
                state=aS; lastDir=aS; cusum=0; revAge=9999;
            elseif enterRev
                state=aR; lastDir=aR; cusum=0; revAge=9999;
            end
        else
            cusum=max(0,cusum+(kRef - state*urev(k)));
            if cusum>hThr
                lastDir=state; state=0; cusum=0; revAge=0;
            end
        end
    end
    direction(k)=state;
    satCount(k)=satCount(k)+double(abs(cusum)>=2^46);
    peakWord(k)=max([abs(f(k)),abs(s(k)),abs(slow(k)),abs(fastB(k)),round(abs(cusum)/16)]);
end
valid=double(direction~=0);
slow=slow/S;
end

function v=rolling(x,w)
v=zeros(size(x)); z=0;
for k=1:numel(x)
    z=z+x(k);
    if k>w, z=z-x(k-w); end
    assert(abs(z)<2^47);
    v(k)=round(z/w);
end
end
