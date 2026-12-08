function timing75_sweep(project,folder,workers,blocks)
% 第75号闭环扫描：
%   Block 1: 连续热频差斜坡（0.2 / 0.5 / ±1.0 mHz/s 双向三角，24 s = 40,800 帧，0.25 mHz 精确 expm 核），
%            覆盖 4 角 (25.3125/36.5625/19.125/9.375) x 3 极性 (+1/-1/0) = 36 条轨迹。
%   Block 2: 共模热频漂 df0 (0 / +50 / +200 mHz) 与连续频差斜坡 (+0.5 mHz/s, 45->51 mHz) 同时耦合，
%            数字载波冻结在 6800 Hz（无模拟 PLL），3 角 x 3 极性 x 3 漂移 = 27 条 x 12 s。
%   Block 3: 9.375° 与 54.375° 双盲角残差成因拆解（ideal_cont / m0 / m7_fix x 3 极性 = 18 条 x 12 s）。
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

proto=jsondecode(fileread(fullfile(folder,'timing75_protocol.json')));
prot71=jsondecode(fileread(fullfile(prior71,'timing71_protocol.json')));
prot70=jsondecode(fileread(fullfile(research,'dac_inl_cal_20261207','timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));
bench72=jsondecode(fileread(fullfile(mem72,'timing72_probe1.json')));

% 严格沿用第71/72/73/74号冻结的 P4 0.25 uV 静态标定表与 Q12 D-EF12 + 跨帧末码补偿配置
lsb12=2^-12;
[profiles70,~,~]=dac70_build_profiles_and_cal(prot70,lsb12);
p4True=profiles70.P4_unseen_segmented_1p0;
codes=(-2048:2047)';
inWin=(codes>=-512) & (codes<=512);
denseMask=inWin | (mod(codes,32)==0) | (codes==-2048) | (codes==2047);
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

s12=s65; s12.frames=20400;
seed0=reshape(proto.pillar1_continuous_ramp.seed,1,[]);
[cRef,Kref]=timing65_setup(project,s12,25.3125,.05,0,seed0);
Ts=cRef.Ts;
pm=prot71.physical_dac_model;
tauR=pm.tau_rise_ns(:)'*1e-9; tauF=pm.tau_fall_ns(:)'*1e-9;
gRTrue=(tauR/Ts).*(1-exp(-Ts./tauR)); gFTrue=(tauF/Ts).*(1-exp(-Ts./tauF));
glVTrue=pm.major_carry_glitch_uV_per_step64(:)'*1e-6;
dcVTrue=pm.dc_pedestal_offset_uV(:)'*1e-6; blRTrue=pm.prev_frame_bleed_ratio(:)';
eNom=prot71.dynamic_bench_calibration.step_cal_errors_pct.nominal(:)'/100;
glErr=prot71.dynamic_bench_calibration.glitch_cal_error_pct(:)'/100;
gRh=gRTrue.*(1+eNom(1:2)); gFh=gFTrue.*(1+eNom(3:4));

qM7=make_qcfg(cRef,Kref,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue,true);
qM0=make_qcfg(cRef,Kref,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue,false);
taps=bench72.tap_q24;
off16=s65.offset_16(:)';

% 自检：df0=0 时 build_kernel_df0 与 Kref 严格一致；逐帧 LCG 与 adc55_fast_run 零差
Kchk=build_kernel_df0(project,cRef,off16,.05,0,0);
assert(norm(Kchk.advance-Kref.advance,'fro')<1e-12 && norm(Kchk.base-Kref.base,'fro')<1e-12);
cChk=base_cfg(cRef,3,seed0,20e-6);
stChk=adc55_stream(cChk);
[fA,~,~,s3A,phA]=adc55_fast_run(cChk,Kref,stChk,false,ones(3,1),false,@(v,h)dac72_memory(v,h,qM7,taps));
[fB,~,~,s3B,phB]=run_seq_lcg(cChk,Kref,ones(3,1),cChk.x0,true,@(v,h)dac72_memory(v,h,qM7,taps));
assert(max(abs(fA(:,4)-fB(:,4)))==0 && max(abs(s3A-s3B))==0 && max(abs(phA-phB))==0,'逐帧LCG自检失败');
clear stChk

% ==================== Block 1: 24 s 连续热频差斜坡 (0.25 mHz 精确核库) ====================
speeds=[0 .01 -.01];
grid41=45.0:0.25:55.0; % 41 档频差
if ismember(1,blocks) || ismember(2,blocks) || ismember(3,blocks)
    nGrid=numel(grid41);
    bank0Cell=cell(nGrid*3,1);
    fprintf('Building df0=0 exact kernel bank (%d kernels)...\n',nGrid*3);
    for idx=1:nGrid*3
        si=floor((idx-1)/3)+1;
        vi=mod(idx-1,3)+1;
        bank0Cell{idx}=build_kernel_df0(project,cRef,off16,grid41(si)/1000,speeds(vi),0);
    end
    bank0=[bank0Cell{:}];
    clear bank0Cell
    fprintf('df0=0 kernel bank ready: %.1f s.\n',toc(t0));
end

if ismember(1,blocks)
    p1=proto.pillar1_continuous_ramp;
    nf=p1.frames; seed1=reshape(p1.seed,1,[]);
    c1=base_cfg(cRef,nf,seed1,20e-6);
    angles=p1.angles_deg(:)'; pols=p1.polarities(:)';
    segE=p1.motion_segments_s(:)'; segR=p1.motion_profile_mrad_s(:)';
    profNames={'ramp_0p2','ramp_0p5','ramp_1p0_tri'};

    % 预计算三种连续斜坡的精确物理频差轨迹（四舍五入至 0.25 mHz 精确 expm 核）
    tVec=(0:nf-1)'/1700;
    splitTrajs=zeros(nf,3);
    splitTrajs(:,1)=round((47.5+0.2*tVec)*4)/4; % 47.5 -> 52.3 mHz (+0.2 mHz/s)
    f05=45.0+0.5*max(0,min(20,tVec-2));
    splitTrajs(:,2)=round(f05*4)/4;
    fTri=45.0+1.0*max(0,min(10,tVec-2))-1.0*max(0,min(10,tVec-12));
    splitTrajs(:,3)=round(fTri*4)/4;

    jobs={};
    for pIdx=1:3
        spGridIdx=round((splitTrajs(:,pIdx)-45.0)*4)+1;
        assert(all(spGridIdx>=1 & spGridIdx<=numel(grid41)));
        for beta=angles
            for pol=pols
                vIdx=ones(nf,1);
                for k=1:numel(segR)
                    v=segR(k)*pol;
                    vIdx(round(segE(k)*1700)+1:round(segE(k+1)*1700))=find(speeds==v);
                end
                seq=(spGridIdx-1)*3+vIdx;
                jobs{end+1}=struct('profile',profNames{pIdx},'pIdx',pIdx,'angle',beta,'polarity',pol,'seq',seq); %#ok<AGROW>
            end
        end
    end
    nc=numel(jobs); trace=zeros(nf,3,nc); recs=cell(nc,1);
    fprintf('Block 1 (24s continuous thermal ramp): %d trajectories x %d frames, %.1f s.\n',nc,nf,toc(t0));
    parfor (j=1:nc,workers)
        jb=jobs{j}; x0=make_x0(cRef,jb.angle,0);
        [f,st,~,s3,ph2]=run_seq_lcg(c1,bank0,jb.seq,x0,true,@(v,h)dac72_memory(v,h,qM7,taps));
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        recs{j}=struct('profile',jb.profile,'angle',jb.angle,'polarity',jb.polarity, ...
            'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
    end
    % 下采样保存物理频差剖面(每 17 帧=10 ms 存一点，或直接存每帧整数 4*f_mHz)供 Python 精确核对
    profMeta=struct();
    for pIdx=1:3
        profMeta.(profNames{pIdx})=round(splitTrajs(1:17:end,pIdx)*4)/4;
    end
    save_block(folder,'timing75_b1_ramp',trace,struct('block',1,'frames',nf,'seed',seed1, ...
        'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'profiles_10ms_mHz',profMeta,'rows',[recs{:}]));
    fprintf('Block 1 complete %.1f s.\n',toc(t0));
end

% ==================== Block 2: 共模热频漂 df0 (+50/+200 mHz) + 连续斜坡 ====================
if ismember(2,blocks)
    p1b=proto.pillar1b_common_mode_drift;
    nf=p1b.frames; seed2=reshape(p1b.seed,1,[]);
    c2=base_cfg(cRef,nf,seed2,20e-6);
    angles=p1b.angles_deg(:)'; pols=p1b.polarities(:)';
    df0List=p1b.common_mode_df0_mHz(:)';
    segE=p1b.motion_segments_s(:)'; segR=p1b.motion_profile_mrad_s(:)';
    grid25=45.0:0.25:51.0; % 25 档 (45..51 mHz)

    % 并行构建 +50 mHz 与 +200 mHz 两个共模频漂核库
    df0Banks=cell(3,1);
    df0Banks{1}=bank0(1:numel(grid25)*3);
    for di=2:3
        dfHz=df0List(di)/1000;
        bCell=cell(numel(grid25)*3,1);
        fprintf('Building df0=%+.0f mHz exact kernel bank (%d kernels)...\n',df0List(di),numel(grid25)*3);
        for idx=1:numel(grid25)*3
            si=floor((idx-1)/3)+1;
            vi=mod(idx-1,3)+1;
            bCell{idx}=build_kernel_df0(project,cRef,off16,grid25(si)/1000,speeds(vi),dfHz);
        end
        df0Banks{di}=[bCell{:}];
        clear bCell
    end
    fprintf('Common-mode kernel banks ready: %.1f s.\n',toc(t0));

    tVec=(0:nf-1)'/1700;
    spRamp=round((45.0+0.5*tVec)*4)/4; % 45.0 -> 51.0 mHz (+0.5 mHz/s over 12s)
    spGridIdx=min(numel(grid25),round((spRamp-45.0)*4)+1);

    jobs={};
    for di=1:3
        for beta=angles
            for pol=pols
                vIdx=ones(nf,1);
                for k=1:numel(segR)
                    v=segR(k)*pol;
                    vIdx(round(segE(k)*1700)+1:round(segE(k+1)*1700))=find(speeds==v);
                end
                seq=(spGridIdx-1)*3+vIdx;
                jobs{end+1}=struct('di',di,'df0_mHz',df0List(di),'angle',beta,'polarity',pol,'seq',seq); %#ok<AGROW>
            end
        end
    end
    nc=numel(jobs); trace=zeros(nf,3,nc); recs=cell(nc,1);
    fprintf('Block 2 (common-mode df0 + ramp): %d trajectories x %d frames, %.1f s.\n',nc,nf,toc(t0));
    for di=1:3
        bCur=df0Banks{di};
        subIdx=find(cellfun(@(z)z.di==di,jobs));
        subTrace=zeros(nf,3,numel(subIdx));
        subRecs=cell(numel(subIdx),1);
        parfor (k=1:numel(subIdx),workers)
            jb=jobs{subIdx(k)}; x0=make_x0(cRef,jb.angle,0);
            [f,st,~,s3,ph2]=run_seq_lcg(c2,bCur,jb.seq,x0,true,@(v,h)dac72_memory(v,h,qM7,taps));
            valid=all(f(:,[5:8 10])==1,2);
            subTrace(:,:,k)=[f(:,4) s3 ph2];
            subRecs{k}=struct('df0_mHz',jb.df0_mHz,'angle',jb.angle,'polarity',jb.polarity, ...
                'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
        end
        for k=1:numel(subIdx)
            trace(:,:,subIdx(k))=subTrace(:,:,k);
            recs{subIdx(k)}=subRecs{k};
        end
    end
    clear df0Banks
    save_block(folder,'timing75_b2_commondrift',trace,struct('block',2,'frames',nf,'seed',seed2, ...
        'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'split_10ms_mHz',spRamp(1:17:end),'rows',[recs{:}]));
    fprintf('Block 2 complete %.1f s.\n',toc(t0));
end

% ==================== Block 3: 9.375° & 54.375° 双盲角残差成因拆解 ====================
if ismember(3,blocks)
    p2=proto.pillar2_9p375_attribution;
    nf=p2.frames; seed3=reshape(p2.seed,1,[]);
    cN=base_cfg(cRef,nf,seed3,20e-6);
    cZ=base_cfg(cRef,nf,seed3,0);
    angles=p2.angles_deg(:)'; pols=p2.polarities(:)';
    models=string(p2.models(:)');
    segE=[0 2.5 5.0 7.5 10.0 12.0]; segR=[0 .01 0 -.01 0];
    sp50Idx=round((50.0-45.0)*4)+1; % index 21 in grid41 -> 50.0 mHz

    jobs={};
    for beta=angles
        for mname=models
            for pol=pols
                vIdx=ones(nf,1);
                for k=1:numel(segR)
                    v=segR(k)*pol;
                    vIdx(round(segE(k)*1700)+1:round(segE(k+1)*1700))=find(speeds==v);
                end
                seq=(sp50Idx-1)*3+vIdx;
                jobs{end+1}=struct('angle',beta,'model',char(mname),'polarity',pol,'seq',seq); %#ok<AGROW>
            end
        end
    end
    nc=numel(jobs); trace=zeros(nf,3,nc); recs=cell(nc,1);
    fprintf('Block 3 (9.375/54.375 residual dissection): %d trajectories, %.1f s.\n',nc,toc(t0));
    parfor (j=1:nc,workers)
        jb=jobs{j}; x0=make_x0(cRef,jb.angle,0);
        if strcmp(jb.model,'ideal_cont_noiseless')
            [f,st,~,s3,ph2]=run_seq_lcg(cZ,bank0,jb.seq,x0,false,@(v,h)ideal_cont_dac(v,h));
            clips=[st.adc_clip_ticks st.dac_clip_ticks 0];
        elseif strcmp(jb.model,'m0_static_rc_20uV')
            [f,st,~,s3,ph2]=run_seq_lcg(cN,bank0,jb.seq,x0,true,@(v,h)dac71_def12_q12(v,h,qM0));
            clips=[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples];
        else
            [f,st,~,s3,ph2]=run_seq_lcg(cN,bank0,jb.seq,x0,true,@(v,h)dac72_memory(v,h,qM7,taps));
            clips=[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples];
        end
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        recs{j}=struct('angle',jb.angle,'model',jb.model,'polarity',jb.polarity, ...
            'valid',nnz(valid),'clips',clips);
    end
    save_block(folder,'timing75_b3_blind_attrib',trace,struct('block',3,'frames',nf,'seed',seed3, ...
        'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'rows',[recs{:}]));
    fprintf('Block 3 complete %.1f s.\n',toc(t0));
end
fprintf('timing75_sweep ALL DONE in %.1f s.\n',toc(t0));
end

function K=build_kernel_df0(project,cRef,offset16,splitHz,speedMrad,df0Hz)
% 构建含共模物理中心频漂 df0Hz 的 26 状态帧转移核，数字载波与解调旋转严格冻结在 6800 Hz
extra=struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',14,'adc_span',2, ...
    'f0',6800+df0Hz,'carrier_hz',6800);
cf=three_mode_split_config('tdm_shared',speedMrad/1000,splitHz,25.3125,0.24,16,extra);
if any(offset16)
    ef=extra; ef.fs=16/cf.Ts; ef.allow_adc_underclock=true;
    fine=three_mode_split_config('tdm_shared',speedMrad/1000,splitHz,25.3125,0.24,16,ef);
    nom=cf.pickoff;
    for ax=1:2
        off=offset16(ax);
        if off>0
            cf.pickoff(ax,:)=nom(ax,:)*fine.As^off;
        elseif off<0
            cf.pickoff(ax,:)=nom(ax,:)/(fine.As^(-off));
        end
    end
end
cf.periodicCarrier=true; cf.logDecimation=1;
K=adc55_frame_kernel(cf);
K.adcDetect=cRef.detect*cRef.timingIQ;
end

function [obs,stats,codes,stokes3,phi2]=run_seq_lcg(c,bank,kernelIndex,x0,useNoise,driveQuantizer)
% 零大数组内存膨胀的向量化逐帧 LCG 变核闭环执行器（与 adc55_stream + adc55_fast_run 逐拍零误差）
nf=numel(kernelIndex);
obs=zeros(nf,10); stokes3=zeros(nf,1); phi2=zeros(nf,1); codes=struct();
adcClips=0; dacClips=0; driveState=[];
valid=(c.validStart-c.senseStart+1):(c.validEnd-c.senseStart);
nVal=numel(valid);
noise=c.p.adc_noise_rms;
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
    ii75=iq(1)^2+iq(2)^2; qq75=iq(3)^2+iq(4)^2;
    phi2(j)=atan2(2*(iq(1)*iq(3)+iq(2)*iq(4)),ii75-qq75);
    cleanIQ=c.detect*(2/c.n)*reshape(clean(valid,:)'*K.sense,[],1);
    [az,usable,energy]=local_az(iq,c); usable=usable && ~any(clip);
    [maz,mok]=local_az(K.motion*s,c); [caz,cok]=local_az(cleanIQ,c);
    accept=usable && ~lost;
    if accept
        I=iq(1:2); Q=iq(3:4); phi=phi2(j)/2;
        R=[cos(phi) -sin(phi);sin(phi) cos(phi)]; principal=[I Q]*R;
        e=principal(:,1)/max(norm(principal(:,1)),1e-9);
        fs=-(c.gamma+c.agc*(1-sqrt(energy)))*e; fc=-c.quad*principal(:,2);
        f=c.forceScale*[fc fs]*R'; cmd=c.drive*f(:);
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
        ap=bitand(ap*ac,mask32);
        bp=bitand(bp*ac+bc,mask32);
    end
    bc=bitand(bc*(ac+uint64(1)),mask32);
    ac=bitand(ac*ac,mask32);
    n=bitshift(n,-1);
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

function [u,st]=ideal_cont_dac(raw,st)
u=raw; if isempty(st), st=struct('clipped_samples',0); end
end

function save_block(folder,name,trace,meta)
prefix=fullfile(folder,name);
fid=fopen([prefix '.bin'],'w','ieee-le'); assert(fid>=0);
c1=onCleanup(@()fclose(fid));
assert(fwrite(fid,trace,'double')==numel(trace)); clear c1
tmp=tempname(folder); fid=fopen(tmp,'w','n','UTF-8'); assert(fid>=0);
c2=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(meta)); clear c2
[ok,msg]=movefile(tmp,[prefix '.json'],'f'); assert(ok,msg);
end

function qcfg=make_qcfg(c,K0,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue,fullM7)
qcfg=struct('step',2^-12,'project',(2/c.n)*K0.drive', ...
    'delta_true',p4True,'dhat_q12',dhatQ12,'cal_en',true,'dyn_en',true,'glitch_cal_en',fullM7, ...
    'gamma_rise_q12',round(gRh*4096),'gamma_fall_q12',round(gFh*4096), ...
    'ginv_rise_q12',round((gRh./(1-gRh))*4096),'ginv_fall_q12',round((gFh./(1-gFh))*4096), ...
    'glitch_q12',round((glVTrue.*(1+glErr)/(2^-12))*4096), ...
    'phys_settling_en',true,'phys_glitch_en',fullM7,'phys_leakage_en',fullM7, ...
    'tau_rise_s',tauR,'tau_fall_s',tauF,'major_carry_glitch_V',glVTrue, ...
    'dc_offset_V',dcVTrue*double(fullM7),'bleed_ratio',blRTrue*double(fullM7), ...
    'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);
if ~fullM7, qcfg.glitch_q12=[0 0]; end
end
