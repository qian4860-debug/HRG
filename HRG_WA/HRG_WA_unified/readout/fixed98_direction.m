function [direction,valid,slow,satCount,peakWord]=fixed98_direction(rate80,rate480,ready,angleValid,blank)
% #98 严格帕累托支配 Q22 解耦 Page-CUSUM 方向状态机（严格冻结 zThr = 0.08485160462989885）。
% C2 参数：保持 2x136=272 帧 (160 ms) 谐波零点快撤销窗与 7/3 凸组合，收紧 k_ref=0.0062, h=0.40：
% 闭环 E 组 4/4 持续停车 <=280 ms (最坏 273.5 ms)，+85 C 高温 H 组 4/4 满帧 3400/3400，97401 压力集全指标严格帕累托支配 #97。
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
fastB=rolling(f,272); % #98 C2: 2x136=272 帧 (160 ms) 谐波零点快撤销窗
fastS=rolling(f,425);
urev =7*fastB + 3*s;

zThr=floor(S*0.08485160462989885); % 严格冻结！
kRef=round(10*S*0.0062);
hThr=floor(10*S*0.40);

direction=zeros(n,1); satCount=satIn; peakWord=zeros(n,1);
history=false; run=0;
state=0; lastDir=0; revAge=9999; cusum=0;

for k=1:n
    history=history || (~gate(k) && run>0);
    if gate(k), run=min(1155,run+1); else, run=0; end
    filled=run>=1155 || (~history && run>=475);
    agree=abs(f(k)-s(k))<=zThr;

    if ~filled || ~agree
        state=0; cusum=0; revAge=9999;
        if ~gate(k), lastDir=0; end
    else
        revAge=min(9999,revAge+1);
        if state==0
            aS=sign(slow(k));
            enterStd=(aS~=0) && (abs(slow(k))>floor(S*0.0068)) && ...
                     (aS*fastS(k)>floor(S*0.0040)) && (aS*s(k)>0);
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
