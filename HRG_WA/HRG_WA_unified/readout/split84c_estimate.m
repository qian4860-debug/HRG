function [held,ready,corrAng,rate80,rate480,refUse,...
    angleValid,dirValid,epoch,anglePublished,directionPublished,accepted,...
    pair,edge,code,weak,evidence,margin,...
    refNow,precision,allowed,deltaRef,independent,cleanAnchor,...
    restored,angleBound,blank,kc,ks,rxCode,...
    calibrated,cmHealthy,cmReason,smallEdge,innovation,localDrift] = ...
    split84c_estimate(az,s3,phi2,fRef,refValidIn,rawAng,refStrobe,refSeq,refT0,refT1,sourceStatus,cm,cv,ct,count,cmd,resp,cal,p)
% 第84号第三阶段。输出共模健康、原因码、短事件及局部创新量，单位 mHz。双通路审核、测量中心外推和年龄相关参考精度，保持独立方向与连续角发布。
% refNow 是诊断量，只有 refUse 为真时参与融合。其余端口单位见 identify84 和第84号说明。
if nargin<19, p=wa84c_params(); end
gRec=680; zThr=cal.zThr; dThr=cal.dThr;
az=double(az(:)); s3=double(s3(:)); phi2=double(phi2(:));
fRef=double(fRef(:)); refValidIn=double(refValidIn(:)); rawAng=double(rawAng(:));
n=numel(az);
assert(n>=426 && all(cellfun(@numel,{s3,phi2,fRef,refValidIn,rawAng,refStrobe,...
    refSeq,refT0,refT1,sourceStatus,cm,cv,ct,count,cmd,resp})==n),'需要等长的帧序列，至少 426 帧');

% 1. 标定矩阵统一定向
wS3=double(cal.s3); if size(wS3,1)~=5, wS3=wS3'; end
wB2=double(cal.bias_2d_compact); if size(wB2,1)~=9, wB2=wB2'; end
wA0=double(cal.ang_ripple_2phi(:));
wA1=double(cal.ang_ripple_dph_2phi(:));
kMin=double(cal.min_sensitivity);
kHi=double(cal.taper_high_sensitivity);
sigS3=double(cal.sigma_s3_frame);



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
[val,vRaw,age,accepted,rxCode,rxTick]=receive84(fRef,refValidIn,...
    refStrobe,refSeq,refT0,refT1,sourceStatus,p.origin,p.minSplit,p.maxSplit);
[cmHealthy,cmReason]=health84c(cm,cv,ct,accepted,refT1,count,cmd,resp);
[edge,code,weak,evidence,margin,refNow,precision,allowed,pair,deltaRef,independent,cleanAnchor,restored,...
    smallEdge,innovation,localDrift]=...
    identify84c(az,phi2,bn,bd,val,vRaw,age,accepted,cm,cmHealthy,ct,p);
valSafe=refNow;
% 参考区间外推可能越出三点标定范围，不得带越界值进入融合。
refAfter=allowed & abs(valSafe-50)<=6;
% 4. Fisher 局部加权融合 + 盲角独立发布门槛 (sLin >= kHi)
ramp=min(1.0,max(0.0,(sLin-kMin)/(kHi-kMin)));
jIq=zeros(n,1); jIq(okLin)=ramp(okLin).*408.0.*(sLin(okLin).^2)/(5.0*sigS3^2);
iqStandOk=okLin & (sLin>=kHi);

innovLinOk=(~okLin) | (abs(valSafe-fLin)<=1.20);
refUse=refAfter & innovLinOk;
% 可选消融。仅依据当前 408 帧线性窗是否满足独立发布条件选择单源，
% 不读初角标签。报文接收与隔离仍连续工作，弱区回到原有加权。
if isfield(cal,'preferIQ') && cal.preferIQ==1
    refUse=refUse & ~iqStandOk;
end

jRef=zeros(n,1); jRef(refUse)=precision(refUse);
jIqEff=zeros(n,1); iqMask=refUse | iqStandOk; jIqEff(iqMask)=jIq(iqMask);
jTot=jIqEff+jRef;
hasJ=jTot>0;
fFused=50.0*ones(n,1);
fFused(hasJ)=(jIqEff(hasJ).*fLin(hasJ)+jRef(hasJ).*valSafe(hasJ))./jTot(hasJ);
trusted=hasJ & isfinite(fFused) & (abs(fFused-50.0)<=6.0+8*eps(56));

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

corrAng=rawAng-[0;cumsum(bias(1:end-1))/1700.0]-ripple;

% 7. 80 ms (136) & 480 ms (816) 标量零阶/一阶矩递推斜率与方向发布
rate80=scalar_ols_rate(corrAng,136);
rate480=scalar_ols_rate(corrAng,816);
rel=ready & (abs(rate80-rate480)<=zThr) & (abs(rate480)>dThr);
direction=zeros(n,1);
direction(rel)=sign(rate480(rel));

% 8. 方向消隐和角度分段互不控制。校正多项式仅在三结点标定域内使用。
% 无迹分裂张量两项可在 0..60 mHz 输出。轴向取模型外部标定，禁止由场景标签给出。
kc=cleanAnchor*cos(p.axis4); ks=cleanAnchor*sin(p.axis4);
calibrated=abs(cleanAnchor-50)<=6;
[dirValid,directionPublished,blank]=direction84c(direction,fullWindow,calibrated,edge,code,rate80,rate480,smallEdge,independent,margin,p);
% 分段相对角在每一段首个有效帧重置。误差界采用已声明速度上限的三角不等式。
good=trusted & calibrated;duration=(rxTick+1)-cummax((rxTick+1).*(~good));
angleValid=cummax(ready)>0 & duration>=p.epochWait;
start=angleValid & ~[false;angleValid(1:end-1)];
epoch=cumsum(start);first=max(1,cummax((rxTick+1).*start));
anglePublished=(corrAng-corrAng(first)).*angleValid;
% 对 20400 帧双精度累加的消去误差保留 1e-15 rad 数值预算，评分本身不加容差。
angleBound=(abs(anglePublished)+(rxTick+1-first)*(p.rateLimit/1700)+1e-15).*angleValid;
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
