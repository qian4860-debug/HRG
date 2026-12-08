function timing76_sweep(project,folder,workers,blocks)
% 第76号全矩阵闭环扫描（免总线式纯显式信号传递 + 首因群时延相位率前馈 PRL）：
%   Block 0: 独立标定集（12 均匀角 x 3 频差 {44,50,56} x 4 满秩共模探针 {-200,0,+200,+400 mHz} = 144 条 x 6 s），
%            零接触测试角 {9.375, 19.125, 25.3125, 36.5625}，用于满秩联合分离 2D 速率偏置与双项 2*phi 角度纹波。
%   Block 1: 宽温共模频漂极端跨度 df0 in {-500, 0, +50, +200, +350, +500, +1000} mHz 叠加
%            +0.5 mHz/s 连续频差斜坡 (45->51 mHz)，4 未见角 x 3 极性 = 84 条 x 12 s（+ df0=+500 mHz 无PRL对照 12 条）。
%   Block 2: 双模态同步连续热斜坡（共模 df0: 0->+400 mHz [+20 mHz/s] 与 频差 Δf: ±1.0 mHz/s 双向三角同步演进），
%            4 未见角 x 3 极性 = 12 条 x 24 s (40,800 帧)。
%   Block 3: 固定采样率数字 NCO vs 首因 PRL vs 理想模拟 PLL 机理消融（df0=+200 mHz, 3 角 x 5 方案）。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
    blocks (1,:) double {mustBeInteger,mustBeInRange(blocks,0,3)}=0:3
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

proto=jsondecode(fileread(fullfile(folder,'timing76_protocol.json')));
prot71=jsondecode(fileread(fullfile(prior71,'timing71_protocol.json')));
prot70=jsondecode(fileread(fullfile(research,'dac_inl_cal_20261207','timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));
bench72=jsondecode(fileread(fullfile(mem72,'timing72_probe1.json')));

% 严格沿用第71-75号冻结的 P4 0.25 uV 离线静态标定表 + Q12 D-EF12 + 跨帧末码补偿配置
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

s12=s65; s12.frames=20400;
seed0=reshape(proto.pillar1_prl_and_joint_2phi.block0_independent_calibration.seed,1,[]);
[cRef,Kref]=timing65_setup(project,s12,25.3125,.05,0,seed0);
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

% 首因闭环群时延精确解析提取（零经验拟合：TDM 1200 Ts + 模拟检出群时延 + 模拟驱动重建群时延）
exA=struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',14,'adc_span',2,'f0',6800,'carrier_hz',6800,'fs',800*6800);
exB=exA; exB.f0=6801; exB.carrier_hz=6801; exB.fs=800*6801;
cfA=three_mode_split_config('tdm_shared',0,0.05,25.3125,0.24,16,exA);
cfB=three_mode_split_config('tdm_shared',0,0.05,25.3125,0.24,16,exB);
mDet=cfB.detect/cfA.detect; mDrv=cfB.drive/cfA.drive;
tauDet_Ts=-atan2(mDet(3,1),mDet(1,1))/(2*pi)/cfA.Ts;
tauDrv_Ts=-atan2(mDrv(3,1),mDrv(1,1))/(2*pi)/cfA.Ts;
tauEff_Ts=1200.0+tauDet_Ts+tauDrv_Ts;
kLead=tauEff_Ts/6400.0;
fprintf('First-principles tau_eff = 1200 + %.2f + %.2f = %.2f Ts -> kLead = %.8f (Q16=%d)\n', ...
    tauDet_Ts,tauDrv_Ts,tauEff_Ts,kLead,round(kLead*65536));

% 自检：prl_en=false 时逐拍向量化 LCG 与 adc55_stream + adc55_fast_run 零差
Kchk=build_kernel_df0(cRef,off16,0.05,0,0,6800);
assert(norm(Kchk.advance-Kref.advance,'fro')<1e-12 && norm(Kchk.base-Kref.base,'fro')<1e-12);
cChk=base_cfg(cRef,3,seed0,20e-6);
stChk=adc55_stream(cChk);
[fA,~,~,s3A,phA]=adc55_fast_run(cChk,Kref,stChk,false,ones(3,1),false,@(v,h)dac72_memory(v,h,qM7,taps));
[fB,~,s3B,phB]=run_seq_prl(cChk,Kref,ones(3,1),cChk.x0,true,@(v,h)dac72_memory(v,h,qM7,taps),false,kLead);
assert(max(abs(fA(:,4)-fB(:,4)))==0 && max(abs(s3A-s3B))==0 && max(abs(phA-phB))==0,'向量化LCG自检失败');
clear stChk

speeds=[0 .01 -.01];

% ==================== Block 0: 独立联合标定集 (144 条 x 6 s: 全秩 4 点探针 {-200, 0, +200, +400} mHz) ====================
if ismember(0,blocks)
    b0=proto.pillar1_prl_and_joint_2phi.block0_independent_calibration;
    nf=b0.frames; c0=base_cfg(cRef,nf,reshape(b0.seed,1,[]),20e-6);
    angs=b0.angles_deg(:)'; splits=b0.splits_mHz(:)'; df0s=[-200.0 0.0 200.0 400.0];
    fprintf('Block 0 (Independent PRL Joint Cal): building 12 kernels (df0 in {-200,0,+200,+400} mHz)...\n');
    b0Bank=cell(numel(df0s)*numel(splits),1);
    idx=0;
    for di=1:numel(df0s)
        for si=1:numel(splits)
            idx=idx+1;
            b0Bank{idx}=build_kernel_df0(cRef,off16,splits(si)/1000,0,df0s(di)/1000,6800);
        end
    end
    bankCal=[b0Bank{:}]; clear b0Bank
    jobs={};
    for di=1:numel(df0s)
        for si=1:numel(splits)
            ki=(di-1)*numel(splits)+si;
            for ang=angs
                jobs{end+1}=struct('df0_mHz',df0s(di),'split_mHz',splits(si),'angle',ang,'ki',ki); %#ok<AGROW>
            end
        end
    end
    nc=numel(jobs); trace=zeros(nf,3,nc); recs=cell(nc,1);
    fprintf('Block 0: %d trajectories x %d frames, %.1f s.\n',nc,nf,toc(t0));
    parfor (j=1:nc,workers)
        jb=jobs{j}; x0=make_x0(cRef,jb.angle,0);
        [f,st,s3,ph2]=run_seq_prl(c0,bankCal,repmat(jb.ki,nf,1),x0,true,@(v,h)dac72_memory(v,h,qM7,taps),true,kLead);
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        recs{j}=struct('df0_mHz',jb.df0_mHz,'split_mHz',jb.split_mHz,'angle',jb.angle, ...
            'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
    end
    save_block(folder,'timing76_b0_cal',trace,struct('block',0,'frames',nf,'seed',reshape(b0.seed,1,[]), ...
        'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'tau_det_Ts',tauDet_Ts,'tau_drv_Ts',tauDrv_Ts, ...
        'tau_eff_Ts',tauEff_Ts,'k_lead',kLead,'rows',[recs{:}]));
    fprintf('Block 0 complete %.1f s.\n',toc(t0));
end

% ==================== Block 1: 极端共模频漂跨度 (-500..+1000 mHz) + 0.5 mHz/s 斜坡 ====================
if ismember(1,blocks)
    b1=proto.pillar1_prl_and_joint_2phi.block1_extreme_common_mode_span;
    nf=b1.frames; c1=base_cfg(cRef,nf,reshape(b1.seed,1,[]),20e-6);
    df0List=b1.df0_mHz_list(:)'; angles=b1.angles_deg(:)'; pols=b1.polarities(:)';
    segE=b1.motion_segments_s(:)'; segR=b1.motion_profile_mrad_s(:)';
    grid25=45.0:0.25:51.0;
    tVec=(0:nf-1)'/1700;
    spRamp=round((45.0+0.5*tVec)*4)/4;
    spIdx=round((spRamp-45.0)*4)+1;

    % 按 df0 逐档建核并运行（峰值内存 <150 MB），并在 df0=+500 mHz 额外运行 12 条无 PRL 对照
    totalRuns=numel(df0List)*numel(angles)*numel(pols)+numel(angles)*numel(pols);
    trace=zeros(nf,3,totalRuns); recs=cell(totalRuns,1);
    cursor=0;
    for di=1:numel(df0List)
        df0=df0List(di);
        fprintf('Block 1: building 75 kernels for df0=%+.0f mHz (%.1f s)...\n',df0,toc(t0));
        bCell=cell(numel(grid25)*3,1);
        for ii=1:numel(grid25)*3
            si=floor((ii-1)/3)+1; vi=mod(ii-1,3)+1;
            bCell{ii}=build_kernel_df0(cRef,off16,grid25(si)/1000,speeds(vi),df0/1000,6800);
        end
        curBank=[bCell{:}]; clear bCell
        prlModes=true;
        if abs(df0-500.0)<1e-6, prlModes=[true false]; end
        for prlOn=prlModes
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
            nc=numel(jobs); subTr=zeros(nf,3,nc); subRc=cell(nc,1);
            parfor (j=1:nc,workers)
                jb=jobs{j}; x0=make_x0(cRef,jb.angle,0);
                [f,st,s3,ph2]=run_seq_prl(c1,curBank,jb.seq,x0,true,@(v,h)dac72_memory(v,h,qM7,taps),prlOn,kLead);
                valid=all(f(:,[5:8 10])==1,2);
                subTr(:,:,j)=[f(:,4) s3 ph2];
                subRc{j}=struct('df0_mHz',df0,'prl_en',prlOn,'angle',jb.angle,'polarity',jb.polarity, ...
                    'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
            end
            trace(:,:,cursor+1:cursor+nc)=subTr;
            recs(cursor+1:cursor+nc)=subRc;
            cursor=cursor+nc;
        end
        clear curBank
    end
    assert(cursor==totalRuns);
    save_block(folder,'timing76_b1_span',trace,struct('block',1,'frames',nf,'seed',reshape(b1.seed,1,[]), ...
        'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'k_lead',kLead,'rows',[recs{:}]));
    fprintf('Block 1 complete %.1f s.\n',toc(t0));
end

% ==================== Block 2: 双模态同步连续热斜坡 (24 s, 40,800 帧) ====================
if ismember(2,blocks)
    b2=proto.pillar1_prl_and_joint_2phi.block2_simultaneous_dual_thermal_ramp;
    nf=b2.frames; c2=base_cfg(cRef,nf,reshape(b2.seed,1,[]),20e-6);
    angles=b2.angles_deg(:)'; pols=b2.polarities(:)';
    segE=b2.motion_segments_s(:)'; segR=b2.motion_profile_mrad_s(:)';
    % 41 个沿一维热轨迹同步演进的精确 (df0, split) 节点 (每 0.5 s 一档: df0 0..400 mHz 步长 10 mHz, split 45..55..45 mHz 步长 0.5 mHz)
    tNodes=(0:40)*0.5; % 相对 t=2 s
    df0Nodes=20.0*tNodes; % 0 -> 400 mHz (+20 mHz/s)
    spNodes=45.0+1.0*min(10.0,tNodes)-1.0*max(0.0,tNodes-10.0); % 45 -> 55 -> 45 mHz
    fprintf('Block 2 (Simultaneous Dual Thermal Ramp): building 123 exact trajectory kernels (%.1f s)...\n',toc(t0));
    bCell=cell(numel(tNodes)*3,1);
    for ii=1:numel(tNodes)*3
        ni=floor((ii-1)/3)+1; vi=mod(ii-1,3)+1;
        bCell{ii}=build_kernel_df0(cRef,off16,spNodes(ni)/1000,speeds(vi),df0Nodes(ni)/1000,6800);
    end
    dualBank=[bCell{:}]; clear bCell
    tVec=(0:nf-1)'/1700;
    nodeIdx=min(41,max(1,round(max(0,min(20,tVec-2.0))*2)+1));
    jobs={};
    for ang=angles
        for pol=pols
            vIdx=ones(nf,1);
            for k=1:numel(segR)
                v=segR(k)*pol;
                vIdx(round(segE(k)*1700)+1:round(segE(k+1)*1700))=find(speeds==v);
            end
            jobs{end+1}=struct('angle',ang,'polarity',pol,'seq',(nodeIdx-1)*3+vIdx); %#ok<AGROW>
        end
    end
    nc=numel(jobs); trace=zeros(nf,3,nc); recs=cell(nc,1);
    fprintf('Block 2: %d trajectories x %d frames, %.1f s.\n',nc,nf,toc(t0));
    parfor (j=1:nc,workers)
        jb=jobs{j}; x0=make_x0(cRef,jb.angle,0);
        [f,st,s3,ph2]=run_seq_prl(c2,dualBank,jb.seq,x0,true,@(v,h)dac72_memory(v,h,qM7,taps),true,kLead);
        valid=all(f(:,[5:8 10])==1,2);
        trace(:,:,j)=[f(:,4) s3 ph2];
        recs{j}=struct('angle',jb.angle,'polarity',jb.polarity, ...
            'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
    end
    save_block(folder,'timing76_b2_dualramp',trace,struct('block',2,'frames',nf,'seed',reshape(b2.seed,1,[]), ...
        'B',cRef.B,'D',cal62.D,'Z',cal62.Z,'k_lead',kLead, ...
        'df0_nodes_mHz',df0Nodes,'split_nodes_mHz',spNodes,'rows',[recs{:}]));
    clear dualBank
    fprintf('Block 2 complete %.1f s.\n',toc(t0));
end

% ==================== Block 3: 固定 fs 数字 NCO vs 首因 PRL vs 理想模拟 PLL 机理消融 ====================
if ismember(3,blocks)
    fprintf('Block 3 (NCO vs PRL vs Analog PLL physical ablation, df0=+200 mHz, %.1f s)...\n',toc(t0));
    cal74=jsondecode(fileread(fullfile(research,'obs_split_comp_20261208','timing74_fit.json')));
    wB2=cal74.bias_2d_compact; if size(wB2,1)~=9, wB2=wB2'; end
    K0=build_kernel_df0(cRef,off16,0.05,0,0.0,6800.0);
    K200=build_kernel_df0(cRef,off16,0.05,0,0.2,6800.0);
    [Kpll,cfPll]=build_kernel_df0(cRef,off16,0.05,0,0.2,6800.2);
    Kpll.adcDetect=cfPll.detect*cRef.timingIQ;
    cPll=cRef; cPll.drive=cfPll.drive;
    angs=proto.pillar1_prl_and_joint_2phi.block3_nco_vs_prl_ablation.angles_deg(:)';
    nf=proto.pillar1_prl_and_joint_2phi.block3_nco_vs_prl_ablation.frames;
    ablRows=[];
    for ang=angs
        r0=sim_ablation_case(cRef,K0,ang,nf,'fixed',0,0,wB2);
        rFix=sim_ablation_case(cRef,K200,ang,nf,'fixed',0,0,wB2);
        rNco=sim_ablation_case(cRef,K200,ang,nf,'nco',0.2,0,wB2);
        rFll=sim_ablation_case(cRef,K200,ang,nf,'fll',0,0,wB2);
        rPrl=sim_ablation_case(cRef,K200,ang,nf,'prl_df0',0,-2*pi*0.2*(tauEff_Ts*cRef.Ts),wB2);
        rPll=sim_ablation_case(cPll,Kpll,ang,nf,'fixed',0,0,wB2);
        ablRows=[ablRows; struct('angle',ang,'df0_0_baseline_urad_s',r0, ...
            'fixed_6800_uncomp_urad_s',rFix,'digital_nco_200mHz_fixFs_urad_s',rNco, ...
            'digital_fll_nco_fixFs_urad_s',rFll,'prl_first_principles_urad_s',rPrl, ...
            'ideal_analog_pll_urad_s',rPll)]; %#ok<AGROW>
    end
    tmp=tempname(folder); fid=fopen(tmp,'w','n','UTF-8'); assert(fid>=0);
    c2=onCleanup(@()fclose(fid));
    fprintf(fid,'%s\n',jsonencode(struct('block',3,'df0_mHz',200,'tau_eff_Ts',tauEff_Ts,'rows',ablRows)));
    clear c2; [ok,msg]=movefile(tmp,fullfile(folder,'timing76_b3_ablation.json'),'f'); assert(ok,msg);
    fprintf('Block 3 complete %.1f s.\n',toc(t0));
end
fprintf('timing76_sweep ALL DONE in %.1f s.\n',toc(t0));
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
% 向量化逐拍零差 LCG + 可选首因群时延相位率前馈（PRL: 1 阶位移 IIR alpha=1/64）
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
    ii76=iq(1)^2+iq(2)^2; qq76=iq(3)^2+iq(4)^2;
    phi2(j)=atan2(2*(iq(1)*iq(3)+iq(2)*iq(4)),ii76-qq76);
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

function tailRate=sim_ablation_case(c,K,beta,nf,mode,fNcoHz,fixedLead,wB2)
valid=(c.validStart-c.senseStart+1):(c.validEnd-c.senseStart);
th0=deg2rad(2*beta); x=zeros(size(c.x0)); x(1:2)=[cos(th0);sin(th0)];
cmd=c.startCommand; psi=0; fNco=fNcoHz; prevPh2=0;
tDrv=(0:c.n-1)'*K.Ts; tSns=(c.validStart:c.validEnd-1)'*K.Ts;
az=zeros(nf,1); ph2=zeros(nf,1);
for j=1:nf
    if strcmp(mode,'nco') || strcmp(mode,'fll')
        w=2*pi*(6800+fNco);
        Kd=[cos(psi+w*tDrv),sin(psi+w*tDrv)];
        Ks=[cos(psi+w*tSns),sin(psi+w*tSns)];
    else
        Kd=K.drive; Ks=K.sense; w=2*pi*6800;
    end
    raw=Kd*reshape(cmd,2,2)';
    s=K.base*x+K.input*reshape(raw',[],1);
    clean=reshape(K.cv*s,2,[])'; a=clean(valid,:);
    iq=K.adcDetect*(2/c.n)*reshape(a'*Ks,[],1);
    ii=iq(1)^2+iq(2)^2; qq=iq(3)^2+iq(4)^2;
    ph2(j)=atan2(2*(iq(1)*iq(3)+iq(2)*iq(4)),ii-qq);
    sn=(iq(1)^2+iq(3)^2)-(iq(2)^2+iq(4)^2); sm=2*(iq(1)*iq(2)+iq(3)*iq(4));
    az(j)=atan2(sm,sn); energy=ii+qq;
    I=iq(1:2); Q=iq(3:4); phi=ph2(j)/2;
    R=[cos(phi) -sin(phi);sin(phi) cos(phi)]; pr=[I Q]*R;
    e=pr(:,1)/max(norm(pr(:,1)),1e-9);
    fs=-(c.gamma+c.agc*(1-sqrt(energy)))*e; fc=-c.quad*pr(:,2);
    phiCmd=phi+fixedLead;
    Rc=[cos(phiCmd) -sin(phiCmd);sin(phiCmd) cos(phiCmd)];
    f=c.forceScale*[fc fs]*Rc'; cmd=c.drive*f(:);
    x=K.advance*s;
    if strcmp(mode,'nco') || strcmp(mode,'fll')
        psi=mod(psi+3200*K.Ts*w,2*pi);
        if strcmp(mode,'fll') && j>1
            dph2=atan2(sin(ph2(j)-prevPh2),cos(ph2(j)-prevPh2));
            fNco=fNco+0.05*(-dph2*1700/(4*pi));
        end
    end
    prevPh2=ph2(j);
end
rawAng=-unwrap(az)/(4*c.B);
ca=cos(az); sa=sin(az); cp=cos(ph2); sp=sin(ph2);
X2c=[ones(nf,1) ca sa cos(2*az) sin(2*az) ca.*cp ca.*sp sa.*cp sa.*sp];
b=X2c*wB2(:,2);
angC=rawAng-[0;cumsum(b(1:end-1))/1700];
r=(angC(1701:end)-angC(1:end-1700))*1e6;
tailRate=mean(r(end-1699:end));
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
