function out=split86b_estimate(az,s3,phi2,fRef,refValidIn,rawAng,refStrobe,refSeq,refT0,refT1,sourceStatus,...
    cm,cv,ct,count,cmd,resp,w86,cal,p)
% 第86号第二阶段完整MATLAB参考读出（与 WA_Guard_Nav86B.slx 全部44路标量输出逐帧精确一致）。
if nargin<20,p=wa86b_params();end
gRec=680;zThr=cal.zThr;dThr=cal.dThr;
az=double(az(:));s3=double(s3(:));phi2=double(phi2(:));
fRef=double(fRef(:));refValidIn=double(refValidIn(:));rawAng=double(rawAng(:));
n=numel(az);
wS3=double(cal.s3);if size(wS3,1)~=5,wS3=wS3';end
wB2=double(cal.bias_2d_compact);if size(wB2,1)~=9,wB2=wB2';end
wA0=double(cal.ang_ripple_2phi(:));wA1=double(cal.ang_ripple_dph_2phi(:));
kMin=double(cal.min_sensitivity);kHi=double(cal.taper_high_sensitivity);
sigS3=double(cal.sigma_s3_frame);

ca=cos(az);sa=sin(az);c2a=cos(2*az);s2a=sin(2*az);cp=cos(phi2);sp=sin(phi2);
nominal=poly5(wS3(:,2),ca,sa,c2a,s2a);
slope=poly5((wS3(:,3)-wS3(:,1))/12,ca,sa,c2a,s2a);
res=s3-nominal;
cRes=[0;cumsum(res)];cSlp=[0;cumsum(slope)];
num204=cRes(205:end)-cRes(1:end-204);den204=cSlp(205:end)-cSlp(1:end-204);
numH2=num204(205:end);numH1=num204(1:end-204);
denH2=den204(205:end);denH1=den204(1:end-204);
en=3.0*numH2-numH1;ed=3.0*denH2-denH1;
sLin=zeros(n,1);sLin(408:end)=abs(ed)/408.0;
fLin=50.0*ones(n,1);obsL=abs(ed)>=kMin*408.0;
tl=50.0*ones(numel(ed),1);tl(obsL)=50.0+en(obsL)./ed(obsL);
fLin(408:end)=tl;okLin=false(n,1);okLin(408:end)=obsL & isfinite(tl) & (abs(tl-50.0)<=6.0);

bn=zeros(n,1);bd=zeros(n,1);
bn(426:end)=cRes(426:n)-cRes(1:n-425);
bd(426:end)=cSlp(426:n)-cSlp(1:n-425);
[val,vRaw,age,accepted,rxCode,rxTick]=receive84(fRef,refValidIn,...
    refStrobe,refSeq,refT0,refT1,sourceStatus,p.origin,p.minSplit,p.maxSplit);
[cmHealthy,cmReason]=health84c(cm,cv,ct,accepted,refT1,count,cmd,resp);
[edge,code,weak,evidence,margin,refNow,precision,allowed,pair,deltaRef,independent,cleanAnchor,restored,...
    smallEdge,innovation,localDrift,jointFault,cautionHold,epRefOut,uPhaseOut,audit86]=...
    identify86b(az,phi2,bn,bd,val,vRaw,age,accepted,cm,cmHealthy,ct,w86,p);

valSafe=refNow;refAfter=allowed & abs(valSafe-50)<=6;
ramp=min(1.0,max(0.0,(sLin-kMin)/(kHi-kMin)));
jIq=zeros(n,1);jIq(okLin)=ramp(okLin).*408.0.*(sLin(okLin).^2)/(5.0*sigS3^2);
iqStandOk=okLin & (sLin>=kHi);
innovLinOk=(~okLin) | (abs(valSafe-fLin)<=1.20);
refUse=refAfter & innovLinOk;
if isfield(cal,'preferIQ') && cal.preferIQ==1,refUse=refUse & ~iqStandOk;end
jRef=zeros(n,1);jRef(refUse)=precision(refUse);
jIqEff=zeros(n,1);iqMask=refUse | iqStandOk;jIqEff(iqMask)=jIq(iqMask);
jTot=jIqEff+jRef;hasJ=jTot>0;
fFused=50.0*ones(n,1);
fFused(hasJ)=(jIqEff(hasJ).*fLin(hasJ)+jRef(hasJ).*valSafe(hasJ))./jTot(hasJ);
trusted=hasJ & isfinite(fFused) & (abs(fFused-50.0)<=6.0+8*eps(56));

held=zeros(n,1);ready=false(n,1);curDf=50.0;run=0;warmed=false;fullWindow=false(n,1);
for idx=1:n
    if trusted(idx),curDf=fFused(idx);run=run+1;else,run=0;end
    held(idx)=curDf;fullWindow(idx)=run>=816;
    if ~warmed,if run>=816,warmed=true;ready(idx)=true;end
    else,if run>=gRec,ready(idx)=true;end
    end
end

b0=poly9(wB2(:,2),ca,sa,c2a,s2a,cp,sp);
b1=poly9((wB2(:,3)-wB2(:,1))/12,ca,sa,c2a,s2a,cp,sp);
b2=poly9((wB2(:,3)+wB2(:,1)-2*wB2(:,2))/72,ca,sa,c2a,s2a,cp,sp);
df=held-50.0;bias=b0+df.*(b1+df.*b2);
dph2=[0;atan2(sin(diff(phi2)),cos(diff(phi2)))];
dph2Filt=zeros(n,1);y=0.0;
for idx=2:n,y=y+(dph2(idx)-y)/64.0;dph2Filt(idx)=y;end
ripple=poly6(wA0,ca,sa,cp,sp)+dph2Filt.*poly6(wA1,ca,sa,cp,sp);
corrAng=rawAng-[0;cumsum(bias(1:end-1))/1700.0]-ripple;

rate80=scalar_ols_rate(corrAng,136);rate480=scalar_ols_rate(corrAng,816);
rel=ready & (abs(rate80-rate480)<=zThr) & (abs(rate480)>dThr);
direction=zeros(n,1);direction(rel)=sign(rate480(rel));

kc=cleanAnchor*cos(p.axis4);ks=cleanAnchor*sin(p.axis4);
calibrated=abs(cleanAnchor-50)<=6;
[dirValid,directionPublished,blank]=direction84c(direction,fullWindow,calibrated,edge,code,rate80,rate480,smallEdge,independent,margin,p);
good=trusted & calibrated;duration=(rxTick+1)-cummax((rxTick+1).*(~good));
angleValid=cummax(ready)>0 & duration>=p.epochWait;
start=angleValid & ~[false;angleValid(1:end-1)];
epoch=cumsum(start);first=max(1,cummax((rxTick+1).*start));
anglePublished=(corrAng-corrAng(first)).*angleValid;
angleBound=(abs(anglePublished)+(rxTick+1-first)*(p.rateLimit/1700)+1e-15).*angleValid;

out=struct('held',held,'ready',ready,'corrAng',corrAng,'rate80',rate80,'rate480',rate480,'refUse',refUse,...
    'angleValid',angleValid,'dirValid',dirValid,'epoch',epoch,'anglePublished',anglePublished,...
    'directionPublished',directionPublished,'accepted',accepted,'pair',pair,'edge',edge,'code',code,...
    'weak',weak,'evidence',evidence,'margin',margin,'refNow',refNow,'precision',precision,'allowed',allowed,...
    'deltaRef',deltaRef,'independent',independent,'cleanAnchor',cleanAnchor,'restored',restored,...
    'angleBound',angleBound,'blank',blank,'kc',kc,'ks',ks,'rxCode',rxCode,'calibrated',calibrated,...
    'cmHealthy',cmHealthy,'cmReason',cmReason,'smallEdge',smallEdge,'innovation',innovation,'localDrift',localDrift,...
    'U',audit86.U,'usable',audit86.usable,'residual',audit86.residual,'reason',audit86.reason,...
    'jointFault',jointFault,'cautionHold',cautionHold,'eP_ref',epRefOut,'U_phase',uPhaseOut);
end

function out=scalar_ols_rate(x,w)
n=numel(x);out=zeros(n,1);U=0;T=0;half=0.5*(w-1);scale=1700e3*12.0/(w*(w*w-1.0));
for k=1:n
    xk=x(k);if k>w,xexp=x(k-w);else,xexp=0;end
    Tn=T+U-w*xexp;Un=U+xk-xexp;out(k)=(half*Un-Tn)*scale;U=Un;T=Tn;
end
end
function v=poly5(w,ca,sa,c2a,s2a),v=w(1)+w(2)*ca+w(3)*sa+w(4)*c2a+w(5)*s2a;end
function v=poly6(w,ca,sa,cp,sp),v=w(1)*cp+w(2)*sp+w(3)*(ca.*cp)+w(4)*(ca.*sp)+w(5)*(sa.*cp)+w(6)*(sa.*sp);end
function v=poly9(w,ca,sa,c2a,s2a,cp,sp),v=poly5(w,ca,sa,c2a,s2a)+w(6)*(ca.*cp)+w(7)*(ca.*sp)+w(8)*(sa.*cp)+w(9)*(sa.*sp);end
