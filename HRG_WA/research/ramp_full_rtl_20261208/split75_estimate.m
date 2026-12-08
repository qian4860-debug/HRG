function [held,ok,biasRate,angCorr]=split75_estimate(az,s3,ph2,refF,rawAng,cal,linMode,gateMHz)
% 第75号 MATLAB 零斜坡滞后线性趋势融合与因果校正角函数（与 split75.py / hrg_ramp75_native.slx 逐帧等价）。
arguments
    az (:,1) double
    s3 (:,1) double
    ph2 (:,1) double
    refF (:,1) double
    rawAng (:,1) double
    cal (1,1) struct
    linMode (1,1) logical = true
    gateMHz (1,1) double = 1.2
end
N=numel(az); W=408; H=204; G=816; HZ=1700;
ca=cos(az); sa=sin(az); c2a=cos(2*az); s2a=sin(2*az);
cp=cos(ph2); sp=sin(ph2);
X1=[ones(N,1) ca sa c2a s2a];
X2c=[X1 ca.*cp ca.*sp sa.*cp sa.*sp];

wS3=cal.s3; if size(wS3,1)~=5, wS3=wS3'; end
wB2=cal.bias_2d_compact; if size(wB2,1)~=9, wB2=wB2'; end

nomS3=X1*wS3(:,2);
slopeS3=X1*((wS3(:,3)-wS3(:,1))/12);
resS3=s3-nomS3;

% 双 204 帧半窗因果求和
cN=[0;cumsum(resS3)]; n204=cN(H+1:end)-cN(1:end-H);
cD=[0;cumsum(slopeS3)]; d204=cD(H+1:end)-cD(1:end-H);
numH2=n204(H+1:end); numH1=n204(1:end-H);
denH2=d204(H+1:end); denH1=d204(1:end-H);

if linMode
    effNum=3*numH2-numH1;
    effDen=3*denH2-denH1;
    varScale=5;
else
    effNum=numH2+numH1;
    effDen=denH2+denH1;
    varScale=1;
end

sBar=zeros(N,1); sBar(W:end)=abs(effDen)/W;
kMin=cal.min_sensitivity; kHi=cal.taper_high_sensitivity;
fIQ=nan(N,1);
obs=abs(effDen)>=kMin*W;
tail=nan(numel(effDen),1);
tail(obs)=50+effNum(obs)./effDen(obs);
fIQ(W:end)=tail;
iqValid=isfinite(fIQ) & fIQ>=44 & fIQ<=56;

refRawOk=isfinite(refF) & refF>=44 & refF<=56;
fIQSafe=fIQ; fIQSafe(~iqValid)=50;
fRefSafe=refF; fRefSafe(~refRawOk)=50;

alpha=min(1,max(0,(sBar-kMin)/(kHi-kMin)));
jIQ=zeros(N,1);
jIQ(iqValid)=alpha(iqValid).*(W*(sBar(iqValid).^2)/(varScale*cal.sigma_s3_frame^2));
innovOk=(~iqValid) | (abs(fRefSafe-fIQSafe)<=gateMHz);
refUse=refRawOk & innovOk;
jRef=zeros(N,1); jRef(refUse)=1/(cal.sigma_ref_mHz^2);
jTot=jIQ+jRef;
est=nan(N,1); hasJ=jTot>0;
est(hasJ)=(jIQ(hasJ).*fIQSafe(hasJ)+jRef(hasJ).*fRefSafe(hasJ))./jTot(hasJ);

valid=isfinite(est) & est>=44 & est<=56;
held=zeros(N,1); cur=50;
for k=1:N
    if valid(k), cur=est(k); end
    held(k)=cur;
end
cOk=[0;cumsum(double(valid))];
ok=false(N,1); ok(G:end)=(cOk(G+1:end)-cOk(1:end-G))==G;

df=held-50;
b0=X2c*wB2(:,2);
b1=X2c*((wB2(:,3)-wB2(:,1))/12);
b2=X2c*((wB2(:,3)+wB2(:,1)-2*wB2(:,2))/72);
biasRate=b0+df.*(b1+df.*b2);
angCorr=rawAng-[0;cumsum(biasRate(1:end-1))/HZ];
end
