function generate83_pairs(project,cache,workers,groups,mode)
% 第83号同噪声同表头配对。只供离线生成；没有任何真值或机制码进入在线算法。
% 由第80号 timing80_sweep.m 的真实26状态帧核、PRL、跨窗 D-EF12 求解器派生。
% 先在冻结仿真时间表上选择频差核，再独立生成参考相位。缓存仅用于复跑。
if nargin<1||isempty(project),project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,workers=0;end
if nargin<4,groups=1:4;end
assert(all(ismember(groups,1:4)));
if ~isfolder(cache),mkdir(cache);end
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

% 共模反例单独建库、单独运行，绝不覆盖标准配对组。
if nargin>=5
    assert(strcmp(mode,'common') && isequal(groups,1));
    run_common_challenge(cache,cRef,nf,df0,off16,qM7,taps,kLead);
    return
end

% 构建共享 75 核库: df0=+200 mHz, split in 46.50:0.25:52.50 mHz, speed in {0, +0.01, -0.01} mrad/s
grid25=46.5:0.25:52.5;
speeds=[0 .01 -.01];
fprintf('Pair83: building %d shared kernels (df0=%+.0f mHz, split 46.50..52.50 mHz)...\n',numel(grid25)*3,df0);
bCell=cell(numel(grid25)*3,1);
for ii=1:numel(grid25)*3
    si=floor((ii-1)/3)+1; vi=mod(ii-1,3)+1;
    bCell{ii}=build_kernel_df0(cRef,off16,grid25(si)/1000,speeds(vi),df0/1000,6800);
end
bank=[bCell{:}]; clear bCell
fprintf('Kernel bank ready in %.1f s.\n',toc(t0));


assert(cRef.stateCount==26 && nf==20400 && isequal(pols,[0 1 -1]));
fs=1700; tick=(0:nf-1)'; t=tick/fs;
startTick=5312; resetTick=12537; period=425;
endpoint=(212:period:nf-1)';
assert(ismember(startTick,endpoint)&&ismember(resetTick,endpoint));
for block=groups(:)'
    dev=mod(block,2)==1;
    if dev,angles=[9.125 10.6 15 30.375];else,angles=[9.375 55.6 60 19.125];end
    dr=1-2*double(block>2);
    % 两侧严格镜像，同一组内三种物理路径的初态、ADC随机流、PRL和标定完全相同。
    split0=49.5+dr*(round((46.5+0.5*t)*4)/4-49.5);
    amp=dr*1.5;
    pulse=amp*(double(tick>=startTick & tick<startTick+period)-double(tick>=resetTick & tick<resetTick+period));
    step=amp*double(tick>=startTick & tick<resetTick);
    split=[split0 split0+pulse split0+step];
    grid=round((split-46.5)*4)+1;
    assert(all(grid>=1 & grid<=25,'all') && isequal(split,46.5+(grid-1)/4));
    seed=830000+100*block+[1 2 3];
    cBlk=base_cfg(cRef,nf,seed,20e-6);
    jobs=cell(1,36);
    for row=1:12
        pol=pols(1+mod(row-1,3));
        angle=angles(ceil(row/3)); vi=ones(nf,1);
        for k=1:numel(segR)
            vi(round(segE(k)*fs)+1:round(segE(k+1)*fs))=find(speeds==segR(k)*pol);
        end
        for kind=1:3
            jobs{3*(row-1)+kind}=struct('angle',angle,'pol',pol,'seq',(grid(:,kind)-1)*3+vi);
        end
    end
    traces=zeros(nf,3,36); clips=zeros(36,3);valid=zeros(36,1);
    fprintf('Paired group %d begins %.1fs\n',block,toc(t0));
    parfor (j=1:36,workers)
        jb=jobs{j}; x0=make_x0(cRef,jb.angle,0);
        [f,st,s3,ph2]=run_seq_prl(cBlk,bank,jb.seq,x0,true,@(v,h)dac72_memory(v,h,qM7,taps),true,kLead);
        valid(j)=nnz(all(f(:,[5:8 10])==1,2));
        traces(:,:,j)=[f(:,4) s3 ph2];
        clips(j,:)=[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples];
        if mod(j,6)==0,fprintf('group %d, job %d/36 done\n',block,j);end
    end
    assert(all(valid==nf) && ~any(clips,'all'),'存在削顶或失锁，请复核第%d组',block);
    % 相位用整数 0.25 mHz 网格积分，避免双精度逐帧累加误差使等面积对不同。
    % 在基线相位上直接加端点阶跃，和真实频差脉冲的相位积分分别构造。
    ticks=[zeros(1,3);cumsum(round(split*4),1)]; ticks=ticks(endpoint+1,:);
    phaseJump=round(amp*4*period)*double(endpoint>=startTick+period & endpoint<resetTick+period);
    ticks(:,4)=ticks(:,1)+phaseJump;
    assert(isequal(ticks(:,4),ticks(:,2)));
    rngPhase=RandStream('mt19937ar','Seed',seed(1)+98);
    noise=30e-6*randn(rngPhase,numel(endpoint),1);
    phases=ticks*(2*pi/(4000*fs))+noise;
    assert(isequal(phases(:,4),phases(:,2)));
    for row=1:12
        n=12*(block-1)+row; cols=3*(row-1)+(1:3); data=traces(:,:,cols);
        assert(isequal(data(1:startTick,:,1),data(1:startTick,:,2),data(1:startTick,:,3)));
        m=struct('frames',nf,'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'fs',fs,'startTick',startTick,...
            'resetTick',resetTick,'period',period,'angle',jobs{cols(1)}.angle,'pol',jobs{cols(1)}.pol,...
            'group',block,'seed',seed,'phaseSeed',seed(1)+98,'amp',amp,'dev',dev,'dr',dr,...
            'edges',segE*fs,'rate',segR,'valid',valid(cols),'clips',clips(cols,:),'stateCount',cRef.stateCount);
        filename=fullfile(cache,sprintf('pair83_%02d.mat',n));
        save(filename,'m','split','endpoint','phases','data','-v6');
    end
    fprintf('Paired group %d saved %.1fs\n',block,toc(t0));
end
end

function run_common_challenge(cache,cRef,nf,df0,off16,qM7,taps,kLead)
% 留下原始频差，仅对机械中心频率注入双极方脉冲，解调载波不变。
pair=load(fullfile(cache,'pair83_04.mat')); m=pair.m;
assert(nf==20400 && df0==200 && m.pol==0 && m.angle==10.6 && m.group==1);
assert(isequal(m.seed,[830101 830102 830103]) && m.stateCount==26);
tick=(0:nf-1)';
window=double(tick>=5312 & tick<5737)-double(tick>=12537 & tick<12962);
cf0_mHz=df0+window*[-.75 .75];
split_mHz=pair.split(:,1);
[grid,~,key]=unique([repmat(split_mHz,2,1) cf0_mHz(:)],'rows');
kernelKey=reshape(key,nf,2);
cells=cell(size(grid,1),1);
fprintf('Common-mode challenge: generating %d independent kernels.\n',numel(cells));
for k=1:numel(cells)
    cells{k}=build_kernel_df0(cRef,off16,grid(k,1)/1000,0,grid(k,2)/1000,6800);
end
bank=[cells{:}];
cBlk=base_cfg(cRef,nf,m.seed,20e-6); x0=make_x0(cRef,m.angle,0);
traces=zeros(nf,3,2);clips=zeros(2,3);valid=zeros(2,1);
for i=1:2
    [f,st,s3,ph2]=run_seq_prl(cBlk,bank,kernelKey(:,i),x0,true,@(v,h)dac72_memory(v,h,qM7,taps),true,kLead);
    valid(i)=nnz(all(f(:,[5:8 10])==1,2));
    traces(:,:,i)=[f(:,4) s3 ph2];
    clips(i,:)=[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples];
    assert(isequal(pair.data(1:5312,:,1),traces(1:5312,:,i)),'共模组与原配对组前缀不符');
    fprintf('Common mode: sign %+d complete.\n',2*i-3);
end
assert(all(valid==nf) && ~any(clips,'all'));
save(fullfile(cache,'common83_04.mat'),'traces','clips','valid','cf0_mHz','split_mHz','-v6');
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
