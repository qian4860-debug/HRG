function [r80,r480,legDir,angleValid,epochID,angleOut,boundRad,satCount,peakWord]=fixed98_slopes_epoch(...
    angle,ready,trusted,calibrated,zThr,dThr,epochWait,rateLimit)
% #98 零浮点漂移 48 位整数递推 OLS 斜率 (r80/r480) + 纪元/有效角/有界误差核。
% 替代 Guard/Slopes 与 Guard/Epoch：角度量化为 Q25 rad (1 LSB = 0.030 urad)，
% 滑动和与一阶矩全程采用精确 48 位有符号整数递推（无限运行时长零累积舍入漂移）。
if nargin<5 || isempty(zThr), zThr=0.08485160462989885; end
if nargin<6 || isempty(dThr), dThr=0.0068; end
if nargin<7 || isempty(epochWait), epochWait=136; end
if nargin<8 || isempty(rateLimit), rateLimit=0.01; end

ang=double(angle(:)); rdy=double(ready(:)); tr=double(trusted(:)); cal=double(calibrated(:));
n=numel(ang);
S25=2^25; S22=2^22;
% 标量常数（均为确定性整数，Q25 rad -> 1 LSB = 0.030 urad，48 位整数递推零漂移）
rateFast=1700*1000*12/(136*(136^2-1));
rateSlow=1700*1000*12/(816*(816^2-1));
kFast=round((rateFast/16)*2^20); % Q20 (Q25/Q22 = 8 -> /2/8 = /16)
kSlow=round((rateSlow/16)*2^24); % Q24 (配合 Wgt>>4 后 >>20)
zThrQ=round(zThr*S22);
dThrQ=round(dThr*S22);
travelStepQ=round((rateLimit/1700)*S25);
lim48=2^47-1; lim32=2^31-1;

r80=zeros(n,1); r480=zeros(n,1); legDir=zeros(n,1);
angleValid=zeros(n,1); epochID=zeros(n,1); angleOut=zeros(n,1); boundRad=zeros(n,1);
satCount=zeros(n,1); peakWord=zeros(n,1);

bufF=zeros(136,1); ptrF=1; sumF=0; momF=0;
bufS=zeros(816,1); ptrS=1; sumS=0; momS=0;

prevWarm=0; runZ=0; validZ=0; epochZ=0; originZ=0; elapsedZ=0;

for k=1:n
    xRaw=round(ang(k)*S25);
    sAng=double(abs(xRaw)>=2^27); % signed int28 covers ±4.0 rad
    xQ=min(2^27-1,max(-2^27,xRaw));

    % Fast OLS (W=136), output & sat gated until 136-sample buffer fills
    expF=bufF(ptrF); bufF(ptrF)=xQ; ptrF=ptrF+1; if ptrF>136, ptrF=1; end
    newSumF=sumF + xQ - expF;
    newMomF=momF + sumF - 136*expF;
    wgt2F=135*newSumF - 2*newMomF;
    sumF=newSumF; momF=newMomF;
    if k>=137
        r80Raw=round(wgt2F*kFast/2^20);
        sR80=double(r80Raw<-2^31 || r80Raw>lim32);
        r80Q=min(lim32,max(-2^31,r80Raw));
    else
        sR80=0; r80Q=0;
    end

    % Slow OLS (W=816), output & sat gated until 816-sample buffer fills (first non-zero exit at k=817)
    expS=bufS(ptrS); bufS(ptrS)=xQ; ptrS=ptrS+1; if ptrS>816, ptrS=1; end
    newSumS=sumS + xQ - expS;
    newMomS=momS + sumS - 816*expS;
    wgt2S=815*newSumS - 2*newMomS;
    sumS=newSumS; momS=newMomS;
    if k>=817
        r480Raw=round(round(wgt2S/16)*kSlow/2^20);
        sR480=double(r480Raw<-2^31 || r480Raw>lim32);
        r480Q=min(lim32,max(-2^31,r480Raw));
    else
        sR480=0; r480Q=0;
    end

    sMom=double(abs(momS)>lim48 || abs(wgt2S)>lim48);
    sR=sR80 + sR480;
    r80(k)=r80Q/S22;
    r480(k)=r480Q/S22;

    % Legacy Guard/Slopes direction (for compatibility with Guard/Direction)
    agree=(abs(r80Q-r480Q)<=zThrQ);
    strong=(abs(r480Q)>dThrQ);
    rdyB=(rdy(k)>=0.5);
    if agree && strong && rdyB
        legDir(k)=sign(r480Q);
    else
        legDir(k)=0;
    end

    % Epoch & AngleValid (exact integer Q25)
    warm=(prevWarm==1) || (rdy(k)==1);
    prevWarm=double(warm);
    good=(tr(k)>=0.5) && (cal(k)>=0.5);
    if good, runZ=runZ+1; else, runZ=0; end
    av=warm && (runZ>=epochWait);
    beg=av && (validZ==0);
    validZ=double(av);
    if beg
        epochZ=epochZ+1;
        originZ=xQ;
        elapsedZ=0;
    else
        elapsedZ=elapsedZ+1;
    end
    angleValid(k)=double(av);
    epochID(k)=epochZ;
    if av
        relQ=xQ-originZ;
        angleOut(k)=relQ/S25;
        bdQ=abs(relQ)+elapsedZ*travelStepQ+1;
        boundRad(k)=bdQ/S25;
    else
        angleOut(k)=0;
        boundRad(k)=0;
    end

    satCount(k)=sAng+sMom+sR;
    peakWord(k)=max([round(abs(r80Q)/256),round(abs(r480Q)/256),round(abs(xQ)/16),round(abs(momS)/2^25)]);
end
end
