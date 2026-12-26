function r=carrier91_matlab(p)
% 第91号 M2 固定电子双链，无噪声恒温/斜坡。独立递推 DAC、ADC、载波力、
% 解调与双滑窗温度反馈。与原生图仅共用参数及 KCL 离散系数，不从 SLX 取状态。
assert(p.thermalRMS==0 && p.adcRms==0 && p.E0==1);
assert(~p.cross && ~p.role && ~p.equal && p.align==0 && p.skewA==0 && p.skewB==0);
assert(p.fixA==0 && p.fixB==0 && ~p.cpTc && p.m11==1 && p.m22==1 && ~p.m12 && ~p.m21 && ~p.xAB && ~p.xBA);
mode=2;a=afe91(p);assert(a.fs==p.fs && p.frame==4*p.n91 && a.latency==5);
pm=p;D=a.latency;
[init,Kx]=coeff90(pm,mode,'X');[aux,Ky]=coeff90(pm,mode,'Y');
pred=pm;pred.b=0;pred.cc=pm.cc*(1+pm.calError);
[~,F]=plant85_coeffs(pred,mode);
x=[init.h85x0;zeros(4,1)];y=[init.h85y0;zeros(4,1)];
fx=zeros(3,1);fy=fx;dx=0;dy=0;
vX=0;vY=0;memX=zeros(5,1);memY=memX;overX=memX;overY=memX;
apXzX=0;apYzX=0;apXzY=0;apYzY=0;

w=2*pi*pm.f0;tick=(0:pm.frame-1)';ph=tick*(w*pm.Ts);
reference=ph-((24*pi/180)+atan(w*pm.cp*pm.rRead)+w*pm.Ts*(a.latency-.5)+(w*pm.Ts)*p.align);
carrier=ph+(atan(w*pm.tauDrive)+.5*w*pm.Ts+p.phiTrim);
% 与原生图的逐拍标量三角运算、增益乘法保持同一标量运算次序。
s=zeros(size(ph));c=s;sd=s;cd=s;
for k=1:numel(ph)
    s(k)=sin(reference(k));c(k)=cos(reference(k));
    sd(k)=sin(carrier(k));cd(k)=cos(carrier(k));
end
side=sin((2*pi*5/pm.frame)*tick);
drive=double(tick<a.driveEnd);N=pm.frame/2;
m=tick-D;
weight=double(m>=a.bleedEnd & m<a.readEnd);
if pm.arm==1,weight=2*double(m>=a.validStart & m<a.readEnd);end
if pm.arm==2,weight=weight.*(1-cos((4*pi/pm.frame)*(m-a.bleedEnd)));end
scale=2*sqrt((1+(pm.f0/a.fcv)^2)*(1+(w*pm.cp*pm.rRead)^2))/(N*pm.q0*2*pi*pm.f0*a.Rcv);
gain=-2*w*pm.q0/(pm.b*pm.driveGain*(1-.75*(mode~=1))*(1+(mode==3)));

% 标量幅值导频预计算常数（与 cv85d_pilot.m 逐拍一致）
wcv=2*pi*pm.f0*pm.Ts;z25=exp(-2*pi*a.fcv*pm.Ts);
h25=320e-9*a.Rcv*(1-z25)/(1-z25*exp(-1i*wcv));
invH=1/h25;
qStep=2^-19;
cvIEst=1;cvQEst=0;

% 内生双源热观测器名义 -24 deg 全通初值（按当前转换拍率重算）
tc=thermo86_params(mode);tc.fsADC=pm.fs;tc.split=p.splitCal;tc.slope=p.slopeCal;
p0=exp(-2*pi*tc.fcv/tc.fsADC);w0=(2*pi/tc.fsADC)*(tc.f0+tc.df25);
lag0=atan2(-p0*sin(w0),1-p0*cos(w0));targ0=(24*pi/180)+lag0;
g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);
apNom=(1-g0)/(1+g0);

% 输出数组长度为 frames+1（第1行对应 t=0，与 Simulink yout 长度一致）
nOut=pm.frames+1;
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86 predC active');
r=struct();for k=keys,r.(k{1})=zeros(nOut,1);end
r.t=(0:pm.frames)'/(pm.fs/pm.frame);

% t=0 初始帧状态（index 1）
r.x(1)=x(1);r.y(1)=y(1);r.vx(1)=x(2);r.vy(1)=y(2);r.temp(1)=pm.tempC;
r.cvGain(1)=1;r.cvLag(1)=0;r.cvValid(1)=0;
% 在线增量维护 thermo85d 状态（O(1)/帧，只使用已完成的历史拍）
thState=initialThermalState(tc);
[r.temp86(1),r.q86(1),r.common86(1),r.thermalOK(1),r.ap86(1),r.uE86(1),r.phase86(1),r.predC(1),r.active(1),thState]=...
    stepThermal(0,0,0,0,tc,apNom,thState,p);
cmdX=gain*pm.seedX;cmdY=gain*pm.seedY;cmdQx=0;cmdQy=0;
previous=0;memory=0;
apDelayed=apNom;

iX=zeros(pm.frame,1);iY=iX;leak=iX;

tempTicks=zeros(pm.frame,1);rise=0;inc=p.tempRate*p.Ts;
wX=weight;wY=weight;wiX=s;wiY=s;wqX=c;wqY=c;
lastX=0;lastY=0;outX=0;outY=0;
for frame=1:pm.frames
    % 本帧系数只用前一帧锁存值。第1帧用标称值，第2帧用 t=0 的输出。
    apUse=apDelayed;apDelayed=r.ap86(frame);
    if frame>1 && pm.dynEq
        deltaT=0;
        if r.thermalOK(frame-1)>0.5
            if p.eqLead,T=r.predC(frame-1);else,T=r.temp86(frame-1);end
            deltaT=max(-75,min(70,T-25));
        end
        R=1+.002*deltaT;pm.repole=exp(-2*pi*20000*p.Ts/R);
        [pm.alphaA,pm.betaA]=coeffEQ(R,pm.repole,p.fcA0,p.gA0,p.tcA,deltaT,p.Ts);
        [pm.alphaB,pm.betaB]=coeffEQ(R,pm.repole,p.fcB0,p.gB0,p.tcB,deltaT,p.Ts);
    end
    xcmd=max(-.48,min(.48,cmdX*sd+cmdQx*cd));
    ycmd=max(-.48,min(.48,cmdY*sd+cmdQy*cd));
    [a1,dx]=dacAverage(xcmd,drive,dx,p);
    [b1,dy]=dacAverage(ycmd,drive,dy,p);
    ux=p.dA*(p.txA*a1);uy=p.dB*(p.txB*b1);
    for n=1:pm.frame
        tempTicks(n)=pm.tempC+rise;rise=rise+inc;
        Tmech=25+(p.tSlope/(-.17))*(tempTicks(n)-25);
        [x,y,cx,cy]=headStep(x,y,ux(n),uy(n),pm,Kx,Ky,init.readX,aux.readY,Tmech);
        lx=-fx(3)/pm.rRead;ly=-fy(3)/pm.rRead;slot=1;
        fx=replica(fx,ux(n),F,slot);fy=replica(fy,uy(n),F,slot);
        leak(n)=pm.trim*(abs(lx)+abs(ly));
        if pm.arm==2,cx=cx-pm.trim*lx;cy=cy-pm.trim*ly;end
        iX(n)=cx;iY(n)=cy;
    end
    ra=1+(.002+p.tc)*(tempTicks-25);rb=1+(.002-p.tc)*(tempTicks-25);
    pa=exp((-2*pi*p.pa/p.fs)./ra);pb=exp((-2*pi*p.pb/p.fs)./rb);
    [ay,clipY,vY,memY,overY]=acquire(iY,rb,pb,a,vY,memY,overY,p.gB);
    [ax,clipX,vX,memX,overX]=acquire(iX,ra,pa,a,vX,memX,overX,p.gA);
    [ax,lastX,outX]=compensate(ax,lastX,outX,pm.alphaA,pm.betaA,pm.repole);
    [ay,lastY,outY]=compensate(ay,lastY,outY,pm.alphaB,pm.betaB,pm.repole);
    apX=zeros(pm.frame,1);apY=apX;
    for n=1:pm.frame
        ynX=apXzX+apUse*(ax(n)-apYzX);apXzX=ax(n);apYzX=ynX;apX(n)=ynX;
        ynY=apXzY+apUse*(ay(n)-apYzY);apXzY=ay(n);apYzY=ynY;apY(n)=ynY;
    end

    z=scale*[integral85(apX.*wiX.*wX),integral85(apY.*wiY.*wY),...
        integral85(apX.*wqX.*wX),integral85(apY.*wqY.*wY)];
    ixRaw=z(1);iyRaw=z(2);qxRaw=z(3);qyRaw=z(4);

    % CV_Pilot85D 的计量延迟为一帧，当前读到上一帧起点的温度。
    ratio=1+a.tempco*(r.temp(frame)-25);pole=exp(-2*pi*a.fcv*pm.Ts/ratio);
    Dcv=1-pole*cos(wcv);Scv=pole*sin(wcv);
    facCV=ratio*(1-pole)/(Dcv^2+Scv^2);
    pRealLast=round((facCV*(320e-9*a.Rcv*Dcv))/qStep)*qStep;
    pImagLast=round((facCV*(-320e-9*a.Rcv*Scv))/qStep)*qStep;
    Iraw=real(invH)*pRealLast-imag(invH)*pImagLast;
    Qraw=imag(invH)*pRealLast+real(invH)*pImagLast;
    pwr=Iraw^2+Qraw^2;
    cvPass=double(pwr>=0.36 && pwr<=1.96);
    if cvPass>0.5
        cvIEst=cvIEst+(Iraw-cvIEst)/8;
        cvQEst=cvQEst+(Qraw-cvQEst)/8;
    end
    cvGain=min(1.4,max(0.6,sqrt(cvIEst^2+cvQEst^2)));
    cvLag=atan2(cvQEst,cvIEst);

    ix=ixRaw/cvGain;iy=iyRaw/cvGain;qx=qxRaw/cvGain;qy=qyRaw/cvGain;

    E=ix^2+iy^2+qx^2+qy^2;amp=sqrt(E);
    S=2*(ix*iy+qx*qy);R=ix^2-iy^2+qx^2-qy^2;
    angle4=atan2(S,R);phi2=atan2(2*(ix*qx+iy*qy),ix^2+iy^2-qx^2-qy^2);
    d=phi2-previous;previous=phi2;delta=atan2(sin(d),cos(d));
    memory=memory+(delta-memory)/64;lead=pm.prl*memory;
    den=max(.001,amp);s3=2*(ix*qy-iy*qx)/(den*den);
    rad=min(pm.capture,max(-pm.capture,pi*pm.f0/30000+pm.agc*(1-amp)))/den;
    quench=pm.quad*s3;Fxi=rad*ix-quench*qy;Fyi=rad*iy+quench*qx;
    Fxq=rad*qx+quench*iy;Fyq=rad*qy-quench*ix;
    if amp>=.0005
        cmdX=gain*(Fxi*cos(lead)-Fxq*sin(lead));cmdQx=gain*(Fxq*cos(lead)+Fxi*sin(lead));
        cmdY=gain*(Fyi*cos(lead)-Fyq*sin(lead));cmdQy=gain*(Fyq*cos(lead)+Fyi*sin(lead));
    else
        cmdX=gain*pm.seedX;cmdY=gain*pm.seedY;cmdQx=0;cmdQy=0;
    end

    idx=frame+1;
    r.ix(idx)=ix;r.iy(idx)=iy;r.qx(idx)=qx;r.qy(idx)=qy;
    r.E(idx)=E;r.s3(idx)=s3;r.az(idx)=angle4;r.phi2(idx)=phi2;r.lead(idx)=lead;
    r.x(idx)=x(1);r.y(idx)=y(1);r.vx(idx)=x(2);r.vy(idx)=y(2);
    r.clips(idx)=nnz(clipX)+nnz(clipY);r.temp(idx)=pm.tempC+rise;
    r.upperX(idx)=2/pm.frame*integral85(apX.*side);
    r.upperY(idx)=2/pm.frame*integral85(apY.*side);
    r.feed_A(idx)=integral85(leak)/pm.frame;
    r.cvGain(idx)=cvGain;r.cvLag(idx)=cvLag;r.cvValid(idx)=cvPass;
    [r.temp86(idx),r.q86(idx),r.common86(idx),r.thermalOK(idx),r.ap86(idx),r.uE86(idx),r.phase86(idx),r.predC(idx),r.active(idx),thState]=...
        stepThermal(phi2,angle4,s3,E,tc,apNom,thState,p);
end
end

function st=initialThermalState(c)
st.tempWindow=zeros(170,1);st.tempRun=0;st.tempPtr=1;
st.prevPhi2=0;st.prevLogA=0;st.run=0;
st.bufF1=zeros(c.N,1);st.bufF2=zeros(c.N,1);st.sumF1=0;st.sumF2=0;
st.bufU1=zeros(c.N,1);st.bufU2=zeros(c.N,1);st.sumU1=0;st.sumU2=0;
st.bufG1=zeros(c.N,1);st.bufG2=zeros(c.N,1);st.sumG1=0;st.sumG2=0;
st.ptr=1;
end

function [temp,qest,cm,valid,ap24,ue,lag,pred,active,st]=stepThermal(phi2,az,s3,E,c,apNom,st,p)
d=phi2-st.prevPhi2;st.prevPhi2=phi2;
fc=c.fs/(4*pi)*atan2(sin(d),cos(d))+c.split/2*cos(az-2*c.axis)/sqrt(max(.5,1-s3^2));
A=sqrt(max(0,E));den=max(.5,A);
cap=min(c.capture,max(-c.capture,c.nominalLoss+c.agc*(1-A)));
radial=cap/den;
logA=log(den);growth=c.fs*(logA-st.prevLogA);st.prevLogA=logA;

k=st.ptr;
st.sumF1=st.sumF1+(fc-st.bufF1(k));st.bufF1(k)=fc;f1=st.sumF1*(1/c.N);
st.sumF2=st.sumF2+(f1-st.bufF2(k));st.bufF2(k)=f1;fbar=st.sumF2*(1/c.N);

st.sumU1=st.sumU1+(radial-st.bufU1(k));st.bufU1(k)=radial;u1=st.sumU1*(1/c.N);
st.sumU2=st.sumU2+(u1-st.bufU2(k));st.bufU2(k)=u1;ue=st.sumU2*(1/c.N);

st.sumG1=st.sumG1+(growth-st.bufG1(k));st.bufG1(k)=growth;g1=st.sumG1*(1/c.N);
st.sumG2=st.sumG2+(g1-st.bufG2(k));st.bufG2(k)=g1;gbar=st.sumG2*(1/c.N);

st.ptr=mod(k,c.N)+1;

qest=pi*c.f0/max(.1,ue-gbar-c.extraLoss);
z=ue*(1/c.radialNom);
f=(fbar-(c.pull0-c.df25*c.pull1)*z)/(1+c.pull1*z);
cm=1e3*f;temp=25+(f-c.df25)/c.slope;
ok=(A>=.96) && (A<=1.04) && (abs(s3)<=.08) && (abs(fc)<=15);
if ok,st.run=min(2*c.N,st.run+1);else,st.run=0;end
valid=double(st.run>=2*c.N && qest>=18000 && qest<=38000 && temp>=-41 && temp<=86);
if valid,st.tempRun=min(171,st.tempRun+1);else,st.tempRun=0;end
pred=temp;active=double(p.lead && st.tempRun>=171);
if active
    dT=min(2.5,max(-2.5,temp-st.tempWindow(st.tempPtr)));
    pred=min(86,max(-41,temp+dT));
end
st.tempWindow(st.tempPtr)=temp;st.tempPtr=mod(st.tempPtr,170)+1;
T=temp;if p.apLead,T=pred;end
f=f+(T-temp)*c.slope;
rr=1+c.rtc*min(70,max(-75,T-25));
pole=exp((-2*pi*c.fcv/c.fsADC)/rr);
w=(2*pi/c.fsADC)*(c.f0+f);
lag=atan2(-pole*sin(w),1-pole*cos(w));
t24=(24*pi/180)+lag;
g24=sin(t24)/(1+cos(t24))*(1+cos(w))/sin(w);
apRaw=(1-g24)/(1+g24);
if valid>0.5,ap24=apRaw;else,ap24=apNom;end
end

function y=integral85(x)
y=0;for n=1:numel(x),y=y+x(n);end
end

function z=replica(x,dac,F,slot)
z=zeros(3,1);
for i=1:3
    z(i)=F(i+2,3,slot)*x(1)+F(i+2,4,slot)*x(2)+F(i+2,5,slot)*x(3)+F(i+2,6,slot)*dac;
end
end

function [adc,clip,v,delay,flags]=acquire(input,ratio,pole,a,v,delay,flags,gain)
q=input.*ratio.*(1-pole)*a.Rcv*gain;
for i=1:numel(q)
    v=pole(i)*v+q(i);q(i)=v;
end
raw=round(min(a.rail,max(-a.rail,q))*32768);
codes=min(32767,max(-32768,raw));
hit=double(raw~=codes);d=a.latency;
adc=[delay;codes(1:end-d)]/32768;clip=[flags;hit(1:end-d)];
delay=codes(end-d+1:end);flags=hit(end-d+1:end);
end

function [xNew,yNew,iX,iY]=headStep(x,y,uX,uY,p,Kx,Ky,gx,gy,temp)
% M2 驱检固定，两个负端持续连接对应检测链。
iX=-x(5)*gx;iY=-y(5)*gy;split=p.splitHz;omega=p.omega;
w=2*pi*p.f0;
dw=2*pi*p.dfHz+w*p.tempSlope*(temp-25);
D=pi*split;
common=(dw*(2*w+dw)+D^2)/w;
deviation=2*(w+dw)*D/w;
axial=deviation*cos(2*p.modalAxis);
shear=deviation*sin(2*p.modalAxis);
c=2*p.dampingHalfDiff*cos(2*p.dampingAxis);
s=2*p.dampingHalfDiff*sin(2*p.dampingAxis);
spin=4*p.B*omega;
cx=-(common-axial)*x(1)+shear*y(1)-c*x(2)+(spin-s)*y(2);
sx=-(common-axial)*x(2)+shear*y(2)+c*x(1)-(spin-s)*y(1);
cy=-(common+axial)*y(1)+shear*x(1)+c*y(2)-(spin+s)*x(2);
sy=-(common+axial)*y(2)+shear*x(2)-c*y(1)+(spin+s)*x(1);
xNew=update(x,uX,cx,sx,Kx);
yNew=update(y,uY,cy,sy,Ky);
end

function z=update(x,u,c,s,K)
j=1;
% 每行的物理贡献按固定顺序逐项求和。K 仅作常系数读取。
z=zeros(5,1);
for i=1:5
    z(i)=K(i,1,j)*x(1)+K(i,2,j)*x(2)+K(i,3,j)*x(3)+K(i,4,j)*x(4)+K(i,5,j)*x(5)...
        +K(i,6,j)*u+K(i,7,j)*c+K(i,8,j)*s;
end
end

function [v,x,y]=compensate(v,x,y,b0,b1,a)
for n=1:numel(v)
    y=b0*v(n)+b1*x+a*y;x=v(n);v(n)=y;
end
end

function [a,b]=coeffEQ(R,repole,f,g,tc,deltaT,Ts)
ratio=1+tc*deltaT;pole=exp((f*(-2*pi*Ts))/ratio);
a=R*(1-repole)/(g*ratio*(1-pole));b=-a*pole;
end

function [out,held]=dacAverage(cmd,gate,held,p)
% 求前端 RC 在每个转换周期的精确平均电压。关窗目标为零，极点继续演化。
v=min(32767,max(-32768,round(65536*(cmd.*gate))))/65536;
out=zeros(size(v));
for i=1:numel(v)
    e=held-v(i);out(i)=v(i)+e*p.area;held=v(i)+e*p.decay;
end
end
