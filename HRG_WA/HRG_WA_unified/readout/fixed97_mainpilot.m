function [y,peak,saturations]=fixed97_mainpilot(p,x)
% #97 偶次防互调双音 (6,12) + 单击大阶跃 (550 ppm -> 7/8) 双阈值自适应极点反演参考。
% 与 WA97_Fixed_MainPilot.slx 逐拍 10 端口比特一致（端口 9=帧内饱和数，端口 10=寄存器最大绝对字）。
o=fixed95_math([]);
dt=x(:,9)-25; rdy=x(:,10)>=0.5;
okT=abs(dt)<=70; dt(~okT)=0;
[a,ta,oka,satA,pkA]=fixed97_main_channel(o,p,'A',x(:,1),x(:,2),x(:,3),x(:,4),dt);
[b,tb,okb,satB,pkB]=fixed97_main_channel(o,p,'B',x(:,5),x(:,6),x(:,7),x(:,8),dt);
valid=rdy & okT & oka & okb;
[fa,pa,tauA,fma,pkTa]=track97(a,ta,p.fcA0);
[fb,pb,tauB,fmb,pkTb]=track97(b,tb,p.fcB0);
rawDiff=o.shift(o.mul(1000,o.sub(pa,pb)),8);
satDiff=double(rawDiff<-2^23 | rawDiff>=2^23);
diffQ=o.i24(rawDiff);
diffMrad=diffQ/2^16;
satVec=satA+satB+satDiff;
pkVec=max([pkA,pkB,pkTa,pkTb,abs(diffQ)],[],2);
y=[fa fb diffMrad tauA tauB valid double(abs(tauA)>2|abs(tauB)>2) double(fma|fmb) satVec pkVec];
peak=max([o.peak, max(pkVec)]);
saturations=o.satCount;

    function [freq,phi,tau,fast,pkT]=track97(df,delay,fc0)
        n=numel(df);
        freq=zeros(n,1); tau=zeros(n,1); fast=zeros(n,1); pkT=zeros(n,1);
        st=0; lag=0; posHit=0; negHit=0; fastRem=0;
        thrMed=floor(0.00035*fc0*2^11);
        thrBig=floor(0.00055*fc0*2^11);
        for k=1:n
            if ~rdy(k)
                st=0; lag=0; posHit=0; negHit=0; fastRem=0;
            elseif valid(k)
                err=df(k)-st;
                isBig=abs(err)>thrBig;
                if err>thrMed, posHit=min(4,posHit+1); else, posHit=0; end
                if err<-thrMed, negHit=min(4,negHit+1); else, negHit=0; end
                trig2=(posHit>=2) || (negHit>=2);
                if isBig
                    fastRem=8;
                    alpha=0.875;
                elseif trig2
                    fastRem=10;
                    alpha=0.5;
                else
                    fastRem=max(0,fastRem-1);
                    if fastRem>0, alpha=0.5; else, alpha=1/32; end
                end
                st=round(st+alpha*err);
                lag=round(lag+(delay(k)-lag)/32);
            end
            freq(k)=st; tau(k)=lag; fast(k)=double(fastRem>0);
            pkT(k)=max(abs(st),abs(lag));
        end
        [~,coeff]=fixed95_poly(2*pi*fc0/p.fs,2*pi*p.f0/p.fs);
        dx=o.div(o.mul(freq,2^19),round(fc0*2^8));
        phi=o.shift(o.mul(fixed95_horner(o,dx,round(coeff*2^24)),dx),22);
        freq=(round(fc0*256)+round(freq/8))/256;
        tau=tau/2^9;
    end
end
