function [held,ok,biasRate,diagOut]=split74_estimate(az,s3,ph2,refF,cal,mode,gateMHz)
% 第74号 MATLAB 估计器与可观测度融合函数（与 split74.py 及 hrg_split74_native.slx 逐帧一致）。
% 输入：
%   az, s3, ph2 : 列向量 (N x 1)，分别为四倍驻波角(rad)、归一化S3、双倍载波相位2*phi(rad)
%   refF        : 列向量 (N x 1)，独立差相参考频差(mHz)，无效样本用 NaN
%   cal         : timing74_fit.json 解析结构体
%   mode        : 'fisher_2D' | 'hard_switch_2D' | 'iq_2D' | 'ref_2D' | 'iq_1D'
%   gateMHz     : 双源新息故障门限(mHz)，默认 1.2
arguments
    az (:,1) double
    s3 (:,1) double
    ph2 (:,1) double
    refF (:,1) double
    cal (1,1) struct
    mode (1,:) char = 'fisher_2D'
    gateMHz (1,1) double = 1.2
end
N=numel(az);
W=408; G=816;
ca=cos(az); sa=sin(az); c2a=cos(2*az); s2a=sin(2*az);
cp=cos(ph2); sp=sin(ph2);
X1=[ones(N,1) ca sa c2a s2a];
X2c=[X1 ca.*cp ca.*sp sa.*cp sa.*sp];

% 兼容 jsondecode 维度方向（行数为基函数个数，列数为 3 个频差结点）
wS3=cal.s3; if size(wS3,1)~=5, wS3=wS3'; end
wB1=cal.bias_1d; if size(wB1,1)~=5, wB1=wB1'; end
wB2=cal.bias_2d_compact; if size(wB2,1)~=9, wB2=wB2'; end

nomS3=X1*wS3(:,2);
slopeS3=X1*((wS3(:,3)-wS3(:,1))/12);
resS3=s3-nomS3;

% 408帧因果滑窗和
cNum=[0;cumsum(resS3)]; num=cNum(W+1:end)-cNum(1:end-W);
cDen=[0;cumsum(slopeS3)]; den=cDen(W+1:end)-cDen(1:end-W);
sBar=zeros(N,1); sBar(W:end)=abs(den)/W;

kMin=cal.min_sensitivity; kHi=cal.taper_high_sensitivity;
fIQ=nan(N,1);
obs=abs(den)>=kMin*W;
tail=nan(numel(den),1);
tail(obs)=50+num(obs)./den(obs);
fIQ(W:end)=tail;
iqValid=isfinite(fIQ) & fIQ>=44 & fIQ<=56;

refRawOk=isfinite(refF) & refF>=44 & refF<=56;
fIQSafe=fIQ; fIQSafe(~iqValid)=50;
fRefSafe=refF; fRefSafe(~refRawOk)=50;

switch mode
    case {'iq_1D','iq_2D'}
        est=fIQ; wIQ=double(iqValid); refUse=false(N,1);
    case 'ref_2D'
        est=refF; wIQ=zeros(N,1); refUse=refRawOk;
    case 'hard_switch_2D'
        est=nan(N,1);
        est(iqValid)=fIQ(iqValid);
        useR=(~iqValid) & refRawOk;
        est(useR)=refF(useR);
        wIQ=double(iqValid); refUse=useR;
    case 'fisher_2D'
        alpha=min(1,max(0,(sBar-kMin)/(kHi-kMin)));
        jIQ=zeros(N,1);
        jIQ(iqValid)=alpha(iqValid).*(W*(sBar(iqValid).^2)/(cal.sigma_s3_frame^2));
        innovOk=(~iqValid) | (abs(fRefSafe-fIQSafe)<=gateMHz);
        refUse=refRawOk & innovOk;
        jRef=zeros(N,1);
        jRef(refUse)=1/(cal.sigma_ref_mHz^2);
        jTot=jIQ+jRef;
        est=nan(N,1); wIQ=zeros(N,1);
        hasJ=jTot>0;
        est(hasJ)=(jIQ(hasJ).*fIQSafe(hasJ)+jRef(hasJ).*fRefSafe(hasJ))./jTot(hasJ);
        wIQ(hasJ)=jIQ(hasJ)./jTot(hasJ);
    otherwise
        error('未知模式: %s',mode);
end

% 816帧完整性保护门控
valid=isfinite(est) & est>=44 & est<=56;
held=zeros(N,1); cur=50;
for k=1:N
    if valid(k), cur=est(k); end
    held(k)=cur;
end
cOk=[0;cumsum(double(valid))];
ok=false(N,1);
ok(G:end)=(cOk(G+1:end)-cOk(1:end-G))==G;

% 霍纳三点二次插值计算静止偏置率 (rad/s)
df=held-50;
if strcmp(mode,'iq_1D')
    b0=X1*wB1(:,2);
    b1=X1*((wB1(:,3)-wB1(:,1))/12);
    b2=X1*((wB1(:,3)+wB1(:,1)-2*wB1(:,2))/72);
else
    b0=X2c*wB2(:,2);
    b1=X2c*((wB2(:,3)-wB2(:,1))/12);
    b2=X2c*((wB2(:,3)+wB2(:,1)-2*wB2(:,2))/72);
end
biasRate=b0+df.*(b1+df.*b2);
diagOut=struct('f_iq',fIQ,'iq_valid',iqValid,'ref_use',refUse,'w_iq',wIQ,'s_bar',sBar);
end
