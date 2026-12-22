function [weights,coef,params]=basis88(p,mode)
% 第88号闭环。每窗800拍，输出列 i1 q1 i2 q2。保留外层1600拍同步检波归一化。
% weights 用直接伪逆复算，coef 用薄 QR 求得固定的基函数系数，仅供原生建图。
a=afeConvPara();c=thermo86_params(mode);
assert(p.frame==3200 && p.fs/p.f0==800 && a.latency==5 && a.bleedEnd==1200);
p0=exp(-2*pi*c.fcv/c.fsADC);w0=(2*pi/c.fsADC)*(c.f0+c.df25);
lag0=atan2(-p0*sin(w0),1-p0*cos(w0));targ0=(24*pi/180)+lag0;
g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);
apNom=(1-g0)/(1+g0);assert(apNom<0 && apNom>-1);
w=2*pi*p.f0;params.step=w*p.Ts;params.start=a.bleedEnd+a.latency;
params.lag=(24*pi/180)+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5);
params.exponents=[-p.Ts/p.rRead/p.cp -p.Ts*2*pi*c.fcv log(-apNom)];
n=(0:799)';ref=(n+params.start)*params.step-params.lag;
E=exp(n*params.exponents);z=-n*params.exponents(2);
D=[sin(ref) cos(ref) ones(800,1) E z.*E(:,2) z.^2.*E(:,2)];
weights=zeros(800,4);coef=zeros(4,8);params.condition=zeros(1,2);
for j=1:2
    cols=(2*j-1):(2*j);m=4+2*j;A=D(:,1:m);params.condition(j)=cond(A);
    assert(params.condition(j)<1e6,'第88号投影基底病态');
    P=pinv(A);weights(:,cols)=800*P(1:2,:)';
    [~,R]=qr(A,0);coef(cols,1:m)=800*(R\(R'\eye(m,2)))';
end
end
