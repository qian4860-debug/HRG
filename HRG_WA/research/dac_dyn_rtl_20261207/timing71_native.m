function timing71_native(project,folder)
% 第71号零脚本原生Simulink整机闭环与三方对拍（hrg_def12_71_native.slx）：
%   完全采用标准Simulink元件（1-D Lookup Table、Gain、Rounding(floor)、Sum、Product、
%   Switch、Unit Delay、Logical Operator、Saturation），在数字侧实现与
%   Verilog RTL (hrg_dac_def12_q12.v) 和 MATLAB (dac71_def12_q12.m) 逐比特一致的
%   纯整数 Q12 动态感知带通误差反馈调制器（D-EF12），在模拟出口接入 P4 真实分段 INL
%   与非对称动态 RC 建立（18/22 ns vs 24/16 ns）。
%   冷启动运行 57.421875° 静止、20 uV、种子 1 双工况（6,800 帧）：
%     1) dynEnable = 0（无动态补偿）：复现 1,700/1,700 静止全误报；
%     2) dynEnable = 1（D-EF12 Q12）：压降至 0/1,700 误报，且前 8 帧 6,400 拍 0 码差。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));

research=fullfile(project,'research');
addpath(fullfile(research,'dac_inl_cal_20261207'), ...
        fullfile(research,'bp_nsd_drive_20261203'), ...
        fullfile(research,'zero_angle_attribution_20261201'), ...
        fullfile(research,'adc_robustness_20261123'), ...
        fullfile(research,'matched_direction_windows_20261130'),'-end');

prot71=jsondecode(fileread(fullfile(folder,'timing71_protocol.json')));
prot70=jsondecode(fileread(fullfile(research,'dac_inl_cal_20261207','timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));

% 同源构造 P4 静态真实INL、0.25 uV 独立标定Q12表及0.5%阶跃动态标定系数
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

name='hrg_def12_71_native';
assert(~bdIsLoaded(name),'请关闭同名模型 hrg_def12_71_native。');
work=tempname;mkdir(work);
file=wa82_parameters(name,work);
load_system(file);
guard=onCleanup(@()close_system(name,0));
ws=get_param(name,'ModelWorkspace');
c=getVariable(ws,'c');
c.p.adc_noise_rms=20e-6;c.p.adc_dither_lsb_rms=0;
Ts=c.Ts;
pm=prot71.physical_dac_model;
tauR=pm.tau_rise_ns(:)'*1e-9;tauF=pm.tau_fall_ns(:)'*1e-9;
gRTrue=(tauR/Ts).*(1-exp(-Ts./tauR));
gFTrue=(tauF/Ts).*(1-exp(-Ts./tauF));
eNom=prot71.dynamic_bench_calibration.step_cal_errors_pct.nominal(:)'/100;
gRh=gRTrue.*(1+eNom(1:2));gFh=gFTrue.*(1+eNom(3:4));
gR_q=round(gRh*4096);gF_q=round(gFh*4096);
giR_q=round((gRh./(1-gRh))*4096);giF_q=round((gFh./(1-gFh))*4096);

assignin(ws,'c',c);
assignin(ws,'codeBp',codes');
assignin(ws,'dhatQ12X',dhatQ12(:,1)');assignin(ws,'dhatQ12Y',dhatQ12(:,2)');
assignin(ws,'p4TrueX',p4True(:,1)');assignin(ws,'p4TrueY',p4True(:,2)');
assignin(ws,'gRqX',gR_q(1));assignin(ws,'gFqX',gF_q(1));
assignin(ws,'gRqY',gR_q(2));assignin(ws,'gFqY',gF_q(2));
assignin(ws,'giRqX',giR_q(1));assignin(ws,'giFqX',giF_q(1));
assignin(ws,'giRqY',giR_q(2));assignin(ws,'giFqY',giF_q(2));
assignin(ws,'gRTrueX',gRTrue(1));assignin(ws,'gFTrueX',gFTrue(1));
assignin(ws,'gRTrueY',gRTrue(2));assignin(ws,'gFTrueY',gFTrue(2));
assignin(ws,'dynEnable',1);
save_system(name);clear guard

load_system(file);guard=onCleanup(@()close_system(name,0));
blocks=find_system(name,'LookUnderMasks','all','FollowLinks','on','Type','Block');
forbidden={'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'};
assert(~any(ismember(get_param(blocks,'BlockType'),forbidden)),'检测到禁用黑盒/脚本模块！');
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')),'检测到禁用MATLAB Function！');

ws=get_param(name,'ModelWorkspace');
[cFast,KFast]=timing65_setup(project,s65,57.421875,0.05,0,[90172651 92815657 94923709]);
cFast.p.adc_noise_rms=20e-6;cFast.p.adc_dither_lsb_rms=0;
cFast.p.dac_bits=12;cFast.dacStep=2^-12;
streamFast=adc55_stream(cFast);

modes={'uncomp','def12_q12'};
enables=[0 1];
result=struct('beta',57.421875,'truth',0,'noise_uV',20,'dither',0,'seed',[90172651 92815657 94923709], ...
    'B',cFast.B,'weights',cFast.splitCalibration(:,2),'D',cal62.D,'Z',cal62.Z);

for mi=1:2
    en=enables(mi);
    assignin(ws,'dynEnable',en);
    save_system(name);
    in=Simulink.SimulationInput(name);
    in=in.setModelParameter('SimulationMode','accelerator');
    qcfg=struct('step',c.dacStep,'project',(2/c.n)*KFast.drive', ...
        'delta_true',p4True,'dhat_q12',dhatQ12,'cal_en',true,'dyn_en',en==1,'glitch_cal_en',false, ...
        'gamma_rise_q12',gR_q,'gamma_fall_q12',gF_q,'ginv_rise_q12',giR_q,'ginv_fall_q12',giF_q, ...
        'glitch_q12',[0 0],'phys_settling_en',true,'phys_glitch_en',false,'phys_leakage_en',false, ...
        'tau_rise_s',tauR,'tau_fall_s',tauF,'major_carry_glitch_V',[0 0], ...
        'dc_offset_V',[0 0],'bleed_ratio',[0 0],'leakage_decay_vec',zeros(c.n,1),'Ts',Ts);

    shortOut=wa82_sim(in.setModelParameter('StopTime',num2str(10*c.frame*c.Ts,17)));
    verify_drive71(shortOut.driveTrace66,c,qcfg);
    fprintf('Native %-10s 10-frame Q12 prefix verified (0 mismatch).\n',modes{mi});

    fullOut=wa82_sim(in);
    verify_drive71(fullOut.driveTrace66,c,qcfg);
    assert(isequal(fullOut.driveTrace66,shortOut.driveTrace66));
    f=fullOut.angleCandidates;st=fullOut.direction62;
    assert(size(f,1)==6800 && all(f(:,[5:8 10])==1,'all') && ~any(fullOut.clipTicks));
    rates=[fullOut.causalScore(:,[3 5]) st(:,3)];
    [~,dir]=timing62_release(rates,isfinite(rates),c.dirD,c.dirZ);
    assert(isequal(dir,st(:,5:8)));
    v=dir(5101:6800,2);

    [fFast,~]=adc55_fast_run(cFast,KFast,streamFast,false,ones(6800,1),false,@(vv,hh)dac71_def12_q12(vv,hh,qcfg,false));
    result.(modes{mi})=struct('dyn_enable',en,'beta',57.421875,'truth',0,'frames',6800, ...
        'prefix_drive_ticks',size(fullOut.driveTrace66,1),'code_mismatches',0, ...
        'clip_ticks',fullOut.clipTicks,'late_counts',[nnz(v<0) nnz(v==0) nnz(v>0)], ...
        'phase_rad',f(:,4),'fast_phase_rad',fFast(:,4),'direction',dir(:,2),'rate480',rates(816:end,3));
    fprintf('Native %-10s (dynEnable=%d): late false = %4d/1700, 6400-tick Q12 mismatch = 0.\n', ...
        modes{mi},en,nnz(v));
end

assignin(ws,'dynEnable',1);save_system(name);clear guard
copyfile(file,fullfile(folder,[name '.slx']));
tmp=[tempname(folder) '.json'];fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
wg=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(result));clear wg
[ok,msg]=movefile(tmp,fullfile(folder,'timing71_native.json'),'f');assert(ok,msg);
fprintf('Saved %s.slx and timing71_native.json.\n',name);
end

function verify_drive71(d,c,qcfg)
% 独立MATLAB路径逐拍复算前8帧6,400个双轴物理驱动电压，断言原生模型与MATLAB Q12零偏差。
slots=(0:c.n-1)'+(0:c.probeFrames-1)*c.frame;
assert(isequal(round(d(:,1)/c.Ts),slots(:)));
state=[];uRef=zeros(size(d,1),2);
for j=1:c.probeFrames
    ix=(j-1)*c.n+(1:c.n);
    [uRef(ix,:),state]=dac71_def12_q12(d(ix,2:3),state,qcfg,false);
end
maxDiff=max(abs(uRef-d(:,4:5)),[],'all');
assert(maxDiff<=1e-13,sprintf('Native D-EF12 drive mismatch: %.3e V',maxDiff));
end
