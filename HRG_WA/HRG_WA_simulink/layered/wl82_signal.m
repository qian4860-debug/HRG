function wl82_signal(b)
% 旧版行为内核的逐信号接口。每个端口只承载一个实数。固定设置仅作对话框参数。
% X/Y 轴和各寄存器在外部独立连接，矩阵运算与离散状态仅在本次求值内存在。
b.NumDialogPrms=4; ni=b.DialogPrm(3).Data; no=b.DialogPrm(4).Data;
b.NumInputPorts=ni;b.NumOutputPorts=no;
for k=1:ni, b.InputPort(k).Dimensions=1; b.InputPort(k).DirectFeedthrough=true;end
for k=1:no, b.OutputPort(k).Dimensions=1; end
b.SampleTimes=[-1 0]; b.SimStateCompliance='DefaultSimState';
b.RegBlockMethod('Outputs',@evaluate);
end
function evaluate(b)
c=b.DialogPrm(1).Data; op=b.DialogPrm(2).Data;
get=@(k)b.InputPort(k).Data;
detect=c.biasV*c.c0F/c.gapM*c.displacementM/c.cfF*c.pgaGain;
switch op
 case 'overload'
    y=double(abs(get(1))>=c.adcFsV || abs(get(2))>=c.adcFsV);
 case 'flag'
    y=double(get(1)>0);
 case 'wl_input'
    y=wl_input(get(1),c);
 case 'w7_switches'
    y=w7_switches(get(1),c);
 case 'wl_capacitance'
    y=[wl_capacitance(get(1),c);wl_capacitance(get(2),c)];
 case 'wl_adc_transfer'
    y=wl_quantize(c.adcGain.*[get(1);get(2)]+c.adcOffsetV,c.adcBits,c.adcFsV,c.adcInlCubic);
 case 'wl_quantize'
    y=[wl_quantize(get(1),c.dacBits,c.dacFsV,c.dacInlCubic);wl_quantize(get(2),c.dacBits,c.dacFsV,c.dacInlCubic)];
 case 'wl_mix'
    v=[get(1);get(2)]; phase=get(3); y=[2*v*cos(phase);-2*v*sin(phase)]/detect;
 case 'wl_env_adc'
    y=zeros(4,1); for j=1:4,y(j)=wl_env_adc(get(j),c,detect);end
 case 'wl_modulate'
    phase=get(5); gain=4*pi*c.head.f0*c.massKg*c.displacementM/c.driveNPerV;
    y=-gain*([get(3);get(4)]*cos(phase)+[get(1);get(2)]*sin(phase));
    if c.tdmEnable,y=y*2*double(mod(phase,4*pi)<2*pi);end
 case {'wa_plant_rhs','wl82_ode'}
    p=c.head; z=[get(1)+1i*get(3);get(2)+1i*get(4)];h=[get(5)+1i*get(7);get(6)+1i*get(8)];
    axis=@(x)[cos(4*x) sin(4*x);sin(4*x) -cos(4*x)];
    g=p.gamma*eye(2)+.5*p.dgamma*axis(p.dampingAxis);
    df=p.detuningHz+p.f0*p.temperatureCoeff*(get(10)-p.referenceTemperature)+p.duffingHz*sum(abs(z).^2);
    dz=-g*z+1i*(2*pi*df*eye(2)-pi*p.splitHz*axis(p.stiffnessAxis))*z-2*p.bryan*get(9)*[0 -1;1 0]*z+h;
    y=[real(dz);imag(dz)];
 case 'wl_control_tick'
    p=c.head;
    d=[get(1)+1i*get(3);get(2)+1i*get(4)];
    err=[p.energyTarget-get(5);-get(6)/max(get(5),p.energyThreshold);get(10)];
    kp=[p.energyKp;p.quadKp;p.pllKp]; ki=[p.energyKi;p.quadKi;p.pllKi];
    lim=[p.energyLimit;p.quadLimit;p.pllLimitHz];
    out=zeros(3,1); memory=[get(11);get(12);get(13)];
    if p.loopEnable>0 && get(5)>p.energyThreshold && hypot(get(7),get(8))>p.angleThreshold && all(isfinite(arrayfun(get,1:10)))
        for j=1:3
            [out(j),memory(j)]=wl_legacy('pi',err(j),memory(j),kp(j),ki(j),5,lim(j),p.antiWindup,true,p.Ts);
        end
    end
    if c.controlFractionBits>0,out=round(out*2^c.controlFractionBits)/2^c.controlFractionBits;end
    J=[0 -1;1 0];
    h=out(1)*d+out(2)*1i*J*d-2*p.bryan*get(17)*c.virtualGainCalibration*J*d;
    y=[memory;out;real(h);imag(h);out(3);out];
 case {'w7_control_tick','w8_control_tick'}
    % 控制器的观测和寄存器分别接线。状态数组仅供控制内核本地迭代。
    warm=strcmp(op,'w8_control_tick') && get(26)*c.head.Ts<c.v8.filterWarmupS;
    if warm
        y=control(c,0,0,0,0,0,0,0,0,0,0,arrayfun(get,(11:27)'),get(28)); y(18:21)=0;
    else
        y=control(c,get(1),get(2),get(3),get(4),get(5),get(6),get(7),get(8),get(9),get(10),arrayfun(get,(11:27)'),get(28));
    end
    if strcmp(op,'w8_control_tick') && c.v8.enabled
        h=c.v8.driveInverse*(y(18:19)+1i*y(20:21));y(18:21)=[real(h);imag(h)];
    end
 case 'w8_feedback_gate'
    y=[get(1);get(2);get(3);get(4)];if get(5)<c.v8.filterWarmupS,y(:)=0;end
 case {'w7_iq','w8_iq','wz_iq','wl_iq_quantize','wl_invariants'}
    % 同一时刻的四个正交基投影，内部标定矩阵需要此数学向量。
    d=[get(1);get(2);get(3);get(4)];
    if strcmp(op,'wl_invariants'), y=wl_invariants(d);else, y=feval(op,d,c);end
 case 'w7_mix'
    y=layers_mix(get(1),get(2),get(3),get(4),c);
 case 'w7_force'
    y=layers_force(get(1),get(2),get(3),get(4),c);
 case 'wl_env_drive'
    y=layers_drive(get(1),get(2),get(3),get(4),get(5),c);
 case 'wl_temperature_force'
    p=c.head; base=2*pi*(p.f0+p.detuningHz+p.f0*p.temperatureCoeff*(c.temperatureC-25));
    now=2*pi*(p.f0+p.detuningHz+p.f0*p.temperatureCoeff*(get(3)-25));
    y=-(now*now-base*base)*[get(1);get(2)];
 case 'w8_env_sense'
    y=layers_v8(get(1),get(2),get(3),get(4),get(5),c);
 case 'wl_env_sense'
    y=layers_sense(get(1),get(2),get(3),get(4),get(5),c);
 otherwise
    error('无对应标量算法 %s',op)
end
for k=1:b.NumOutputPorts, b.OutputPort(k).Data=double(y(k)); end
end

% V7 与 V8 共用的限速 PI/PIR 控制。虚拟速率和历史状态分离。
function y=control(c,ix,iy,qx,qy,E,Q,R,S,L,phase,st,virtual)
% Input invariant10, state17, public virtual rate1. No head truth input.
v=c.v7;Ts=c.head.Ts;d=[ix+1i*qx;iy+1i*qy];
st(16)=st(16)+1;t=st(16)*Ts;
valid=c.head.loopEnable>0&&E>c.head.energyThreshold&&hypot(R,S)>c.head.angleThreshold&&all(isfinite([ix iy qx qy E Q R S L phase]));
phi=atan2(S,R);
if valid&&st(15)>0
 delta=atan2(sin(phi-st(13)),cos(phi-st(13)));
 if abs(delta)<.8*pi
  target=min(v.resonantMaximumRadS,abs(delta)/Ts);
  st(14)=st(14)+(1-exp(-Ts/v.frequencyEstimateTauS))*(target-st(14));
 end
end
if valid,st(13)=phi;end
st(15)=double(valid);mode=st(17);
if mode==0
 if ~v.startupEnable||E>=v.startupSwitchEnergy,mode=1;
 elseif t>=v.startupTimeoutS,mode=2;end
end
err=[c.head.energyTarget-E;-Q/max(E,c.head.energyThreshold);phase];
kp=[c.head.energyKp;c.head.quadKp;c.head.pllKp];ki=[c.head.energyKi;c.head.quadKi;c.head.pllKi];
lim=[c.head.energyLimit;c.head.quadLimit;c.head.pllLimitHz];
out=zeros(3,1);raw=out;res=out;
pir=strcmp(v.controlMode,'PIR')&&st(14)>=v.resonantMinimumRadS&&valid&&mode==1;
lambda=-v.resonantLeakRadS+1i*st(14);A=exp(lambda*Ts);B=expm1(lambda*Ts)/lambda;
if mode==1&&valid
 if st(17)==0
  % Do not carry startup force into the steady-state integrator. Start near
  % nominal maintenance and let PI acquire amplitude with limited overshoot.
  st(1)=c.head.gamma-kp(1)*err(1);
 end
 for j=1:3
  k=6+2*j-1;r=st(k)+1i*st(k+1);
  old=r;
  if pir,r=A*r+B*err(j);else,r=exp(-Ts*v.resonantLeakRadS)*r;end
  if pir,res(j)=v.resonantGain(j)*real(r);end
  raw(j)=kp(j)*err(j)+st(j)+res(j);
  clipped=max(-lim(j),min(lim(j),raw(j)));
  slew=v.slewPerS(j)*Ts;out(j)=max(st(3+j)-slew,min(st(3+j)+slew,clipped));
  if c.controlFractionBits>0,out(j)=round(out(j)*2^c.controlFractionBits)/2^c.controlFractionBits;end
  % Freeze resonator input under limiting; leak it down without storing windup.
  if abs(raw(j)-out(j))>1e-10,r=exp(-Ts*v.resonantLeakRadS)*old;end
  st(k)=real(r);st(k+1)=imag(r);
  st(j)=st(j)+Ts*(ki(j)*err(j)+c.head.antiWindup*(out(j)-raw(j)));
 end
 h=out(1)*d+out(2)*1i*[0 -1;1 0]*d-2*c.head.bryan*virtual*[0 -1;1 0]*d;
elseif mode==0&&c.head.loopEnable>0
 h=v.startupAmplitudePerS*[cos(2*v.startupDirectionRad);sin(2*v.startupDirectionRad)];
else
 h=zeros(2,1); % Timeout or invalid feedback cannot silently continue excitation.
end
st(4:6)=out;st(17)=mode;
h=h*c.v7.driveCalibration;
y=[st;real(h);imag(h);out(3);out;mode;double(pir);st(14);res;max(abs(raw-out));double(valid)];
end

% literature_v7/w7_force 的各轴独立输入实现。
function a=layers_force(x,y0,z,w,c)
% [actual voltage(2); generalized displacement / Aref(2)].
v=[x;y0];x=c.displacementM*[z;w];B=c.v7.driveBiasV;
if strcmp(c.v7.actuationMode,'linear'),F=c.driveNPerV*v;
else
 % Symmetric opposing electrodes: F=1/2 V^2 dC/dx, no invented q^3 term.
 % Modal/electrode participation is an explicit measured/FEM scale.
 rho=x/c.gapM;assert(all(abs(rho)<.2),'Electrostatic gap model outside small-motion range');
 F=c.v7.electrostaticForceScale*c.c0F/(2*c.gapM)* ...
  ((B+v).^2./(1-rho).^2-(B-v).^2./(1+rho).^2);
end
a=F/(c.massKg*c.displacementM);
end

% literature_v7/w7_mix 的各轴独立输入实现。
function y=layers_mix(x,y0,z,w,c)
% Only voltage, NCO phase and clock are inputs; mask tracks ADC data latency.
v=[x;y0];phase=z;t=w-c.adcDelay/c.fsAdc;
g=w7_switches(t,c);
if strcmp(c.v7.tdmMode,'switched')
 % General finite-window least squares, NOT merely division by read duty.
 % Nominal mask Gram inverse also corrects non-whole-cycle blank windows.
 % NCO phase offset relative to the frame shifts the Gram matrix.
 phi=phase-2*pi*c.head.f0*w;rot=[cos(phi) -sin(phi);sin(phi) cos(phi)];
 G=rot'*c.v7.nominalGram*rot;
 coeff=G\[cos(phase);-sin(phase)];
else,coeff=2*[cos(phase);-sin(phase)];end
y=[v*coeff(1);v*coeff(2)]*g(4)/(c.biasV*c.c0F/c.gapM*c.displacementM/c.cfF*c.pgaGain);
end

% layered/wl_env_drive 的各轴独立输入实现。
function y=layers_drive(x,y0,z,w,ref,c)
h=[x;y0]+1i*[z;w];psi=ref;s=1i*2*pi*c.head.f0;
forceGain=c.driveNPerV/(c.massKg*c.displacementM);hToV=2*imag(s)/forceGain;
v=[real(h);imag(h)]*hToV;
v=wl_quantize(v,c.dacBits,c.dacFsV,c.dacInlCubic);
h=(v(1:2)+1i*v(3:4))/hToV;
a=pi*c.head.f0/c.fsAdc;
H=sin(a)/a*exp(-s*(c.dacDelay+.5)/c.fsAdc);
if c.circuitEnable,H=H/(1+s/(2*pi*c.driverBandwidthHz));end
h=diag(c.driverGain)*c.head.drive*h*H*exp(1i*psi);
y=[real(h);imag(h)];
end

% layered/wl_env_sense 的各轴独立输入实现。
function y=layers_sense(x,y0,z,w,ref,c)
% Narrow-band equivalent only. Never use this path to claim ADC/SDM SINAD.
z=[x;y0]+1i*[z;w];psi=ref;s=1i*2*pi*c.head.f0;
H=1;
if c.circuitEnable
 H=(s*c.rfOhm*c.cfF)/(1+s*c.rfOhm*c.cfF);
 H=H/(1+s/(2*pi*c.cvBandwidthHz))/(1+s/(2*pi*c.pgaBandwidthHz))/(1+s/(2*pi*c.antiAliasHz));
end
H=H*exp(-s*c.adcDelay/c.fsAdc);
d=c.head.detect*z*H*exp(-1i*psi);
if c.circuitEnable,d=d.*(1+.75*(c.displacementM/c.gapM)^2*abs(d).^2);end
y=[real(d);imag(d)];
end

% V8 先处理电极非线性，随后应用各通道增益和 AFE 传递函数。
function y=layers_v8(x,y0,qx,qy,psi,c)
% Third-order ELECTRODE fundamental before linear AFE; excludes RF harmonics.
z=[x;y0]+1i*[qx;qy];s=2i*pi*c.head.f0;
d=c.head.detect*z;
if c.circuitEnable
 d=d.*(1+.75*(c.displacementM/c.gapM)^2*abs(d).^2);
 H=(s*c.rfOhm*c.cfF)/(1+s*c.rfOhm*c.cfF);
 H=H/(1+s/(2*pi*c.cvBandwidthHz))/(1+s/(2*pi*c.pgaBandwidthHz))/(1+s/(2*pi*c.antiAliasHz));
else,H=1;end
H=H*exp(-s*c.adcDelay/c.fsAdc);
d=diag(c.adcGain)*d*H*exp(-1i*psi);y=[real(d);imag(d)];
end
