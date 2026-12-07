function timing70_sweep(project,folder,workers)
% 第70号主批量仿真入口：
%   Part A/B：固定20 uV读出噪声与2 Vpp 16位ADC，覆盖20条测试臂 x 72条完整4 s闭环
%             （8个初角 x 3个真值 x 3组独立种子 = 1,440条轨迹），系统验证：
%             1) 理想 / 未校准 / 独立开环电压标定 / 错误标定 四臂对照；
%             2) 改变相位、周期、极性、幅值及未见分段MSB码型（P1..P4）；
%             3) 叠加真定点整数算术（Q16/Q12/Q10）、非对称动态建立、关断泄漏及全叠加压力；
%             4) 同量程1.6 Vpp 14位 vs 16位ADC隔离位宽对照。
%   Part C：对第69号第10/11组两条弱速反例执行 2(噪声) x 3(驱动) x 2(频差) 因子拆解。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
end

totalTic=tic;
research=fullfile(project,'research');
addpath(fullfile(research,'zero_angle_attribution_20261201'), ...
        fullfile(research,'bp_nsd_drive_20261203'), ...
        fullfile(research,'adc_robustness_20261123'), ...
        fullfile(research,'matched_direction_windows_20261130'),'-end');

prot=jsondecode(fileread(fullfile(folder,'timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));

% --- 1. 独立离线电压台架标定（严格不接触任何陀螺参数或真值） ---
lsb12=2^-12;
[profiles,cals,benchReport]=dac70_build_profiles_and_cal(prot,lsb12);
write_json(fullfile(folder,'timing70_bench_cal.json'),benchReport);
fprintf('Independent DAC bench calibration saved. P4 unseen RMS: %.4f -> %.4f LSB.\n', ...
    benchReport.profiles.P4_cal_sparse.true_rms_lsb,benchReport.profiles.P4_cal_sparse.res_unseen_rms_lsb);

if workers>0 && isempty(gcp('nocreate'))
    parpool('Threads',workers);
end

% --- 2. 预构建24个(初角 x 真值)物理核（与种子无关，仅需构建一次） ---
angles=prot.panel.angles_deg(:)';
truths=prot.panel.truth_mrad_s(:)';
seeds=prot.panel.seeds;
nSeeds=size(seeds,1);
op=prot.operating_point;

baseConfigs={};
baseKernels={};
points=[];
for beta=angles
    for truth=truths
        [c,K]=timing65_setup(project,s65,beta,op.split_Hz,truth,seeds(1,:));
        baseConfigs{end+1}=c; %#ok<AGROW>
        baseKernels{end+1}=K; %#ok<AGROW>
        points(end+1,:)=[beta truth]; %#ok<AGROW>
    end
end
nPts=numel(baseConfigs);
c0=baseConfigs{1};
assert(c0.n==800 && c0.frame==3200 && abs(1/c0.Ts-op.clock_Hz)<1e-7);

% 预生成3组独立噪声流（同种子内所有20条臂共用同一物理拍噪声实现严格配对）
streams=cell(nSeeds,1);
for si=1:nSeeds
    ct=c0;
    ct.p.noise_seed=seeds(si,1);
    ct.p.adc_dither_seeds=seeds(si,2:3)';
    streams{si}=adc55_stream(ct);
end

% --- 3. 构建20条预设实验臂规格 ---
armNames=string(prot.arms(:));
armSpecs=cell(numel(armNames),1);
for ai=1:numel(armNames)
    armSpecs{ai}=make_arm_spec(armNames(ai),prot,profiles,cals,c0);
end

% --- 4. 逐臂运行72条4 s闭环并写二进制相位与JSON结果 ---
armSummaries=cell(numel(armNames),1);
for ai=1:numel(armNames)
    tArm=tic;
    spec=armSpecs{ai};
    nTraj=nSeeds*nPts;
    rows=cell(nTraj,1);
    phases=zeros(op.frames,nTraj);
    parfor (idx=1:nTraj,workers)
        si=1+floor((idx-1)/nPts);
        pi=1+mod(idx-1,nPts);
        [rows{idx},phases(:,idx)]=run_single_traj( ...
            baseConfigs{pi},baseKernels{pi},streams{si},points(pi,:),si,seeds(si,:),spec,s65,cal62,op);
    end
    rowArr=[rows{:}];
    binName=sprintf('timing70_arm_%s.bin',spec.name);
    jsonName=sprintf('timing70_arm_%s.json',spec.name);
    write_bin(fullfile(folder,binName),phases);
    armPayload=struct( ...
        'arm',spec.name, ...
        'description',spec.desc, ...
        'B',c0.B, ...
        'weights',c0.splitCalibration(:,2), ...
        'D',cal62.D, ...
        'Z',cal62.Z, ...
        'bin_file',binName, ...
        'rows',rowArr);
    write_json(fullfile(folder,jsonName),armPayload);

    passed=sum([rowArr.pass]);
    statIdx=[rowArr.truth]==0;
    weakIdx=~statIdx;
    wrongSum=sum(arrayfun(@(r)r.wrong_late,rowArr(weakIdx)));
    maxCar=max([rowArr.carrier_uV]);
    armSummaries{ai}=struct('arm',spec.name,'passed',passed,'total',nTraj, ...
        'static_passed',sum([rowArr(statIdx).pass]),'weak_passed',sum([rowArr(weakIdx).pass]), ...
        'weak_wrong_frames',wrongSum,'max_carrier_uV',maxCar);
    fprintf('[%2d/%2d] %-20s pass %2d/72 (static %2d/24, weak %2d/48, wrong %5d) maxCar=%6.3f uV  (%.1f s)\n', ...
        ai,numel(armNames),spec.name,passed,sum([rowArr(statIdx).pass]),sum([rowArr(weakIdx).pass]), ...
        wrongSum,maxCar,toc(tArm));
end

% --- 5. 内建一致性断言：确认ideal与P1_uncal精确复现第69号第10-12组 ---
sIdeal=armSummaries{armNames=="ideal"};
sP1Unc=armSummaries{armNames=="P1_uncal"};
assert(sIdeal.passed==71 && sIdeal.static_passed==24, ...
    sprintf('Ideal baseline mismatch vs timing69: got %d/72',sIdeal.passed));
assert(sP1Unc.passed==24 && sP1Unc.static_passed==0, ...
    sprintf('P1_uncal mismatch vs timing69: got %d/72 (static %d/24)',sP1Unc.passed,sP1Unc.static_passed));
fprintf('Built-in regression assertion PASSED: ideal=71/72, P1_uncal=24/72 (exact match to timing69).\n');

% --- 6. Part C：对第69号第10/11组两条弱速反例进行 2x3x2 因子拆解 ---
dissect=run_counterexample_dissection(project,prot,s65,cal62,streams,c0);
write_json(fullfile(folder,'timing70_dissection.json'),dissect);

summary=struct( ...
    'experiment',prot.experiment, ...
    'date',prot.date, ...
    'total_trajectories',numel(armNames)*nSeeds*nPts, ...
    'dissection_trajectories',numel(dissect.runs), ...
    'arms',[armSummaries{:}], ...
    'elapsed_s',toc(totalTic));
write_json(fullfile(folder,'timing70_matlab_summary.json'),summary);
fprintf('All timing70 MATLAB simulations finished in %.1f s.\n',toc(totalTic));
end

function spec=make_arm_spec(name,prot,profiles,cals,c0)
% 按冻结协议组装每条测试臂的ADC参数、DAC误差表、独立标定表与动态/定点开关。
op=prot.operating_point;
st=prot.physical_and_fixed_point_stress;
spec=struct( ...
    'name',char(name),'desc',char(name), ...
    'dac_bits',op.dac_bits,'dac_shape',op.dac_shape,'ideal_continuous',false, ...
    'adc_bits',op.adc_bits,'adc_span',op.adc_span_Vpp,'adc_gain',op.adc_gain, ...
    'adc_noise_uV',op.adc_noise_uV,'adc_dither',op.adc_dither_lsb, ...
    'delta_true',cals.zero,'delta_hat',cals.zero,'has_cal',false, ...
    'fxp_frac_bits',0,'settling_en',false,'leakage_en',false, ...
    'tau_rise_s',st.settling_asym.tau_rise_ns(:)'*1e-9, ...
    'tau_fall_s',st.settling_asym.tau_fall_ns(:)'*1e-9, ...
    'major_carry_glitch_V',st.settling_asym.major_carry_glitch_uV_per_step64(:)'*1e-6, ...
    'dc_offset_V',st.off_leakage.dc_pedestal_offset_uV(:)'*1e-6, ...
    'bleed_ratio',st.off_leakage.prev_frame_bleed_ratio(:)', ...
    'Ts',c0.Ts);

switch char(name)
    case 'ideal'
        spec.desc='理想12位跨窗整形DAC（复现第69号20 uV基线）';
    case 'P1_uncal'
        spec.delta_true=profiles.P1_opp_sin64_0p25;
        spec.desc='P1(第69号反相sin64 0.25LSB)未校准';
    case 'P1_cal_sparse'
        spec.delta_true=profiles.P1_opp_sin64_0p25;
        spec.delta_hat=cals.P1_cal_sparse;spec.has_cal=true;
        spec.desc='P1独立稀疏电压标定(75%未见码)';
    case 'P1_wrong_sign'
        spec.delta_true=profiles.P1_opp_sin64_0p25;
        spec.delta_hat=cals.P1_wrong_sign;spec.has_cal=true;
        spec.desc='P1错误标定(极性反号负对照)';
    case 'P2_uncal'
        spec.delta_true=profiles.P2_opp_sin48_phase_0p50;
        spec.desc='P2(反相sin48非对称相 0.50LSB)未校准';
    case 'P2_cal_sparse'
        spec.delta_true=profiles.P2_opp_sin48_phase_0p50;
        spec.delta_hat=cals.P2_cal_sparse;spec.has_cal=true;
        spec.desc='P2独立稀疏电压标定(75%未见码)';
    case 'P3_uncal'
        spec.delta_true=profiles.P3_same_sin96_0p50;
        spec.desc='P3(同相sin96 0.50/0.42LSB)未校准';
    case 'P3_cal_sparse'
        spec.delta_true=profiles.P3_same_sin96_0p50;
        spec.delta_hat=cals.P3_cal_sparse;spec.has_cal=true;
        spec.desc='P3独立稀疏电压标定(75%未见码)';
    case 'P4_uncal'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.desc='P4(未见非正弦分段MSB+多项式+DNL ~1LSB)未校准';
    case 'P4_cal_sparse'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.delta_hat=cals.P4_cal_sparse;spec.has_cal=true;
        spec.desc='P4分段独立稀疏电压标定(72%未见码)';
    case 'P4_cal_dense'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.delta_hat=cals.P4_cal_dense;spec.has_cal=true;
        spec.desc='P4独立全码电压标定(6.25 uV台架噪声)';
    case 'P4_wrong_stale'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.delta_hat=cals.P4_wrong_stale;spec.has_cal=true;
        spec.desc='P4错误标定(误套P1过期表)';
    case 'P4_cal_fxp_Q16'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.delta_hat=cals.P4_cal_dense;spec.has_cal=true;spec.fxp_frac_bits=16;
        spec.desc='P4标定+真定点整数EF(Q16小数位)';
    case 'P4_cal_fxp_Q12'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.delta_hat=cals.P4_cal_dense;spec.has_cal=true;spec.fxp_frac_bits=12;
        spec.desc='P4标定+真定点整数EF(Q12小数位)';
    case 'P4_cal_fxp_Q10'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.delta_hat=cals.P4_cal_dense;spec.has_cal=true;spec.fxp_frac_bits=10;
        spec.desc='P4标定+真定点整数EF(Q10小数位)';
    case 'P4_cal_settle'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.delta_hat=cals.P4_cal_dense;spec.has_cal=true;spec.settling_en=true;
        spec.desc='P4标定+非对称建立(18/22与24/16 ns)+进位毛刺';
    case 'P4_cal_leakage'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.delta_hat=cals.P4_cal_dense;spec.has_cal=true;spec.leakage_en=true;
        spec.desc='P4标定+关断泄漏与±15 uV差分失调';
    case 'P4_cal_combined'
        spec.delta_true=profiles.P4_unseen_segmented_1p0;
        spec.delta_hat=cals.P4_cal_dense;spec.has_cal=true;
        spec.fxp_frac_bits=16;spec.settling_en=true;spec.leakage_en=true;
        spec.desc='P4标定+Q16定点+非对称建立+泄漏全叠加';
    case 'same_span_adc14_1p6'
        spec.adc_bits=14;spec.adc_span=1.6;
        spec.desc='同量程1.6 Vpp 14位ADC对照(理想EF12)';
    case 'same_span_adc16_1p6'
        spec.adc_bits=16;spec.adc_span=1.6;
        spec.desc='同量程1.6 Vpp 16位ADC对照(理想EF12)';
    otherwise
        error('未知测试臂: %s',char(name));
end
end

function [row,phase]=run_single_traj(c,K,stream,point,seedIdx,seedVec,spec,s65,cal62,op)
% 执行单条4 s五电极分时闭环轨迹并按第62号冻结480 ms门限记分。
bits=spec.dac_bits;
gain=spec.adc_gain;
c.p.dac_bits=bits;
c.dacStep=2^-bits;
c.p.adc_bits=spec.adc_bits;
c.adcStep=spec.adc_span/gain/2^spec.adc_bits;
c.adcMin=-spec.adc_span/(2*gain);
c.adcMax=-c.adcMin-c.adcStep;
c.p.adc_noise_rms=(spec.adc_noise_uV/1e6)/gain;
c.p.adc_dither_lsb_rms=spec.adc_dither;

lo=max(-2^(bits-1),ceil(c.dacMin/c.dacStep));
hi=min(2^(bits-1)-1,floor(c.dacMax/c.dacStep));
codes=(-2^(bits-1):2^(bits-1)-1)';
y_hat=repmat(codes,1,2)+spec.delta_hat;
decayVec=exp(-((0:c.n-1)'*c.Ts)/10e-6);

qcfg=struct( ...
    'step',c.dacStep,'low_code',lo,'high_code',hi, ...
    'shape',spec.dac_shape,'ideal_continuous',spec.ideal_continuous, ...
    'coefficient',2-2^-14-2^-20,'project',(2/c.n)*K.drive', ...
    'delta_true',spec.delta_true,'y_hat',y_hat,'has_cal',spec.has_cal, ...
    'fxp_frac_bits',spec.fxp_frac_bits,'yhat_int',[], ...
    'settling_en',spec.settling_en,'tau_rise_s',spec.tau_rise_s, ...
    'tau_fall_s',spec.tau_fall_s,'major_carry_glitch_V',spec.major_carry_glitch_V, ...
    'leakage_en',spec.leakage_en,'dc_offset_V',spec.dc_offset_V, ...
    'bleed_ratio',spec.bleed_ratio,'leakage_decay_vec',decayVec,'Ts',c.Ts);
if spec.fxp_frac_bits>0
    qcfg.yhat_int=round(y_hat*(2^spec.fxp_frac_bits));
end

quantizer=@(v,h)dac70_quantize(v,h,qcfg);
[f,st]=adc55_fast_run(c,K,stream,false,ones(op.frames,1),false,quantizer);
phase=f(:,4);
valid=all(f(:,[5:8 10])==1,2);
q=st.drive_quantizer;
clips=[st.adc_clip_ticks st.dac_clip_ticks q.clipped_samples];
assert(numel(phase)==op.frames && q.frames==op.frames && all(isfinite(phase)));

ok=all(valid) && ~any(clips);
counts=[];
avg=[];
pass=false;
wrongLate=0;
if ok
    dt=1/op.frame_Hz;
    angle=split_bias_angle(phase,f(:,9),dt,c.splitCalibration,op.split_Hz);
    [rates,ready]=timing59_rates(f(:,1),angle,valid,dt,s65.windows_s(:)');
    [~,dir]=timing62_release(rates,ready,cal62.D(:)',cal62.Z);
    for first=[5101 1701]
        ix=first:op.frames;
        v=dir(ix,2);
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

row=struct( ...
    'seed_index',seedIdx,'seed',seedVec,'beta',point(1),'truth',point(2), ...
    'arm',spec.name,'dac',bits,'adc',spec.adc_bits,'span',spec.adc_span, ...
    'clips',clips,'valid_frames',nnz(valid), ...
    'peak_pin_V',st.peak_V*gain,'margin_pin_V',st.min_margin_V*gain, ...
    'pass',pass,'wrong_late',wrongLate,'counts',counts,'mean_rates',avg, ...
    'carrier_uV',1e6*sqrt(q.carrier_sum_sq_V2/(2*q.frames)), ...
    'sample_rms_uV',1e6*sqrt(q.sample_sum_sq_V2/(2*q.frames*c.n)));
end

function dissect=run_counterexample_dissection(project,prot,s65,cal62,streams,c0)
% 第69号§5.2：对第10组(25.3125°, -0.01)与第11组(87.1875°, +0.01)反例做 2x3x2 因子拆解。
cases=prot.counterexample_dissection.cases;
noises=prot.counterexample_dissection.factors.noise_uV(:)';
drives=string(prot.counterexample_dissection.factors.drive_mode(:)');
splits=prot.counterexample_dissection.factors.split_Hz(:)';
seeds=prot.panel.seeds;
op=prot.operating_point;

runs={};
for ci=1:numel(cases)
    cs=cases(ci);
    si=cs.seed_index;
    for sp=splits
        [c,K]=timing65_setup(project,s65,cs.beta_deg,sp,cs.truth_mrad_s,seeds(si,:));
        for nu=noises
            for dm=drives
                cRun=c;
                cRun.p.adc_bits=16;cRun.adcStep=2/2^16;cRun.adcMin=-1;cRun.adcMax=1-cRun.adcStep;
                cRun.p.adc_noise_rms=nu/1e6;cRun.p.adc_dither_lsb_rms=0;
                if dm=="ef12_shift"
                    bits=12;shape=true;idealCont=false;
                elseif dm=="static16"
                    bits=16;shape=false;idealCont=false;
                else
                    bits=16;shape=false;idealCont=true;
                end
                cRun.p.dac_bits=bits;cRun.dacStep=2^-bits;
                lo=max(-2^(bits-1),ceil(cRun.dacMin/cRun.dacStep));
                hi=min(2^(bits-1)-1,floor(cRun.dacMax/cRun.dacStep));
                codes=(-2^(bits-1):2^(bits-1)-1)';
                qcfg=struct('step',cRun.dacStep,'low_code',lo,'high_code',hi, ...
                    'shape',shape,'ideal_continuous',idealCont,'coefficient',2-2^-14-2^-20, ...
                    'project',(2/cRun.n)*K.drive','delta_true',zeros(numel(codes),2), ...
                    'y_hat',repmat(codes,1,2),'has_cal',false,'fxp_frac_bits',0, ...
                    'yhat_int',[],'settling_en',false,'tau_rise_s',[0 0],'tau_fall_s',[0 0], ...
                    'major_carry_glitch_V',[0 0],'leakage_en',false,'dc_offset_V',[0 0], ...
                    'bleed_ratio',[0 0],'leakage_decay_vec',zeros(cRun.n,1),'Ts',cRun.Ts);
                [f,~]=adc55_fast_run(cRun,K,streams{si},false,ones(op.frames,1),false,@(v,h)dac70_quantize(v,h,qcfg));
                valid=all(f(:,[5:8 10])==1,2);
                dt=1/op.frame_Hz;
                angle=split_bias_angle(f(:,4),f(:,9),dt,cRun.splitCalibration,sp);
                [rates,ready]=timing59_rates(f(:,1),angle,valid,dt,s65.windows_s(:)');
                [~,dir]=timing62_release(rates,ready,cal62.D(:)',cal62.Z);
                ix=5101:op.frames;
                v=dir(ix,2);
                r480=rates(ix,3);
                waitMask=(v==0);
                % 提取最长连续待确认段起止帧（零基帧号）
                edges=diff([0;waitMask;0]);
                stIdx=find(edges==1);
                enIdx=find(edges==-1)-1;
                if isempty(stIdx)
                    maxWait=0;waitSpan=[-1 -1];
                else
                    [maxWait,mi]=max(enIdx-stIdx+1);
                    waitSpan=[5100+stIdx(mi)-1, 5100+enIdx(mi)-1];
                end
                correctPct=100*nnz(v==sign(cs.truth_mrad_s))/numel(v);
                runs{end+1}=struct( ...
                    'case',cs.name,'beta',cs.beta_deg,'truth',cs.truth_mrad_s, ...
                    'seed_index',si,'split_Hz',sp,'noise_uV',nu,'drive_mode',char(dm), ...
                    'counts_late',[nnz(v<0) nnz(v==0) nnz(v>0)], ...
                    'correct_pct',correctPct,'passed',correctPct>88 && ~any(v*cs.truth_mrad_s<0), ...
                    'longest_wait_frames',maxWait,'longest_wait_frame0_range',waitSpan, ...
                    'mean_r480_mrad_s',mean(r480),'min_abs_r480_mrad_s',min(abs(r480))); %#ok<AGROW>
            end
        end
    end
end
dissect=struct('description','第69号第10/11组反例2x3x2因子拆解（噪声x驱动x频差）','runs',[runs{:}]);
end

function write_bin(filepath,data)
tmp=tempname(fileparts(filepath));
fid=fopen(tmp,'w','ieee-le');assert(fid>=0);
g=onCleanup(@()fclose(fid));
assert(fwrite(fid,data,'double')==numel(data));
clear g
[ok,msg]=movefile(tmp,filepath,'f');assert(ok,msg);
end

function write_json(filepath,obj)
tmp=[tempname(fileparts(filepath)) '.json'];
fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(obj));
clear g
[ok,msg]=movefile(tmp,filepath,'f');assert(ok,msg);
end
