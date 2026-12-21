function report=calibrate85(project,dest)
% 第85号连续模式离谐双频小信号标定。仅估计电气副本的实数倍率 fcTrim。
% 测量端以两路 DAC 监视电压和延迟后的 ADC 码为输入，不读机械状态、真实 Cc 或闭环残差。
% 标定时打开环路、保留完整压电力和反作用，谐振子从零态开始。评估另用闭环 DAC 波形。
% 仅模拟实验。低于一 ADC 码的电压不得据此声称实物可分辨。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,dest=fullfile(root,'tests','calibrate85.json');end
old=path;back=onCleanup(@()path(old)); %#ok<NASGU>
u=fullfile(project,'HRG_WA_unified');
for key={'Parameter','tests','Heading','sense'}
    addpath(fullfile(u,key{1}),fullfile(root,key{1}));
end
p=carrier85_params();a=afeConvPara();
% 副本参数预先指定，所有被测互容复用同一组离谐基准。被测值只用于受试电路。
nom=p;nom.cc=2.02e-12;nom.b=0;nom.calError=0;
cfg=struct('fs_Hz',p.fs,'f0_Hz',p.f0,'tone_Hz',[3400 10200],...
    'amplitudeEach_V',.03,'discard',16000,'count',102400,'seed',85033,...
    'adcNoise_V',p.adcRms,'monitorNoise_V',8e-6,'lsb_V',a.spanADC/(2^a.bitsADC),...
    'benchMode',1,'temperature_C',25,'defaultReplica_pF',nom.cc*1e12);
assert(p.fs==a.fs && p.f0==6800 && p.tempC==cfg.temperature_C);
report=struct('release',version('-release'),'cfg',cfg,...
    'calibration','Continuous, open-loop, measured DAC and 16-bit ADC with delay, both axes. Nominal replica is independent of actual coupling.',...
    'evaluation','Last 170 of 850 closed-loop frames. Pure electrical current at equal measured DEF12 drive, linear CV decomposition before quantization.',...
    'adcShadow','Synthetic ADC on electrical branch alone, independent sampled noise. Not a measurement of electrical leakage inside the mechanical loop.',...
    'limits','Below one ADC code is flagged. Exact zero has undefined dB. No inference for switched readout, matching of independent axes or monitor drift.');
% 评估标定相对真实 Cc 的两种偏差、额外电路失配、零直通、幅度跨档与监视偏差。
design={'nominalPlus','nominalMinus','componentPlus','componentMinus','lagLimit','monitorLimit','lowCoupling','noCoupling'};
replicas=[2.02 1.98 2.02 1.98 2.02 2.02 2.02 2.02];
targets=[2 2 2 2 2 2 1 0];
mismatch=[0 0 .01 -.01 .12 0 0 0]; monitorGain=[1 1 1 1 1 1.012 1 1];
for i=1:length(design)
    plant=p;plant.cc=targets(i)*1e-12;
    template=nom;template.cc=replicas(i)*1e-12;
    template.cp=nom.cp*(1+mismatch(i));template.tauDrive=nom.tauDrive*(1+mismatch(i));
    if i==1 || monitorGain(i)~=monitorGain(i-1) || targets(i)~=targets(i-1)
        data=bench(plant,a,cfg,monitorGain(i));
    end
    fit=estimate(data,template,a,cfg);
    if i==1
        report.trim=fit.trim;
        fprintf('Independent fcTrim %.14g\n',fit.trim);
    end
    % 第85号正常整机的两路实际 DAC 激励。调整前后用同一条序列，只比较电气残差。
    if i==1 || targets(i)~=targets(i-1)
        replay=plant;replay.adcRms=0;replay.thermalRMS=0;replay.tempRate=0;replay.frames=850;
        [~,dx,dy]=carrier85_matlab(replay,1);
        ix=electric(dx,replay);iy=electric(dy,replay);
        base=measure(ix,iy,replay,a,cfg,0);
    end
    ex=electric(dx,template);ey=electric(dy,template);
    prior=measure(ix-ex,iy-ey,replay,a,cfg,1);
    corrected=measure(ix-fit.trim*ex,iy-fit.trim*ey,replay,a,cfg,2);
    row=struct('name',design{i},'actual_pF',targets(i),'template_pF',replicas(i),...
        'templateCpDriverError',mismatch(i),'monitorGain',monitorGain(i),...
        'fit',fit,'baseline',base,'untrimmed',prior,'trimmed',corrected,...
        'untrimmed_dB',ratio(base.analogIQ_V,prior.analogIQ_V),...
        'trimmed_dB',ratio(base.analogIQ_V,corrected.analogIQ_V),...
        'adcShadow_dB',ratio(base.adcIQ_V,corrected.adcIQ_V));
    if ~base.resolvesOneCode,row.adcShadow_dB=NaN;end
    row.analog40=fit.accepted && row.trimmed_dB>=40;
    report.cases(i)=row;
    fprintf('%s trim %.10g accepted %d pre %.8g dB calibrated %.8g dB, residual %.7g V\n',...
        row.name,fit.trim,fit.accepted,row.untrimmed_dB,row.trimmed_dB,corrected.analogIQ_V);
end
assert(all([report.cases(1:4).analog40]) && ~any([report.cases(5:6).analog40]));
assert(~report.cases(end).fit.accepted && isnan(report.cases(end).trimmed_dB));
if ~isempty(dest)
    f=fopen(dest,'w','n','UTF-8');assert(f>=0);closeFile=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function data=bench(p,a,cfg,monitorGain)
% 12位阶梯小信号及建立误差。使用监视 ADC 含噪读数，标定器不持有未量化 DAC 电压。
t=(0:cfg.count+cfg.discard-1)'/cfg.fs_Hz;
s=RandStream('mt19937ar','Seed',cfg.seed);
[~,K]=plant85_coeffs(p,1);
x=zeros(5,1);y=x;
ux=tone(t,cfg,0,.4,a);uy=tone(t,cfg,.2,-1,a);
ix=zeros(size(t));iy=ix;
for k=1:numel(t)
    [x,y,ix(k),iy(k)]=head85_step(x,y,ux(k),uy(k),0,p.splitHz,25,1,1,0,0,0,p,1,K);
end
mx=monitorGain*ux+cfg.monitorNoise_V*randn(s,size(t));
my=monitorGain*uy+cfg.monitorNoise_V*randn(s,size(t));
[vx,cx]=quantize(cv(ix,a)+cfg.adcNoise_V*randn(s,size(t)),cfg);
[vy,cy]=quantize(cv(iy,a)+cfg.adcNoise_V*randn(s,size(t)),cfg);
[mx,cmx]=quantize(mx,cfg);[my,cmy]=quantize(my,cfg);
data=struct('mx',mx,'my',my,'vx',vx,'vy',vy,'clips',cx+cy+cmx+cmy);
end

function u=tone(t,cfg,a1,a2,a)
% 两个远离 6.8 kHz 的同步正弦。独立离线标定波形，非正常闭环驱动。
v=cfg.amplitudeEach_V*(sin(2*pi*cfg.tone_Hz(1)*t+a1)+sin(2*pi*cfg.tone_Hz(2)*t+a2));
code=round(v*4096);stat=code/4096+(code/2048).^3*(a.inlLSB/4096);
area=(a.tauRC/a.Ts)*(1-exp(-a.Ts/a.tauRC));
u=stat-area*diff([0;stat])+a.majorGlitchV*sign(diff([0;floor(code/64)]));
end

function fit=estimate(d,nom,a,cfg)
% 标称网络预测已经包含 C/V 极点、量化前时延及 ADC 延迟。
% 提取双轴同频投影，两个频点的实部取失谐绝对值加权平均，以削弱异号机械尾项。
t=(0:cfg.count-1)'/cfg.fs_Hz;
idx=cfg.discard+(1:cfg.count);
H=2/cfg.count*exp(-2i*pi*cfg.tone_Hz(:)*t');
px=cv(electric(d.mx,nom),a);py=cv(electric(d.my,nom),a);
ex=H*px(idx);ey=H*py(idx);vx=H*d.vx(idx);vy=H*d.vy(idx);
coef=(conj(ex).*vx+conj(ey).*vy)./(abs(ex).^2+abs(ey).^2);
w=abs(1-(cfg.tone_Hz(:)/cfg.f0_Hz).^2);w=w/sum(w);
fit=struct('real',real(coef),'imag',imag(coef),'weight',w,'clipCount',d.clips,...
    'minSignal_V',min(hypot(abs(vx),abs(vy))),'trim',w'*real(coef));
% 微弱传递、错误极性或过载不允许沿用副本，返回零表示旁路，不能当成已测到的零互容。
fit.accepted=d.clips==0 && fit.minSignal_V>32*cfg.lsb_V && fit.trim>0 && fit.trim<2;
if ~fit.accepted,fit.trim=0;end
end

function i=electric(u,p)
% 纯电气已知驱动离线回放，连续固定端接，状态为驱动级和正负端电压。
p.b=0;[~,K]=plant85_coeffs(p,1);A=K(3:5,3:6,1);
i=zeros(size(u));x=0;y=0;z=0;
for k=1:numel(u)
    i(k)=-z/p.rRead;
    y1=A(2,1)*x+A(2,2)*y+A(2,3)*z+A(2,4)*u(k);
    z=A(3,1)*x+A(3,2)*y+A(3,3)*z+A(3,4)*u(k);
    x=A(1,1)*x+A(1,4)*u(k);y=y1;
end
end

function v=cv(i,a)
pole=exp(-2*pi*a.fcv*a.Ts);
v=filter([zeros(1,a.latency),a.Rcv*(1-pole)],[1 -pole],i);
end

function [q,n,hit]=quantize(x,cfg)
raw=round(x/cfg.lsb_V);codes=min(32767,max(-32768,raw));hit=codes~=raw;n=nnz(hit);
q=cfg.lsb_V*codes;
end

function y=measure(x,z,p,a,cfg,id)
% 最后 170 帧的等效双轴复电压范数 RMS。ADC 影子试验与模拟分解分列。
s=RandStream('mt19937ar','Seed',cfg.seed+100+id);
vx=cv(x,a);vz=cv(z,a);
[ax,nx,hx]=quantize(vx+cfg.adcNoise_V*randn(s,size(x)),cfg);
[az,nz,hz]=quantize(vz+cfg.adcNoise_V*randn(s,size(x)),cfg);
h=2/p.frame*exp(-2i*pi*(0:p.frame-1)/800);
iq=@(v) h*reshape(v,p.frame,[]);
energy=@(u,v) sqrt(mean(abs(u(681:850)).^2+abs(v(681:850)).^2));
y.analogIQ_V=energy(iq(vx),iq(vz));y.adcIQ_V=energy(iq(ax),iq(az));
y.resolvesOneCode=y.analogIQ_V>=cfg.lsb_V;y.adcClipsAll=nx+nz;
y.adcClipsTail=nnz(hx(680*p.frame+1:end))+nnz(hz(680*p.frame+1:end));
end

function d=ratio(x,y)
if x>0 && y>0,d=20*log10(x/y);else,d=NaN;end
end
