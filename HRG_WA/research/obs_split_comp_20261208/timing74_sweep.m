function timing74_sweep(project,folder,workers,blocks)
% 第74号全矩阵闭环扫描：
%   Block 0: 独立静止2D标定（12角 x 3频差[44,50,56] x 3初载波相位 = 108条 x 4s），零接触测试角/种子。
%   Block 1..6: 主12s矩阵（复现4x3 + 盲角反例3x1[含新盲角54.375°] + 留出2x2 = 171条 x 12s），
%               同步记录三通道 [az4, S3, phi2]，并与第73号重合轨迹逐字节对齐。
%   Block 7: 静止残差正交归因（4初载波相位扫描 + 60s完整周期 + 阶跃时刻5s/8s移位 + 理想/m0/m7消融）。
%   Block 8: 低速保真升级压测（运动中t=3.5s并发频差阶跃镜像 + 10.50°跨盲角多速率镜像）。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
    blocks (1,:) double {mustBeInteger,mustBeInRange(blocks,0,8)}=0:8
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
    fullfile(research,'matched_direction_windows_20261130'),'-end');

proto=jsondecode(fileread(fullfile(folder,'timing74_protocol.json')));
prot71=jsondecode(fileread(fullfile(prior71,'timing71_protocol.json')));
prot70=jsondecode(fileread(fullfile(research,'dac_inl_cal_20261207','timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));
bench72=jsondecode(fileread(fullfile(mem72,'timing72_probe1.json')));

% 严格复用第71/72/73号冻结的 P4 0.25 uV 静态标定表、Q12 D-EF12 参数与跨帧末码响应表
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

s12=s65; s12.frames=proto.frames_12s;
calSeed=reshape(proto.calibration.seed,1,[]);
[cRef,K0]=timing65_setup(project,s12,25.3125,.05,0,calSeed);
Ts=cRef.Ts;
pm=prot71.physical_dac_model;
tauR=pm.tau_rise_ns(:)'*1e-9; tauF=pm.tau_fall_ns(:)'*1e-9;
gRTrue=(tauR/Ts).*(1-exp(-Ts./tauR)); gFTrue=(tauF/Ts).*(1-exp(-Ts./tauF));
glVTrue=pm.major_carry_glitch_uV_per_step64(:)'*1e-6;
dcVTrue=pm.dc_pedestal_offset_uV(:)'*1e-6; blRTrue=pm.prev_frame_bleed_ratio(:)';
eNom=prot71.dynamic_bench_calibration.step_cal_errors_pct.nominal(:)'/100;
glErr=prot71.dynamic_bench_calibration.glitch_cal_error_pct(:)'/100;
gRh=gRTrue.*(1+eNom(1:2)); gFh=gFTrue.*(1+eNom(3:4));

qM7=make_qcfg(cRef,K0,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue,true);
qM0=make_qcfg(cRef,K0,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue,false);
taps=bench72.tap_q24;

% 构建全矩阵所需的机电帧转移核库（按频差与速率查表复用）
% 核编号约定：
%   1..9:   freqs=[50 45 55] x speeds=[0 +0.01 -0.01]
%   10..11: freqs=[44 56] x speed=0
%   12..19: freqs=[50 55] x speeds=[+0.1 -0.1 +0.5 -0.5]
freqs=[50 45 55 44 56]; speeds=[0 .01 -.01];
bank=K0;
for i=1:5
    for j=1:3
        if (i==1 && j==1) || (i>3 && j>1), continue; end
        cf=timing56_config(project,16,25.3125,speeds(j),s65.offset_16(:)',calSeed,freqs(i)/1000);
        K=adc55_frame_kernel(cf); K.adcDetect=cRef.detect*cRef.timingIQ;
        if i<=3, ix=3*(i-1)+j; else, ix=6+i; end
        bank(ix)=K;
    end
end
if any(blocks==8)
    extraFreqs=[50 55]; extraSpeeds=[.1 -.1 .5 -.5];
    ix=11;
    for i=1:2
        for j=1:4
            ix=ix+1;
            cf=timing56_config(project,16,25.3125,extraSpeeds(j),s65.offset_16(:)',calSeed,extraFreqs(i)/1000);
            K=adc55_frame_kernel(cf); K.adcDetect=cRef.detect*cRef.timingIQ;
            bank(ix)=K;
        end
    end
end
fprintf('Kernel bank ready (%d kernels): %.1f s.\n',numel(bank),toc(t0));

% ==================== Block 0: 独立 2D 静止标定 ====================
if ismember(0,blocks)
    cfg=proto.calibration;
    nf=cfg.frames; seed=reshape(cfg.seed,1,[]);
    c=base_cfg(cRef,nf,seed,20e-6);
    angles=cfg.angles_deg(:)'; levels=cfg.split_mHz(:)'; phi0s=cfg.phi0_rad(:)';
    inputs=[]; starts=[]; seqs=[];
    idMap=[10 1 11]; % 44->10, 50->1, 56->11
    for beta=angles
        for split=levels
            for phi0=phi0s
                x0=make_x0(cRef,beta,phi0);
                seq=ones(nf,1)*idMap(levels==split);
                inputs(end+1,:)=[beta split phi0]; starts(:,end+1)=x0; seqs(:,end+1)=seq; %#ok<AGROW>
            end
        end
    end
    stream=adc55_stream(c); nc=size(inputs,1);
    records=cell(nc,1); trace=zeros(nf,3,nc);
    fprintf('Block 0 (calibration): %d records x %d frames, %.1f s.\n',nc,nf,toc(t0));
    parfor (j=1:nc,workers)
        cc=c; cc.x0=starts(:,j);
        [f,st,~,s3,ph2]=adc55_fast_run(cc,bank,stream,false,seqs(:,j),false,@(v,h)dac72_memory(v,h,qM7,taps));
        assert(isequal(size(f),[nf 10]) && all(isfinite(s3)) && all(isfinite(ph2)));
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        records{j}=struct('angle',inputs(j,1),'split',inputs(j,2),'phi0_rad',inputs(j,3), ...
            'polarity',0,'valid',nnz(valid), ...
            'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
    end
    clear stream
    save_block(folder,'timing74_b0',trace,struct('block',0,'panel',0,'seed_index',1,'seed',seed, ...
        'frames',nf,'B',c.B,'weights',c.splitCalibration(:,2),'D',cal62.D,'Z',cal62.Z,'rows',[records{:}]));
    fprintf('Block 0 complete %.1f s.\n',toc(t0));
end

% ==================== Blocks 1..6: 主 12 s 矩阵 ====================
panels=proto.pillar2_main_panels.panels;
for block=1:6
    if ~ismember(block,blocks), continue; end
    panel=1+(block>3)+(block>4);
    si=block-[0 3 4]*double((1:3)'==panel);
    pcfg=panels(panel); angles=pcfg.angles_deg(:)';
    seeds=reshape(pcfg.seeds,[],3); seed=seeds(si,:);
    nf=proto.frames_12s;
    levels=proto.pillar2_main_panels.split_after_mHz(:)';
    pols=proto.pillar2_main_panels.polarities(:)';
    c=base_cfg(cRef,nf,seed,20e-6);
    inputs=[]; starts=[]; seqs=[];
    stepFrame=round(proto.pillar2_main_panels.split_step_s*1700);
    segEdges=proto.pillar2_main_panels.motion_segments_s(:)';
    segRate=proto.pillar2_main_panels.motion_profile_mrad_s(:)';
    for beta=angles
        base=timing56_config(project,16,beta,0,s65.offset_16(:)',seed,.05);
        for split=levels
            for pol=pols
                seq=ones(nf,1);
                for k=1:numel(segRate)
                    v=segRate(k)*pol;
                    seq(round(segEdges(k)*1700)+1:round(segEdges(k+1)*1700))=find(speeds==v);
                end
                seq(stepFrame+1:end)=seq(stepFrame+1:end)+3*(find(freqs(1:3)==split)-1);
                inputs(end+1,:)=[beta split pol]; starts(:,end+1)=base.x0; seqs(:,end+1)=seq; %#ok<AGROW>
            end
        end
    end
    stream=adc55_stream(c); nc=size(inputs,1);
    records=cell(nc,1); trace=zeros(nf,3,nc);
    fprintf('Block %d (panel %d seed %d): %d records, %.1f s.\n',block,panel,si,nc,toc(t0));
    parfor (j=1:nc,workers)
        cc=c; cc.x0=starts(:,j);
        [f,st,~,s3,ph2]=adc55_fast_run(cc,bank,stream,false,seqs(:,j),false,@(v,h)dac72_memory(v,h,qM7,taps));
        assert(isequal(size(f),[nf 10]) && all(isfinite(s3)) && all(isfinite(ph2)));
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        records{j}=struct('angle',inputs(j,1),'split',inputs(j,2),'polarity',inputs(j,3), ...
            'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
    end
    clear stream
    save_block(folder,sprintf('timing74_b%d',block),trace,struct('block',block,'panel',panel, ...
        'seed_index',si,'seed',seed,'frames',nf,'B',c.B,'weights',c.splitCalibration(:,2), ...
        'D',cal62.D,'Z',cal62.Z,'rows',[records{:}]));
    fprintf('Block %d complete %.1f s.\n',block,toc(t0));
end

% ==================== Block 7: 静止残差五因子正交归因 ====================
if ismember(7,blocks)
    p1=proto.pillar1_attribution;
    % 7a/7c/7d 共用 12s (20400帧) 与统一种子
    nf=proto.frames_12s;
    seed7=reshape(p1.phi0_sweep.seed,1,[]);
    cN=base_cfg(cRef,nf,seed7,20e-6);
    cZ=base_cfg(cRef,nf,seed7,0);
    stream7=adc55_stream(cN);
    jobs={};
    % 7a: 4角 x 4初载波相位 (m7_fix, 50mHz)
    for beta=p1.phi0_sweep.angles_deg(:)'
        for phi0=p1.phi0_sweep.phi0_rad(:)'
            jobs{end+1}=struct('group','phi0_sweep','model','m7_fix_20uV','angle',beta, ...
                'phi0_rad',phi0,'split',50,'step_s',5.0); %#ok<AGROW>
        end
    end
    % 7c: 阶跃时刻移位 (5s vs 8s) x (50 vs 55)
    for beta=p1.step_time_shift.angles_deg(:)'
        for ts=p1.step_time_shift.step_times_s(:)'
            for sp=p1.step_time_shift.split_after_mHz(:)'
                jobs{end+1}=struct('group','step_shift','model','m7_fix_20uV','angle',beta, ...
                    'phi0_rad',0.0,'split',sp,'step_s',ts); %#ok<AGROW>
            end
        end
    end
    % 7d: 驱动历史与模拟硬件消融 (ideal_cont_noiseless / m0_static_rc_20uV / m7_fix_20uV)
    for beta=p1.dac_history_ablation.angles_deg(:)'
        for mname=string(p1.dac_history_ablation.models(:)')
            jobs{end+1}=struct('group','dac_ablation','model',char(mname),'angle',beta, ...
                'phi0_rad',0.0,'split',50,'step_s',5.0); %#ok<AGROW>
        end
    end
    nc=numel(jobs); trace=zeros(nf,3,nc); records=cell(nc,1);
    fprintf('Block 7 (12s attribution): %d records, %.1f s.\n',nc,toc(t0));
    parfor (j=1:nc,workers)
        jb=jobs{j};
        seq=ones(nf,1);
        if jb.split==55
            stf=round(jb.step_s*1700);
            seq(stf+1:end)=7; % freqs(3)=55, speed=0 -> ix=3*(3-1)+1=7
        end
        if strcmp(jb.model,'ideal_cont_noiseless')
            cc=cZ; cc.x0=make_x0(cRef,jb.angle,jb.phi0_rad);
            [f,st,~,s3,ph2]=adc55_fast_run(cc,bank,[],false,seq,false,@(v,h)ideal_cont_dac(v,h));
            clipVec=[st.adc_clip_ticks st.dac_clip_ticks 0];
        elseif strcmp(jb.model,'m0_static_rc_20uV')
            cc=cN; cc.x0=make_x0(cRef,jb.angle,jb.phi0_rad);
            [f,st,~,s3,ph2]=adc55_fast_run(cc,bank,stream7,false,seq,false,@(v,h)dac71_def12_q12(v,h,qM0));
            clipVec=[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples];
        else
            cc=cN; cc.x0=make_x0(cRef,jb.angle,jb.phi0_rad);
            [f,st,~,s3,ph2]=adc55_fast_run(cc,bank,stream7,false,seq,false,@(v,h)dac72_memory(v,h,qM7,taps));
            clipVec=[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples];
        end
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        records{j}=struct('group',jb.group,'model',jb.model,'angle',jb.angle, ...
            'phi0_rad',jb.phi0_rad,'split',jb.split,'step_s',jb.step_s, ...
            'valid',nnz(valid),'clips',clipVec);
    end
    clear stream7
    save_block(folder,'timing74_b7_attrib',trace,struct('block',7,'frames',nf,'seed',seed7, ...
        'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'rows',[records{:}]));

    % 7b: 60s 完整 2*phi 周期长时对照 (102,000 帧，逐帧 LCG 零内存膨胀且与 adc55_stream 逐拍一致)
    nf60=p1.long60s_cycle.frames;
    seed60=reshape(p1.long60s_cycle.seed,1,[]);
    cN60=base_cfg(cRef,nf60,seed60,20e-6);
    cZ60=base_cfg(cRef,nf60,seed60,0);
    % 先在 3 帧短窗上自检逐帧 LCG 与 adc55_stream 逐拍零误差
    cChk=base_cfg(cRef,3,seed60,20e-6);
    stChk=adc55_stream(cChk);
    [fRef,~,~,s3Ref,phRef]=adc55_fast_run(cChk,bank,stChk,false,ones(3,1),false,@(v,h)dac72_memory(v,h,qM7,taps));
    [fOn,~,~,s3On,phOn]=run_long_lcg(cChk,bank(1),cChk.x0,true,@(v,h)dac72_memory(v,h,qM7,taps));
    assert(max(abs(fRef(:,4)-fOn(:,4)))==0 && max(abs(s3Ref-s3On))==0 && max(abs(phRef-phOn))==0, ...
        '逐帧 LCG 与 adc55_stream 对拍失败');
    clear stChk
    jobs60={};
    for beta=p1.long60s_cycle.angles_deg(:)'
        for mname=string(p1.long60s_cycle.models(:)')
            jobs60{end+1}=struct('angle',beta,'model',char(mname)); %#ok<AGROW>
        end
    end
    nc60=numel(jobs60); trace60=zeros(nf60,3,nc60); rec60=cell(nc60,1);
    fprintf('Block 7b (60s full-cycle): %d records x %d frames, %.1f s.\n',nc60,nf60,toc(t0));
    parfor (j=1:nc60,workers)
        jb=jobs60{j}; x0j=make_x0(cRef,jb.angle,0);
        if strcmp(jb.model,'ideal_cont_noiseless')
            [f,st,~,s3,ph2]=run_long_lcg(cZ60,bank(1),x0j,false,@(v,h)ideal_cont_dac(v,h));
            clipVec=[st.adc_clip_ticks st.dac_clip_ticks 0];
        else
            [f,st,~,s3,ph2]=run_long_lcg(cN60,bank(1),x0j,true,@(v,h)dac72_memory(v,h,qM7,taps));
            clipVec=[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples];
        end
        valid=all(f(:,[5:8 10])==1,2);
        trace60(:,:,j)=[f(:,4) s3 ph2];
        rec60{j}=struct('angle',jb.angle,'model',jb.model,'split',50,'valid',nnz(valid),'clips',clipVec);
    end
    save_block(folder,'timing74_b7_long60s',trace60,struct('block',70,'frames',nf60,'seed',seed60, ...
        'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'rows',[rec60{:}]));
    fprintf('Block 7 complete %.1f s.\n',toc(t0));
end

% ==================== Block 8: 低速镜像升级压测 ====================
if ismember(8,blocks)
    p3=proto.pillar3_stress_mirror;
    % 8a: 运动中(t=3.5s)并发频差阶跃镜像压测
    ccfg=p3.concurrent_step; nf=ccfg.frames; seed8a=reshape(ccfg.seed,1,[]);
    c8a=base_cfg(cRef,nf,seed8a,20e-6);
    stream8a=adc55_stream(c8a);
    stepF=round(ccfg.step_s*1700);
    segE=ccfg.motion_segments_s(:)'; segR=ccfg.motion_profile_mrad_s(:)';
    inputs=[]; starts=[]; seqs=[];
    for beta=ccfg.angles_deg(:)'
        x0=make_x0(cRef,beta,0);
        for sp=ccfg.split_after_mHz(:)'
            for pol=ccfg.polarities(:)'
                seq=ones(nf,1);
                for k=1:numel(segR)
                    v=segR(k)*pol;
                    seq(round(segE(k)*1700)+1:round(segE(k+1)*1700))=find(speeds==v);
                end
                seq(stepF+1:end)=seq(stepF+1:end)+3*(find(freqs(1:3)==sp)-1);
                inputs(end+1,:)=[beta sp pol]; starts(:,end+1)=x0; seqs(:,end+1)=seq; %#ok<AGROW>
            end
        end
    end
    nc=size(inputs,1); trace=zeros(nf,3,nc); recs=cell(nc,1);
    fprintf('Block 8a (concurrent step during motion): %d records, %.1f s.\n',nc,toc(t0));
    parfor (j=1:nc,workers)
        cc=c8a; cc.x0=starts(:,j);
        [f,st,~,s3,ph2]=adc55_fast_run(cc,bank,stream8a,false,seqs(:,j),false,@(v,h)dac72_memory(v,h,qM7,taps));
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        recs{j}=struct('angle',inputs(j,1),'split',inputs(j,2),'polarity',inputs(j,3), ...
            'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
    end
    clear stream8a
    save_block(folder,'timing74_b8_concurrent',trace,struct('block',81,'frames',nf,'seed',seed8a, ...
        'step_s',ccfg.step_s,'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'rows',[recs{:}]));

    % 8b: 跨盲角 (10.50 deg 起步穿越 10.60 deg 刚度轴) 多速率镜像压测
    bcfg=p3.cross_blind_angle; nf=bcfg.frames; seed8b=reshape(bcfg.seed,1,[]);
    c8b=base_cfg(cRef,nf,seed8b,20e-6);
    stream8b=adc55_stream(c8b);
    stepF=round(bcfg.step_s*1700);
    x0=make_x0(cRef,bcfg.start_angle_deg,0);
    % 核映射辅助: (freq=50/55, signed_speed) -> bank index
    inputs=[]; seqs=[];
    for rate=bcfg.rates_mrad_s(:)'
        for sp=bcfg.split_after_mHz(:)'
            for pol=bcfg.polarities(:)'
                v=rate*pol;
                k50=speed_to_kernel(50,v);
                kAfter=speed_to_kernel(sp,v);
                seq=ones(nf,1)*k50;
                seq(stepF+1:end)=kAfter;
                inputs(end+1,:)=[rate sp pol]; seqs(:,end+1)=seq; %#ok<AGROW>
            end
        end
    end
    nc=size(inputs,1); trace=zeros(nf,3,nc); recs=cell(nc,1);
    fprintf('Block 8b (cross blind angle 10.50 deg): %d records, %.1f s.\n',nc,toc(t0));
    parfor (j=1:nc,workers)
        cc=c8b; cc.x0=x0;
        [f,st,~,s3,ph2]=adc55_fast_run(cc,bank,stream8b,false,seqs(:,j),false,@(v,h)dac72_memory(v,h,qM7,taps));
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        recs{j}=struct('angle',bcfg.start_angle_deg,'rate_mrad_s',inputs(j,1), ...
            'split',inputs(j,2),'polarity',inputs(j,3), ...
            'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
    end
    clear stream8b
    save_block(folder,'timing74_b8_crossblind',trace,struct('block',82,'frames',nf,'seed',seed8b, ...
        'start_angle_deg',bcfg.start_angle_deg,'step_s',bcfg.step_s,'B',cRef.B, ...
        'D',cal62.D,'Z',cal62.Z,'rows',[recs{:}]));
    fprintf('Block 8 complete %.1f s.\n',toc(t0));
end
fprintf('timing74_sweep ALL DONE in %.1f s.\n',toc(t0));
end

function ix=speed_to_kernel(freq,v)
if abs(v)<1e-12
    ix=1+(freq==55)*6;
elseif abs(v-0.01)<1e-12
    ix=2+(freq==55)*6;
elseif abs(v+0.01)<1e-12
    ix=3+(freq==55)*6;
else
    extra=[.1 -.1 .5 -.5];
    j=find(abs(extra-v)<1e-12,1);
    assert(~isempty(j),'未知测试角速率');
    ix=11+(freq==55)*4+j;
end
end

function c=base_cfg(cRef,nf,seed,noiseRms)
c=cRef; c.duration=nf/1700;
c.p.noise_seed=seed(1); c.p.adc_dither_seeds=seed(2:3)';
c.p.dac_bits=12; c.dacStep=2^-12;
c.p.adc_bits=16; c.adcStep=2/2^16; c.adcMin=-1; c.adcMax=1-c.adcStep;
c.p.adc_noise_rms=noiseRms; c.p.adc_dither_lsb_rms=0;
end

function x0=make_x0(cRef,beta,phi0)
% 按指定物理驻波初角 beta(deg) 与初始载波相位 phi0(rad) 构造归一化初态
th0=deg2rad(2*beta);
q0=[cos(th0);sin(th0)];
x0=zeros(size(cRef.x0));
x0(1:2)=q0*cos(phi0);
x0(3:4)=-q0*sin(phi0);
end

function [u,st]=ideal_cont_dac(raw,st)
% 理想无限位连续驱动对照（零量化、零动态失配、零泄漏）
u=raw;
if isempty(st), st=struct('clipped_samples',0); end
end

function [obs,stats,codes,stokes3,phi2]=run_long_lcg(c,K,x0,useNoise,driveQuantizer)
% 60 s 长时专用的逐帧 LCG 闭环执行器：与 adc55_stream + adc55_fast_run 逐拍零误差，内存 < 2 MB。
nf=round(c.duration*1700);
obs=zeros(nf,10); stokes3=zeros(nf,1); phi2=zeros(nf,1); codes=struct();
adcClips=0; dacClips=0; driveState=[];
connected=c.senseStart+(0:c.validEnd-c.senseStart-1);
nConn=numel(connected);
valid=(c.validStart-c.senseStart+1):(c.validEnd-c.senseStart);
adcDetect=c.detect; if isfield(K,'adcDetect'), adcDetect=K.adcDetect; end
noise=c.p.adc_noise_rms;
% 预计算 LCG 跳步参数（跳过 drive+float 前导 1200 拍与检测后尾 400 拍）
aL=uint64(1664525); bL=uint64(1013904223); mask32=uint64(4294967295);
[aPre,bPre]=lcg_pow(aL,bL,c.senseStart);
[aPost,bPost]=lcg_pow(aL,bL,c.frame-c.validEnd);
s1=uint64(c.p.noise_seed); s2=bitand(uint64(c.p.noise_seed)+uint64(1),mask32);
x=x0; cmd=c.startCommand; seen=false; lost=false; ang=0; last=0;
scaleNoise=sqrt(12)*noise;
buf=zeros(nConn,2);
for j=1:nf
    first=(j-1)*c.frame;
    raw=K.drive*reshape(cmd,2,2)';
    dacClips=dacClips+nnz(any(raw<c.dacMin | raw>c.dacMax,2));
    [u,driveState]=driveQuantizer(raw,driveState);
    s=K.base*x+K.input*reshape(u',[],1);
    clean=reshape(K.cv*s,2,[])';
    analog=clean;
    if useNoise && noise~=0
        s1=bitand(aPre*s1+bPre,mask32);
        s2=bitand(aPre*s2+bPre,mask32);
        for k=1:nConn
            buf(k,1)=double(s1)/4294967296.0-0.5;
            buf(k,2)=double(s2)/4294967296.0-0.5;
            s1=bitand(aL*s1+bL,mask32);
            s2=bitand(aL*s2+bL,mask32);
        end
        s1=bitand(aPost*s1+bPost,mask32);
        s2=bitand(aPost*s2+bPost,mask32);
        analog=analog+scaleNoise*buf;
    end
    input=analog(valid,:);
    clip=any(input<c.adcMin | input>c.adcMax,2);
    adcClips=adcClips+nnz(clip);
    if useNoise
        a=min(c.adcMax,max(c.adcMin,round(input/c.adcStep)*c.adcStep));
    else
        % 理想连续无噪声对照：保留无限位读出以彻底隔离模拟/量化误差
        a=input;
    end
    iq=adcDetect*(2/c.n)*reshape(a'*K.sense,[],1);
    stokes3(j)=2*(iq(1)*iq(4)-iq(2)*iq(3))/max(dot(iq,iq),realmin);
    ii74=iq(1)^2+iq(2)^2; qq74=iq(3)^2+iq(4)^2;
    phi2(j)=atan2(2*(iq(1)*iq(3)+iq(2)*iq(4)),ii74-qq74);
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
ap=uint64(1); bp=uint64(0);
ac=a; bc=b; n=uint64(steps);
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
z4096=zeros(4096,2);
qcfg=struct('step',2^-12,'project',(2/c.n)*K0.drive', ...
    'delta_true',p4True,'dhat_q12',dhatQ12,'cal_en',true,'dyn_en',true,'glitch_cal_en',fullM7, ...
    'gamma_rise_q12',round(gRh*4096),'gamma_fall_q12',round(gFh*4096), ...
    'ginv_rise_q12',round((gRh./(1-gRh))*4096),'ginv_fall_q12',round((gFh./(1-gFh))*4096), ...
    'glitch_q12',round((glVTrue.*(1+glErr)/(2^-12))*4096), ...
    'phys_settling_en',true,'phys_glitch_en',fullM7,'phys_leakage_en',fullM7, ...
    'tau_rise_s',tauR,'tau_fall_s',tauF,'major_carry_glitch_V',glVTrue, ...
    'dc_offset_V',dcVTrue*double(fullM7),'bleed_ratio',blRTrue*double(fullM7), ...
    'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);
if ~fullM7
    qcfg.glitch_q12=[0 0];
end
end
