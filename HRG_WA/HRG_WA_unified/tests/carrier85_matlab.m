function [r,driveX_V,driveY_V]=carrier85_matlab(p,mode)
% 第85号独立浮点闭环复算。三种载波接法共用标称温度与恒定非零转速，禁用随机源及温变。
% 不读 SLX 波形，不向控制器回送机械状态。仅按等式读取头部标定常数与固定电气端接。
% x、y 为两轴五个独立物理状态，fx、fy 为端电压副本，仅局部存储，所有物理量单独传递。
% 可选第二、第三输出为实际 DEF12 后的门控 DAC 端电压，仅用于等激励直通分离。
assert(p.thermalRMS==0 && p.adcRms==0 && p.tempRate==0,'本复算限定为无随机注入、无温变。');
a=afeConvPara();assert(a.fs==p.fs && p.frame==3200 && a.latency==5 && ismember(mode,1:3));
[init,K]=plant85_coeffs(p,mode);
pred=p;pred.b=0;pred.cc=p.cc*(1+p.calError);
[~,F]=plant85_coeffs(pred,mode);
x=[init.h85x0;zeros(4,1)];y=[init.h85y0;zeros(4,1)];
fx=zeros(3,1);fy=fx;dx=zeros(5,1);dy=dx;
vX=0;vY=0;memX=zeros(5,1);memY=memX;overX=memX;overY=memX;
w=2*pi*p.f0;tick=(0:p.frame-1)';ph=tick*(w*p.Ts);
reference=ph-(atan(p.f0/a.fcv)+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5));
carrier=ph+(atan(w*p.tauDrive)+.5*w*p.Ts);
s=sin(reference);c=cos(reference);sd=sin(carrier);cd=cos(carrier);
side=sin((2*pi*5/p.frame)*tick);
if mode==1
    drive=ones(size(tick));sense=drive;weight=drive;N=p.frame;
else
    drive=double(tick<800);sense=double(tick>=1200 & tick<2800);N=1600;
    m=tick-a.latency;
    weight=double(m>=1200 & m<2800);
    if p.arm==1,weight=2*double(m>=2000 & m<2800);end
    if p.arm==2,weight=weight.*(1-cos((2*pi/1600)*(m-1200)));end
end
bleed=double(~drive & ~sense);
scale=2*sqrt((1+(p.f0/a.fcv)^2)*(1+(w*p.cp*p.rRead)^2))/(N*p.q0*w*a.Rcv);
gain=-2*w*p.q0/(p.b*p.driveGain*(1-.75*(mode~=1))*(1+(mode==3)));
ratio=1+a.tempco*(p.tempC-25);pole=exp(-2*pi*a.fcv*p.Ts/ratio);
% 第零帧尚无观测，使用双轴起振。每帧末产生的命令只影响下一帧。
cmdX=gain*p.seedX;cmdY=gain*p.seedY;cmdQx=0;cmdQy=0;
previous=0;memory=0;
r=struct();
for key=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A')
    r.(key{1})=zeros(p.frames,1);
end
r.t=(1:p.frames)'/(p.fs/p.frame);
if nargout>1
    driveX_V=zeros(p.frames*p.frame,1);driveY_V=driveX_V;
end
iX=zeros(p.frame,1);iY=iX;leak=iX;
for frame=1:p.frames
    [ux,dx]=dac(cmdX*sd+cmdQx*cd,drive,dx,a);
    [uy,dy]=dac(cmdY*sd+cmdQy*cd,drive,dy,a);
    if nargout>1
        idx=(frame-1)*p.frame+(1:p.frame);driveX_V(idx)=ux;driveY_V(idx)=uy;
    end
    for n=1:p.frame
        [x,y,cx,cy]=head85_step(x,y,ux(n),uy(n),p.omega,p.splitHz,p.tempC,drive(n),sense(n),bleed(n),0,0,p,mode,K);
        if mode==3
            lx=sense(n)*(fx(2)-fx(3))*(.5/p.rRead);
            ly=sense(n)*(fy(2)-fy(3))*(.5/p.rRead);
            slot=3-2*drive(n)-sense(n);
        else
            lx=-fx(3)/p.rRead;ly=-fy(3)/p.rRead;slot=1;
        end
        fx=replica(fx,ux(n),F,slot);fy=replica(fy,uy(n),F,slot);
        leak(n)=p.trim*(abs(lx)+abs(ly));
        if p.arm==2,cx=cx-p.trim*lx;cy=cy-p.trim*ly;end
        iX(n)=cx;iY(n)=cy;
    end
    [ax,clipX,vX,memX,overX]=acquire(iX,ratio,pole,a,vX,memX,overX);
    [ay,clipY,vY,memY,overY]=acquire(iY,ratio,pole,a,vY,memY,overY);
    ix=scale*integral85(ax.*s.*weight);iy=scale*integral85(ay.*s.*weight);
    qx=scale*integral85(ax.*c.*weight);qy=scale*integral85(ay.*c.*weight);
    E=ix^2+iy^2+qx^2+qy^2;amp=sqrt(E);
    S=2*(ix*iy+qx*qy);R=ix^2-iy^2+qx^2-qy^2;
    angle4=atan2(S,R);phi2=atan2(2*(ix*qx+iy*qy),ix^2+iy^2-qx^2-qy^2);
    d=phi2-previous;previous=phi2;delta=atan2(sin(d),cos(d));
    memory=memory+(delta-memory)/64;lead=p.prl*memory;
    den=max(.001,amp);s3=2*(ix*qy-iy*qx)/(den*den);
    rad=min(p.capture,max(-p.capture,pi*p.f0/p.Q+p.agc*(1-amp)))/den;
    quench=p.quad*s3;Fxi=rad*ix-quench*qy;Fyi=rad*iy+quench*qx;
    Fxq=rad*qx+quench*iy;Fyq=rad*qy-quench*ix;
    if amp>=.0005
        cmdX=gain*(Fxi*cos(lead)-Fxq*sin(lead));cmdQx=gain*(Fxq*cos(lead)+Fxi*sin(lead));
        cmdY=gain*(Fyi*cos(lead)-Fyq*sin(lead));cmdQy=gain*(Fyq*cos(lead)+Fyi*sin(lead));
    else
        cmdX=gain*p.seedX;cmdY=gain*p.seedY;cmdQx=0;cmdQy=0;
    end
    r.ix(frame)=ix;r.iy(frame)=iy;r.qx(frame)=qx;r.qy(frame)=qy;
    r.E(frame)=E;r.s3(frame)=s3;r.az(frame)=angle4;r.phi2(frame)=phi2;r.lead(frame)=lead;
    r.x(frame)=x(1);r.y(frame)=y(1);r.vx(frame)=x(2);r.vy(frame)=y(2);
    r.clips(frame)=nnz(clipX)+nnz(clipY);r.temp(frame)=p.tempC;
    r.upperX(frame)=2/p.frame*integral85(ax.*side);
    r.upperY(frame)=2/p.frame*integral85(ay.*side);
    r.feed_A(frame)=integral85(leak)/p.frame;
end
end

function y=integral85(x)
% 按时间顺序累加，与每拍更新的一拍延迟等价。
y=0;for n=1:numel(x),y=y+x(n);end
end

function [v,state]=dac(command,gate,state,a)
% 门外仍在更新量化器及误差反馈的记忆，输出则为关断。尺度为 2^-24 V 与 2^-12 V。
word=round((min(.48,max(-.48,command)).*gate)*2^24);v=zeros(size(command));
g=(a.tauRC/a.Ts)*(1-exp(-a.Ts/a.tauRC));
pred=round(g/(1-g)*4096)/4096;area=round(g*4096)/4096;
h=state(1);z=state(2);last=state(3);prior=state(4);seg=state(5);
for i=1:numel(command)
    w=word(i)+2*h-floor(h/2^14)-floor(h/2^20)-z;
    corrected=w+floor((w-last)*pred);
    code=min(2047,max(-2048,floor(corrected/4096+.5)));
    last=code*4096-floor((code*4096-last)*area);
    z=h;h=max(-4096,min(4096,w-last));
    u=code/2048;stat=code/4096+u*u*u*(a.inlLSB/4096);now=floor(code/64);
    v(i)=gate(i)*(stat+g*(prior-stat)+a.majorGlitchV*sign(now-seg));
    prior=stat;seg=now;
end
state=[h;z;last;prior;seg];
end

function z=replica(x,dac,F,slot)
% 纯电气副本只由驱动器输出和选通更新，不读机械量。
z=zeros(3,1);
for i=1:3
    z(i)=F(i+2,3,slot)*x(1)+F(i+2,4,slot)*x(2)+F(i+2,5,slot)*x(3)+F(i+2,6,slot)*dac;
end
end

function [adc,clip,v,delay,flags]=acquire(input,ratio,pole,a,v,delay,flags)
% 伪电阻温度系数、单极点、模拟限幅、十六位整数量化及五拍 ADC 延迟。跨帧连续。
q=input*ratio*(1-pole)*a.Rcv;
for i=1:numel(q)
    v=pole*v+q(i);q(i)=v;
end
raw=round(min(a.rail,max(-a.rail,q))*32768);
codes=min(32767,max(-32768,raw));
hit=double(raw~=codes);d=a.latency;
adc=[delay;codes(1:end-d)]/32768;clip=[flags;hit(1:end-d)];
delay=codes(end-d+1:end);flags=hit(end-d+1:end);
end
