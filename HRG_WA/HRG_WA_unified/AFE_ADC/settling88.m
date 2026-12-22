function out=settling88(X)
% 第88号 MATLAB 参考。按帧常值的 R、C、带宽，跨帧保留电极和 C/V 状态。
% 输入列按 WA88_Settling 根端口。参考算法用 filter 处理每帧，再按时标解调。
p=piezoHeadPara();a=afeConvPara();F=a.frame;T=1/a.fs;
assert(size(X,2)==11 && mod(size(X,1),F)==0 && all(isfinite(X),'all'));
assert(all(X(:,3:4)>=0 & X(:,3:4)<=1e5,'all') && ...
    all(X(:,5:6)>=100 & X(:,5:6)<=5000,'all') && all(X(:,9)>=1e3 & X(:,9)<=1e6));
k=(0:F-1)'; x=k>=1200 & k<2000; y=k>=2000 & k<2800; both=x|y;
connect=[1201 1201 2001]; axes=[1 2 2];CV=zeros(1,3);J=zeros(1,3);
out=zeros(size(X,1),15);
for s=0:F:size(X,1)-1
    r=s+(1:F);in=X(r,:);h=in(1,:);
    assert(all(in(:,3:9)==h(3:9),'all'),'每帧内保持电气参数与注入幅度不变');
    tc=1/(2*pi*h(9));b=exp(-T/tc);P=zeros(F,3);
    for j=1:3
        ax=axes(j);te=(p.rRead+h(ax+2))*h(ax+4)*1e-12;
        pole=exp(-T/te); z=T*(1/tc-1/te);
        % expm1与原生差商在远离重极点时独立数值求值。
        if abs(te/tc-1)<1e-8
            w=b*T/tc;
        elseif z<50
            w=b*expm1(z)*te/(te-tc);
        else
            w=(pole-b)*te/(te-tc);
        end
        iq=zeros(F,1);iq(connect(j))=h(ax+6)*1e-12/te;
        i=filter(1,[1 -pole],(1-pole)*in(:,ax)+pole*iq,pole*J(j));
        initial=[J(j);i(1:end-1)]+iq;J(j)=i(end);
        P(:,j)=a.Rcv*((1-b-w)*in(:,ax)+w*initial);
    end
    applied=[both.*P(:,1) both.*P(:,2) x.*P(:,1)+y.*P(:,3)];
    v=filter(1,[1 -b],applied,b*CV,1);CV=v(end,:);
    out(r,1:3)=min(a.rail,max(-a.rail,v));
    noise=[in(:,10:11) x.*in(:,10)+y.*in(:,11)];
    raw=round((out(r,1:3)+noise)*(2^a.bitsADC/a.spanADC));lim=2^(a.bitsADC-1);
    Q=min(lim-1,max(-lim,raw));
    out(r,4:11)=[Q*(a.spanADC/2^a.bitsADC) Q~=raw x y];
end
out(:,4:11)=[zeros(a.latency,8);out(1:end-a.latency,4:11)];
% 用 Moore-Penrose 解拟合，与原生图中固定的五项标量权重对照。
n=(0:799)';D=[cos(2*pi*n/800) sin(2*pi*n/800) ones(800,1) ...
    exp(-n*T/((p.rRead+p.rOn)*p.cp)) exp(-n*T*2*pi*a.fcv)];
c=n*T*2*pi*a.fcv;W=pinv(D);
W2=pinv([D c.*exp(-c) c.^2.*exp(-c)]);
W=[W(1:2,:);W2(1:2,:)];
% ADC时标下每个800拍窗末拍输出有效，保留中间累加值用于逐拍验算。
shift=mod(1200+a.latency,800);idx=mod((0:size(out,1)-1)'-shift,800)+1;
for j=1:4
    taps=W(j,idx)'.*out(:,6);A=reshape([zeros(800-shift,1);taps;zeros(shift,1)],800,[]);
    V=reshape(cumsum(A,1),[],1);out(:,11+j)=V(801-shift:end-shift);
end
end
