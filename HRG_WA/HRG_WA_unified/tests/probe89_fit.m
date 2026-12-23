function r=probe89_fit(hz,h,holdHz,holdH,fs,clips,referenceOK)
% H(f)=C*(1-a)/(1-a*exp(-jw))*exp(-jwd)，C 可复，d 是整拍。
% 只传入实测复响应和时基。训练数据独立确定参数，盲测数据只验收。
r=struct('fc',NaN,'g',NaN,'delay',NaN,'phase_urad',NaN,'condJ',Inf,...
    'fit_ppm',Inf,'gap_ppm',0,'blind1_ppm',Inf,'blind2_ppm',Inf,...
    'clips',clips,'ok',false,'reason',"insufficient");
if ~referenceOK,r.reason="reference";return;end
if clips>0,r.reason="clip";return;end
if numel(unique(hz))<3 || numel(hz)~=numel(h) || numel(holdHz)~=2 || numel(holdH)~=2 || ...
        any(~isfinite([hz(:);holdHz(:);h(:);holdH(:)])) || any(abs(h(:))<.05) || ...
        any(abs(holdH(:))<.05) || any(ismember(holdHz,hz)) || numel(unique(holdHz))<2,return;end
w=2*pi*hz(:)/fs;h=h(:);
% 对数增益、相位、对数极点及以拍为单位的时延组成实雅可比，先在标称极点检验频点跨度。
r.condJ=geometry(w,20000,fs);
if r.condJ>500,r.reason="conditioning";return;end
ds=0:16;cost=zeros(size(ds));fc=cost;C=cost;
opt=optimset('TolX',1e-7,'Display','off');
for k=1:numel(ds)
    fc(k)=fminbnd(@(f)profile(f,ds(k),w,h,fs),8000,40000,opt);
    [cost(k),C(k)]=profile(fc(k),ds(k),w,h,fs);
end
[rmsError,order]=sort(sqrt(cost/numel(h)));
k=order(1);r.fc=fc(k);r.g=real(C(k));r.delay=ds(k);
r.phase_urad=1e6*angle(C(k));r.condJ=geometry(w,r.fc,fs);
r.fit_ppm=1e6*rmsError(1);r.gap_ppm=1e6*(rmsError(2)-rmsError(1));
% 反馈链只实现实数标量，保留虚部作为未建模相移告警，盲测按实际可部署的实数模型。
model=r.g*response(r.fc,r.delay,2*pi*holdHz(:)/fs,fs);
err=1e6*abs(model./holdH(:)-1);
r.blind1_ppm=err(1);r.blind2_ppm=err(2);
if r.condJ>500 || r.gap_ppm<500
    r.reason="conditioning";
elseif r.fit_ppm>10 || abs(r.phase_urad)>10 || r.fc<=8001 || r.fc>=39999 || r.g<=0
    r.reason="model";
elseif any(err>10)
    r.reason="blind";
else
    r.ok=true;r.reason="pass";
end
end

function k=geometry(w,fc,fs)
x=2*pi*fc/fs;a=exp(-x);z=exp(-1i*w);one=ones(size(w));
J=[one 1i*one x*a*(1-z)./((1-a)*(1-a*z)) -1i*w];
k=cond([real(J);imag(J)]);
end

function [cost,C]=profile(fc,d,w,h,fs)
s=response(fc,d,w,fs);
C=(s'*h)/(s'*s);
cost=sum(abs(h-C*s).^2);
end

function s=response(fc,d,w,fs)
a=exp(-2*pi*fc/fs);
s=(1-a)*exp(-1i*d*w)./(1-a*exp(-1i*w));
end
