function r=carrier8788_matlab(p,mode,shared)
% 逐拍独立递推，复用 #85D 数字内核。路由由帧号和槽号显式求解。
% 仅用于固定温度、确定性核验。KCL 离散系数同源，另用端口脚本核对物理边界。
assert(p.thermalRMS==0 && p.adcRms==0 && p.tempRate==0,'本复算限定为无随机注入、无温变。');
a=afeConvPara();assert(a.fs==p.fs && p.frame==3200 && a.latency==5 && ismember(mode,1:3));
pm=p;if mode==1,pm.prl=0.50;else,pm.prl=0.25;end
[init,Kx]=coeff87(pm,mode,'X');[aux,Ky]=coeff87(pm,mode,'Y');
dvX=[init.injPX;init.injNX];dvY=[aux.injPY;aux.injNY];
pred=pm;pred.b=0;pred.cc=pm.cc*(1+pm.calError);
[~,F]=plant85_coeffs(pred,mode);
x=[init.h85x0;zeros(4,1)];y=[init.h85y0;zeros(4,1)];
fx=zeros(3,1);fy=fx;dx=zeros(5,1);dy=dx;
vX=0;vY=0;memX=zeros(5,1);memY=memX;overX=memX;overY=memX;
apXzX=0;apYzX=0;apXzY=0;apYzY=0;

w=2*pi*pm.f0;tick=(0:pm.frame-1)';ph=tick*(w*pm.Ts);
reference=ph-((24*pi/180)+atan(w*pm.cp*pm.rRead)+w*pm.Ts*(a.latency-.5));
carrier=ph+(atan(w*pm.tauDrive)+.5*w*pm.Ts);
% 与原生图的逐拍标量三角运算、增益乘法保持同一标量运算次序。
s=zeros(size(ph));c=s;sd=s;cd=s;
for k=1:numel(ph)
    s(k)=sin(reference(k));c(k)=cos(reference(k));
    sd(k)=sin(carrier(k));cd(k)=cos(carrier(k));
end
side=sin((2*pi*5/pm.frame)*tick);
if mode==1
    drive=ones(size(tick));sense=drive;weight=drive;N=pm.frame;
else
    drive=double(tick<800);sense=double(tick>=1200 & tick<2800);N=1600;
    m=tick-a.latency;
    weight=double(m>=1200 & m<2800);
    if pm.arm==1,weight=2*double(m>=2000 & m<2800);end
    if pm.arm==2,weight=weight.*(1-cos((2*pi/1600)*(m-1200)));end
end
bleed=double(~drive & ~sense);
scale=2*sqrt((1+(pm.f0/a.fcv)^2)*(1+(w*pm.cp*pm.rRead)^2))/(N*pm.q0*2*pi*pm.f0*a.Rcv);
gain=-2*w*pm.q0/(pm.b*pm.driveGain*(1-.75*(mode~=1))*(1+(mode==3)));
ratio=1+a.tempco*(pm.tempC-25);pole=exp(-2*pi*a.fcv*pm.Ts/ratio);

% 标量幅值导频预计算常数（与 cv85d_pilot.m 逐拍一致）
wcv=2*pi*pm.f0*pm.Ts;z25=exp(-2*pi*a.fcv*pm.Ts);
h25=320e-9*a.Rcv*(1-z25)/(1-z25*exp(-1i*wcv));
invH=1/h25;
Dcv=1-pole*cos(wcv);Scv=pole*sin(wcv);
facCV=ratio*(1-pole)/(Dcv^2+Scv^2)*320e-9*a.Rcv;
qStep=2^-19;
cvIEst=1;cvQEst=0;

% 内生双源热观测器名义 -24 deg 全通初值（与 loop85d.m & thermo85d_graph.m 一致）
tc=thermo86_params(mode);
p0=exp(-2*pi*tc.fcv/tc.fsADC);w0=(2*pi/tc.fsADC)*(tc.f0+tc.df25);
lag0=atan2(-p0*sin(w0),1-p0*cos(w0));targ0=(24*pi/180)+lag0;
g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);
apNom=(1-g0)/(1+g0);

% 输出数组长度为 frames+1（第1行对应 t=0，与 Simulink yout 长度一致）
nOut=pm.frames+1;
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');
r=struct();for k=keys,r.(k{1})=zeros(nOut,1);end
r.t=(0:pm.frames)'/(pm.fs/pm.frame);

% t=0 初始帧状态（index 1）
r.x(1)=x(1);r.y(1)=y(1);r.vx(1)=x(2);r.vy(1)=y(2);r.temp(1)=pm.tempC;
r.cvGain(1)=1;r.cvLag(1)=0;r.cvValid(1)=0;
% 在线增量维护 thermo85d 状态（O(1)/帧，与 thermo85d_graph.m 位精确等价）
thState=initThermo85dState(tc);
[r.temp86(1),r.q86(1),r.common86(1),r.thermalOK(1),r.ap86(1),r.uE86(1),r.phase86(1),thState]=...
    stepThermo85d(0,0,0,0,tc,apNom,thState);
cmdX=gain*pm.seedX;cmdY=gain*pm.seedY;cmdQx=0;cmdQy=0;
previous=0;memory=0;
pRealNext=round((facCV*Dcv)/qStep)*qStep;
pImagNext=round((-facCV*Scv)/qStep)*qStep;
apDelayed=apNom;

iX=zeros(pm.frame,1);iY=iX;leak=iX;
history=zeros(pm.frames,4);
ra=1+(.002+p.tc)*(p.tempC-25);rb=1+(.002-p.tc)*(p.tempC-25);
pa=exp(-2*pi*p.pa*p.Ts/ra);pb=exp(-2*pi*p.pb*p.Ts/rb);
selX=double(tick>=1200 & tick<2000);selY=double(tick>=2000 & tick<2800);
if shared
    wx=[zeros(5,1);selX(1:end-5)];wy=[zeros(5,1);selY(1:end-5)];
    shape=2*(1-p.taper*cos((tick-1205)*(2*pi/800)));
    wX=wx.*shape;wY=wy.*shape;
else
    wx=ones(size(tick));wy=wx;wX=weight;wY=weight;
end
wiX=s;wiY=s;wqX=c;wqY=c;
if isfield(p,'level')
    wX=ones(size(tick));wY=wX;B=basis88(p,mode);idx=mod(tick-1205,800)+1;
    wiX=wx.*B(idx,2*p.level-1);wiY=wy.*B(idx,2*p.level-1);
    wqX=wx.*B(idx,2*p.level);wqY=wy.*B(idx,2*p.level);
end
oldBit=0;oldRole=0;
for frame=1:pm.frames
    % 本帧 AllPass 系数取自 AP_FrameZ 延迟输出
    apUse=apDelayed;
    apDelayed=r.ap86(frame);

    f=frame-1+double(mode~=1 & tick>=2800);
    active=double(f<p.stopSwap);hi=floor(mod(f,4)/2);lo=mod(f,2);
    if ~p.binary,lo=abs(hi-lo);end
    bit=p.cross*lo.*active;role=p.role*hi.*active;
    if shared
        evX=diff([0;selX]);evY=diff([0;selY]);
    else
        evX=diff([oldRole+oldBit;role+bit]);evY=evX;
    end
    after=[repmat(oldBit,5,1);bit(1:end-5)];
    oldRole=role(end);oldBit=bit(end);
    xcmd=max(-.48,min(.48,cmdX*sd+cmdQx*cd));
    ycmd=max(-.48,min(.48,cmdY*sd+cmdQy*cd));
    [a1,dx]=dac85d_gated((1-bit).*xcmd+bit.*ycmd,drive,dx,a);
    [b1,dy]=dac85d_gated((1-bit).*ycmd+bit.*xcmd,drive,dy,a);
    ux=(1-bit).*(p.dA*a1)+bit.*(p.dB*b1);
    uy=(1-bit).*(p.dB*b1)+bit.*(p.dA*a1);
    for n=1:pm.frame
        if evX(n),x(4:5)=x(4:5)+evX(n)*dvX;end
        if evY(n),y(4:5)=y(4:5)+evY(n)*dvY;end
        [x,y,cx,cy]=head87_step(x,y,ux(n),uy(n),pm.omega,pm.splitHz,pm.tempC,drive(n),...
            sense(n),bleed(n),0,0,pm,mode,Kx,Ky,role(n),init.readX,aux.readY);
        if mode==3
            lx=sense(n)*(fx(2)-fx(3))*(.5/pm.rRead);
            ly=sense(n)*(fy(2)-fy(3))*(.5/pm.rRead);
            slot=3-2*drive(n)-sense(n);
        else
            lx=-fx(3)/pm.rRead;ly=-fy(3)/pm.rRead;slot=1;
        end
        fx=replica(fx,ux(n),F,slot);fy=replica(fy,uy(n),F,slot);
        if shared
            leak(n)=pm.trim*(selX(n)*abs(lx)+selY(n)*abs(ly));
        else
            leak(n)=pm.trim*(abs(lx)+abs(ly));
        end
        if pm.arm==2,cx=cx-pm.trim*lx;cy=cy-pm.trim*ly;end
        iX(n)=cx;iY(n)=cy;
    end
    if shared
        ia=selX.*iX+selY.*iY;ay=zeros(size(iX));clipY=ay;
    else
        ia=(1-bit).*iX+bit.*iY;ib=bit.*iX+(1-bit).*iY;
        [ay,clipY,vY,memY,overY]=acquire(ib,rb,pb,a,vY,memY,overY,p.gB);
    end
    [ax,clipX,vX,memX,overX]=acquire(ia,ra,pa,a,vX,memX,overX,p.gA);
    % 5.44 MHz 闭环一阶数字全通滤波器 AllPassX/Y
    apX=zeros(pm.frame,1);apY=apX;
    for n=1:pm.frame
        ynX=apXzX+apUse*(ax(n)-apYzX);apXzX=ax(n);apYzX=ynX;apX(n)=ynX;
        ynY=apXzY+apUse*(ay(n)-apYzY);apXzY=ay(n);apYzY=ynY;apY(n)=ynY;
    end

    if shared
        apY=apX;
    else
        idx=after==1;buf=apX(idx);apX(idx)=apY(idx);apY(idx)=buf;
    end
    z=scale*[integral85(apX.*wiX.*wX),integral85(apY.*wiY.*wY),...
        integral85(apX.*wqX.*wX),integral85(apY.*wqY.*wY)];
    history(frame,:)=z;
    if frame>=7+isfield(p,'predict') && p.equal
        a0=history(frame:-1:frame-6,:);
        z=((a0(1,:)+a0(7,:))+2*(a0(2,:)+a0(6,:))+3*(a0(3,:)+a0(5,:))+4*a0(4,:))/16;
        if isfield(p,'predict')
            z=([4 5 6 7 0 -1 -2 -3]/16)*history(frame:-1:frame-7,:);
        end
        z=z.*[p.refX p.refY p.refX p.refY];
    end
    ixRaw=z(1);iyRaw=z(2);qxRaw=z(3);qyRaw=z(4);

    % 标量幅值导频 CV_Pilot85D（frame 对应 t=frame*Tframe, 采样上一帧锁存的 pRealLast/pImagLast）
    pRealLast=pRealNext;pImagLast=pImagNext;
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
    pRealNext=round((facCV*Dcv)/qStep)*qStep;
    pImagNext=round((-facCV*Scv)/qStep)*qStep;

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
    r.clips(idx)=nnz(clipX)+nnz(clipY);r.temp(idx)=pm.tempC;
    r.upperX(idx)=2/pm.frame*integral85(apX.*side.*wx);
    r.upperY(idx)=2/pm.frame*integral85(apY.*side.*wy);
    r.feed_A(idx)=integral85(leak)/pm.frame;
    r.cvGain(idx)=cvGain;r.cvLag(idx)=cvLag;r.cvValid(idx)=cvPass;
    [r.temp86(idx),r.q86(idx),r.common86(idx),r.thermalOK(idx),r.ap86(idx),r.uE86(idx),r.phase86(idx),thState]=...
        stepThermo85d(phi2,angle4,s3,E,tc,apNom,thState);
end
end

function st=initThermo85dState(c)
st.prevPhi2=0;st.prevLogA=0;st.run=0;
st.bufF1=zeros(c.N,1);st.bufF2=zeros(c.N,1);st.sumF1=0;st.sumF2=0;
st.bufU1=zeros(c.N,1);st.bufU2=zeros(c.N,1);st.sumU1=0;st.sumU2=0;
st.bufG1=zeros(c.N,1);st.bufG2=zeros(c.N,1);st.sumG1=0;st.sumG2=0;
st.ptr=1;
end

function [temp,qest,cm,valid,ap24,ue,lag,st]=stepThermo85d(phi2,az,s3,E,c,apNom,st)
d=phi2-st.prevPhi2;st.prevPhi2=phi2;
fc=c.fs/(4*pi)*atan2(sin(d),cos(d))+c.split/2*cos(az-2*c.axis)/sqrt(max(.5,1-s3^2));
A=sqrt(max(0,E));den=max(.5,A);
cap=min(c.capture,max(-c.capture,c.nominalLoss+c.agc*(1-A)));
radial=cap/den;
logA=log(den);growth=c.fs*(logA-st.prevLogA);st.prevLogA=logA;

k=st.ptr;
st.sumF1=st.sumF1+fc-st.bufF1(k);st.bufF1(k)=fc;f1=st.sumF1*(1/c.N);
st.sumF2=st.sumF2+f1-st.bufF2(k);st.bufF2(k)=f1;fbar=st.sumF2*(1/c.N);

st.sumU1=st.sumU1+radial-st.bufU1(k);st.bufU1(k)=radial;u1=st.sumU1*(1/c.N);
st.sumU2=st.sumU2+u1-st.bufU2(k);st.bufU2(k)=u1;ue=st.sumU2*(1/c.N);

st.sumG1=st.sumG1+growth-st.bufG1(k);st.bufG1(k)=growth;g1=st.sumG1*(1/c.N);
st.sumG2=st.sumG2+g1-st.bufG2(k);st.bufG2(k)=g1;gbar=st.sumG2*(1/c.N);

st.ptr=mod(k,c.N)+1;

qest=pi*c.f0/max(.1,ue-gbar-c.extraLoss);
z=ue/c.radialNom;
f=(fbar-(c.pull0-c.df25*c.pull1)*z)/(1+c.pull1*z);
cm=1e3*f;temp=25+(f-c.df25)/c.slope;
ok=(A>=.96) && (A<=1.04) && (abs(s3)<=.08) && (abs(fc)<=15);
if ok,st.run=min(2*c.N,st.run+1);else,st.run=0;end
valid=double(st.run>=2*c.N && qest>=18000 && qest<=38000 && temp>=-41 && temp<=86);
rr=1+c.rtc*min(70,max(-75,temp-25));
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
q=input*ratio*(1-pole)*a.Rcv*gain;
for i=1:numel(q)
    v=pole*v+q(i);q(i)=v;
end
raw=round(min(a.rail,max(-a.rail,q))*32768);
codes=min(32767,max(-32768,raw));
hit=double(raw~=codes);d=a.latency;
adc=[delay;codes(1:end-d)]/32768;clip=[flags;hit(1:end-d)];
delay=codes(end-d+1:end);flags=hit(end-d+1:end);
end

function [xNew,yNew,iX,iY]=head87_step(x,y,uX,uY,omega,split,temp,d,r,b,nX,nY,p,mode,Kx,Ky,rev,gx,gy)
% 载波头离线一步。x、y 各为五个私有状态，顺序与 plant85_coeffs 对齐。
% 驱动 V、角速度 rad/s、频差 Hz、温度 °C、开关电平和热噪声加速度 1/s 各自独立。
% 更新前取检测电流。只有共享电极在读出窗之外断开，固定检测电极始终接通。
if mode==3
    iX=(x(4)-x(5))*r*.5*gx;
    iY=(y(4)-y(5))*r*.5*gy;
    if d,slot=1;elseif r,slot=2;elseif b,slot=3;else,slot=4;end
else
    if rev,iX=x(4)*gx;iY=y(4)*gy;slot=2;
    else,iX=-x(5)*gx;iY=-y(5)*gy;slot=1;end
end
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
xNew=update(x,uX,cx,sx,nX,Kx,slot);
yNew=update(y,uY,cy,sy,nY,Ky,slot);
end

function z=update(x,u,c,s,a,K,j)
% 每行的物理贡献按固定顺序逐项求和。K 仅作常系数读取。
z=zeros(5,1);
for i=1:5
    z(i)=K(i,1,j)*x(1)+K(i,2,j)*x(2)+K(i,3,j)*x(3)+K(i,4,j)*x(4)+K(i,5,j)*x(5)...
        +K(i,6,j)*u+K(i,7,j)*c+K(i,8,j)*s+K(i,9,j)*a;
end
end
