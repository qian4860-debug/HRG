function [held,ready,bias,ripple,corrAng,phiLead,refIso,boxCorrob,scResync,predMhz,...
    rate80,rate480,direction,refUse,age,accepted,srcCode,angleValid,dirValid,...
    gapLatched,anglePublished,directionPublished,lastTick,rxTick,trusted,sum425Res,sum425Slope] = ...
    split82_estimate(az,s3,phi2,fRef,refValidIn,rawAng,refStrobe,refSeq,refT0,refT1,sourceStatus,cal)
% #82 全角读出，继承 #81 的双窗 I/Q、数值保护、霍纳偏置与双 OLS。
% 量测为 4β、归一化 S3、2φ、参考频差(mHz)、有效位、解缠后的原始角(rad)。
% 新增到达脉冲、序号、左右端点和链路状态。输出前 13 项保留内部诊断语义。
% 只有 angleValid 时可用相对角 anglePublished，方向须取 dirValid 和 directionPublished。
% 端点和接收时间均用零基帧。无独立误差上界，无重锚时角度断点持续到本次运行结束。
gRec=680; zThr=cal.zThr; dThr=cal.dThr;
az=double(az(:)); s3=double(s3(:)); phi2=double(phi2(:));
fRef=double(fRef(:)); refValidIn=double(refValidIn(:)); rawAng=double(rawAng(:));
n=numel(az);
assert(n>=426 && all(cellfun(@numel,{s3,phi2,fRef,refValidIn,rawAng,refStrobe,...
    refSeq,refT0,refT1,sourceStatus})==n),'需要等长的帧序列，至少 426 帧');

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

% 2. 三角基函数均以命名标量序列计算，标定矩阵只用于读取静态系数。
ca=cos(az); sa=sin(az); c2a=cos(2*az); s2a=sin(2*az);
cp=cos(phi2); sp=sin(phi2);
nominal=poly5(wS3(:,2),ca,sa,c2a,s2a);
slope=poly5((wS3(:,3)-wS3(:,1))/12,ca,sa,c2a,s2a);
res=s3-nominal;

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

% 防止读到 t1 帧。位置 k+1 的值含零基 [k-425,k)。
bn=zeros(n,1); bd=zeros(n,1);
bn(426:end)=cRes(426:n)-cRes(1:n-425);
bd(426:end)=cSlp(426:n)-cSlp(1:n-425);
sBox=abs(bd)/425;
fBox=50.0*ones(n,1);
obsB=abs(bd)>=kMin*425;
fBox(obsB)=50.0+bn(obsB)./bd(obsB);
okBox=obsB & isfinite(fBox) & (abs(fBox-50.0)<=6.0);
sum425Res=zeros(n,1); sum425Slope=zeros(n,1);

% 3. 有效事件才采样裸参考。到期/断流时清除数值锚点及隔离历史。
[valSafe,vRaw,age,accepted,srcCode,rxTick]=receive81(fRef,refValidIn,...
    refStrobe,refSeq,refT0,refT1,sourceStatus);
refIso=false(n,1); boxCorrob=false(n,1); scResync=false(n,1); predMhz=50.0*ones(n,1);
hasAnchor=false; lastAcc=50.0; stepsSince=1; vHat=0.0; consecRej=0;
prevRaw=50.0; prevRawValid=false;
isoHold=false; corrobHold=false; resyncHold=false; predHold=50.0;
sqrt425=sqrt(425.0);

for idx=1:n
    if accepted(idx) || ~vRaw(idx)
        if ~vRaw(idx)
            isoHold=false; corrobHold=false; resyncHold=false; predHold=50.0;
            hasAnchor=false; lastAcc=50.0; stepsSince=1; vHat=0.0; consecRej=0;
            prevRaw=50.0; prevRawValid=false;
        else
            val=valSafe(idx);
            % 只回看已存的 425 帧箱式统计量，线性窗继续用接收时刻。
            endpoint=idx-age(idx);
            sum425Res(idx)=bn(endpoint); sum425Slope(idx)=bd(endpoint);
            boxStrong=okBox(endpoint) && (sBox(endpoint)>=kHi);
            if boxStrong
                sigB=sigS3/(sqrt425*sBox(endpoint));
                sigC=hypot(sigB,sigRef);
                gateB=min(1.20,max(0.30,6.0*sigC+0.12));
                boxRej=abs(val-fBox(endpoint))>gateB;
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
    refIso(idx)=isoHold && vRaw(idx);
    boxCorrob(idx)=corrobHold && vRaw(idx);
    scResync(idx)=resyncHold && vRaw(idx);
    predMhz(idx)=predHold;
end

% 4. Fisher 局部加权融合 + 盲角独立发布门槛 (sLin >= kHi)
ramp=min(1.0,max(0.0,(sLin-kMin)/(kHi-kMin)));
jIq=zeros(n,1); jIq(okLin)=ramp(okLin).*408.0.*(sLin(okLin).^2)/(5.0*sigS3^2);
iqStandOk=okLin & (sLin>=kHi);
refAfter=vRaw & (~refIso);
innovLinOk=(~okLin) | (abs(valSafe-fLin)<=1.20);
refUse=refAfter & innovLinOk;
% 可选消融。仅依据当前 408 帧线性窗是否满足独立发布条件选择单源，
% 不读初角标签。报文接收与隔离仍连续工作，弱区回到原有加权。
if isfield(cal,'preferIQ') && cal.preferIQ==1
    refUse=refUse & ~iqStandOk;
end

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
fullWindow=false(n,1);
for idx=1:n
    if trusted(idx)
        curDf=fFused(idx); run=run+1;
    else
        run=0;
    end
    held(idx)=curDf; fullWindow(idx)=run>=816;
    if ~warmed
        if run>=816, warmed=true; ready(idx)=true; end
    else
        if run>=gRec, ready(idx)=true; end
    end
end

% 6. 2D (4θ, 2φ) 三结点霍纳偏置 + 因果积分 + 双项 2φ 角度纹波
b0=poly9(wB2(:,2),ca,sa,c2a,s2a,cp,sp);
b1=poly9((wB2(:,3)-wB2(:,1))/12,ca,sa,c2a,s2a,cp,sp);
b2=poly9((wB2(:,3)+wB2(:,1)-2*wB2(:,2))/72,ca,sa,c2a,s2a,cp,sp);
df=held-50.0;
bias=b0+df.*(b1+df.*b2);

dph2=[0;atan2(sin(diff(phi2)),cos(diff(phi2)))];
dph2Filt=zeros(n,1); y=0.0;
for idx=2:n
    y=y+(dph2(idx)-y)/64.0;
    dph2Filt(idx)=y;
end
ripple=poly6(wA0,ca,sa,cp,sp)+dph2Filt.*poly6(wA1,ca,sa,cp,sp);
phiLead=kLead*dph2Filt;
corrAng=rawAng-[0;cumsum(bias(1:end-1))/1700.0]-ripple;

% 7. 80 ms (136) & 480 ms (816) 标量零阶/一阶矩递推斜率与方向发布
rate80=scalar_ols_rate(corrAng,136);
rate480=scalar_ols_rate(corrAng,816);
rel=ready & (abs(rate80-rate480)<=zThr) & (abs(rate480)>dThr);
direction=zeros(n,1);
direction(rel)=sign(rate480(rel));

% 8. 连续角与方向有独立的有效条件。680 帧允许恢复估计，816 帧才填满长窗。
dirValid=fullWindow & (direction~=0);
directionPublished=direction.*dirValid;
started=cumsum(ready)>0;
gapLatched=cumsum(started & ~ready)>0;
angleValid=ready & ~gapLatched;
lastTick=cummax((rxTick+1).*angleValid)-1;
anglePublished=zeros(n,1);
first=find(angleValid,1);
if ~isempty(first)
    anglePublished(first:end)=corrAng(1+lastTick(first:end))-corrAng(first);
end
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


% 每一项为独立的乘法与累加，w 仅含模型静态标定常数。
function v=poly5(w,ca,sa,c2a,s2a)
v=w(1)+w(2)*ca+w(3)*sa+w(4)*c2a+w(5)*s2a;
end

function v=poly6(w,ca,sa,cp,sp)
v=w(1)*cp+w(2)*sp+w(3)*(ca.*cp)+w(4)*(ca.*sp)+w(5)*(sa.*cp)+w(6)*(sa.*sp);
end

function v=poly9(w,ca,sa,c2a,s2a,cp,sp)
v=poly5(w,ca,sa,c2a,s2a)+w(6)*(ca.*cp)+w(7)*(ca.*sp)+w(8)*(sa.*cp)+w(9)*(sa.*sp);
end
