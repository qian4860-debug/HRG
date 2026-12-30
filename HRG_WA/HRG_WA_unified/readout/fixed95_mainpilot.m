function [y,peak,saturations]=fixed95_mainpilot(p,x)
% 用两路双音、温度和使能位计算极点、时延、告警及整数峰值。
% Scalar-in-time reference for signed Q11-Hz offsets, Q9-ns delays.
o=fixed95_math([]); dt=x(:,9)-25; rdy=x(:,10)>=.5;
okT=abs(dt)<=70;dt(~okT)=0;
[a,ta,oka]=fixed95_main_channel(o,p,'A',x(:,1),x(:,2),x(:,3),x(:,4),dt);
[b,tb,okb]=fixed95_main_channel(o,p,'B',x(:,5),x(:,6),x(:,7),x(:,8),dt);
valid=rdy & okT & oka & okb;
[fa,pa,tauA,fma]=track(a,ta,p.fcA0);
[fb,pb,tauB,fmb]=track(b,tb,p.fcB0);
diff=o.i24(o.shift(o.mul(1000,o.sub(pa,pb)),8))/2^16;
y=[fa fb diff tauA tauB valid abs(tauA)>2|abs(tauB)>2 fma|fmb];
peak=o.peak;saturations=o.satCount;
    function [freq,phi,tau,fast]=track(df,delay,fc0)
        freq=zeros(size(df)); tau=freq; fast=freq;
        st=0; lag=0; count=0; prev=0;thr=floor(0.0004*fc0*2^11);
        for k=1:numel(df)
            if ~rdy(k),st=0;lag=0;count=0;prev=0;
            elseif valid(k)
                err=df(k)-st;sgn=sign(err)*(abs(err)>thr);
                if sgn~=0 && sgn==prev,count=10;else,count=max(count-1,0);end
                prev=sgn;
                if count>0,coef=2;else,coef=32;end
                st=round(st+err/coef);lag=round(lag+(delay(k)-lag)/32);
            end
            freq(k)=st;tau(k)=lag;fast(k)=count>0;
        end
        [~,coeff]=fixed95_poly(2*pi*fc0/p.fs,2*pi*p.f0/p.fs);
        dx=o.div(o.mul(freq,2^19),round(fc0*2^8));
        phi=o.shift(o.mul(fixed95_horner(o,dx,round(coeff*2^24)),dx),22);
        freq=(round(fc0*256)+round(freq/8))/256;tau=tau/2^9;
    end
end
