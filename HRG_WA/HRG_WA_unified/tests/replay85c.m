function [o,q]=replay85c(r,project,m,fit,freeze,guardQ)
% 第85C及86号独立读出计算。温度只进模拟共模传感器，冻结位置只进受试锁存。
% 机械状态、事件标签与真实角速率不进判决。沿用84C接收、参考、方向与分段角保护。
if nargin<5,freeze=0;end
if nargin<6,guardQ=true;end
folder=fullfile(project,'HRG_WA_unified','tests');
old=jsondecode(fileread(fullfile(folder,'fit85.json')));
a=struct('az',r.az(2:end),'phi2',r.phi2(2:end),'s3',r.s3(2:end));
s=nav85_inputs(a,project,[0 0 0 0 old(m).fit(5)]);
[s.rawAng,bias]=bias85b(r.az,r.s3,r.phi2,r.gain,fit(m).coeff);
s.rawAng=s.rawAng*(1/fit(m).gain);
[o.temp86,o.q86,o.common86,o.thermalOK,o.ap86,o.uE86,o.phase86]=thermo86(r.phi2,r.az,r.s3,r.E,m);
% 用区间中心两个相邻帧的均值近似线性温漂。故障由传感器模型在测量前或探针后注入。
src=lagpair(200.00011-170*(r.temp-25),212);
aux=lagpair(polyval(thermometer86(),r.gain-1),204);
q=bridge86cm_matlab(src,aux,s.refStrobe,true,freeze,.65);
o.bias=bias;o.probeCode=q.reason;o.cmValid=q.valid;o.common=q.cm;
supportCV=double(abs(r.gain-1)<=.00086 & abs(r.s3)<=.025 & r.valid~=0);
% 对未校准的等效损耗拒绝发布导航，不影响测温或独立共模健康检查。
o.domain=double(supportCV & (~guardQ | (o.thermalOK & abs(o.q86-30000)<=375)));
% 用原始观测重新得到每帧融合可信位。标定域门逐帧作用于方向投票与历元，不借用未来状态。
n=numel(r.az);az=s.az;s3=s.s3;cal=s.cal;p=wa84c_params();
wS3=double(cal.s3);if size(wS3,1)~=5,wS3=wS3';end
kMin=double(cal.min_sensitivity);kHi=double(cal.taper_high_sensitivity);
ca=cos(az);sa=sin(az);c2a=cos(2*az);s2a=sin(2*az);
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

% 按84C的端点对齐和 Fisher 加权执行，但活动度改为上游探针许可后的二阶差判据。
cm=q.cm;cv=q.valid;ct=s.commonT1;count=q.count;cmd=q.cmd;resp=q.response;
fRef=s.fRef;refValidIn=s.refValidIn;refStrobe=s.refStrobe;refSeq=s.refSeq;
refT0=s.refT0;refT1=s.refT1;sourceStatus=s.sourceStatus;phi2=s.phi2;gRec=680;
sigS3=double(cal.sigma_s3_frame);zThr=cal.zThr;dThr=cal.dThr;
bn=zeros(n,1); bd=zeros(n,1);
bn(426:end)=cRes(426:n)-cRes(1:n-425);
bd(426:end)=cSlp(426:n)-cSlp(1:n-425);
[val,vRaw,age,accepted,rxCode,rxTick]=receive84(fRef,refValidIn,...
    refStrobe,refSeq,refT0,refT1,sourceStatus,p.origin,p.minSplit,p.maxSplit);
[cmHealthy,cmReason,q.previousReason]=health85b(cm,cv,ct,accepted,refT1,count,cmd,resp);
% 仅导频旁证参与弱区共模上界。欠量程、端点错误和无效包使证据链中断。
p.bound86=struct('witness',aux,'valid',supportCV,'t1',refT1,'budget',1.3);
z=bound86(cm,aux,double(supportCV & cmHealthy==1),accepted,refT1,1.3);
o.U86=z.U;o.boundOK=z.usable;o.residual86=z.residual;o.reason86=z.reason;o.witness86=aux;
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

corrAng=s.rawAng;
rate80=scalar_ols_rate(corrAng,136);
rate480=scalar_ols_rate(corrAng,816);
rel=ready & (abs(rate80-rate480)<=zThr) & (abs(rate480)>dThr);
direction=zeros(n,1);
direction(rel)=sign(rate480(rel));

% 8. 方向消隐和角度分段互不控制。校正多项式仅在三结点标定域内使用。
% 无迹分裂张量两项可在 0..60 mHz 输出。轴向取模型外部标定，禁止由场景标签给出。
kc=cleanAnchor*cos(p.axis4); ks=cleanAnchor*sin(p.axis4);
calibrated=abs(cleanAnchor-50)<=6 & logical(o.domain);
[dirValid,directionPublished,blank]=direction84c(direction,fullWindow,calibrated,edge,code,rate80,rate480,smallEdge,independent,margin,p);
% 分段相对角在每一段首个有效帧重置。误差界采用已声明速度上限的三角不等式。
good=trusted & calibrated;duration=(rxTick+1)-cummax((rxTick+1).*(~good));
angleValid=cummax(ready)>0 & duration>=p.epochWait;
start=angleValid & ~[false;angleValid(1:end-1)];
epoch=cumsum(start);first=max(1,cummax((rxTick+1).*start));
anglePublished=(corrAng-corrAng(first)).*angleValid;
% 对 20400 帧双精度累加的消去误差保留 1e-15 rad 数值预算，评分本身不加容差。
angleBound=(abs(anglePublished)+(rxTick+1-first)*(p.rateLimit/1700)+1e-15).*angleValid;
o.held=held;o.ready=ready;o.corrAng=corrAng;o.rate80=rate80;o.rate480=rate480;o.refUse=refUse;
o.angleValid=angleValid;o.dirValid=dirValid;o.epoch=epoch;o.anglePublished=anglePublished;
o.directionPublished=directionPublished;o.accepted=accepted;o.code=code;o.angleBound=angleBound;
o.blank=blank;o.cmHealthy=cmHealthy;o.cmReason=cmReason;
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

function y=lagpair(x,k)
y=[zeros(k,1);x(1:end-k)];y=.5*(y+[0;y(1:end-1)]);
end
