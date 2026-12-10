function timing80_sweep(project,folder,workers,blocks)
% 第80号真实物理频差脉冲/阶跃与基线镜像对照闭环扫描（26状态机电模型 + PRL + Q12 D-EF12）：
%   共享同一组 df0=+200 mHz、频差 46.50:0.25:52.50 mHz x 3 转速 (75 个物理核)，
%   测试 4 个关键方位角 {9.125, 9.375, 19.125, 30.375} deg x 3 极性 {0, +1, -1} = 每块 12 条 x 12 s (20,400 帧)：
%     Block 1 (timing80_b1_base):       平滑 +0.5 mHz/s 频差斜坡 (46.5->52.5 mHz)，用于叠加正负镜像参考相移毛刺/阶跃；
%     Block 2 (timing80_b2_real_pulse): 同一斜坡叠加真实物理频差脉冲 (+1.5 mHz @ 3.00-3.25 s, -1.5 mHz @ 7.25-7.50 s)；
%     Block 3 (timing80_b3_real_step):  同一斜坡叠加真实物理频差持续阶跃 (+1.5 mHz @ 3.00 s, -1.5 mHz 复位 @ 7.25 s)。
%   注：遵循第80号协议，.bin 波形文件不纳入 Git，仅向 JSON 写入完整元数据与 SHA-256 摘要。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
    blocks (1,:) double {mustBeInteger,mustBeInRange(blocks,1,3)}=1:3
end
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

proto=jsondecode(fileread(fullfile(folder,'timing80_protocol.json')));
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
    parpool('Threads',workers);
end

swp=proto.datasets_and_benchmarks.new_80_closed_loop_physical_sweeps;
nf=swp.frames;
df0=swp.common_mode_df0_mHz;
angles=swp.angles_deg(:)';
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

% 构建共享 75 核库: df0=+200 mHz, split in 46.50:0.25:52.50 mHz, speed in {0, +0.01, -0.01} mrad/s
grid25=46.5:0.25:52.5;
speeds=[0 .01 -.01];
fprintf('Timing80: building %d shared kernels (df0=%+.0f mHz, split 46.50..52.50 mHz)...\n',numel(grid25)*3,df0);
bCell=cell(numel(grid25)*3,1);
for ii=1:numel(grid25)*3
    si=floor((ii-1)/3)+1; vi=mod(ii-1,3)+1;
    bCell{ii}=build_kernel_df0(cRef,off16,grid25(si)/1000,speeds(vi),df0/1000,6800);
end
bank=[bCell{:}]; clear bCell
fprintf('Kernel bank ready in %.1f s.\n',toc(t0));

tVec=(0:nf-1)'/1700;
spBase=round((46.5+0.5*tVec)*4)/4;
spPulse=round((spBase+1.5*(tVec>=3.0 & tVec<3.25)-1.5*(tVec>=7.25 & tVec<7.50))*4)/4;
spStep=round((spBase+1.5*(tVec>=3.0 & tVec<7.25))*4)/4;

blockSpecs={ ...
    1,'timing80_b1_base',swp.blocks.b1_base.seed,spBase,'smooth_ramp'; ...
    2,'timing80_b2_real_pulse',swp.blocks.b2_real_pulse.seed,spPulse,'real_split_pulse_pm1p5mHz'; ...
    3,'timing80_b3_real_step',swp.blocks.b3_real_step.seed,spStep,'real_split_step_pm1p5mHz' ...
};

for bi=1:size(blockSpecs,1)
    bid=blockSpecs{bi,1};
    if ~ismember(bid,blocks), continue; end
    bname=blockSpecs{bi,2};
    sraw=reshape(blockSpecs{bi,3},1,[]);
    seed3=[sraw(1) sraw(2) sraw(2)+1];
    spVec=blockSpecs{bi,4};
    evTag=blockSpecs{bi,5};
    assert(all(spVec>=46.5 & spVec<=52.5),'Split grid out of bounds');
    spIdx=round((spVec-46.5)*4)+1;
    cBlk=base_cfg(cRef,nf,seed3,20e-6);

    jobs={};
    for ang=angles
        for pol=pols
            vIdx=ones(nf,1);
            for k=1:numel(segR)
                v=segR(k)*pol;
                vIdx(round(segE(k)*1700)+1:round(segE(k+1)*1700))=find(speeds==v);
            end
            jobs{end+1}=struct('angle',ang,'polarity',pol,'seq',(spIdx-1)*3+vIdx); %#ok<AGROW>
        end
    end
    nc=numel(jobs);
    trace=zeros(nf,3,nc);
    recs=cell(nc,1);
    fprintf('Block %d (%s): running %d trajectories x %d frames (%.1f s)...\n',bid,bname,nc,nf,toc(t0));
    parfor (j=1:nc,workers)
        jb=jobs{j};
        x0=make_x0(cRef,jb.angle,0);
        [f,st,s3,ph2]=run_seq_prl(cBlk,bank,jb.seq,x0,true,@(v,h)dac72_memory(v,h,qM7,taps),true,kLead);
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        recs{j}=struct('df0_mHz',df0,'prl_en',true,'angle',jb.angle,'polarity',jb.polarity, ...
            'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
    end
    meta=struct('block',bid,'name',bname,'event_tag',evTag,'frames',nf,'seed',seed3, ...
        'df0_mHz',df0,'prl_en',true,'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'k_lead',kLead, ...
        'motion_segments_s',segE,'motion_profile_mrad_s',segR,'rows',[recs{:}]);
    save_block_with_sha(folder,bname,trace,meta);
    fprintf('Block %d (%s) complete at %.1f s.\n',bid,bname,toc(t0));
end
fprintf('TIMING80_SWEEP_ALL_DONE in %.1f s.\n',toc(t0));
end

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

function save_block_with_sha(folder,name,trace,meta)
prefix=fullfile(folder,name);
binPath=[prefix '.bin'];
fid=fopen(binPath,'w','ieee-le'); assert(fid>=0);
c1=onCleanup(@()fclose(fid));
assert(fwrite(fid,trace,'double')==numel(trace)); clear c1
% 计算未入库 .bin 的精确 SHA-256 存入 JSON 以保证可溯源复算
md=java.security.MessageDigest.getInstance('SHA-256');
fsha=fopen(binPath,'rb'); assert(fsha>=0);
cSha=onCleanup(@()fclose(fsha));
rawBytes=fread(fsha,inf,'*uint8'); clear cSha
md.update(rawBytes);
dig=typecast(md.digest(),'uint8');
meta.bin_sha256=lower(reshape(dec2hex(dig,2).',1,[]));
meta.bin_bytes=numel(rawBytes);
tmp=tempname(folder); fid=fopen(tmp,'w','n','UTF-8'); assert(fid>=0);
c2=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(meta)); clear c2
[ok,msg]=movefile(tmp,[prefix '.json'],'f'); assert(ok,msg);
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
