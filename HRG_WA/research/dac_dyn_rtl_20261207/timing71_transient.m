function timing71_transient(project,folder,workers)
% 第71号瞬态多阶跃与温变恢复实验（承接第69号§5.3）：
%   12 s（20,400帧）连续切换工况：0 -> +0.01 -> 0 -> -0.01 -> 0 mrad/s，
%   跨 4 个初角 x 3 组独立种子 = 12 条轨迹，对比四组模式：
%     1) ideal_ef12           : 理想12位整形DAC对照；
%     2) P4_rc_uncomp         : P4+非对称RC建立未动态补偿（验证瞬态全毁）；
%     3) P4_all_phys_def12    : 全物理叠加DAC + D-EF12 Q12（验证阶跃与回零完全恢复）；
%     4) P4_def12_therm_5mHz  : 全物理叠加DAC + D-EF12 Q12 + t=5.0 s突加未建模+5 mHz热频差阶跃
%                               （如实记账未恢复率与热漂移敏感度，绝不遮掩）。
%   事前冻结恢复判据：从阶跃起算帧起，首次达成连续 200 帧（117.6 ms）正确方向且后续0反向帧。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
end

t0=tic;
research=fullfile(project,'research');
addpath(fullfile(research,'dac_inl_cal_20261207'), ...
        fullfile(research,'zero_angle_attribution_20261201'), ...
        fullfile(research,'bp_nsd_drive_20261203'), ...
        fullfile(research,'adc_robustness_20261123'), ...
        fullfile(research,'matched_direction_windows_20261130'),'-end');

prot71=jsondecode(fileread(fullfile(folder,'timing71_protocol.json')));
prot70=jsondecode(fileread(fullfile(research,'dac_inl_cal_20261207','timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));

tr=prot71.transient_recovery;
nf=tr.frames; % 20,400帧 = 12 s
s12=s65;s12.frames=nf;
angles=tr.angles_deg(:)';
seeds=prot71.panel.seeds;
nSeeds=size(seeds,1);

% 构造0.25 uV P4独立静态标定表与动态标定参数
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

% 为每个初角构建6个物理核：[0, +0.01, -0.01] @ 50 mHz 与 [0, +0.01, -0.01] @ 55 mHz
pm=prot71.physical_dac_model;
kBanks=cell(numel(angles),1);
cBases=cell(numel(angles),1);
for ai=1:numel(angles)
    beta=angles(ai);
    [c0,K0]=timing65_setup(project,s12,beta,0.05,0,seeds(1,:));
    [~,Kp]=timing65_setup(project,s12,beta,0.05,0.01,seeds(1,:));
    [~,Km]=timing65_setup(project,s12,beta,0.05,-0.01,seeds(1,:));
    [~,K0t]=timing65_setup(project,s12,beta,0.05+tr.thermal_split_step_mHz*1e-3,0,seeds(1,:));
    [~,Kpt]=timing65_setup(project,s12,beta,0.05+tr.thermal_split_step_mHz*1e-3,0.01,seeds(1,:));
    [~,Kmt]=timing65_setup(project,s12,beta,0.05+tr.thermal_split_step_mHz*1e-3,-0.01,seeds(1,:));
    cBases{ai}=c0;
    kBanks{ai}=[K0 Kp Km K0t Kpt Kmt];
end

% 预生成12 s噪声流（每种子约65.3M样本）
cRef=cBases{1};
Ts=cRef.Ts;
streams=cell(nSeeds,1);
for si=1:nSeeds
    ct=cRef;ct.p.noise_seed=seeds(si,1);ct.p.adc_dither_seeds=seeds(si,2:3)';
    streams{si}=adc55_stream(ct);
end

% 帧级核索引序列：nominal（全程50 mHz）与 thermal_step（t>=5.0 s切55 mHz，补偿仍用50 mHz）
segs=tr.segments;
kNom=ones(nf,1);
for si=1:numel(segs)
    f0=round(segs(si).start_s*1700)+1;
    f1=min(nf,round(segs(si).end_s*1700));
    if segs(si).truth_mrad_s>0,idxVal=2;elseif segs(si).truth_mrad_s<0,idxVal=3;else,idxVal=1;end
    kNom(f0:f1)=idxVal;
end
kTherm=kNom;
thermStart=round(tr.thermal_step_time_s*1700)+1;
kTherm(thermStart:end)=kTherm(thermStart:end)+3;

tauR=pm.tau_rise_ns(:)'*1e-9;tauF=pm.tau_fall_ns(:)'*1e-9;
gRTrue=(tauR/Ts).*(1-exp(-Ts./tauR));gFTrue=(tauF/Ts).*(1-exp(-Ts./tauF));
glVTrue=pm.major_carry_glitch_uV_per_step64(:)'*1e-6;
dcVTrue=pm.dc_pedestal_offset_uV(:)'*1e-6;blRTrue=pm.prev_frame_bleed_ratio(:)';
eNom=prot71.dynamic_bench_calibration.step_cal_errors_pct.nominal(:)'/100;
glErr=prot71.dynamic_bench_calibration.glitch_cal_error_pct(:)'/100;
gRh=gRTrue.*(1+eNom(1:2));gFh=gFTrue.*(1+eNom(3:4));

modes={'ideal_ef12','P4_rc_uncomp','P4_all_phys_def12','P4_def12_therm_5mHz'};
allModeResults=cell(numel(modes),1);

for mi=1:numel(modes)
    mName=modes{mi};
    kSeq=kNom;
    if strcmp(mName,'P4_def12_therm_5mHz'),kSeq=kTherm;end
    nCases=numel(angles)*nSeeds;
    recs=cell(nCases,1);
    parfor (ci=1:nCases,workers)
        si=1+floor((ci-1)/numel(angles));
        ai=1+mod(ci-1,numel(angles));
        c=cBases{ai};K=kBanks{ai};
        c.p.dac_bits=12;c.dacStep=2^-12;
        c.p.adc_bits=16;c.adcStep=2/2^16;c.adcMin=-1;c.adcMax=1-c.adcStep;
        c.p.adc_noise_rms=20e-6;c.p.adc_dither_lsb_rms=0;
        qcfg=make_tr_qcfg(mName,c,K(1),p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue);
        [f,st]=adc55_fast_run(c,K,streams{si},false,kSeq,false,@(v,h)dac71_def12_q12(v,h,qcfg,false));
        valid=all(f(:,[5:8 10])==1,2);
        dt=1/1700;
        % 补偿始终按名义50 mHz执行，检验t>=5 s未建模+5 mHz热漂移的真实后果
        angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,0.05);
        [rates,ready]=timing59_rates(f(:,1),angle,valid,dt,s65.windows_s(:)');
        [~,dir]=timing62_release(rates,ready,cal62.D(:)',cal62.Z);
        d480=dir(:,2);
        segMetrics=score_segments(d480,segs,tr.hold_consecutive_frames);
        recs{ci}=struct('mode',mName,'beta',angles(ai),'seed_index',si, ...
            'valid_frames',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples], ...
            'segments',segMetrics);
    end
    recArr=[recs{:}];
    allModeResults{mi}=summarize_transient(mName,recArr,segs);
    fprintf('[TRANSIENT] %-22s step+ rec %2d/12 (med %.2fs) | ret0_1 rec %2d/12 (med %.2fs) | step- rec %2d/12 (med %.2fs) | ret0_2 rec %2d/12 (med %.2fs)\n', ...
        mName, ...
        allModeResults{mi}.seg_summary(2).recovered,allModeResults{mi}.seg_summary(2).median_recovery_s, ...
        allModeResults{mi}.seg_summary(3).recovered,allModeResults{mi}.seg_summary(3).median_recovery_s, ...
        allModeResults{mi}.seg_summary(4).recovered,allModeResults{mi}.seg_summary(4).median_recovery_s, ...
        allModeResults{mi}.seg_summary(5).recovered,allModeResults{mi}.seg_summary(5).median_recovery_s);
end

out=struct('duration_s',tr.duration_s,'frames',nf,'hold_consecutive_frames',tr.hold_consecutive_frames, ...
    'thermal_split_step_mHz',tr.thermal_split_step_mHz,'modes',[allModeResults{:}],'elapsed_s',toc(t0));
tmp=[tempname(folder) '.json'];fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(out));clear g
[ok,msg]=movefile(tmp,fullfile(folder,'timing71_transient.json'),'f');assert(ok,msg);
fprintf('timing71_transient complete in %.1f s.\n',toc(t0));
end

function qcfg=make_tr_qcfg(mName,c,K0,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue)
z4096=zeros(4096,2);
qcfg=struct('step',c.dacStep,'project',(2/c.n)*K0.drive', ...
    'delta_true',z4096,'dhat_q12',z4096,'cal_en',false,'dyn_en',false,'glitch_cal_en',false, ...
    'gamma_rise_q12',[0 0],'gamma_fall_q12',[0 0],'ginv_rise_q12',[0 0],'ginv_fall_q12',[0 0], ...
    'glitch_q12',[0 0],'phys_settling_en',false,'phys_glitch_en',false,'phys_leakage_en',false, ...
    'tau_rise_s',tauR,'tau_fall_s',tauF,'major_carry_glitch_V',glVTrue, ...
    'dc_offset_V',dcVTrue,'bleed_ratio',blRTrue,'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);
if strcmp(mName,'P4_rc_uncomp')
    qcfg.delta_true=p4True;qcfg.dhat_q12=dhatQ12;qcfg.cal_en=true;qcfg.phys_settling_en=true;
elseif strcmp(mName,'P4_all_phys_def12') || strcmp(mName,'P4_def12_therm_5mHz')
    qcfg.delta_true=p4True;qcfg.dhat_q12=dhatQ12;qcfg.cal_en=true;
    qcfg.dyn_en=true;qcfg.glitch_cal_en=true;
    qcfg.gamma_rise_q12=round(gRh*4096);qcfg.gamma_fall_q12=round(gFh*4096);
    qcfg.ginv_rise_q12=round((gRh./(1-gRh))*4096);qcfg.ginv_fall_q12=round((gFh./(1-gFh))*4096);
    qcfg.glitch_q12=round((glVTrue.*(1+glErr)/(2^-12))*4096);
    qcfg.phys_settling_en=true;qcfg.phys_glitch_en=true;qcfg.phys_leakage_en=true;
end
end

function out=score_segments(d480,segs,holdN)
% 按冻结口径计算每段阶跃恢复时间（首次达成连续holdN帧正确且之后该段0反向帧）。
out=repmat(struct('name','','recovered',false,'recovery_s',NaN,'wrong_after_rec',0,'tail_hit_pct',0),1,numel(segs));
for si=1:numel(segs)
    f0=round(segs(si).start_s*1700)+1;
    f1=min(numel(d480),round(segs(si).end_s*1700));
    v=d480(f0:f1);
    expDir=segs(si).expected_dir;
    okVec=(v==expDir);
    % 搜索首个连续holdN帧为true的起点
    recIdx=NaN;
    runLen=0;
    for k=1:numel(okVec)
        if okVec(k)
            runLen=runLen+1;
            if runLen>=holdN
                recIdx=k-holdN+1;
                break;
            end
        else
            runLen=0;
        end
    end
    wrongAfter=0;
    if ~isnan(recIdx)
        tailV=v(recIdx:end);
        if expDir==0
            wrongAfter=nnz(tailV~=0);
        else
            wrongAfter=nnz(tailV==-expDir);
        end
    end
    recOk=~isnan(recIdx) && wrongAfter==0;
    tailStart=max(1,numel(v)-1700+1);
    out(si).name=segs(si).name;
    out(si).recovered=recOk;
    out(si).recovery_s= (recIdx-1)/1700;
    out(si).wrong_after_rec=wrongAfter;
    out(si).tail_hit_pct=100*mean(okVec(tailStart:end));
end
end

function sm=summarize_transient(mName,recArr,segs)
nSeg=numel(segs);
ss=repmat(struct('name','','recovered',0,'unrecovered',0,'total',numel(recArr), ...
    'median_recovery_s',NaN,'max_recovery_s',NaN,'mean_tail_hit_pct',0),1,nSeg);
for si=1:nSeg
    rFlags=arrayfun(@(r)r.segments(si).recovered,recArr);
    rTimes=arrayfun(@(r)r.segments(si).recovery_s,recArr);
    tHits=arrayfun(@(r)r.segments(si).tail_hit_pct,recArr);
    ss(si).name=segs(si).name;
    ss(si).recovered=sum(rFlags);
    ss(si).unrecovered=sum(~rFlags);
    ss(si).mean_tail_hit_pct=mean(tHits);
    if any(rFlags)
        ss(si).median_recovery_s=median(rTimes(rFlags));
        ss(si).max_recovery_s=max(rTimes(rFlags));
    end
end
sm=struct('mode',mName,'seg_summary',ss,'runs',recArr);
end
