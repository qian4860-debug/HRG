function timing72_sweep(project,folder,workers,panels)
% 第72号完整12 s阶跃归因。继承第71号机电核、标定和回放，不使用方向真值调整数字补偿。
% panels=1为原四角三种子，2为新角和新种子。每一臂保留逐帧四倍角及原始计数。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
    panels (1,:) double {mustBeMember(panels,[1 2])}=[1 2]
end
research=fullfile(project,'research');
prior=fullfile(research,'dac_dyn_rtl_20261207');addpath(prior,'-end');
proto=jsondecode(fileread(fullfile(folder,'timing72_protocol.json')));
for panel=panels
    run_panel(project,folder,workers,panel,proto,prior)
end
end

function run_panel(project,folder,workers,panel,proto,prior)
t0=tic;
research=fullfile(project,'research');
addpath(fullfile(research,'dac_inl_cal_20261207'), ...
        fullfile(research,'zero_angle_attribution_20261201'), ...
        fullfile(research,'bp_nsd_drive_20261203'), ...
        fullfile(research,'adc_robustness_20261123'), ...
        fullfile(research,'matched_direction_windows_20261130'),'-end');

prot71=jsondecode(fileread(fullfile(prior,'timing71_protocol.json')));
prot70=jsondecode(fileread(fullfile(research,'dac_inl_cal_20261207','timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));

tr=prot71.transient_recovery;
nf=tr.frames; % 20,400帧 = 12 s
s12=s65;s12.frames=nf;
angles=tr.angles_deg(:)';
seeds=prot71.panel.seeds;
modes=proto.arms;
if panel==2
    angles=proto.holdout_angles_deg(:)';seeds=proto.holdout_seed(:)';modes=proto.holdout_arms;
end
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


bench=dac72_probe(pm,Ts,cRef.n,proto.bench_seed);
write_json(fullfile(folder,sprintf('timing72_probe%d.json',panel)),bench);
fprintf('Panel %d setup: %.1fs.\n',panel,toc(t0));
for mi=1:numel(modes)
    mName=modes{mi}; mask=str2double(mName(2)); seq=kNom;
    if endsWith(mName,'_heat'),seq=kTherm;end
    % 因子1同时开关物理毛刺和原有毛刺补偿。因子2和4独立开关直流和上帧残留。
    q=make_tr_qcfg(cRef,kBanks{1}(1),p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue);
    q.phys_glitch_en=logical(bitget(mask,1));q.glitch_cal_en=q.phys_glitch_en;
    q.dc_offset_V=q.dc_offset_V*bitget(mask,2);q.bleed_ratio=q.bleed_ratio*bitget(mask,3);
    taps=bench.tap_q24;
    if endsWith(mName,'_reverse'),taps=-taps;end
    if endsWith(mName,'_perturb')
        taps=round(2^24*((bench.amplitude.*[1.1 .9]).*exp(-((0:cRef.n-1)'*Ts)./(bench.tau_s.*[.9 1.1]))));
    end
    useFix=contains(mName,'fix') || contains(mName,'reverse');
    nCases=numel(angles)*nSeeds; recs=cell(nCases,1);phases=zeros(nf,nCases);
    parfor (ci=1:nCases,workers)
        si=1+floor((ci-1)/numel(angles));ai=1+mod(ci-1,numel(angles));
        c=cBases{ai};K=kBanks{ai};
        c.p.dac_bits=12;c.dacStep=2^-12;
        c.p.adc_bits=16;c.adcStep=2/2^16;c.adcMin=-1;c.adcMax=1-c.adcStep;
        c.p.adc_noise_rms=20e-6;c.p.adc_dither_lsb_rms=0;
        if useFix
            quant=@(v,h)dac72_memory(v,h,q,taps);
        else
            quant=@(v,h)dac71_def12_q12(v,h,q,false);
        end
        [f,st]=adc55_fast_run(c,K,streams{si},false,seq,false,quant);
        valid=all(f(:,[5:8 10])==1,2);phases(:,ci)=f(:,4);
        angle=split_bias_angle(f(:,4),f(:,9),1/1700,c.splitCalibration,.05);
        [rates,ready]=timing59_rates(f(:,1),angle,valid,1/1700,s65.windows_s(:)');
        [~,dir]=timing62_release(rates,ready,cal62.D(:)',cal62.Z);
        % 三态逐帧保存为字符，0为负向、1为待确认、2为正向。另存分段统计供独立解算对拍。
        d=dir(:,2); assert(numel(d)==nf && all(isfinite(f(:,4))));
        recs{ci}=struct('beta',angles(ai),'seed',seeds(si,:),'valid',nnz(valid), ...
            'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples], ...
            'carrier_uV',1e6*sqrt(st.drive_quantizer.carrier_sum_sq_V2/(2*nf)), ...
            'direction',char(49+d(:)'),'segments',score_segments(d,segs,200));
    end
    prefix=fullfile(folder,sprintf('timing72_p%d_%s',panel,mName));
    data=struct('mode',mName,'panel',panel,'B',cRef.B,'weights',cRef.splitCalibration(:,2), ...
        'D',cal62.D,'Z',cal62.Z,'rows',[recs{:}]);
    fid=fopen([prefix '.bin'],'w','ieee-le');assert(fid>=0);g=onCleanup(@()fclose(fid));
    assert(fwrite(fid,phases,'double')==numel(phases));clear g
    write_json([prefix '.json'],data);
    fprintf('Panel %d %s: %d records, %.1f s.\n',panel,mName,nCases,toc(t0));
end
end

function write_json(path,data)
% 先写临时文件，全部关闭后再替换，避免将部分结果带入复算。
tmp=tempname(fileparts(path));fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(data));clear guard
[ok,msg]=movefile(tmp,path,'f');assert(ok,msg);
end

function qcfg=make_tr_qcfg(c,K0,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue)
z4096=zeros(4096,2);
qcfg=struct('step',2^-12,'project',(2/c.n)*K0.drive', ...
    'delta_true',z4096,'dhat_q12',z4096,'cal_en',false,'dyn_en',false,'glitch_cal_en',false, ...
    'gamma_rise_q12',[0 0],'gamma_fall_q12',[0 0],'ginv_rise_q12',[0 0],'ginv_fall_q12',[0 0], ...
    'glitch_q12',[0 0],'phys_settling_en',false,'phys_glitch_en',false,'phys_leakage_en',false, ...
    'tau_rise_s',tauR,'tau_fall_s',tauF,'major_carry_glitch_V',glVTrue, ...
    'dc_offset_V',dcVTrue,'bleed_ratio',blRTrue,'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);
    qcfg.delta_true=p4True;qcfg.dhat_q12=dhatQ12;qcfg.cal_en=true;
    qcfg.dyn_en=true;qcfg.glitch_cal_en=true;
    qcfg.gamma_rise_q12=round(gRh*4096);qcfg.gamma_fall_q12=round(gFh*4096);
    qcfg.ginv_rise_q12=round((gRh./(1-gRh))*4096);qcfg.ginv_fall_q12=round((gFh./(1-gFh))*4096);
    qcfg.glitch_q12=round((glVTrue.*(1+glErr)/(2^-12))*4096);
    qcfg.phys_settling_en=true;qcfg.phys_glitch_en=true;qcfg.phys_leakage_en=true;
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
