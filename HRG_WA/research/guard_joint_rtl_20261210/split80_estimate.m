function [held,ready,bias,ripple,corrAng,phiLead,refIso,boxCorrob,scResync,predMhz,rate80,rate480,direction]= ...
    split80_estimate(az,s3,phi2,fRef,refValidIn,rawAng,cal,guardEn,gRec,zThr,dThr)
% 第80号免总线显式标量信号 MATLAB 独立复算函数（与 guard80.py 及 hrg_wa80_native.slx 逐拍等价）：
%   1. 共享双 204 帧滑窗，同时输出零斜坡滞后线性趋势 I/Q (3*H2-H1) 与时间对齐箱式 I/Q (H2+H1)；
%   2. 425 帧参考边缘统一状态机：单通道有界斜率干净锚点 + 持续阶跃自动重同步 + 强可观测角箱式双源门控；
%   3. 参考不可用时复用冻结标定表 taper_high_sensitivity 作为独立 I/Q 发布门槛；
%   4. 冷启动 816 帧 / 故障恢复 gRec (默认 680) 帧门控 + 2D (4θ,2φ) 霍纳偏置 + 双项 2φ 角度纹波；
%   5. 80 ms (136 帧) 与 480 ms (816 帧) 标量零阶/一阶矩递推斜率及方向发布判决。
if nargin<8 || isempty(guardEn), guardEn=true; end
if nargin<9 || isempty(gRec), gRec=680; end
if nargin<10 || isempty(zThr), zThr=0.08485160462989885; end
if nargin<11 || isempty(dThr), dThr=0.006774163644984639; end

az=double(az(:)); s3=double(s3(:)); phi2=double(phi2(:));
fRef=double(fRef(:)); refValidIn=double(refValidIn(:)); rawAng=double(rawAng(:));
n=numel(az);

% 1. 标定矩阵统一定向
wS3=double(cal.s3); if size(wS3,1)~=5, wS3=wS3'; end
wB2=double(cal.bias_2d_compact); if size(wB2,1)~=9, wB2=wB2'; end
wA0=double(cal.ang_ripple_2phi(:));
wA1=double(cal.ang_ripple_dph_2phi(:));
kMin=double(cal.min_sensitivity);
kHi=double(cal.taper_high_sensitivity);
sigS3=double(cal.sigma_s3_frame);
sigRef=double(cal.sigma_ref_mHz);
kLead=double(cal.k_lead);

% 2. 1D S3 残差与斜率 -> 双 204 帧滑窗 (线性趋势 3*H2-H1 + 时间对齐箱式 H2+H1)
ca=cos(az); sa=sin(az); c2a=cos(2*az); s2a=sin(2*az);
cp=cos(phi2); sp=sin(phi2);
X1=[ones(n,1) ca sa c2a s2a];
h=X1*wS3;
slope=(h(:,3)-h(:,1))/12.0;
res=s3-h(:,2);

cRes=[0;cumsum(res)];
cSlp=[0;cumsum(slope)];
num204=cRes(205:end)-cRes(1:end-204);
den204=cSlp(205:end)-cSlp(1:end-204);
numH2=num204(205:end); numH1=num204(1:end-204);
denH2=den204(205:end); denH1=den204(1:end-204);

en=3.0*numH2-numH1; ed=3.0*denH2-denH1;
sLin=zeros(n,1); sLin(408:end)=abs(ed)/408.0;
fLin=50.0*ones(n,1);
obsL=abs(ed)>=kMin*408.0;
tl=50.0*ones(numel(ed),1); tl(obsL)=50.0+en(obsL)./ed(obsL);
fLin(408:end)=tl;
okLin=false(n,1); okLin(408:end)=obsL & isfinite(tl) & (abs(tl-50.0)<=6.0);

bn=numH2+numH1; bd=denH2+denH1;
sBox=zeros(n,1); sBox(408:end)=abs(bd)/408.0;
fBox=50.0*ones(n,1);
obsB=abs(bd)>=kMin*408.0;
tb=50.0*ones(numel(bd),1); tb(obsB)=50.0+bn(obsB)./bd(obsB);
fBox(408:end)=tb;
okBox=false(n,1); okBox(408:end)=obsB & isfinite(tb) & (abs(tb-50.0)<=6.0);

% 3. 425 帧参考边缘统一状态机（0 基帧号 k0=0..n-1，首边缘 k0=637）
vRaw=(refValidIn>0.5) & isfinite(fRef) & (abs(fRef-50.0)<=6.0);
valSafe=50.0*ones(n,1); valSafe(vRaw)=fRef(vRaw);

refIso=false(n,1); boxCorrob=false(n,1); scResync=false(n,1); predMhz=50.0*ones(n,1);
hasAnchor=false; lastAcc=50.0; stepsSince=1; vHat=0.0; consecRej=0;
prevRaw=50.0; prevRawValid=false;
isoHold=false; corrobHold=false; resyncHold=false; predHold=50.0;
sqrt408=sqrt(408.0);

for idx=1:n
    k0=idx-1;
    if k0>=637 && mod(k0-637,425)==0
        if ~guardEn
            isoHold=false; corrobHold=false; resyncHold=false; predHold=valSafe(idx);
        elseif ~vRaw(idx)
            isoHold=false; corrobHold=false; resyncHold=false; predHold=50.0;
            hasAnchor=false; lastAcc=50.0; stepsSince=1; vHat=0.0; consecRej=0;
            prevRaw=50.0; prevRawValid=false;
        else
            val=valSafe(idx);
            boxStrong=okBox(idx) && (sBox(idx)>=kHi);
            if boxStrong
                sigB=sigS3/(sqrt408*sBox(idx));
                sigC=hypot(sigB,sigRef);
                gateB=min(1.20,max(0.30,6.0*sigC+0.12));
                boxRej=abs(val-fBox(idx))>gateB;
            else
                boxRej=false;
            end

            if hasAnchor
                dt=stepsSince;
                spCap=max(-0.20,min(0.20,vHat));
                pred=lastAcc+spCap*dt;
                tol=0.65;
                scExc=abs(val-pred)>tol;
                rsOk=(consecRej>=1) && prevRawValid && (abs(val-prevRaw)<=0.65);
                scRej=scExc && ~rsOk;
            else
                pred=val; scExc=false; rsOk=false; scRej=false;
            end

            predHold=pred;
            if boxStrong
                isoNow=boxRej;
                corrobHold=(~boxRej) && scExc;
                resyncHold=false;
            else
                isoNow=scRej;
                corrobHold=false;
                resyncHold=scExc && rsOk;
            end

            isoHold=isoNow;
            if ~isoNow
                if hasAnchor && stepsSince==1
                    vHat=0.5*vHat+0.5*(val-lastAcc);
                else
                    vHat=0.0;
                end
                lastAcc=val; hasAnchor=true; stepsSince=1; consecRej=0;
            else
                consecRej=consecRej+1;
                stepsSince=stepsSince+1;
            end
            prevRaw=val; prevRawValid=true;
        end
    end
    if guardEn
        refIso(idx)=isoHold && vRaw(idx);
        boxCorrob(idx)=corrobHold && vRaw(idx);
        scResync(idx)=resyncHold && vRaw(idx);
    end
    predMhz(idx)=predHold;
end

% 4. Fisher 局部加权融合 + 盲角独立发布门槛 (sLin >= kHi)
ramp=min(1.0,max(0.0,(sLin-kMin)/(kHi-kMin)));
jIq=zeros(n,1); jIq(okLin)=ramp(okLin).*408.0.*(sLin(okLin).^2)/(5.0*sigS3^2);
if guardEn
    iqStandOk=okLin & (sLin>=kHi);
else
    iqStandOk=okLin;
end
refAfter=vRaw & (~refIso);
innovLinOk=(~okLin) | (abs(valSafe-fLin)<=1.20);
refUse=refAfter & innovLinOk;

jRef=zeros(n,1); jRef(refUse)=1.0/(sigRef^2);
jIqEff=zeros(n,1); iqMask=refUse | iqStandOk; jIqEff(iqMask)=jIq(iqMask);
jTot=jIqEff+jRef;
hasJ=jTot>0;
fFused=50.0*ones(n,1);
fFused(hasJ)=(jIqEff(hasJ).*fLin(hasJ)+jRef(hasJ).*valSafe(hasJ))./jTot(hasJ);
trusted=hasJ & isfinite(fFused) & (abs(fFused-50.0)<=6.0);

% 5. 冷启动 816 / 恢复 gRec 保护门控
held=zeros(n,1); ready=false(n,1);
curDf=50.0; run=0; warmed=false;
if guardEn, gRecEff=gRec; else, gRecEff=816; end
for idx=1:n
    if trusted(idx)
        curDf=fFused(idx); run=run+1;
    else
        run=0;
    end
    held(idx)=curDf;
    if ~warmed
        if run>=816, warmed=true; ready(idx)=true; end
    else
        if run>=gRecEff, ready(idx)=true; end
    end
end

% 6. 2D (4θ, 2φ) 三结点霍纳偏置 + 因果积分 + 双项 2φ 角度纹波
X=[ones(n,1) ca sa c2a s2a ca.*cp ca.*sp sa.*cp sa.*sp];
b0=X*wB2(:,2);
b1=X*((wB2(:,3)-wB2(:,1))/12.0);
b2=X*((wB2(:,3)+wB2(:,1)-2.0*wB2(:,2))/72.0);
df=held-50.0;
bias=b0+df.*(b1+df.*b2);

dph2=[0;atan2(sin(diff(phi2)),cos(diff(phi2)))];
dph2Filt=zeros(n,1); y=0.0;
for idx=2:n
    y=y+(dph2(idx)-y)/64.0;
    dph2Filt(idx)=y;
end
Xa=[cp sp ca.*cp ca.*sp sa.*cp sa.*sp];
ripple=Xa*wA0+dph2Filt.*(Xa*wA1);
phiLead=kLead*dph2Filt;
corrAng=rawAng-[0;cumsum(bias(1:end-1))/1700.0]-ripple;

% 7. 80 ms (136) & 480 ms (816) 标量零阶/一阶矩递推斜率与方向发布
rate80=scalar_ols_rate(corrAng,136);
rate480=scalar_ols_rate(corrAng,816);
rel=ready & (abs(rate80-rate480)<=zThr) & (abs(rate480)>dThr);
direction=zeros(n,1);
direction(rel)=sign(rate480(rel));
end

function out=scalar_ols_rate(x,w)
n=numel(x); out=zeros(n,1);
U=0.0; T=0.0; half=0.5*(w-1);
scale=1700e3*12.0/(w*(w*w-1.0));
for k=1:n
    xk=x(k);
    if k>w, xexp=x(k-w); else, xexp=0.0; end
    Tn=T+U-w*xexp;
    Un=U+xk-xexp;
    out(k)=(half*Un-Tn)*scale;
    U=Un; T=Tn;
end
end
