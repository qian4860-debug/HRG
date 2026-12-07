function timing70_precision_sweep(project,folder,workers)
% 第70号第二阶段实验：
%   1. 标定台架精度阈值曲线（P1与P4）：验证“6.25 uV原始逐码”失效后，采用
%      (a) 同6.25 uV台架下的平滑低维物理基回归（无需换更贵仪器），以及
%      (b) 1.0 uV / 0.25 uV / 0.05 uV 精密电压表/锁相标定，定位完全恢复 71/72 的精确阈值；
%   2. 无台架噪声掩盖下的真定点整数EF位宽悬崖扫描（Q16 / Q12 / Q10 / Q8）；
%   3. 将“非对称RC建立(rc_only)”、“主进位毛刺(glitch_only)”与“关断泄漏+直流偏置(leak_only)”
%      彻底解耦，查明 37.08 uV 误差暴涨的真正物理元凶。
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

lsb12=2^-12;
[profiles,~,~]=dac70_build_profiles_and_cal(prot,lsb12);
codes=(-2048:2047)';
inWin=(codes>=-512) & (codes<=512);
sparseMask=false(numel(codes),1);
sparseMask(inWin & mod(codes,4)==0)=true;
sparseMask(~inWin & mod(codes,32)==0)=true;
sparseMask([1,numel(codes)])=true;
denseMask=false(numel(codes),1);
denseMask(inWin)=true;
denseMask(~inWin & mod(codes,32)==0)=true;
denseMask([1,numel(codes)])=true;

% --- 1. 构造多精度独立离线标定表（严格只用开环电压读数，零陀螺真值接触） ---
rngP=RandStream('mt19937ar','Seed',202612079);
p1True=profiles.P1_opp_sin64_0p25;
p4True=profiles.P4_unseen_segmented_1p0;

calsP=struct();
benchP=struct();
% (a) 同6.25 uV稀疏台架 + 正则化平滑周期/样条低维去噪（P1：257个稀疏测点做窗内傅里叶低通去噪）
[calsP.P1_cal_basis_6p25uV,benchP.P1_cal_basis_6p25uV]=fit_p1_denoised(codes,p1True,sparseMask,inWin,6.25e-6/lsb12,rngP,lsb12);
% (b) P1 精密台架 1.0 uV 与 0.25 uV（仍只测25%稀疏码点，75%未见码）
[calsP.P1_cal_dmm_1p0uV,benchP.P1_cal_dmm_1p0uV]=fit_spline_noise(codes,p1True,sparseMask,inWin,1.0e-6/lsb12,rngP,lsb12);
[calsP.P1_cal_dmm_0p25uV,benchP.P1_cal_dmm_0p25uV]=fit_spline_noise(codes,p1True,sparseMask,inWin,0.25e-6/lsb12,rngP,lsb12);
% (c) P4 精密台架全码标定：1.0 uV / 0.25 uV / 0.05 uV
[calsP.P4_cal_dmm_1p0uV,benchP.P4_cal_dmm_1p0uV]=fit_dense_noise(codes,p4True,denseMask,inWin,1.0e-6/lsb12,rngP,lsb12);
[calsP.P4_cal_dmm_0p25uV,benchP.P4_cal_dmm_0p25uV]=fit_dense_noise(codes,p4True,denseMask,inWin,0.25e-6/lsb12,rngP,lsb12);
[calsP.P4_cal_dmm_0p05uV,benchP.P4_cal_dmm_0p05uV]=fit_dense_noise(codes,p4True,denseMask,inWin,0.05e-6/lsb12,rngP,lsb12);

write_json(fullfile(folder,'timing70_precision_bench.json'),struct('uses_gyro_truth',false,'profiles',benchP));

if workers>0 && isempty(gcp('nocreate'))
    parpool('Threads',workers);
end

% --- 2. 构建24个物理核与3组配对噪声流 ---
angles=prot.panel.angles_deg(:)';
truths=prot.panel.truth_mrad_s(:)';
seeds=prot.panel.seeds;
nSeeds=size(seeds,1);
op=prot.operating_point;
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

% --- 3. 13条第二阶段精确归因臂 ---
st=prot.physical_and_fixed_point_stress;
armList={ ...
    make_p_spec('P1_cal_basis_6p25uV','P1同6.25uV稀疏台架+低维平滑去噪',p1True,calsP.P1_cal_basis_6p25uV,0,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P1_cal_dmm_1p0uV','P1精密1.0uV稀疏标定(75%未见码)',p1True,calsP.P1_cal_dmm_1p0uV,0,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P1_cal_dmm_0p25uV','P1精密0.25uV稀疏标定(75%未见码)',p1True,calsP.P1_cal_dmm_0p25uV,0,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P4_cal_dmm_1p0uV','P4精密1.0uV全码标定',p4True,calsP.P4_cal_dmm_1p0uV,0,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P4_cal_dmm_0p25uV','P4精密0.25uV全码标定',p4True,calsP.P4_cal_dmm_0p25uV,0,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P4_cal_dmm_0p05uV','P4近理想0.05uV全码标定(算法上限)',p4True,calsP.P4_cal_dmm_0p05uV,0,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P4_0p05uV_fxp_Q16','P4(0.05uV)+真定点Q16',p4True,calsP.P4_cal_dmm_0p05uV,16,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P4_0p05uV_fxp_Q12','P4(0.05uV)+真定点Q12',p4True,calsP.P4_cal_dmm_0p05uV,12,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P4_0p05uV_fxp_Q10','P4(0.05uV)+真定点Q10',p4True,calsP.P4_cal_dmm_0p05uV,10,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P4_0p05uV_fxp_Q8','P4(0.05uV)+真定点Q8',p4True,calsP.P4_cal_dmm_0p05uV,8,false,[0 0],[0 0],[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P4_0p05uV_rc_only','P4(0.05uV)+仅非对称RC建立(无毛刺)',p4True,calsP.P4_cal_dmm_0p05uV,0,true,st.settling_asym.tau_rise_ns(:)'*1e-9,st.settling_asym.tau_fall_ns(:)'*1e-9,[0 0],false,[0 0],[0 0],c0), ...
    make_p_spec('P4_0p05uV_glitch_only','P4(0.05uV)+仅主进位毛刺(无RC失配)',p4True,calsP.P4_cal_dmm_0p05uV,0,true,[1e-12 1e-12],[1e-12 1e-12],st.settling_asym.major_carry_glitch_uV_per_step64(:)'*1e-6,false,[0 0],[0 0],c0), ...
    make_p_spec('P4_0p05uV_leak_only','P4(0.05uV)+仅关断泄漏与±15uV偏置',p4True,calsP.P4_cal_dmm_0p05uV,0,false,[0 0],[0 0],[0 0],true,st.off_leakage.dc_pedestal_offset_uV(:)'*1e-6,st.off_leakage.prev_frame_bleed_ratio(:)',c0) ...
};

summaries=cell(numel(armList),1);
for ai=1:numel(armList)
    tArm=tic;
    spec=armList{ai};
    nTraj=nSeeds*nPts;
    rows=cell(nTraj,1);
    phases=zeros(op.frames,nTraj);
    parfor (idx=1:nTraj,workers)
        si=1+floor((idx-1)/nPts);
        pi=1+mod(idx-1,nPts);
        [rows{idx},phases(:,idx)]=run_one_p(baseConfigs{pi},baseKernels{pi},streams{si},points(pi,:),si,seeds(si,:),spec,s65,cal62,op);
    end
    rowArr=[rows{:}];
    binName=sprintf('timing70_p2_%s.bin',spec.name);
    jsonName=sprintf('timing70_p2_%s.json',spec.name);
    write_bin(fullfile(folder,binName),phases);
    write_json(fullfile(folder,jsonName),struct('arm',spec.name,'description',spec.desc, ...
        'B',c0.B,'weights',c0.splitCalibration(:,2),'D',cal62.D,'Z',cal62.Z,'bin_file',binName,'rows',rowArr));
    statIdx=[rowArr.truth]==0;
    weakIdx=~statIdx;
    passed=sum([rowArr.pass]);
    wrongSum=sum(arrayfun(@(r)r.wrong_late,rowArr(weakIdx)));
    maxCar=max([rowArr.carrier_uV]);
    summaries{ai}=struct('arm',spec.name,'passed',passed,'total',nTraj, ...
        'static_passed',sum([rowArr(statIdx).pass]),'weak_passed',sum([rowArr(weakIdx).pass]), ...
        'weak_wrong_frames',wrongSum,'max_carrier_uV',maxCar);
    fprintf('[P2 %2d/%2d] %-22s pass %2d/72 (static %2d/24, weak %2d/48, wrong %5d) maxCar=%6.3f uV  (%.1f s)\n', ...
        ai,numel(armList),spec.name,passed,sum([rowArr(statIdx).pass]),sum([rowArr(weakIdx).pass]), ...
        wrongSum,maxCar,toc(tArm));
end

write_json(fullfile(folder,'timing70_precision_summary.json'),struct( ...
    'arms',[summaries{:}],'elapsed_s',toc(totalTic)));
fprintf('Phase 2 precision sweep finished in %.1f s.\n',toc(totalTic));
end

function spec=make_p_spec(name,desc,dTrue,dHat,fxpBits,setEn,tR,tF,glV,lkEn,dcV,blR,c0)
spec=struct('name',name,'desc',desc,'delta_true',dTrue,'delta_hat',dHat, ...
    'fxp_frac_bits',fxpBits,'settling_en',setEn,'tau_rise_s',tR,'tau_fall_s',tF, ...
    'major_carry_glitch_V',glV,'leakage_en',lkEn,'dc_offset_V',dcV,'bleed_ratio',blR,'Ts',c0.Ts);
end

function [hat,st]=fit_p1_denoised(codes,truth,mask,inWin,noiseLsb,rngS,lsb)
% 仅使用6.25 uV噪声下的257个工作窗稀疏电压测点，在周期/低频傅里叶基上做正则最小二乘去噪
% （基函数仅含窗内1..24次通用谐波，不硬编码64周期，测试通用平滑低秩去噪增益）。
idx=find(mask);
meas=truth(idx,:)+noiseLsb*randn(rngS,numel(idx),2);
idxW=find(mask & inWin);
cObs=codes(idxW);
% 窗长1024码，取通用傅里叶基 k=1..24（含sin/cos共48个基函数，对257测点降噪约 sqrt(257/48)=2.3x；
% 其中含k=16对应周期64，且不预先剔除其他谐波，保证无先验泄漏）
Kmax=24;
PhiObs=[ones(numel(cObs),1), cos(2*pi*cObs*(1:Kmax)/1024), sin(2*pi*cObs*(1:Kmax)/1024)];
PhiAll=[ones(numel(codes),1), cos(2*pi*codes*(1:Kmax)/1024), sin(2*pi*codes*(1:Kmax)/1024)];
hat=zeros(size(truth));
measWin=truth(idxW,:)+noiseLsb*randn(rngS,numel(idxW),2);
for ch=1:2
    % L2正则化（lambda=1e-4）防止窗边界过拟合
    coef=(PhiObs'*PhiObs+1e-4*eye(size(PhiObs,2)))\(PhiObs'*measWin(:,ch));
    hat(:,ch)=PhiAll*coef;
end
% 窗外用步长32测量平滑拼接
outerIdx=find(mask & ~inWin);
hat(~inWin,:)=interp1(codes([outerIdx;idxW]),[meas(ismember(idx,outerIdx),:);measWin],codes(~inWin),'linear','extrap');
st=calc_st(truth,hat,mask,inWin,lsb);
end

function [hat,st]=fit_spline_noise(codes,truth,mask,inWin,noiseLsb,rngS,lsb)
idx=find(mask);
meas=truth(idx,:)+noiseLsb*randn(rngS,numel(idx),2);
hat=zeros(size(truth));
for ch=1:2
    hat(:,ch)=interp1(codes(idx),meas(:,ch),codes,'spline');
end
st=calc_st(truth,hat,mask,inWin,lsb);
end

function [hat,st]=fit_dense_noise(codes,truth,mask,inWin,noiseLsb,rngS,lsb)
idx=find(mask);
meas=truth(idx,:)+noiseLsb*randn(rngS,numel(idx),2);
hat=zeros(size(truth));
for ch=1:2
    hat(:,ch)=interp1(codes(idx),meas(:,ch),codes,'linear');
end
st=calc_st(truth,hat,mask,inWin,lsb);
end

function st=calc_st(truth,hat,mask,inWin,lsb)
res=truth-hat;
unseen=inWin & ~mask;
st=struct('res_all_rms_lsb',sqrt(mean(res(inWin,:).^2,'all')), ...
    'res_all_rms_uV',1e6*lsb*sqrt(mean(res(inWin,:).^2,'all')), ...
    'res_unseen_rms_uV',1e6*lsb*sqrt(mean(res(unseen,:).^2,'all')));
end

function [row,phase]=run_one_p(c,K,stream,point,seedIdx,seedVec,spec,s65,cal62,op)
c.p.dac_bits=12;c.dacStep=2^-12;
c.p.adc_bits=16;c.adcStep=2/2^16;c.adcMin=-1;c.adcMax=1-c.adcStep;
c.p.adc_noise_rms=20e-6;c.p.adc_dither_lsb_rms=0;
lo=-2048;hi=2047;codes=(-2048:2047)';
y_hat=repmat(codes,1,2)+spec.delta_hat;
qcfg=struct('step',c.dacStep,'low_code',lo,'high_code',hi,'shape',true,'ideal_continuous',false, ...
    'coefficient',2-2^-14-2^-20,'project',(2/c.n)*K.drive','delta_true',spec.delta_true, ...
    'y_hat',y_hat,'has_cal',true,'fxp_frac_bits',spec.fxp_frac_bits,'yhat_int',[], ...
    'settling_en',spec.settling_en,'tau_rise_s',spec.tau_rise_s,'tau_fall_s',spec.tau_fall_s, ...
    'major_carry_glitch_V',spec.major_carry_glitch_V,'leakage_en',spec.leakage_en, ...
    'dc_offset_V',spec.dc_offset_V,'bleed_ratio',spec.bleed_ratio, ...
    'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);
if spec.fxp_frac_bits>0,qcfg.yhat_int=round(y_hat*(2^spec.fxp_frac_bits));end
[f,st]=adc55_fast_run(c,K,stream,false,ones(op.frames,1),false,@(v,h)dac70_quantize(v,h,qcfg));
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
    'arm',spec.name,'dac',12,'adc',16,'span',2,'clips',clips,'valid_frames',nnz(valid), ...
    'peak_pin_V',st.peak_V,'margin_pin_V',st.min_margin_V,'pass',pass,'wrong_late',wrongLate, ...
    'counts',counts,'mean_rates',avg,'carrier_uV',1e6*sqrt(q.carrier_sum_sq_V2/(2*q.frames)), ...
    'sample_rms_uV',1e6*sqrt(q.sample_sum_sq_V2/(2*q.frames*c.n)));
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
