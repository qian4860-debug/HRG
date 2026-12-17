function generate84b_check(project,cache,workers)
% 第84号第二阶段独立复核。沿用 generate84_extra 的 26 态机电核，修改激励和随机流。
% 由第80号 timing80_sweep.m 的真实26状态帧核、PRL、跨窗 D-EF12 求解器派生。
% 先在冻结仿真时间表上选择频差核，再独立生成参考相位。缓存仅用于复跑。
if nargin<1||isempty(project),project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA84b_check');end
if nargin<3,workers=0;end
if ~isfolder(cache),mkdir(cache);end
assert(isempty(dir(fullfile(cache,'blind84_*.mat'))),'请给独立复核指定空缓存，以保留原始盲测。');
oldpath=path; restore=onCleanup(@()path(oldpath));
t0=tic;
research=fullfile(project,'research');
prior71=fullfile(research,'dac_dyn_rtl_20261207');
mem72=fullfile(research,'dac_memory_20261207');
addpath(prior71,mem72, ...
    fullfile(research,'dac_inl_cal_20261207'), ...
    fullfile(research,'zero_angle_attribution_20261201'), ...
    fullfile(research,'bp_nsd_drive_20261203'), ...
    fullfile(research,'adc_robustness_20261123'), ...
    fullfile(research,'adc_timing_calibration_20261126'), ...
    fullfile(research,'matched_direction_windows_20261130'), ...
    fullfile(research,'three_mode_split_20261113'),'-end');

proto=jsondecode(fileread(fullfile(research,'guard_joint_rtl_20261210','timing80_protocol.json')));
prot71=jsondecode(fileread(fullfile(prior71,'timing71_protocol.json')));
prot70=jsondecode(fileread(fullfile(research,'dac_inl_cal_20261207','timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));
bench72=jsondecode(fileread(fullfile(mem72,'timing72_probe1.json')));
cal76=jsondecode(fileread(fullfile(research,'prl_serial_soc_20261208','timing76_fit.json')));

% 严格沿用第71-76号冻结的 P4 0.25 uV 离线静态标定表 + Q12 D-EF12 + 跨帧末码补偿配置
lsb12=2^-12;
[profiles70,~,~]=dac70_build_profiles_and_cal(prot70,lsb12);
p4True=profiles70.P4_unseen_segmented_1p0;
codes=(-2048:2047)';
denseMask=(codes>=-512 & codes<=512) | (mod(codes,32)==0) | (codes==-2048) | (codes==2047);
rngS=RandStream('mt19937ar','Seed',prot71.physical_dac_model.static_bench_seed);
obsIdx=find(denseMask);
obsMeas=p4True(obsIdx,:)+(prot71.physical_dac_model.static_bench_noise_uV*1e-6/lsb12)*randn(rngS,numel(obsIdx),2);
dhatFloat=zeros(size(p4True));
for ch=1:2
    dhatFloat(:,ch)=interp1(codes(obsIdx),obsMeas(:,ch),codes,'linear');
end
dhatQ12=round(dhatFloat*4096);

if workers>0 && isempty(gcp('nocreate'))
    pool=parpool('Threads',workers);
    stop=onCleanup(@()delete(pool));
end

swp=proto.datasets_and_benchmarks.new_80_closed_loop_physical_sweeps;
nf=swp.frames;
df0=swp.common_mode_df0_mHz;

pols=swp.polarities(:)';
segE=swp.motion_segments_s(:)';
segR=swp.motion_profile_mrad_s(:)';
kLead=cal76.k_lead;

s12=s65; s12.frames=nf;
b1Seed=reshape(swp.blocks.b1_base.seed,1,[]);
seedRef=[b1Seed(1) b1Seed(2) b1Seed(2)+1];
[cRef,Kref]=timing65_setup(project,s12,25.3125,.05,0,seedRef);
Ts=cRef.Ts; pm=prot71.physical_dac_model;
tauR=pm.tau_rise_ns(:)'*1e-9; tauF=pm.tau_fall_ns(:)'*1e-9;
gRTrue=(tauR/Ts).*(1-exp(-Ts./tauR)); gFTrue=(tauF/Ts).*(1-exp(-Ts./tauF));
glVTrue=pm.major_carry_glitch_uV_per_step64(:)'*1e-6;
dcVTrue=pm.dc_pedestal_offset_uV(:)'*1e-6; blRTrue=pm.prev_frame_bleed_ratio(:)';
eNom=prot71.dynamic_bench_calibration.step_cal_errors_pct.nominal(:)'/100;
glErr=prot71.dynamic_bench_calibration.glitch_cal_error_pct(:)'/100;
gRh=gRTrue.*(1+eNom(1:2)); gFh=gFTrue.*(1+eNom(3:4));
qM7=make_qcfg(cRef,Kref,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue);
taps=bench72.tap_q24;
off16=s65.offset_16(:)';

% 预定三个脉冲。前两个等面积，分别完全落在窗内、等分跨窗；第三个缩短到 80 帧。
% 独立 ADC 流按行派生，各行内部 3 条物理路径共用初态与随机流。
assert(cRef.stateCount==26 && nf==20400 && df0==200 && isequal(pols,[0 1 -1]));
fs=1700; tick=(0:nf-1)'; period=425; endpoint=(212:period:nf-1)';
startTick=4462+104; resetTick=12962-79; firstWidth=158; resetWidth=158;
shortTick=17637+174;shortWidth=80;
angles=[10.6 55.6 19.125 60];
pos=double(tick>=startTick & tick<startTick+firstWidth);
neg=double(tick>=resetTick & tick<resetTick+resetWidth);
small=double(tick>=shortTick & tick<shortTick+shortWidth);
jobs=cell(12,1);speeds=zeros(nf,1);
for k=1:numel(segR)
    speeds(round(segE(k)*fs)+1:round(segE(k+1)*fs))=segR(k);
end
% 三臂分别为干净、本体频差脉冲、仅共模频率变化。纯参考异常直接复用干净轨迹。
% 共模反例在正负投影轴交替选 ±A/2，用相同的主参考包挑战独立观测。
kernelRows=zeros(nf*3*12,3);
for row=1:12
    group=ceil(row/3);pol=pols(1+mod(row-1,3));
    amp=1.25*(-1)^(row+1); resetAmp=-amp; shortAmp=1.50*sign(amp);
    pulse=amp*pos+resetAmp*neg+shortAmp*small;
    split=50+zeros(nf,3); split(:,2)=50+pulse;
    df=200+zeros(nf,3);df(:,3)=200+(-1)^group*.5*pulse;
    seed=897000+100*row+[1 2 3];
    m=struct('frames',nf,'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'fs',fs,'startTick',startTick,...
        'resetTick',resetTick,'period',period,'angle',angles(group),'pol',pol,...
        'seed',seed,'phaseSeed',seed(1)+98,'amp',amp,'resetAmp',resetAmp,'dev',false,...
        'shortAmp',shortAmp,'shortTick',shortTick,'shortWidth',shortWidth,'firstWidth',firstWidth,'resetWidth',resetWidth,'edges',segE*fs,'rate',segR,'stateCount',cRef.stateCount);
    % 两个独立构造途径。故障端点相位按重叠长度解析生成，不从本体脉冲轨复制。
    integral=[zeros(1,2);cumsum(round(split(:,1:2)*4),1)]; samples=integral(endpoint+1,:);
    overlap1=max(0,min(firstWidth,endpoint-startTick));
    overlap2=max(0,min(resetWidth,endpoint-resetTick));
    overlap3=max(0,min(shortWidth,endpoint-shortTick));
    samples(:,3)=samples(:,1)+4*(amp*overlap1+resetAmp*overlap2+shortAmp*overlap3);
    assert(isequal(samples(:,2),samples(:,3)));
    rs=RandStream('mt19937ar','Seed',m.phaseSeed);
    phases=samples*(2*pi/(fs*4000))+30e-6*randn(rs,numel(endpoint),1);
    jobs{row}=struct('m',m,'split',split,'df',df,'phases',phases);
    idx=(row-1)*nf*3+(1:nf*3);
    kernelRows(idx,:)=[split(:) df(:) repmat(speeds*pol,3,1)];
end
[grid,~,key]=unique(kernelRows,'rows');kernelKey=reshape(key,nf,36);
cells=cell(size(grid,1),1); fprintf('Creating %d kernels.\n',numel(cells));
for k=1:numel(cells)
    cells{k}=build_kernel_df0(cRef,off16,grid(k,1)/1000,grid(k,3),grid(k,2)/1000,6800);
end
bank=[cells{:}];
fprintf('Kernel bank complete in %.1fs.\n',toc(t0));
for batch=1:2
    traces=zeros(nf,3,18);clips=zeros(18,3);valid=zeros(18,1);
    parfor (j=1:18,workers)
        col=(batch-1)*18+j; row=ceil(col/3);
        meta=jobs{row}.m;x0=make_x0(cRef,meta.angle,0);
        cBlk=base_cfg(cRef,nf,meta.seed,20e-6);
        [f,st,s3,ph2]=run_seq_prl(cBlk,bank,kernelKey(:,col),x0,true,@(v,h)dac72_memory(v,h,qM7,taps),true,kLead);
        valid(j)=nnz(all(f(:,[5:8 10])==1,2));
        traces(:,:,j)=[f(:,4) s3 ph2];
        clips(j,:)=[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples];
        if mod(j,3)==0,fprintf('Run %d/36 done.\n',col);end
    end
    assert(all(valid==nf) && ~any(clips,'all'),'存在失锁或削顶');
    for r=1:6
        row=(batch-1)*6+r; cols=(r-1)*3+(1:3); item=jobs{row};
        m=item.m; m.valid=valid(cols); m.clips=clips(cols,:);data=traces(:,:,cols);
        phases=item.phases;split=item.split;df=item.df;
        assert(isequal(data(1:startTick,:,1),data(1:startTick,:,2),data(1:startTick,:,3)));
        save(fullfile(cache,sprintf('blind84_%02d.mat',row)),'data','phases','split','df','endpoint','m','-v6');
    end
    fprintf('Batch %d saved after %.1fs.\n',batch,toc(t0));
end
end

% 以下函数来自第80号，保持电压、时钟、极性和噪声递推不变。
function [K,cf]=build_kernel_df0(cRef,off16,splitHz,speedMrad,df0Hz,carrHz)
extra=struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',14,'adc_span',2, ...
    'f0',6800+df0Hz,'carrier_hz',carrHz,'fs',800*carrHz);
cf=three_mode_split_config('tdm_shared',speedMrad/1000,splitHz,25.3125,0.24,16,extra);
if any(off16)
    ef=extra; ef.fs=16/cf.Ts; ef.allow_adc_underclock=true;
    fine=three_mode_split_config('tdm_shared',speedMrad/1000,splitHz,25.3125,0.24,16,ef);
    nom=cf.pickoff;
    for ax=1:2
        off=off16(ax);
        if off>0, cf.pickoff(ax,:)=nom(ax,:)*fine.As^off;
        elseif off<0, cf.pickoff(ax,:)=nom(ax,:)/(fine.As^(-off)); end
    end
end
cf.periodicCarrier=true; cf.logDecimation=1;
K=adc55_frame_kernel(cf);
K.adcDetect=cRef.detect*cRef.timingIQ;
K.Ts=cf.Ts;
end

function [obs,stats,stokes3,phi2]=run_seq_prl(c,bank,kernelIndex,x0,useNoise,driveQuantizer,prlEn,kLead)
nf=numel(kernelIndex);
obs=zeros(nf,10); stokes3=zeros(nf,1); phi2=zeros(nf,1);
adcClips=0; dacClips=0; driveState=[];
valid=(c.validStart-c.senseStart+1):(c.validEnd-c.senseStart);
nVal=numel(valid); noise=c.p.adc_noise_rms;
aL=uint64(1664525); bL=uint64(1013904223); mask32=uint64(4294967295);
[aVal0,bVal0]=lcg_pow(aL,bL,c.validStart);
[aFrm,bFrm]=lcg_pow(aL,bL,c.frame);
aVec=zeros(nVal,1,'uint64'); bVec=zeros(nVal,1,'uint64');
aVec(1)=uint64(1); bVec(1)=uint64(0);
for k=2:nVal
    aVec(k)=bitand(aL*aVec(k-1),mask32);
    bVec(k)=bitand(aL*bVec(k-1)+bL,mask32);
end
s1=uint64(c.p.noise_seed); s2=bitand(uint64(c.p.noise_seed)+uint64(1),mask32);
x=x0; cmd=c.startCommand; seen=false; lost=false; ang=0; last=0; lastIdx=0;
prevPh2=0; dph2F=0;
scaleNoise=sqrt(12)*noise;
K=bank(1); adcDetect=c.detect;
for j=1:nf
    ki=kernelIndex(j);
    if ki~=lastIdx
        lastIdx=ki; K=bank(ki);
        adcDetect=c.detect; if isfield(K,'adcDetect'), adcDetect=K.adcDetect; end
    end
    first=(j-1)*c.frame;
    raw=K.drive*reshape(cmd,2,2)';
    dacClips=dacClips+nnz(any(raw<c.dacMin | raw>c.dacMax,2));
    [u,driveState]=driveQuantizer(raw,driveState);
    s=K.base*x+K.input*reshape(u',[],1);
    clean=reshape(K.cv*s,2,[])';
    input=clean(valid,:);
    if useNoise && noise~=0
        s1v=bitand(aVal0*s1+bVal0,mask32);
        s2v=bitand(aVal0*s2+bVal0,mask32);
        input(:,1)=input(:,1)+scaleNoise*(double(bitand(aVec*s1v+bVec,mask32))/4294967296.0-0.5);
        input(:,2)=input(:,2)+scaleNoise*(double(bitand(aVec*s2v+bVec,mask32))/4294967296.0-0.5);
        s1=bitand(aFrm*s1+bFrm,mask32);
        s2=bitand(aFrm*s2+bFrm,mask32);
    end
    clip=any(input<c.adcMin | input>c.adcMax,2);
    adcClips=adcClips+nnz(clip);
    if useNoise
        a=min(c.adcMax,max(c.adcMin,round(input/c.adcStep)*c.adcStep));
    else
        a=input;
    end
    iq=adcDetect*(2/c.n)*reshape(a'*K.sense,[],1);
    stokes3(j)=2*(iq(1)*iq(4)-iq(2)*iq(3))/max(dot(iq,iq),realmin);
    ii80=iq(1)^2+iq(2)^2; qq80=iq(3)^2+iq(4)^2;
    phi2(j)=atan2(2*(iq(1)*iq(3)+iq(2)*iq(4)),ii80-qq80);
    cleanIQ=c.detect*(2/c.n)*reshape(clean(valid,:)'*K.sense,[],1);
    [az,usable,energy]=local_az(iq,c); usable=usable && ~any(clip);
    [maz,mok]=local_az(K.motion*s,c); [caz,cok]=local_az(cleanIQ,c);
    accept=usable && ~lost;
    if accept
        if seen
            dph2=atan2(sin(phi2(j)-prevPh2),cos(phi2(j)-prevPh2));
            dph2F=dph2F+(dph2-dph2F)/64.0;
        end
        prevPh2=phi2(j);
        I=iq(1:2); Q=iq(3:4); phi=phi2(j)/2;
        R=[cos(phi) -sin(phi);sin(phi) cos(phi)]; principal=[I Q]*R;
        e=principal(:,1)/max(norm(principal(:,1)),1e-9);
        fs=-(c.gamma+c.agc*(1-sqrt(energy)))*e; fc=-c.quad*principal(:,2);
        if prlEn
            phiCmd=phi+kLead*dph2F;
            Rc=[cos(phiCmd) -sin(phiCmd);sin(phiCmd) cos(phiCmd)];
        else
            Rc=R;
        end
        f=c.forceScale*[fc fs]*Rc'; cmd=c.drive*f(:);
        if seen, delta=az-last; ang=ang-atan2(sin(delta),cos(delta))/(4*c.B); end
        seen=true; last=az;
    else
        cmd=c.startCommand; lost=lost||seen;
    end
    obs(j,:)=[(first+c.validEnd+c.adcLatency)*c.Ts,maz,caz,az,mok,cok,usable,accept,ang,seen&&~lost];
    x=K.advance*s;
end
stats=struct('adc_clip_ticks',adcClips,'dac_clip_ticks',dacClips,'scored_frames',nf,'drive_quantizer',driveState);
end

function [ap,bp]=lcg_pow(a,b,steps)
mask32=uint64(4294967295);
ap=uint64(1); bp=uint64(0); ac=a; bc=b; n=uint64(steps);
while n>0
    if bitand(n,uint64(1))==1
        ap=bitand(ap*ac,mask32); bp=bitand(bp*ac+bc,mask32);
    end
    bc=bitand(bc*(ac+uint64(1)),mask32);
    ac=bitand(ac*ac,mask32); n=bitshift(n,-1);
end
end

function [az,valid,energy]=local_az(iq,c)
i=iq(1:2); q=iq(3:4); mag=i.^2+q.^2; s=mag(1)-mag(2); m=2*(i(1)*i(2)+q(1)*q(2));
energy=dot(i,i)+dot(q,q); az=atan2(m,s);
valid=energy>=c.minEnergy && hypot(s,m)>=c.minLinearity*energy;
end

function c=base_cfg(cRef,nf,seed,noiseRms)
c=cRef; c.duration=nf/1700;
c.p.noise_seed=seed(1); c.p.adc_dither_seeds=seed(2:3)';
c.p.dac_bits=12; c.dacStep=2^-12;
c.p.adc_bits=16; c.adcStep=2/2^16; c.adcMin=-1; c.adcMax=1-c.adcStep;
c.p.adc_noise_rms=noiseRms; c.p.adc_dither_lsb_rms=0;
end

function x0=make_x0(cRef,beta,phi0)
th0=deg2rad(2*beta); q0=[cos(th0);sin(th0)];
x0=zeros(size(cRef.x0)); x0(1:2)=q0*cos(phi0); x0(3:4)=-q0*sin(phi0);
end

function qcfg=make_qcfg(c,K0,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue)
qcfg=struct('step',2^-12,'project',(2/c.n)*K0.drive', ...
    'delta_true',p4True,'dhat_q12',dhatQ12,'cal_en',true,'dyn_en',true,'glitch_cal_en',true, ...
    'gamma_rise_q12',round(gRh*4096),'gamma_fall_q12',round(gFh*4096), ...
    'ginv_rise_q12',round((gRh./(1-gRh))*4096),'ginv_fall_q12',round((gFh./(1-gFh))*4096), ...
    'glitch_q12',round((glVTrue.*(1+glErr)/(2^-12))*4096), ...
    'phys_settling_en',true,'phys_glitch_en',true,'phys_leakage_en',true, ...
    'tau_rise_s',tauR,'tau_fall_s',tauF,'major_carry_glitch_V',glVTrue, ...
    'dc_offset_V',dcVTrue,'bleed_ratio',blRTrue, ...
    'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);
end
