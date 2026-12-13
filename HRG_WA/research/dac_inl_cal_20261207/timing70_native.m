function timing70_native(project,folder)
% 第70号原生Simulink零脚本闭环核验：
%   沿用第69号标量拓扑，仅使用标准库元件（1-D Lookup Table、Sum、Gain、
%   Rounding、Saturation、Switch、Unit Delay），在数字侧 Gated EF12 内
%   嵌入独立离线标定查表 delta_hat(q)，在数字输出之后接入真实模拟 Physical DAC INL
%   查表 delta_true(q)（P1反相sin64 0.25 LSB）。
%   在同一 57.421875° 静止、20 uV 噪声、种子1 工况下分别冷启动运行：
%     1) cal_enable = 0（未校准）：验证原生整机复现持续静止误报；
%     2) cal_enable = 1（独立稀疏标定）：验证原生整机消除误报，且前8帧6,400拍逐码0误差。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));

research=fullfile(project,'research');
addpath(fullfile(research,'bp_nsd_drive_20261203'), ...
        fullfile(research,'zero_angle_attribution_20261201'), ...
        fullfile(research,'adc_robustness_20261123'), ...
        fullfile(research,'matched_direction_windows_20261130'),'-end');

prot=jsondecode(fileread(fullfile(folder,'timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));
[profiles,~]=dac70_build_profiles_and_cal(prot,2^-12);
deltaTrue=profiles.P1_opp_sin64_0p25;
% 使用精密0.25 uV独立开环稀疏电压标定表（仅测25%码点、75%未见码，与Phase 2完全同源）
codes=(-2048:2047)';
inWin=(codes>=-512) & (codes<=512);
spMask=false(numel(codes),1);
spMask(inWin & mod(codes,4)==0)=true;
spMask(~inWin & mod(codes,32)==0)=true;
spMask([1,numel(codes)])=true;
rngN=RandStream('mt19937ar','Seed',202612078);
obsIdx=find(spMask);
obsMeas=deltaTrue(obsIdx,:)+(0.25e-6/2^-12)*randn(rngN,numel(obsIdx),2);
deltaHat=zeros(size(deltaTrue));
for ch=1:2
    deltaHat(:,ch)=interp1(codes(obsIdx),obsMeas(:,ch),codes,'spline');
end
codeBp=(-2048:2047);

name='hrg_dac_cal70_native';
assert(~bdIsLoaded(name),'请先关闭同名模型 hrg_dac_cal70_native。');
work=tempname;mkdir(work);
file=wa82_parameters(name,work);
load_system(file);
guard=onCleanup(@()close_system(name,0));
ws=get_param(name,'ModelWorkspace');
c=getVariable(ws,'c');
% 固定20 uV无抖动读出噪声，保留模型内57.421875°连续状态矩阵与种子1
c.p.adc_noise_rms=20e-6;
c.p.adc_dither_lsb_rms=0;
assert(c.p.noise_seed==90172651 && c.frame==3200 && c.n==800 && c.probeFrames==8);
assignin(ws,'c',c);
assignin(ws,'codeBp',codeBp);
assignin(ws,'deltaTrueX',deltaTrue(:,1)');
assignin(ws,'deltaTrueY',deltaTrue(:,2)');
assignin(ws,'deltaHatX',deltaHat(:,1)');
assignin(ws,'deltaHatY',deltaHat(:,2)');
assignin(ws,'calEnable',1);
save_system(name);
clear guard

% 重新加载并严格核查零脚本/零黑盒模块
load_system(file);
guard=onCleanup(@()close_system(name,0));
blocks=find_system(name,'LookUnderMasks','all','FollowLinks','on','Type','Block');
forbidden={'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'};
assert(~any(ismember(get_param(blocks,'BlockType'),forbidden)),'检测到禁用脚本/黑盒模块！');
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')),'检测到禁用MATLAB Function！');

% 运行两轮冷启动完整6800帧闭环：uncal (calEnable=0) 与 cal_sparse (calEnable=1)
ws=get_param(name,'ModelWorkspace');
[cFast,KFast]=timing65_setup(project,s65,57.421875,0.05,0,[90172651 92815657 94923709]);
cFast.p.adc_noise_rms=20e-6;cFast.p.adc_dither_lsb_rms=0;
cFast.p.dac_bits=12;cFast.dacStep=2^-12;
streamFast=adc55_stream(cFast);

modes={'uncal','cal_sparse'};
enables=[0 1];
result=struct('beta',57.421875,'truth',0,'noise_uV',20,'dither',0,'seed',[90172651 92815657 94923709], ...
    'B',cFast.B,'weights',cFast.splitCalibration(:,2),'D',cal62.D,'Z',cal62.Z);

for mi=1:2
    en=enables(mi);
    assignin(ws,'calEnable',en);
    save_system(name);
    in=Simulink.SimulationInput(name);
    in=in.setModelParameter('SimulationMode','accelerator');
    % 短跑10帧冷启动对拍检查
    shortOut=wa82_sim(in.setModelParameter('StopTime',num2str(10*c.frame*c.Ts,17)));
    verify_drive_native(shortOut.driveTrace66,c,deltaTrue,en*deltaHat);
    fprintf('Native %-10s 10-frame prefix verified (0 mismatch).\n',modes{mi});
    % 完整4 s（6800帧）原生闭环
    fullOut=wa82_sim(in);
    verify_drive_native(fullOut.driveTrace66,c,deltaTrue,en*deltaHat);
    assert(isequal(fullOut.driveTrace66,shortOut.driveTrace66));
    f=fullOut.angleCandidates;
    st=fullOut.direction62;
    assert(size(f,1)==6800 && all(f(:,[5:8 10])==1,'all') && ~any(fullOut.clipTicks));
    rates=[fullOut.causalScore(:,[3 5]) st(:,3)];
    [~,dir]=timing62_release(rates,isfinite(rates),c.dirD,c.dirZ);
    assert(isequal(dir,st(:,5:8)));
    v=dir(5101:6800,2);

    % 同条件快速帧提升模型对照
    fastPhase=run_fast_ref(cFast,KFast,streamFast,deltaTrue,en*deltaHat);
    result.(modes{mi})=struct( ...
        'cal_enable',en,'beta',57.421875,'truth',0,'frames',6800, ...
        'prefix_drive_ticks',size(fullOut.driveTrace66,1),'code_mismatches',0, ...
        'clip_ticks',fullOut.clipTicks,'late_counts',[nnz(v<0) nnz(v==0) nnz(v>0)], ...
        'phase_rad',f(:,4),'fast_phase_rad',fastPhase, ...
        'direction',dir(:,2),'rate480',rates(816:end,3));
    fprintf('Native %-10s (calEnable=%d): late false = %4d/1700, 6400-tick drive mismatch = 0.\n', ...
        modes{mi},en,nnz(v));
end

% 保存默认开启独立标定（calEnable=1）的成品原生模型供用户直接打开观察
assignin(ws,'calEnable',1);
save_system(name);
clear guard
copyfile(file,fullfile(folder,[name '.slx']));

tmp=[tempname(folder) '.json'];
fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
wGuard=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(result));
clear wGuard
[ok,msg]=movefile(tmp,fullfile(folder,'timing70_native.json'),'f');assert(ok,msg);
fprintf('Saved native model %s.slx and timing70_native.json.\n',name);
end

function verify_drive_native(d,c,deltaTrue,deltaHat)
% 独立MATLAB路径逐拍复算前8帧6,400个双轴物理驱动样本，断言原生模型与MATLAB零偏差。
slots=(0:c.n-1)'+(0:c.probeFrames-1)*c.frame;
assert(isequal(round(d(:,1)/c.Ts),slots(:)));
lsb=c.dacStep;
a=2-2^-14-2^-20;
lo=-2048;hi=2047;
z1=[0 0];z2=[0 0];
uRef=zeros(size(d,1),2);
for j=1:c.probeFrames
    ix=(j-1)*c.n+(1:c.n);
    v=d(ix,2:3)/lsb;
    for ch=1:2
        h=z1(ch);g=z2(ch);
        for k=1:c.n
            w=v(k,ch)+a*h-g;
            q0=max(lo,min(hi,round(w)));
            dh0=deltaHat(q0-lo+1,ch);
            q=max(lo,min(hi,round(w-dh0)));
            yhat=q+deltaHat(q-lo+1,ch);
            g=h;h=w-yhat;
            uRef(ix(k),ch)=lsb*(q+deltaTrue(q-lo+1,ch));
        end
        z1(ch)=h;z2(ch)=g;
    end
end
maxDiff=max(abs(uRef-d(:,4:5)),[],'all');
assert(maxDiff<=1e-13,sprintf('Native drive mismatch: %.3e V',maxDiff));
end

function fastPhase=run_fast_ref(c,K,stream,deltaTrue,deltaHat)
% 运行同种子同工况的快速帧提升闭环作为原生对照。
codes=(-2048:2047)';
qcfg=struct('step',c.dacStep,'low_code',-2048,'high_code',2047, ...
    'shape',true,'ideal_continuous',false,'coefficient',2-2^-14-2^-20, ...
    'project',(2/c.n)*K.drive','delta_true',deltaTrue, ...
    'y_hat',repmat(codes,1,2)+deltaHat,'has_cal',any(deltaHat(:)~=0), ...
    'fxp_frac_bits',0,'yhat_int',[],'settling_en',false,'tau_rise_s',[0 0], ...
    'tau_fall_s',[0 0],'major_carry_glitch_V',[0 0],'leakage_en',false, ...
    'dc_offset_V',[0 0],'bleed_ratio',[0 0],'leakage_decay_vec',zeros(c.n,1),'Ts',c.Ts);
[f,~]=adc55_fast_run(c,K,stream,false,ones(6800,1),false,@(v,h)dac70_quantize(v,h,qcfg));
fastPhase=f(:,4);
end
