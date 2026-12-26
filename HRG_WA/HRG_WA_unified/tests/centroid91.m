function R=centroid91(dest)
% 按 #90 建图温度律重算 800 拍合流投影核。仅验证名义温点，不引入闭环频率噪声。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
p=params87(0,2);a=afeConvPara();c=thermo86_params(2);
n=(0:799)';w=2*pi*p.f0;
lag=24*pi/180+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5);
theta=(n+a.bleedEnd+a.latency)*(w*p.Ts)-lag;
B=[sin(theta) cos(theta)];el=-p.Ts/(p.rRead*p.cp);
temp=linspace(-42,87,50)';co=zeros(50,12);
for k=1:50
    A=basis(temp(k),1e-6);
    % 直接最小二乘伪逆替代构图的 QR 正规方程回代。
    P=pinv(A);C=P(1:2,:)*P';co(k,:)=C(:)';
end
model=(((temp-25)/60).^(0:4))\co;
crossT=fzero(@dr,[80 82]);
temp=[-40;0;25;55;crossT;81.2;85];
cent=zeros(size(temp));sigma=cent;moment=cent;
for k=1:numel(temp)
    [A,sigma(k)]=basis(temp(k),1e-4);
    W=reshape((((temp(k)-25)/60).^(0:4))*model,2,6)*A';
    cent(k)=.5*trace(W*(B.*n));
    moment(k)=max(abs(W*A-eye(2,6)),[],'all');
end
assert(abs(cent(3)-448.28)<.01 && max(cent)-min(cent)>2.9 && abs(sigma(5))<1e-10);
R=table(temp,sigma,cent,cent-448.28,moment,'VariableNames',{'temp_C','rAP_minus_rEL','nEff_ticks','delta_ticks','maxMomentError'});
writetable(R,fullfile(dest,'centroid91.csv'));
    function [A,d]=basis(T,tol)
        [d,cv]=dr(T);e=exp(el*n);
        if abs(d)<tol,h=n.*e;else,h=e.*expm1(n*d)/d;end
        A=[B ones(800,1) e exp(cv*n) h];
    end
    function [d,cv]=dr(T)
        cv=-2*pi*c.fcv*p.Ts/(1+c.rtc*(T-25));
        phi=2*pi*(c.f0+c.df25+c.slope*(T-25))/c.fsADC;
        target=24*pi/180-angle(1-exp(cv-1i*phi));
        g=tan(target/2)/tan(phi/2);d=log((g-1)/(g+1))-el;
    end
end
