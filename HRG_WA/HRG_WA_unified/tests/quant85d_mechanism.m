function R=quant85d_mechanism(dest,reuseCSV)
% 第85D号分时复用条件下 ADC/DAC 量化、分时窗与误差反馈耦合机理完整实验：
% Part A: 校验 WA85D_{Continuous,TDM_NonMux,TDM_Mux}.slx 无噪闭环与 carrier85d_matlab.m 逐帧精度 (<1e-8)；
% Part B: 真实原生 Simulink WA85D_TDM_Mux.slx vs WA85B_TDM_Mux.slx 在4组低速留出对上的标度误差对照；
% Part C: 12 组正交消融（含 5 种子集合验证），定量分离 DAC 槽外 EF 振铃、ADC16 量化、DAC12 步长、
%         跨段毛刺、静态 INL 与 Hann vs 晚窗矩形窗对低速运动标度稳定性的独立贡献。
folder=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(dest),dest=folder;end
if nargin<2,reuseCSV=false;end
root=fileparts(folder);

% === Part A: 三模式原生 SLX vs 独立 MATLAB 无噪闭环复算核对 ===
fprintf('=== [85D-A] Verifying WA85D_{Continuous,TDM_NonMux,TDM_Mux}.slx vs carrier85d_matlab ===\n');
names={'WA85D_Continuous','WA85D_TDM_NonMux','WA85D_TDM_Mux'};
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');
matchRows=struct([]);
for mode=1:3
    p=carrier85_params();p.frames=800;p.thermalRMS=0;p.adcRms=0;p.tempRate=0;
    p.omega=24e-6;p.tempC=60;p.Q=27000;
    if mode==1,p.prl=0.50;else,p.prl=0.25;end
    ref=carrier85d_matlab(p,mode);
    m=names{mode};assert(~bdIsLoaded(m));
    load_system(fullfile(root,'final',[m '.slx']));c=onCleanup(@()close_system(m,0));
    in=input85(m,p,mode);in=in.setModelParameter('SimulationMode','accelerator');
    y=sim(in);assert(y.yout.numElements==numel(keys));
    maxErr=0;worstKey='';
    for j=1:numel(keys)
        sig=double(y.yout.getElement(j).Values.Data(:));
        e=max(abs(sig-ref.(keys{j})));
        if e>maxErr,maxErr=e;worstKey=keys{j};end
    end
    row=struct('mode',mode,'model',m,'frames',p.frames+1,'maxAbsDiff',maxErr,'worstKey',worstKey,...
        'settledTemp86_C',ref.temp86(end),'settledQ86',ref.q86(end),'settledAP86',ref.ap86(end),...
        'clips',sum(ref.clips));
    fprintf('  Mode%d (%s): maxDiff = %.3e (%s) | T86=%.2fC Q86=%.1f ap=%.6f clips=%d\n',...
        mode,m,maxErr,worstKey,row.settledTemp86_C,row.settledQ86,row.settledAP86,row.clips);
    assert(maxErr<1e-8,'WA85D 原生载波与 MATLAB 复算偏差超限');
    if isempty(matchRows),matchRows=row;else,matchRows(end+1)=row;end %#ok<AGROW>
    clear c
end

if reuseCSV && isfile(fullfile(dest,'quant85d_native_compare.csv')) && isfile(fullfile(dest,'quant85d_mechanism.csv')) && isfile(fullfile(dest,'quant85d_ensemble.csv'))
    nativeTbl=readtable(fullfile(dest,'quant85d_native_compare.csv'),'TextType','string');
    nativeRows=table2struct(nativeTbl);
    mechTbl=readtable(fullfile(dest,'quant85d_mechanism.csv'),'TextType','string');
    ensTbl=readtable(fullfile(dest,'quant85d_ensemble.csv'),'TextType','string');
else
% === Part B: 真实原生 Simulink WA85B_TDM_Mux vs WA85D_TDM_Mux 低速双向标度直接对照 ===
fprintf('\n=== [85D-B] Native SLX Comparison: WA85B_TDM_Mux vs WA85D_TDM_Mux on 4 Holdout Rate Pairs ===\n');
pairList=[61 62; 31 33; 57 58; 59 60];
pairSpeeds=[7; 10; 16; 32];
nativeRows=struct([]);
for whichM=1:2
    if whichM==1,m='WA85B_TDM_Mux';tag='85B_Base';else,m='WA85D_TDM_Mux';tag='85D_SlotGateEF_CLAP';end
    assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));c=onCleanup(@()close_system(m,0));
    src={'ThermalX','ThermalY','NoiseX','NoiseY'};
    for k=1:size(pairList,1)
        rates=zeros(1,2);clips=0;
        for sgn=1:2
            id=pairList(k,sgn);
            [p,seed]=case85c(id);
            if whichM==2,p.prl=0.25;end
            in=input85(m,p,3);in=in.setModelParameter('SimulationMode','accelerator');
            for j=1:4,in=in.setBlockParameter([m '/Condition/Source' src{j}],'Seed',num2str(seed+j));end
            y=sim(in);
            az=double(y.yout.getElement(7).Values.Data(:));
            s3=double(y.yout.getElement(6).Values.Data(:));
            phi2=double(y.yout.getElement(8).Values.Data(:));
            cl=double(y.yout.getElement(14).Values.Data(:));
            clips=clips+sum(cl);
            ang=raw_angle_base(az,s3,p);
            t=(0:p.frames)'/1700;I=t>1;
            v=t(I)-mean(t(I));
            rates(sgn)=(v'*ang(I))/(v'*v)*1e6;
        end
        diffRate=0.5*(rates(2)-rates(1)); % urad/s
        symErrPct=100*(diffRate/pairSpeeds(k)-1);
        evenDrift=0.5*(rates(2)+rates(1));
        nr=struct('model',string(tag),'pairID',sprintf('%d/%d',pairList(k,1),pairList(k,2)),...
            'speed_urad_s',pairSpeeds(k),'negRate_urad_s',rates(1),'posRate_urad_s',rates(2),...
            'diffRate_urad_s',diffRate,'rawScaleErr_pct',symErrPct,'evenDrift_urad_s',evenDrift,'clips',clips);
        if isempty(nativeRows),nativeRows=nr;else,nativeRows(end+1)=nr;end %#ok<AGROW>
        fprintf('  %-20s pair %2d/%2d (±%2d urad/s): diff=%.3f rawScaleErr=%+6.3f%% even=%+6.3f clips=%d\n',...
            tag,pairList(k,1),pairList(k,2),pairSpeeds(k),diffRate,symErrPct,evenDrift,clips);
    end
    clear c
end

% === Part C: 12 组正交量化消融 + 5 种子集合统计（并行加速）===
fprintf('\n=== [85D-C] 12-Variant Orthogonal Quantization Decomposition (4 Pairs + 5-Seed Ensemble) ===\n');
variants={...
    'V0_Base_ADC16_DAC12',         struct('slotGate',0,'midTread',0,'noGlitch',0,'noEF',0,'adcBits',16,'dacBits',12,'noINL',0,'arm',2);...
    'V1_SlotGateEF_ADC16_DAC12',   struct('slotGate',1,'midTread',0,'noGlitch',0,'noEF',0,'adcBits',16,'dacBits',12,'noINL',0,'arm',2);...
    'V2_MidTread_ADC16_DAC12',     struct('slotGate',0,'midTread',1,'noGlitch',0,'noEF',0,'adcBits',16,'dacBits',12,'noINL',0,'arm',2);...
    'V3_SlotGate_MidTread',        struct('slotGate',1,'midTread',1,'noGlitch',0,'noEF',0,'adcBits',16,'dacBits',12,'noINL',0,'arm',2);...
    'V4_NoGlitch_ADC16_DAC12',     struct('slotGate',0,'midTread',0,'noGlitch',1,'noEF',0,'adcBits',16,'dacBits',12,'noINL',0,'arm',2);...
    'V5_NoEF_ADC16_DAC12',         struct('slotGate',0,'midTread',0,'noGlitch',0,'noEF',1,'adcBits',16,'dacBits',12,'noINL',0,'arm',2);...
    'V6_ADC20_BaseDAC12',          struct('slotGate',0,'midTread',0,'noGlitch',0,'noEF',0,'adcBits',20,'dacBits',12,'noINL',0,'arm',2);...
    'V7_ADC20_SlotGateDAC12',      struct('slotGate',1,'midTread',0,'noGlitch',0,'noEF',0,'adcBits',20,'dacBits',12,'noINL',0,'arm',2);...
    'V8_ADC16_BaseDAC16',          struct('slotGate',0,'midTread',0,'noGlitch',0,'noEF',0,'adcBits',16,'dacBits',16,'noINL',0,'arm',2);...
    'V9_ADC20_DAC16_Ref',          struct('slotGate',1,'midTread',0,'noGlitch',0,'noEF',0,'adcBits',20,'dacBits',16,'noINL',0,'arm',2);...
    'V10_NoINL_ADC16_DAC12',       struct('slotGate',0,'midTread',0,'noGlitch',0,'noEF',0,'adcBits',16,'dacBits',12,'noINL',1,'arm',2);...
    'V11_LateRect_SlotGateEF',     struct('slotGate',1,'midTread',0,'noGlitch',0,'noEF',0,'adcBits',16,'dacBits',12,'noINL',0,'arm',1)};

% 使用局部基准斜率去除机械非理想共同偏置，聚焦量化与分时窗净影响
mechRows=cell(size(variants,1),1);
ensRows=cell(size(variants,1),1);
seedOffsets=[0 101 211 307 409];

pool=gcp('nocreate');if isempty(pool),parpool('Threads');end
parfor vi=1:size(variants,1)
    vname=variants{vi,1};opt=variants{vi,2};
    % 1) 4个固定速度对 (7, 10, 16, 32 urad/s)
    errs=zeros(4,1);glitches=zeros(4,1);offEF=zeros(4,1);
    for k=1:4
        [r1,g1,ef1]=run_tdm_quant(pairList(k,1),0,opt);
        [r2,g2,ef2]=run_tdm_quant(pairList(k,2),0,opt);
        diffR=0.5*(r2-r1);
        errs(k)=100*(diffR/pairSpeeds(k)-1);
        glitches(k)=0.5*(g1+g2);offEF(k)=0.5*(ef1+ef2);
    end
    mechRows{vi}=struct('variant',string(vname),'err7_pct',errs(1),'err10_pct',errs(2),...
        'err16_pct',errs(3),'err32_pct',errs(4),'rms4_pct',sqrt(mean(errs.^2)),...
        'maxAbs_pct',max(abs(errs)),'glitchPerFrame',mean(glitches),'offSlotEF_LSB',mean(offEF));
    % 2) 5种子集合验证：低速对 (61/62 ±7) 与 (31/33 ±10)
    e7=zeros(5,1);e10=zeros(5,1);
    for si=1:5
        so=seedOffsets(si);
        [a1,~,~]=run_tdm_quant(61,so,opt);[a2,~,~]=run_tdm_quant(62,so,opt);
        e7(si)=100*(0.5*(a2-a1)/7-1);
        [b1,~,~]=run_tdm_quant(31,so,opt);[b2,~,~]=run_tdm_quant(33,so,opt);
        e10(si)=100*(0.5*(b2-b1)/10-1);
    end
    ensRows{vi}=struct('variant',string(vname),...
        'rms5_7urad_pct',sqrt(mean(e7.^2)),'std5_7urad_pct',std(e7,1),'mean5_7urad_pct',mean(e7),...
        'rms5_10urad_pct',sqrt(mean(e10.^2)),'std5_10urad_pct',std(e10,1),'mean5_10urad_pct',mean(e10));
end

mechTbl=struct2table(vertcat(mechRows{:}));
ensTbl=struct2table(vertcat(ensRows{:}));
nativeTbl=struct2table(nativeRows);

% 以 V9_ADC20_DAC16_Ref 的固有几何项作参考，计算纯量化 RMS 残差
refRow=mechTbl(mechTbl.variant=="V9_ADC20_DAC16_Ref",:);
mechTbl.netQuantRMS_pct=sqrt(mean(([mechTbl.err7_pct-refRow.err7_pct, mechTbl.err10_pct-refRow.err10_pct,...
    mechTbl.err16_pct-refRow.err16_pct, mechTbl.err32_pct-refRow.err32_pct]).^2,2));

writetable(mechTbl,fullfile(dest,'quant85d_mechanism.csv'));
writetable(ensTbl,fullfile(dest,'quant85d_ensemble.csv'));
writetable(nativeTbl,fullfile(dest,'quant85d_native_compare.csv'));
end

disp(mechTbl(:,{'variant','err7_pct','err10_pct','rms4_pct','netQuantRMS_pct','glitchPerFrame','offSlotEF_LSB'}));
disp(ensTbl(:,{'variant','rms5_7urad_pct','std5_7urad_pct','rms5_10urad_pct','std5_10urad_pct'}));

v0Ens=ensTbl(ensTbl.variant=="V0_Base_ADC16_DAC12",:);
v1Ens=ensTbl(ensTbl.variant=="V1_SlotGateEF_ADC16_DAC12",:);
v8Ens=ensTbl(ensTbl.variant=="V8_ADC16_BaseDAC16",:);
v6Ens=ensTbl(ensTbl.variant=="V6_ADC20_BaseDAC12",:);
v7Ens=ensTbl(ensTbl.variant=="V7_ADC20_SlotGateDAC12",:);
v0Mech=mechTbl(mechTbl.variant=="V0_Base_ADC16_DAC12",:);
v1Mech=mechTbl(mechTbl.variant=="V1_SlotGateEF_ADC16_DAC12",:);

assert(v1Ens.rms5_7urad_pct < 0.45*v0Ens.rms5_7urad_pct,'SlotGateEF 5种子总降幅未达 2.2x 以上');
assert(v6Ens.rms5_7urad_pct/v7Ens.rms5_7urad_pct > 10,'ADC20 下 DAC12 槽门控隔离降幅未达 10x 以上');
assert(v1Mech.rms4_pct < 0.25*v0Mech.rms4_pct,'4对总RMS降幅未达 4x 以上');
assert(v1Ens.rms5_7urad_pct < v8Ens.rms5_7urad_pct,'SlotGateEF 12b 应优于未门控 16b DAC');

R=struct('carrierMatch',matchRows,'nativeCompare',nativeRows,...
    'improvement_7urad_5seed',v0Ens.rms5_7urad_pct/v1Ens.rms5_7urad_pct,...
    'improvement_10urad_5seed',v0Ens.rms5_10urad_pct/v1Ens.rms5_10urad_pct,...
    'dacOnlyIsolation_7urad',v6Ens.rms5_7urad_pct/v7Ens.rms5_7urad_pct,...
    'v0_vs_v1_vs_v8_7urad',[v0Ens.rms5_7urad_pct, v1Ens.rms5_7urad_pct, v8Ens.rms5_7urad_pct],...
    'v0_vs_v1_vs_v8_10urad',[v0Ens.rms5_10urad_pct, v1Ens.rms5_10urad_pct, v8Ens.rms5_10urad_pct],...
    'mechanismTable',table2struct(mechTbl),'ensembleTable',table2struct(ensTbl));

f=fopen(fullfile(dest,'quant85d_summary.json'),'w','n','UTF-8');assert(f>=0);
cl=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(R,'PrettyPrint',true));
end

function ang=raw_angle_base(az,s3,p)
h=max(-1,min(1,s3(:)));az=az(:);
c=cos(az-2*p.modalAxis);d=sin(az-2*p.dampingAxis);
den=max(.2,sqrt(max(0,1-h.*h)));
base=(pi*p.splitHz*h.*c-p.dampingHalfDiff*d)./(2*p.B*den);
delta=[0;diff(az)];
ang=cumsum(-atan2(sin(delta),cos(delta))/(4*p.B)-base/1700);
end

function [rate_urad_s,glitchPerFrame,offEF_LSB]=run_tdm_quant(caseId,seedOffset,opt)
[p,seed]=case85c(caseId);seed=seed+seedOffset;
p.arm=opt.arm;p.prl=0.25;
a=afeConvPara();mode=3;
[init,K]=plant85_coeffs(p,mode);
pred=p;pred.b=0;pred.cc=p.cc*(1+p.calError);
[~,F]=plant85_coeffs(pred,mode);
x1=init.h85x0;x2=0;x3=0;x4=0;x5=0;
y1=init.h85y0;y2=0;y3=0;y4=0;y5=0;
fx1=0;fx2=0;fx3=0;fy1=0;fy2=0;fy3=0;
dx=zeros(5,1);dy=dx;vX=0;vY=0;memX=zeros(5,1);memY=memX;

w=2*pi*p.f0;tick=(0:p.frame-1)';ph=tick*(w*p.Ts);
reference=ph-(atan(p.f0/a.fcv)+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5));
carrier=ph+(atan(w*p.tauDrive)+.5*w*p.Ts);
s=sin(reference);c=cos(reference);sd=sin(carrier);cd=cos(carrier);
drive=double(tick<800);
m=tick-a.latency;
weight=double(m>=1200 & m<2800);
if p.arm==1,weight=2*double(m>=2000 & m<2800);end
if p.arm==2,weight=weight.*(1-cos((2*pi/1600)*(m-1200)));end
scale=2*sqrt((1+(p.f0/a.fcv)^2)*(1+(w*p.cp*p.rRead)^2))/(1600*p.q0*w*a.Rcv);
gain=-2*w*p.q0/(p.b*p.driveGain*0.25*2);

s1=RandStream('mt19937ar','Seed',seed+1);s2=RandStream('mt19937ar','Seed',seed+2);
s3r=RandStream('mt19937ar','Seed',seed+3);s4=RandStream('mt19937ar','Seed',seed+4);
adcScale=2^(opt.adcBits-1);adcMax=adcScale-1;adcMin=-adcScale;
dacHalf=2^(opt.dacBits-1);dacMax=dacHalf-1;dacMin=-dacHalf;dacLSB=2^(24-opt.dacBits);
segDiv=2^(opt.dacBits-6);
gRC=(a.tauRC/a.Ts)*(1-exp(-a.Ts/a.tauRC));
predRC=round(gRC/(1-gRC)*4096)/4096;areaRC=round(gRC*4096)/4096;
inlV=a.inlLSB/4096*(1-opt.noINL);glV=a.majorGlitchV*(1-opt.noGlitch);

D_sp=pi*p.splitHz;c2m=cos(2*p.modalAxis);s2m=sin(2*p.modalAxis);
cdamp=2*p.dampingHalfDiff*cos(2*p.dampingAxis);sdamp=2*p.dampingHalfDiff*sin(2*p.dampingAxis);
spin=4*p.B*p.omega;halfInvR=0.5/p.rRead;
K1=K(:,:,1);K2=K(:,:,2);K3=K(:,:,3);
F1=F(3:5,[3 4 5 6],1);F2=F(3:5,[3 4 5 6],2);F3=F(3:5,[3 4 5 6],3);
wcv=2*pi*p.f0*p.Ts;z0=exp(-2*pi*a.fcv*p.Ts);H25=(1-z0)/(1-z0*exp(-1i*wcv));

cmdX=gain*p.seedX;cmdY=gain*p.seedY;cmdQx=0;cmdQy=0;
previous=0;memory=0;
azArr=zeros(p.frames+1,1);s3Arr=zeros(p.frames+1,1);
glCount=0;offEFAcc=0;offEFCnt=0;
useTrim=(p.arm==2);trim=p.trim;

for frame=1:p.frames
    tStart=(frame-1)*p.frame*p.Ts;
    tempVec=p.tempC+p.tempRate*(tStart+tick*p.Ts);
    [ux,dx,gx,efx]=stepDAC(cmdX*sd+cmdQx*cd,drive,dx,opt,dacMin,dacMax,dacHalf,dacLSB,segDiv,gRC,predRC,areaRC,inlV,glV);
    [uy,dy,gy,efy]=stepDAC(cmdY*sd+cmdQy*cd,drive,dy,opt,dacMin,dacMax,dacHalf,dacLSB,segDiv,gRC,predRC,areaRC,inlV,glV);
    glCount=glCount+gx+gy;offEFAcc=offEFAcc+efx+efy;offEFCnt=offEFCnt+2;

    thX=p.thermalRMS*randn(s1,p.frame,1);thY=p.thermalRMS*randn(s2,p.frame,1);
    ex=p.adcRms*randn(s3r,p.frame,1);ey=p.adcRms*randn(s4,p.frame,1);
    dwVec=2*pi*p.dfHz+w*p.tempSlope*(tempVec-25);
    comVec=(dwVec.*(2*w+dwVec)+D_sp^2)/w;
    devVec=2*(w+dwVec)*D_sp/w;
    axVec=devVec*c2m;shVec=devVec*s2m;

    iX=zeros(p.frame,1);iY=iX;
    for n=1:p.frame
        if n<=800
            Ks=K1;Fs=F1;cx=0;cy=0;lx=0;ly=0;
        elseif n<=1200 || n>2800
            Ks=K3;Fs=F3;cx=0;cy=0;lx=0;ly=0;
        else
            Ks=K2;Fs=F2;
            cx=(x4-x5)*halfInvR;cy=(y4-y5)*halfInvR;
            lx=(fx2-fx3)*halfInvR;ly=(fy2-fy3)*halfInvR;
        end
        if useTrim,iX(n)=cx-trim*lx;iY(n)=cy-trim*ly;else,iX(n)=cx;iY(n)=cy;end
        kxx=comVec(n)-axVec(n);kyy=comVec(n)+axVec(n);sh=shVec(n);
        fcx=-kxx*x1+sh*y1-cdamp*x2+(spin-sdamp)*y2;
        fsx=-kxx*x2+sh*y2+cdamp*x1-(spin-sdamp)*y1;
        fcy=-kyy*y1+sh*x1+cdamp*y2-(spin+sdamp)*x2;
        fsy=-kyy*y2+sh*x2-cdamp*y1+(spin+sdamp)*x1;
        uXn=ux(n);uYn=uy(n);tXn=thX(n);tYn=thY(n);
        nx1=Ks(1,1)*x1+Ks(1,2)*x2+Ks(1,3)*x3+Ks(1,4)*x4+Ks(1,5)*x5+Ks(1,6)*uXn+Ks(1,7)*fcx+Ks(1,8)*fsx+Ks(1,9)*tXn;
        nx2=Ks(2,1)*x1+Ks(2,2)*x2+Ks(2,3)*x3+Ks(2,4)*x4+Ks(2,5)*x5+Ks(2,6)*uXn+Ks(2,7)*fcx+Ks(2,8)*fsx+Ks(2,9)*tXn;
        nx3=Ks(3,3)*x3+Ks(3,6)*uXn;
        nx4=Ks(4,1)*x1+Ks(4,2)*x2+Ks(4,3)*x3+Ks(4,4)*x4+Ks(4,5)*x5+Ks(4,6)*uXn+Ks(4,7)*fcx+Ks(4,8)*fsx+Ks(4,9)*tXn;
        nx5=Ks(5,1)*x1+Ks(5,2)*x2+Ks(5,3)*x3+Ks(5,4)*x4+Ks(5,5)*x5+Ks(5,6)*uXn+Ks(5,7)*fcx+Ks(5,8)*fsx+Ks(5,9)*tXn;
        x1=nx1;x2=nx2;x3=nx3;x4=nx4;x5=nx5;
        ny1=Ks(1,1)*y1+Ks(1,2)*y2+Ks(1,3)*y3+Ks(1,4)*y4+Ks(1,5)*y5+Ks(1,6)*uYn+Ks(1,7)*fcy+Ks(1,8)*fsy+Ks(1,9)*tYn;
        ny2=Ks(2,1)*y1+Ks(2,2)*y2+Ks(2,3)*y3+Ks(2,4)*y4+Ks(2,5)*y5+Ks(2,6)*uYn+Ks(2,7)*fcy+Ks(2,8)*fsy+Ks(2,9)*tYn;
        ny3=Ks(3,3)*y3+Ks(3,6)*uYn;
        ny4=Ks(4,1)*y1+Ks(4,2)*y2+Ks(4,3)*y3+Ks(4,4)*y4+Ks(4,5)*y5+Ks(4,6)*uYn+Ks(4,7)*fcy+Ks(4,8)*fsy+Ks(4,9)*tYn;
        ny5=Ks(5,1)*y1+Ks(5,2)*y2+Ks(5,3)*y3+Ks(5,4)*y4+Ks(5,5)*y5+Ks(5,6)*uYn+Ks(5,7)*fcy+Ks(5,8)*fsy+Ks(5,9)*tYn;
        y1=ny1;y2=ny2;y3=ny3;y4=ny4;y5=ny5;
        nfx1=Fs(1,1)*fx1+Fs(1,2)*fx2+Fs(1,3)*fx3+Fs(1,4)*uXn;
        nfx2=Fs(2,1)*fx1+Fs(2,2)*fx2+Fs(2,3)*fx3+Fs(2,4)*uXn;
        nfx3=Fs(3,1)*fx1+Fs(3,2)*fx2+Fs(3,3)*fx3+Fs(3,4)*uXn;
        fx1=nfx1;fx2=nfx2;fx3=nfx3;
        nfy1=Fs(1,1)*fy1+Fs(1,2)*fy2+Fs(1,3)*fy3+Fs(1,4)*uYn;
        nfy2=Fs(2,1)*fy1+Fs(2,2)*fy2+Fs(2,3)*fy3+Fs(2,4)*uYn;
        nfy3=Fs(3,1)*fy1+Fs(3,2)*fy2+Fs(3,3)*fy3+Fs(3,4)*uYn;
        fy1=nfy1;fy2=nfy2;fy3=nfy3;
    end
    ratio=1+a.tempco*(tempVec(1600)-25);pole=exp(-2*pi*a.fcv*p.Ts/ratio);
    [ax,vX,memX]=stepADC(iX,ex,ratio,pole,a,vX,memX,adcScale,adcMin,adcMax);
    [ay,vY,memY]=stepADC(iY,ey,ratio,pole,a,vY,memY,adcScale,adcMin,adcMax);

    Hcur=ratio*(1-pole)/(1-pole*exp(-1i*wcv));
    corr=H25/Hcur;cr=real(corr);ci=imag(corr);
    ix0=scale*sum(ax.*s.*weight);iy0=scale*sum(ay.*s.*weight);
    qx0=scale*sum(ax.*c.*weight);qy0=scale*sum(ay.*c.*weight);
    ix=cr*ix0-ci*qx0;qx=ci*ix0+cr*qx0;
    iy=cr*iy0-ci*qy0;qy=ci*iy0+cr*qy0;

    E=ix^2+iy^2+qx^2+qy^2;amp=sqrt(E);
    angle4=atan2(2*(ix*iy+qx*qy),ix^2-iy^2+qx^2-qy^2);
    phi2=atan2(2*(ix*qx+iy*qy),ix^2+iy^2-qx^2-qy^2);
    d=phi2-previous;previous=phi2;delta=atan2(sin(d),cos(d));
    memory=memory+(delta-memory)/64;lead=p.prl*memory;
    den=max(.001,amp);s3=2*(ix*qy-iy*qx)/(den*den);
    rad=min(p.capture,max(-p.capture,pi*p.f0/30000+p.agc*(1-amp)))/den;
    quench=p.quad*s3;Fxi=rad*ix-quench*qy;Fyi=rad*iy+quench*qx;
    Fxq=rad*qx+quench*iy;Fyq=rad*qy-quench*ix;
    if amp>=.0005
        cmdX=gain*(Fxi*cos(lead)-Fxq*sin(lead));cmdQx=gain*(Fxq*cos(lead)+Fxi*sin(lead));
        cmdY=gain*(Fyi*cos(lead)-Fyq*sin(lead));cmdQy=gain*(Fyq*cos(lead)+Fyi*sin(lead));
    else
        cmdX=gain*p.seedX;cmdY=gain*p.seedY;cmdQx=0;cmdQy=0;
    end
    azArr(frame+1)=angle4;s3Arr(frame+1)=s3;
end
ang=raw_angle_base(azArr,s3Arr,p);
t=(0:p.frames)'/1700;I=t>1;v=t(I)-mean(t(I));
rate_urad_s=(v'*ang(I))/(v'*v)*1e6;
glitchPerFrame=glCount/(2*p.frames);
offEF_LSB=offEFAcc/max(1,offEFCnt);
end

function [v,state,glCnt,offEF]=stepDAC(command,gate,state,opt,dacMin,dacMax,dacHalf,dacLSB,segDiv,gRC,predRC,areaRC,inlV,glV)
word=round(min(.48,max(-.48,command))*2^24);
v=zeros(size(command));
h=state(1);z=state(2);last=state(3);prior=state(4);seg=state(5);
glCnt=0;efSq=0;efN=0;
for i=1:numel(command)
    if opt.slotGate && gate(i)<0.5
        v(i)=0;continue
    end
    wi=word(i)*gate(i);
    if opt.noEF
        w=wi;
    else
        w=wi+2*h-floor(h/2^14)-floor(h/2^20)-z;
    end
    corrected=w+floor((w-last)*predRC);
    code=min(dacMax,max(dacMin,floor(corrected/dacLSB+.5)));
    last=code*dacLSB-floor((code*dacLSB-last)*areaRC);
    z=h;h=max(-dacLSB,min(dacLSB,w-last));
    u=code/dacHalf;stat=code/(2*dacHalf)+u*u*u*inlV;
    if opt.midTread,now=floor((code+segDiv/2)/segDiv);else,now=floor(code/segDiv);end
    if gate(i)>=0.5
        dSeg=sign(now-seg);if dSeg~=0,glCnt=glCnt+1;end
        v(i)=stat+gRC*(prior-stat)+glV*dSeg;
    else
        efSq=efSq+(h/dacLSB)^2;efN=efN+1;
        v(i)=0;
    end
    prior=stat;seg=now;
end
state=[h;z;last;prior;seg];
if efN>0,offEF=sqrt(efSq/efN);else,offEF=0;end
end

function [adc,v,delay]=stepADC(input,noise,ratio,pole,a,v,delay,adcScale,adcMin,adcMax)
q=input*ratio*(1-pole)*a.Rcv;
for i=1:numel(q),v=pole*v+q(i);q(i)=v;end
raw=round((min(a.rail,max(-a.rail,q))+noise)*adcScale);
codes=min(adcMax,max(adcMin,raw));
d=a.latency;
adc=[delay;codes(1:end-d)]/adcScale;
delay=codes(end-d+1:end);
end

function z=replica(x,dac,F,slot)
z=zeros(3,1);
for i=1:3
    z(i)=F(i+2,3,slot)*x(1)+F(i+2,4,slot)*x(2)+F(i+2,5,slot)*x(3)+F(i+2,6,slot)*dac;
end
end
