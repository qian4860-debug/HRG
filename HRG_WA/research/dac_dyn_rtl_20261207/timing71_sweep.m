function timing71_sweep(project,folder,workers,rtlOnly)
% 第71号主批量闭环仿真入口（10臂 x 72轨迹 = 720条完整4 s闭环 + 50帧RTL黄金向量导出）：
%   验证纯整数Q12动态感知误差反馈调制器（D-EF12）对“36.60 uV非对称RC建立杀手”及
%   “P4 1.0 LSB分段INL + 非对称建立 + 进位毛刺 + 关断泄漏”全物理叠加DAC的抑制能力，
%   并量化独立阶跃标定容差（0.5% / 3% / 10% / 错换负对照）及与1.6 Vpp 16位ADC的协同表现。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
    rtlOnly (1,1) logical=false
end

totalTic=tic;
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

% --- 1. 构造P4真实静态INL与0.25 uV独立全码开环静态标定查表（零陀螺真值接触） ---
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
dhatQ12=round(dhatFloat*4096); % Q12定点静态标定表（4096x2 整数）

if workers>0 && isempty(gcp('nocreate'))
    parpool('Threads',workers);
end

% --- 2. 预构建24个物理核与3组配对噪声流 ---
op=prot71.operating_point;
angles=prot71.panel.angles_deg(:)';
truths=prot71.panel.truth_mrad_s(:)';
seeds=prot71.panel.seeds;
nSeeds=size(seeds,1);

baseConfigs={};baseKernels={};points=[];
for beta=angles
    for truth=truths
        [c,K]=timing65_setup(project,s65,beta,op.split_Hz,truth,seeds(1,:));
        baseConfigs{end+1}=c;baseKernels{end+1}=K;points(end+1,:)=[beta truth]; %#ok<AGROW>
    end
end
nPts=numel(baseConfigs);c0=baseConfigs{1};
streams=cell(nSeeds,1);
for si=1:nSeeds
    ct=c0;ct.p.noise_seed=seeds(si,1);ct.p.adc_dither_seeds=seeds(si,2:3)';
    streams{si}=adc55_stream(ct);
end

% 计算物理真实动态建立系数 gamma = (tau/Ts)*(1 - exp(-Ts/tau))
pm=prot71.physical_dac_model;
Ts=c0.Ts;
tauR=pm.tau_rise_ns(:)'*1e-9;
tauF=pm.tau_fall_ns(:)'*1e-9;
gRTrue=(tauR/Ts).*(1-exp(-Ts./tauR));
gFTrue=(tauF/Ts).*(1-exp(-Ts./tauF));
glVTrue=pm.major_carry_glitch_uV_per_step64(:)'*1e-6;
dcVTrue=pm.dc_pedestal_offset_uV(:)'*1e-6;
blRTrue=pm.prev_frame_bleed_ratio(:)';

% 记录独立开环动态台架参数表（供报告与Python审查）
dynBench=struct('uses_gyro_truth',false,'Ts_ns',Ts*1e9, ...
    'gamma_rise_true',gRTrue,'gamma_fall_true',gFTrue, ...
    'gamma_sym_avg',0.5*(gRTrue+gFTrue),'static_bench_noise_uV',pm.static_bench_noise_uV);
write_json(fullfile(folder,'timing71_dyn_bench.json'),dynBench);

% --- 3. 构建10条实验臂并跑满720条4 s闭环 ---
armNames=string(prot71.arms(:));
summaries=cell(numel(armNames),1);
if ~rtlOnly
for ai=1:numel(armNames)
    tArm=tic;
    spec=make_arm71(armNames(ai),prot71,p4True,dhatQ12,gRTrue,gFTrue,tauR,tauF,glVTrue,dcVTrue,blRTrue,Ts);
    nTraj=nSeeds*nPts;
    rows=cell(nTraj,1);
    phases=zeros(op.frames,nTraj);
    parfor (idx=1:nTraj,workers)
        si=1+floor((idx-1)/nPts);
        pi=1+mod(idx-1,nPts);
        [rows{idx},phases(:,idx)]=run_one71(baseConfigs{pi},baseKernels{pi},streams{si},points(pi,:),si,seeds(si,:),spec,s65,cal62,op);
    end
    rowArr=[rows{:}];
    binName=sprintf('timing71_arm_%s.bin',spec.name);
    jsonName=sprintf('timing71_arm_%s.json',spec.name);
    write_bin(fullfile(folder,binName),phases);
    write_json(fullfile(folder,jsonName),struct('arm',spec.name,'description',spec.desc, ...
        'B',c0.B,'weights',c0.splitCalibration(:,2),'D',cal62.D,'Z',cal62.Z,'bin_file',binName,'rows',rowArr));

    statIdx=[rowArr.truth]==0;weakIdx=~statIdx;
    passed=sum([rowArr.pass]);
    wrongSum=sum(arrayfun(@(r)r.wrong_late,rowArr(weakIdx)));
    maxCar=max([rowArr.carrier_uV]);
    summaries{ai}=struct('arm',spec.name,'passed',passed,'total',nTraj, ...
        'static_passed',sum([rowArr(statIdx).pass]),'weak_passed',sum([rowArr(weakIdx).pass]), ...
        'weak_wrong_frames',wrongSum,'max_carrier_uV',maxCar);
    fprintf('[71 %2d/%2d] %-28s pass %2d/72 (static %2d/24, weak %2d/48, wrong %5d) maxCar=%6.3f uV  (%.1f s)\n', ...
        ai,numel(armNames),spec.name,passed,sum([rowArr(statIdx).pass]),sum([rowArr(weakIdx).pass]), ...
        wrongSum,maxCar,toc(tArm));
end
end

% --- 4. 导出50帧真实闭环RTL黄金测试向量（40,000活跃驱动拍 + 120,000关断拍，全物理叠加D-EF12） ---
specRtl=make_arm71("P4_all_phys_def12",prot71,p4True,dhatQ12,gRTrue,gFTrue,tauR,tauF,glVTrue,dcVTrue,blRTrue,Ts);
export_rtl_vectors(folder,baseConfigs{7},baseKernels{7},streams{1},specRtl,50); % 25.3125°, 0 mrad/s

if ~rtlOnly
    write_json(fullfile(folder,'timing71_matlab_summary.json'),struct( ...
        'experiment',prot71.experiment,'date',prot71.date, ...
        'total_trajectories',numel(armNames)*nSeeds*nPts, ...
        'arms',[summaries{:}],'elapsed_s',toc(totalTic)));
end
fprintf('timing71_sweep complete in %.1f s.\n',toc(totalTic));
end

function spec=make_arm71(name,prot71,p4True,dhatQ12,gRTrue,gFTrue,tauR,tauF,glVTrue,dcVTrue,blRTrue,Ts)
% 按冻结协议组装第71号各测试臂的Q12动态标定参数与物理模拟开关。
op=prot71.operating_point;
errCfg=prot71.dynamic_bench_calibration.step_cal_errors_pct;
glErr=prot71.dynamic_bench_calibration.glitch_cal_error_pct(:)'/100;
lsb=2^-12;

spec=struct('name',char(name),'desc',char(name), ...
    'adc_bits',op.adc_bits,'adc_span',op.adc_span_Vpp_baseline, ...
    'adc_noise_uV',op.adc_noise_uV,'adc_dither',op.adc_dither_lsb, ...
    'delta_true',p4True,'dhat_q12',dhatQ12,'cal_en',true, ...
    'dyn_en',false,'glitch_cal_en',false, ...
    'gamma_rise_q12',[0 0],'gamma_fall_q12',[0 0], ...
    'ginv_rise_q12',[0 0],'ginv_fall_q12',[0 0],'glitch_q12',[0 0], ...
    'phys_settling_en',true,'phys_glitch_en',false,'phys_leakage_en',false, ...
    'tau_rise_s',tauR,'tau_fall_s',tauF,'major_carry_glitch_V',glVTrue, ...
    'dc_offset_V',dcVTrue,'bleed_ratio',blRTrue,'Ts',Ts);

setDyn=@(gR,gF) deal(round(gR*4096),round(gF*4096),round((gR./(1-gR))*4096),round((gF./(1-gF))*4096));

switch char(name)
    case 'P4_rc_uncomp'
        spec.desc='P4+非对称RC建立，仅静态Q12标定(无动态补偿)';
    case 'P4_rc_sym_only'
        gSym=0.5*(gRTrue+gFTrue);
        spec.dyn_en=true;
        [spec.gamma_rise_q12,spec.gamma_fall_q12,spec.ginv_rise_q12,spec.ginv_fall_q12]=setDyn(gSym,gSym);
        spec.desc='P4+非对称RC建立，仅对称线性滞后补偿(无升降不对称项)';
    case 'P4_rc_def12_0p5pct'
        e=errCfg.nominal(:)'/100;
        gRh=gRTrue.*(1+e(1:2));gFh=gFTrue.*(1+e(3:4));
        spec.dyn_en=true;
        [spec.gamma_rise_q12,spec.gamma_fall_q12,spec.ginv_rise_q12,spec.ginv_fall_q12]=setDyn(gRh,gFh);
        spec.desc='P4+非对称RC建立，D-EF12 Q12动态标定(0.5%阶跃误差)';
    case 'P4_rc_def12_3pct'
        e=errCfg.tolerance_3pct(:)'/100;
        gRh=gRTrue.*(1+e(1:2));gFh=gFTrue.*(1+e(3:4));
        spec.dyn_en=true;
        [spec.gamma_rise_q12,spec.gamma_fall_q12,spec.ginv_rise_q12,spec.ginv_fall_q12]=setDyn(gRh,gFh);
        spec.desc='P4+非对称RC建立，D-EF12 Q12动态标定(3%容差压力)';
    case 'P4_rc_def12_10pct'
        e=errCfg.stress_10pct(:)'/100;
        gRh=gRTrue.*(1+e(1:2));gFh=gFTrue.*(1+e(3:4));
        spec.dyn_en=true;
        [spec.gamma_rise_q12,spec.gamma_fall_q12,spec.ginv_rise_q12,spec.ginv_fall_q12]=setDyn(gRh,gFh);
        spec.desc='P4+非对称RC建立，D-EF12 Q12动态标定(10%大失配边界)';
    case 'P4_rc_def12_wrong_swap'
        % 负对照：X/Y两轴升降动态参数交叉错配
        spec.dyn_en=true;
        [spec.gamma_rise_q12,spec.gamma_fall_q12,spec.ginv_rise_q12,spec.ginv_fall_q12]=setDyn(fliplr(gRTrue),fliplr(gFTrue));
        spec.desc='P4+非对称RC建立，错误动态标定(X/Y轴参数错换负对照)';
    case 'P4_all_phys_uncomp'
        spec.phys_glitch_en=true;spec.phys_leakage_en=true;
        spec.desc='P4+非对称建立+毛刺+泄漏全物理叠加，无动态补偿';
    case 'P4_all_phys_def12'
        spec.phys_glitch_en=true;spec.phys_leakage_en=true;
        e=errCfg.nominal(:)'/100;
        gRh=gRTrue.*(1+e(1:2));gFh=gFTrue.*(1+e(3:4));
        spec.dyn_en=true;spec.glitch_cal_en=true;
        [spec.gamma_rise_q12,spec.gamma_fall_q12,spec.ginv_rise_q12,spec.ginv_fall_q12]=setDyn(gRh,gFh);
        spec.glitch_q12=round((glVTrue.*(1+glErr)/lsb)*4096);
        spec.desc='全物理叠加DAC + D-EF12 Q12(0.5%动态+毛刺补偿, 2 Vpp ADC)';
    case 'P4_all_phys_def12_1p6Vpp'
        spec.adc_span=op.adc_span_Vpp_opt;
        spec.phys_glitch_en=true;spec.phys_leakage_en=true;
        e=errCfg.nominal(:)'/100;
        gRh=gRTrue.*(1+e(1:2));gFh=gFTrue.*(1+e(3:4));
        spec.dyn_en=true;spec.glitch_cal_en=true;
        [spec.gamma_rise_q12,spec.gamma_fall_q12,spec.ginv_rise_q12,spec.ginv_fall_q12]=setDyn(gRh,gFh);
        spec.glitch_q12=round((glVTrue.*(1+glErr)/lsb)*4096);
        spec.desc='全物理叠加DAC + D-EF12 Q12(0.5%) + 1.6 Vpp 16位ADC';
    case 'P4_all_phys_def12_3pct_1p6Vpp'
        spec.adc_span=op.adc_span_Vpp_opt;
        spec.phys_glitch_en=true;spec.phys_leakage_en=true;
        e=errCfg.tolerance_3pct(:)'/100;
        gRh=gRTrue.*(1+e(1:2));gFh=gFTrue.*(1+e(3:4));
        spec.dyn_en=true;spec.glitch_cal_en=true;
        [spec.gamma_rise_q12,spec.gamma_fall_q12,spec.ginv_rise_q12,spec.ginv_fall_q12]=setDyn(gRh,gFh);
        spec.glitch_q12=round((glVTrue.*(1+glErr)/lsb)*4096);
        spec.desc='全物理叠加DAC + D-EF12 Q12(3%容差) + 1.6 Vpp 16位ADC';
    otherwise
        error('未知臂: %s',char(name));
end
end

function [row,phase]=run_one71(c,K,stream,point,seedIdx,seedVec,spec,s65,cal62,op)
c.p.dac_bits=12;c.dacStep=2^-12;
c.p.adc_bits=spec.adc_bits;c.adcStep=spec.adc_span/2^spec.adc_bits;
c.adcMin=-spec.adc_span/2;c.adcMax=-c.adcMin-c.adcStep;
c.p.adc_noise_rms=spec.adc_noise_uV*1e-6;c.p.adc_dither_lsb_rms=spec.adc_dither;

qcfg=struct('step',c.dacStep,'project',(2/c.n)*K.drive', ...
    'delta_true',spec.delta_true,'dhat_q12',spec.dhat_q12,'cal_en',spec.cal_en, ...
    'dyn_en',spec.dyn_en,'glitch_cal_en',spec.glitch_cal_en, ...
    'gamma_rise_q12',spec.gamma_rise_q12,'gamma_fall_q12',spec.gamma_fall_q12, ...
    'ginv_rise_q12',spec.ginv_rise_q12,'ginv_fall_q12',spec.ginv_fall_q12, ...
    'glitch_q12',spec.glitch_q12,'phys_settling_en',spec.phys_settling_en, ...
    'phys_glitch_en',spec.phys_glitch_en,'phys_leakage_en',spec.phys_leakage_en, ...
    'tau_rise_s',spec.tau_rise_s,'tau_fall_s',spec.tau_fall_s, ...
    'major_carry_glitch_V',spec.major_carry_glitch_V, ...
    'dc_offset_V',spec.dc_offset_V,'bleed_ratio',spec.bleed_ratio, ...
    'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);

[f,st]=adc55_fast_run(c,K,stream,false,ones(op.frames,1),false,@(v,h)dac71_def12_q12(v,h,qcfg,false));
phase=f(:,4);valid=all(f(:,[5:8 10])==1,2);q=st.drive_quantizer;
clips=[st.adc_clip_ticks st.dac_clip_ticks q.clipped_samples];
ok=all(valid) && ~any(clips);counts=[];avg=[];pass=false;wrongLate=0;
if ok
    dt=1/op.frame_Hz;
    angle=split_bias_angle(phase,f(:,9),dt,c.splitCalibration,op.split_Hz);
    [rates,ready]=timing59_rates(f(:,1),angle,valid,dt,s65.windows_s(:)');
    [~,dir]=timing62_release(rates,ready,cal62.D(:)',cal62.Z);
    for first=[5101 1701]
        ix=first:op.frames;v=dir(ix,2);
        counts(end+1,:)=[nnz(v<0) nnz(v==0) nnz(v>0)]; %#ok<AGROW>
        avg(end+1,:)=mean(rates(ix,2:3),1); %#ok<AGROW>
    end
    v=dir(5101:end,2);
    if point(2)==0
        pass=1000*nnz(v)<15*numel(v);
    else
        wrongLate=nnz(v*point(2)<0);
        pass=100*nnz(v==sign(point(2)))>88*numel(v) && wrongLate==0;
    end
end
row=struct('seed_index',seedIdx,'seed',seedVec,'beta',point(1),'truth',point(2), ...
    'arm',spec.name,'dac',12,'adc',spec.adc_bits,'span',spec.adc_span, ...
    'clips',clips,'valid_frames',nnz(valid),'peak_pin_V',st.peak_V,'margin_pin_V',st.min_margin_V, ...
    'pass',pass,'wrong_late',wrongLate,'counts',counts,'mean_rates',avg, ...
    'carrier_uV',1e6*sqrt(q.carrier_sum_sq_V2/(2*q.frames)), ...
    'sample_rms_uV',1e6*sqrt(q.sample_sum_sq_V2/(2*q.frames*c.n)));
end

function export_rtl_vectors(folder,c,K,stream,spec,nFrames)
% 导出50帧真实闭环驱动激励与逐拍Q12黄金码，连同4096项双轴静态LUT及动态标定配置，
% 供Vivado 2025.1 xsim 对 hrg_dac_def12_q12.v 做40,000活跃拍+120,000关断拍零差对拍。
c.p.dac_bits=12;c.dacStep=2^-12;
c.p.adc_bits=16;c.adcStep=2/2^16;c.adcMin=-1;c.adcMax=1-c.adcStep;
c.p.adc_noise_rms=20e-6;c.p.adc_dither_lsb_rms=0;
c.duration=((nFrames-1)*c.frame+c.validEnd+c.adcLatency)*c.Ts;
qcfg=struct('step',c.dacStep,'project',(2/c.n)*K.drive', ...
    'delta_true',spec.delta_true,'dhat_q12',spec.dhat_q12,'cal_en',spec.cal_en, ...
    'dyn_en',spec.dyn_en,'glitch_cal_en',spec.glitch_cal_en, ...
    'gamma_rise_q12',spec.gamma_rise_q12,'gamma_fall_q12',spec.gamma_fall_q12, ...
    'ginv_rise_q12',spec.ginv_rise_q12,'ginv_fall_q12',spec.ginv_fall_q12, ...
    'glitch_q12',spec.glitch_q12,'phys_settling_en',spec.phys_settling_en, ...
    'phys_glitch_en',spec.phys_glitch_en,'phys_leakage_en',spec.phys_leakage_en, ...
    'tau_rise_s',spec.tau_rise_s,'tau_fall_s',spec.tau_fall_s, ...
    'major_carry_glitch_V',spec.major_carry_glitch_V, ...
    'dc_offset_V',spec.dc_offset_V,'bleed_ratio',spec.bleed_ratio, ...
    'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);

[~,~,codes]=adc55_fast_run(c,K,stream,true,ones(nFrames,1),true,@(v,h)dac71_def12_q12(v,h,qcfg,false));
% 逐帧回放并记录精确Q12输入与黄金输出码
state=[];
fid=fopen(fullfile(folder,'rtl_vec_50frames.txt'),'w');assert(fid>=0);
g1=onCleanup(@()fclose(fid));
for fr=1:nFrames
    ix=(fr-1)*c.n+(1:c.n);
    [~,state,tr]=dac71_def12_q12(codes.dac_input_V(ix,:),state,qcfg,true);
    for k=1:c.n
        fprintf(fid,'%d %d %d %d %d %d\n', ...
            tr.v_int(k,1),tr.v_int(k,2),tr.code(k,1),tr.code(k,2),tr.z1_after(k,1),tr.z1_after(k,2));
    end
end
clear g1

% 导出4096行双轴Q12 LUT供Verilog $readmemh / $readmemb 或 fscanf 载入
fidL=fopen(fullfile(folder,'rtl_lut_q12.txt'),'w');assert(fidL>=0);
g2=onCleanup(@()fclose(fidL));
for i=1:4096
    fprintf(fidL,'%d %d\n',spec.dhat_q12(i,1),spec.dhat_q12(i,2));
end
clear g2

% 导出RTL标量配置寄存器
cfgRtl=struct('frames',nFrames,'drive_ticks_per_frame',c.n,'off_ticks_per_frame',c.frame-c.n, ...
    'gamma_rise_q12',spec.gamma_rise_q12,'gamma_fall_q12',spec.gamma_fall_q12, ...
    'ginv_rise_q12',spec.ginv_rise_q12,'ginv_fall_q12',spec.ginv_fall_q12, ...
    'glitch_q12',spec.glitch_q12);
write_json(fullfile(folder,'rtl_cfg_q12.json'),cfgRtl);
fprintf('Exported %d-frame (%d active ticks) RTL golden vectors to %s.\n',nFrames,nFrames*c.n,folder);
end

function write_bin(filepath,data)
tmp=tempname(fileparts(filepath));fid=fopen(tmp,'w','ieee-le');assert(fid>=0);
g=onCleanup(@()fclose(fid));assert(fwrite(fid,data,'double')==numel(data));clear g
[ok,msg]=movefile(tmp,filepath,'f');assert(ok,msg);
end

function write_json(filepath,obj)
tmp=[tempname(fileparts(filepath)) '.json'];fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(obj));clear g
[ok,msg]=movefile(tmp,filepath,'f');assert(ok,msg);
end
