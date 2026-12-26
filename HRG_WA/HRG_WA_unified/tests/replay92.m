function o=replay92(r,project,f,pm,phase,scenario,stage)
% 单表资格和频差位置独立，物理频率取复核工装的双轴见证保持值。
% 只作资格内局部导航。运行期并未增加一台能测任意频差瞬变的独立时钟。
if nargin<6,scenario="missing";end
if nargin<7,stage=4;end
if strcmp(scenario,'wrong')
    if f.center==50,alt=29;else,alt=2;end
    other=case91(f.n,alt,0);pm.splitCal=other.splitCal;pm.slopeCal=other.slopeCal;
    scenario="clean";
end
[param,args]=names92(pm,phase,f,scenario);
[qualified,reason]=qual92_ref(args{:});
f.split=pm.splitCal;
m=2;freeze=0;
folder=fullfile(project,'HRG_WA_unified','tests');
old=jsondecode(fileread(fullfile(folder,'fit85.json')));
a=struct('az',r.az(2:end),'phi2',r.phi2(2:end),'s3',r.s3(2:end));
s=nav85_inputs(a,project,[0 0 0 0 old(m).fit(5)]);
[s.rawAng,bias,~,~,z]=bias92(r,phase,f,stage);
k=(0:numel(r.t)-1)';packetFault=param.v92_fault*(k>=1487 & k<2337);
physical=args{6}+.002*sin(k*(2*pi*1.2/1700))+packetFault;
s.fRef=physical-(f.center-50);
supported=(qualified==1) & abs(s.fRef-50)<=6;

src=lagpair(200.00011-170*(r.temp-25),212);
auxCV=lagpair(polyval(thermometer86(),r.cvGain-1),204);
auxW3=lagpair(r.common86,43);
okW3=double((r.thermalOK>=0.5) & ([zeros(44,1);r.thermalOK(1:end-44)]>=0.5));
q=bridge86cm_matlab(src,auxCV,s.refStrobe,true,freeze,0.65);

o.bias=bias;o.probeCode=q.reason;o.cmValid=q.valid;o.common=q.cm;
o.witnessCV=auxCV;o.witnessW3=auxW3;
o.domain=double(supported>=.5 & abs(r.s3)<=param.v92_limit & r.temp86>=-41 & r.temp86<=86 & ...
    r.q86>=22000 & r.q86<=34000 & r.cvValid>=0.5 & r.thermalOK>=0.5);

n=numel(r.az);az=s.az;s3=s.s3;cal=s.cal;p=wa86b_params();p.center92=f.center;
wS3=double(cal.s3);if size(wS3,1)~=5,wS3=wS3';end
kMin=double(cal.min_sensitivity);kHi=double(cal.taper_high_sensitivity);
ca=cos(az);sa=sin(az);c2a=cos(2*az);s2a=sin(2*az);
nominal=poly5(f.s3Nom,ca,sa,c2a,s2a);
slope=poly5((wS3(:,3)-wS3(:,1))/12,ca,sa,c2a,s2a);
res=s3-nominal;
cRes=[0;cumsum(res)];cSlp=[0;cumsum(slope)];
num204=cRes(205:end)-cRes(1:end-204);den204=cSlp(205:end)-cSlp(1:end-204);
en=3.0*num204(205:end)-num204(1:end-204);ed=3.0*den204(205:end)-den204(1:end-204);
sLin=zeros(n,1);sLin(408:end)=abs(ed)/408.0;
fLin=50.0*ones(n,1);obsL=abs(ed)>=kMin*408.0;
tl=50.0*ones(numel(ed),1);tl(obsL)=50.0+en(obsL)./ed(obsL);
fLin(408:end)=tl;okLin=false(n,1);okLin(408:end)=obsL & isfinite(tl) & (abs(tl-50.0)<=6.0);

cm=q.cm;cv=q.valid;ct=s.commonT1;count=q.count;cmd=q.cmd;resp=q.response;
fRef=s.fRef;refValidIn=s.refValidIn;refStrobe=s.refStrobe;refSeq=s.refSeq;
refT0=s.refT0;refT1=s.refT1;sourceStatus=s.sourceStatus;phi2=s.phi2;gRec=680;
sigS3=double(cal.sigma_s3_frame);zThr=cal.zThr;dThr=cal.dThr;
bn=zeros(n,1);bd=zeros(n,1);
bn(426:end)=cRes(426:n)-cRes(1:n-425);bd(426:end)=cSlp(426:n)-cSlp(1:n-425);
[val,vRaw,age,accepted,~,rxTick]=receive84(fRef,refValidIn,...
    refStrobe,refSeq,refT0,refT1,sourceStatus,p.origin,p.minSplit,p.maxSplit);
[cmHealthy,cmReason]=health90_fulltemp(cm,cv,ct,accepted,refT1,count,cmd,resp);

w86=struct('witness',auxCV,'valid',double(r.cvValid>=0.5),'t1',refT1,...
    'budget',1.3*ones(n,1),'budgetPhase',1.3*ones(n,1),...
    'w3',auxW3,'w3Valid',okW3,'w3T1',refT1,'w3Budget',1.5*ones(n,1));
p.cmLimit=15000;
[edge,code,~,~,margin,refNow,precision,allowed,~,~,independent,cleanAnchor,~,...
    smallEdge,~,~,jointFault,cautionHold,~,~,audit86]=...
    identify92(az,phi2,bn,bd,val,vRaw,age,accepted,cm,cmHealthy,ct,w86,p);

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

corrAng=s.rawAng;
rate80=scalar_ols_rate(corrAng,136);rate480=scalar_ols_rate(corrAng,816);
rel=ready & (abs(rate80-rate480)<=zThr) & (abs(rate480)>dThr);
direction=zeros(n,1);direction(rel)=sign(rate480(rel));

calibrated=abs(cleanAnchor-50)<=6 & logical(o.domain);
[dirValid,directionPublished,blank]=direction84c(direction,fullWindow,calibrated,edge,code,rate80,rate480,smallEdge,independent,margin,p);
good=trusted & calibrated;duration=(rxTick+1)-cummax((rxTick+1).*(~good));
angleValid=cummax(ready)>0 & duration>=p.epochWait;
start=angleValid & ~[false;angleValid(1:end-1)];
epoch=cumsum(start);first=max(1,cummax((rxTick+1).*start));
anglePublished=(corrAng-corrAng(first)).*angleValid;
angleBound=(abs(anglePublished)+(rxTick+1-first)*(p.rateLimit/1700)+1e-15).*angleValid;

o.df=held;o.ready=ready;o.angle_corr=corrAng;o.rate80=rate80;o.rate480=rate480;o.refUsed=refUse;
o.angleValid=angleValid;o.dirValid=dirValid;o.epoch=epoch;o.angle_rad=anglePublished;
o.direction=directionPublished;o.accepted=accepted;o.eventCode=code;o.bound_rad=angleBound;
o.blank=blank;o.cmHealthy=cmHealthy;o.cmReason=cmReason;
o.U86=audit86.U;o.boundOK=audit86.usable;o.residual86=audit86.residual;o.reason86=audit86.reason;
o.jointFault=jointFault;o.cautionHold=cautionHold;
o.df=held+(f.center-50);o.reference_mHz=physical;
o.qualified=qualified*ones(n,1);o.profileReason=reason*ones(n,1);
o.correction=z;
[o.motion,o.motionValid,o.slow]=direction92(rate80,rate480,ready,angleValid,blank);
o.localDf=held;
end

function [ok,reason]=health90_fulltemp(cm,cv,ct,packet,t1,count,cmd,resp)
n=numel(cm);ok=zeros(n,1);reason=zeros(n,1);
prev=0;prev2=0;can2=false;repeat2=0;last=-1;wasOK=false;same=0;activity=0;active=false;oldCmd=0;
priorDelta=0;past=false;pair=false;score=0;
for k=reshape(find(packet==1),1,[])
    gap=last>=0 && t1(k)-last~=425;
    fresh=cv(k)==1 && ct(k)==t1(k) && abs(cm(k))<=15000;
    contiguous=wasOK && fresh && ~gap;
    if contiguous && can2 && abs(cm(k)-prev2)<=1e-8,repeat2=min(4,repeat2+1);else,repeat2=0;end
    can2=contiguous;
    if contiguous
        d=abs(cm(k)-prev);
        if d<=1e-8,same=min(4,same+1);else,same=0;end
        if d>.08,activity=min(13,activity+3);else,activity=max(0,activity-1);end
    else
        same=0;activity=0;
    end
    active=active || count(k)~=-1 || cmd(k)~=0 || resp(k)~=0;
    pilot=abs(cmd(k))>=.06 && abs(cmd(k))<=.20 && (gap || abs(cmd(k)-oldCmd)>.02);
    returned=abs((resp(k)-cm(k))-cmd(k))<=.003;
    delta=cm(k)-prev;
    use=fresh && past && ~gap;
    explained=pair && active && pilot && returned && abs(delta)<=4 && abs(delta-priorDelta)<=.08;
    if ~use,score=0;
    elseif abs(delta)>.08 && ~explained,score=min(13,score+3);
    else,score=max(0,score-1);
    end
    if cv(k)~=1,reason(k)=1;
    elseif ct(k)~=t1(k),reason(k)=2;
    elseif ~(abs(cm(k))<=15000),reason(k)=3;
    elseif gap,reason(k)=4;
    elseif active && count(k)~=t1(k),reason(k)=7;
    elseif active && ~pilot,reason(k)=8;
    elseif active && ~returned,reason(k)=9;
    elseif ~active && (same>=4 || repeat2>=4),reason(k)=5;
    elseif score>=10,reason(k)=6;
    else,ok(k)=1;
    end
    oldCmd=cmd(k);last=t1(k);prev2=prev;prev=cm(k);wasOK=fresh;
    past=fresh;pair=use;priorDelta=delta;
end
end

function out=scalar_ols_rate(x,w)
n=numel(x);out=zeros(n,1);U=0;T=0;half=0.5*(w-1);scale=1700e3*12.0/(w*(w*w-1.0));
for k=1:n
    xk=x(k);if k>w,xexp=x(k-w);else,xexp=0;end
    Tn=T+U-w*xexp;Un=U+xk-xexp;out(k)=(half*Un-Tn)*scale;U=Un;T=Tn;
end
end
function v=poly5(w,ca,sa,c2a,s2a),v=w(1)+w(2)*ca+w(3)*sa+w(4)*c2a+w(5)*s2a;end
function y=lagpair(x,k),y=[zeros(k,1);x(1:end-k)];y=.5*(y+[0;y(1:end-1)]);end
