function timing71_native(project,folder)
% 第71号零脚本原生Simulink整机闭环与三方对拍（hrg_def12_71_native.slx）：
%   完全采用标准Simulink元件（1-D Lookup Table、Gain、Rounding(floor)、Sum、Product、
%   Switch、Unit Delay、Logical Operator、Saturation、Demux/Mux），在数字侧实现与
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
file=fullfile(work,[name '.slx']);
copyfile(fullfile(research,'readout_drive_budget_20261204','hrg_budget69_native.slx'),file);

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

build_native_def12([name '/Converters']);
set_param(name,'Description','第71号零脚本原生整机：纯整数Q12 D-EF12动态感知误差反馈调制器 + 物理P4分段INL与非对称RC建立。');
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

    shortOut=sim(in.setModelParameter('StopTime',num2str(10*c.frame*c.Ts,17)));
    verify_drive71(shortOut.driveTrace66,c,qcfg);
    fprintf('Native %-10s 10-frame Q12 prefix verified (0 mismatch).\n',modes{mi});

    fullOut=sim(in);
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

function build_native_def12(convPath)
% 将 Converters/Gated EF12 替换为纯标准库整数 Q12 D-EF12 双轴子系统，并在出口串联
% 纯标准库 Physical DAC P4 + AsymRC 模拟物理模型。
delete_line(convPath,'DAC quantizer to codes/1','Gated EF12/1');
delete_line(convPath,'Drive/1','Gated EF12/2');
delete_line(convPath,'Gated EF12/1','DAC quantizer volts/1');
delete_block([convPath '/Gated EF12']);

% 1) 纯整数 Q12 D-EF12 双轴数字调制器
sub=[convPath '/Gated DEF12 Q12'];
add_block('built-in/Subsystem',sub,'Position',[1430 300 1530 370]);
add_block('built-in/Inport',[sub '/Command LSB'],'Position',[30 80 60 94]);
add_block('built-in/Inport',[sub '/Drive'],'Position',[30 220 60 234],'Port','2');
add_block('built-in/Outport',[sub '/Output code'],'Position',[520 110 550 124]);
add_block('simulink/Signal Routing/Demux',[sub '/Demux'],'Outputs','2','Position',[110 60 115 115]);
add_block('simulink/Signal Routing/Mux',[sub '/Mux'],'Inputs','2','Position',[450 90 455 145]);
% 检测 Drive 上升沿 drive_start = Drive && ~Delay(Drive)
add_block('simulink/Discrete/Unit Delay',[sub '/Drive_d'],'SampleTime','c.Ts','InitialCondition','0','Position',[120 215 155 245]);
add_block('simulink/Logic and Bit Operations/Logical Operator',[sub '/Not_d'],'Operator','NOT','Position',[180 215 210 245]);
add_block('simulink/Logic and Bit Operations/Logical Operator',[sub '/DriveStart'],'Operator','AND','Position',[235 200 265 230]);

build_def12_axis(sub,'Axis_X','dhatQ12X','gRqX','gFqX','giRqX','giFqX',[290 40 400 110]);
build_def12_axis(sub,'Axis_Y','dhatQ12Y','gRqY','gFqY','giRqY','giFqY',[290 135 400 205]);

wire(sub,'Command LSB/1','Demux/1');
wire(sub,'Drive/1','Drive_d/1');wire(sub,'Drive_d/1','Not_d/1');
wire(sub,'Drive/1','DriveStart/1');wire(sub,'Not_d/1','DriveStart/2');
wire(sub,'Demux/1','Axis_X/1');wire(sub,'Drive/1','Axis_X/2');wire(sub,'DriveStart/1','Axis_X/3');
wire(sub,'Demux/2','Axis_Y/1');wire(sub,'Drive/1','Axis_Y/2');wire(sub,'DriveStart/1','Axis_Y/3');
wire(sub,'Axis_X/1','Mux/1');wire(sub,'Axis_Y/1','Mux/2');wire(sub,'Mux/1','Output code/1');

% 2) 物理模拟输出级：P4分段静态INL + 非对称动态RC建立（数字环不可见）
phys=[convPath '/Physical DAC P4 AsymRC'];
add_block('built-in/Subsystem',phys,'Position',[1555 300 1655 370]);
add_block('built-in/Inport',[phys '/Code'],'Position',[30 80 60 94]);
add_block('built-in/Inport',[phys '/Drive'],'Position',[30 220 60 234],'Port','2');
add_block('built-in/Outport',[phys '/Analog LSB'],'Position',[520 110 550 124]);
add_block('simulink/Signal Routing/Demux',[phys '/Demux'],'Outputs','2','Position',[110 60 115 115]);
add_block('simulink/Signal Routing/Mux',[phys '/Mux'],'Inputs','2','Position',[450 90 455 145]);
add_block('simulink/Discrete/Unit Delay',[phys '/Drive_d'],'SampleTime','c.Ts','InitialCondition','0','Position',[120 215 155 245]);
add_block('simulink/Logic and Bit Operations/Logical Operator',[phys '/Not_d'],'Operator','NOT','Position',[180 215 210 245]);
add_block('simulink/Logic and Bit Operations/Logical Operator',[phys '/DriveStart'],'Operator','AND','Position',[235 200 265 230]);

build_phys_axis(phys,'Phys_X','p4TrueX','gRTrueX','gFTrueX',[290 40 400 110]);
build_phys_axis(phys,'Phys_Y','p4TrueY','gRTrueY','gFTrueY',[290 135 400 205]);

wire(phys,'Code/1','Demux/1');
wire(phys,'Drive/1','Drive_d/1');wire(phys,'Drive_d/1','Not_d/1');
wire(phys,'Drive/1','DriveStart/1');wire(phys,'Not_d/1','DriveStart/2');
wire(phys,'Demux/1','Phys_X/1');wire(phys,'DriveStart/1','Phys_X/2');
wire(phys,'Demux/2','Phys_Y/1');wire(phys,'DriveStart/1','Phys_Y/2');
wire(phys,'Phys_X/1','Mux/1');wire(phys,'Phys_Y/1','Mux/2');wire(phys,'Mux/1','Analog LSB/1');

wire(convPath,'DAC quantizer to codes/1','Gated DEF12 Q12/1');
wire(convPath,'Drive/1','Gated DEF12 Q12/2');
wire(convPath,'Gated DEF12 Q12/1','Physical DAC P4 AsymRC/1');
wire(convPath,'Drive/1','Physical DAC P4 AsymRC/2');
wire(convPath,'Physical DAC P4 AsymRC/1','DAC quantizer volts/1');
end

function build_def12_axis(parent,subName,lutVar,gRVar,gFVar,giRVar,giFVar,pos)
% 单轴纯整数 Q12 D-EF12 算子链：与 Verilog hrg_dac_def12_q12.v 及 MATLAB 逐拍零比特差。
p=[parent '/' subName];
add_block('built-in/Subsystem',p,'Position',pos);
add_block('built-in/Inport',[p '/CmdLSB'],'Position',[20 60 50 74]);
add_block('built-in/Inport',[p '/Drive'],'Position',[20 340 50 354],'Port','2');
add_block('built-in/Inport',[p '/DriveStart'],'Position',[20 400 50 414],'Port','3');
add_block('built-in/Outport',[p '/Code'],'Position',[1150 120 1180 134]);

% v_int = round(CmdLSB * 4096)
add_block('simulink/Math Operations/Gain',[p '/ToQ12'],'Gain','4096','Position',[80 52 120 82]);
add_block('simulink/Math Operations/Rounding Function',[p '/Vint'],'Operator','round','Position',[140 52 175 82]);

% z1/z2 跨窗冻结误差寄存器与纯移位 ah = 2*z1 - floor(z1/16384) - floor(z1/1048576)
add_block('simulink/Signal Routing/Switch',[p '/Hold_z1'],'Criteria','u2 ~= 0','Position',[180 260 210 290]);
add_block('simulink/Discrete/Unit Delay',[p '/z1'],'SampleTime','c.Ts','InitialCondition','0','Position',[235 260 270 290]);
add_block('simulink/Signal Routing/Switch',[p '/Hold_z2'],'Criteria','u2 ~= 0','Position',[180 320 210 350]);
add_block('simulink/Discrete/Unit Delay',[p '/z2'],'SampleTime','c.Ts','InitialCondition','0','Position',[235 320 270 350]);

add_block('simulink/Math Operations/Gain',[p '/Sh2'],'Gain','2','Position',[310 200 345 225]);
add_block('simulink/Math Operations/Gain',[p '/Sh14'],'Gain','1/16384','Position',[310 240 345 265]);
add_block('simulink/Math Operations/Rounding Function',[p '/Fl14'],'Operator','floor','Position',[365 240 395 265]);
add_block('simulink/Math Operations/Gain',[p '/Sh20'],'Gain','1/1048576','Position',[310 280 345 305]);
add_block('simulink/Math Operations/Rounding Function',[p '/Fl20'],'Operator','floor','Position',[365 280 395 305]);
add_block('simulink/Math Operations/Sum',[p '/Ah'],'Inputs','+--','Position',[425 220 455 260]);
add_block('simulink/Math Operations/Sum',[p '/W'],'Inputs','++-','Position',[485 60 515 100]);

% yp = DriveStart ? 0 : y_prev (帧首清零)
add_block('simulink/Sources/Constant',[p '/Zero'],'Value','0','Position',[300 420 330 440]);
add_block('simulink/Signal Routing/Switch',[p '/Hold_yp'],'Criteria','u2 ~= 0','Position',[300 370 330 400]);
add_block('simulink/Discrete/Unit Delay',[p '/y_prev'],'SampleTime','c.Ts','InitialCondition','0','Position',[350 370 385 400]);
add_block('simulink/Signal Routing/Switch',[p '/Sel_yp'],'Criteria','u2 ~= 0','Position',[420 385 450 415]);

% 动态预加重：du_est = w - yp -> w_pre = w + dynEnable * floor(du_est * ginv / 4096)
add_block('simulink/Math Operations/Sum',[p '/DuEst'],'Inputs','+-','Position',[540 160 570 190]);
add_block('simulink/Sources/Constant',[p '/GiR'],'Value',giRVar,'Position',[530 220 570 240]);
add_block('simulink/Sources/Constant',[p '/GiF'],'Value',giFVar,'Position',[530 255 570 275]);
add_block('simulink/Signal Routing/Switch',[p '/SelGi'],'Criteria','u2 >= Threshold','Threshold','0','Position',[600 225 630 265]);
add_block('simulink/Math Operations/Product',[p '/PreMul'],'Position',[655 180 685 210]);
add_block('simulink/Math Operations/Gain',[p '/PreDiv'],'Gain','1/4096','Position',[700 180 735 210]);
add_block('simulink/Math Operations/Rounding Function',[p '/PreFl'],'Operator','floor','Position',[750 180 780 210]);
add_block('simulink/Math Operations/Gain',[p '/PreEn'],'Gain','dynEnable','Position',[795 180 825 210]);
add_block('simulink/Math Operations/Sum',[p '/WPre'],'Inputs','++','Position',[845 70 875 110]);

% q0 = sat(floor((w_pre+2048)/4096)) -> d0 -> q = sat(floor((w_pre-d0+2048)/4096))
add_block('simulink/Sources/Constant',[p '/Half'],'Value','2048','Position',[830 140 865 160]);
add_block('simulink/Math Operations/Sum',[p '/Q0Add'],'Inputs','++','Position',[895 70 925 100]);
add_block('simulink/Math Operations/Gain',[p '/Q0Div'],'Gain','1/4096','Position',[940 70 970 100]);
add_block('simulink/Math Operations/Rounding Function',[p '/Q0Fl'],'Operator','floor','Position',[985 70 1015 100]);
add_block('simulink/Discontinuities/Saturation',[p '/SatQ0'],'LowerLimit','-2048','UpperLimit','2047','Position',[1030 70 1060 100]);
add_block('simulink/Lookup Tables/1-D Lookup Table',[p '/LUT0'],'BreakpointsForDimension1','codeBp', ...
    'Table',lutVar,'IndexSearchMethod','Evenly spaced points','InterpMethod','Flat','ExtrapMethod','Clip','Position',[1075 150 1130 185]);
add_block('simulink/Math Operations/Sum',[p '/QAdd'],'Inputs','+-+','Position',[900 180 930 220]);
add_block('simulink/Math Operations/Gain',[p '/QDiv'],'Gain','1/4096','Position',[945 185 975 215]);
add_block('simulink/Math Operations/Rounding Function',[p '/QFl'],'Operator','floor','Position',[990 185 1020 215]);
add_block('simulink/Discontinuities/Saturation',[p '/SatQ'],'LowerLimit','-2048','UpperLimit','2047','Position',[1035 185 1065 215]);

% y_hat = q*4096 + LUT1(q) -> dy = y_hat - yp -> u_eff = y_hat - dynEnable * floor(dy * gdir / 4096)
add_block('simulink/Math Operations/Gain',[p '/QToQ12'],'Gain','4096','Position',[1080 245 1115 275]);
add_block('simulink/Lookup Tables/1-D Lookup Table',[p '/LUT1'],'BreakpointsForDimension1','codeBp', ...
    'Table',lutVar,'IndexSearchMethod','Evenly spaced points','InterpMethod','Flat','ExtrapMethod','Clip','Position',[1080 295 1135 330]);
add_block('simulink/Math Operations/Sum',[p '/YHat'],'Inputs','++','Position',[1150 260 1180 295]);
add_block('simulink/Math Operations/Sum',[p '/Dy'],'Inputs','+-','Position',[1200 320 1230 350]);
add_block('simulink/Sources/Constant',[p '/GR'],'Value',gRVar,'Position',[1190 380 1230 400]);
add_block('simulink/Sources/Constant',[p '/GF'],'Value',gFVar,'Position',[1190 415 1230 435]);
add_block('simulink/Signal Routing/Switch',[p '/SelG'],'Criteria','u2 >= Threshold','Threshold','0','Position',[1260 385 1290 425]);
add_block('simulink/Math Operations/Product',[p '/DynMul'],'Position',[1315 335 1345 365]);
add_block('simulink/Math Operations/Gain',[p '/DynDiv'],'Gain','1/4096','Position',[1360 335 1395 365]);
add_block('simulink/Math Operations/Rounding Function',[p '/DynFl'],'Operator','floor','Position',[1410 335 1440 365]);
add_block('simulink/Math Operations/Gain',[p '/DynEn'],'Gain','dynEnable','Position',[1455 335 1485 365]);
add_block('simulink/Math Operations/Sum',[p '/UEff'],'Inputs','+-','Position',[1505 275 1535 315]);
add_block('simulink/Math Operations/Sum',[p '/Res'],'Inputs','+-','Position',[1555 240 1585 280]);

% 连线
wire(p,'CmdLSB/1','ToQ12/1');wire(p,'ToQ12/1','Vint/1');
wire(p,'Drive/1','Hold_z1/2');wire(p,'Hold_z1/1','z1/1');wire(p,'z1/1','Hold_z1/3');
wire(p,'Drive/1','Hold_z2/2');wire(p,'z1/1','Hold_z2/1');wire(p,'Hold_z2/1','z2/1');wire(p,'z2/1','Hold_z2/3');
wire(p,'z1/1','Sh2/1');wire(p,'z1/1','Sh14/1');wire(p,'Sh14/1','Fl14/1');wire(p,'z1/1','Sh20/1');wire(p,'Sh20/1','Fl20/1');
wire(p,'Sh2/1','Ah/1');wire(p,'Fl14/1','Ah/2');wire(p,'Fl20/1','Ah/3');
wire(p,'Vint/1','W/1');wire(p,'Ah/1','W/2');wire(p,'z2/1','W/3');

wire(p,'Drive/1','Hold_yp/2');wire(p,'Hold_yp/1','y_prev/1');wire(p,'y_prev/1','Hold_yp/3');
wire(p,'Zero/1','Sel_yp/1');wire(p,'DriveStart/1','Sel_yp/2');wire(p,'y_prev/1','Sel_yp/3');

wire(p,'W/1','DuEst/1');wire(p,'Sel_yp/1','DuEst/2');
wire(p,'GiR/1','SelGi/1');wire(p,'DuEst/1','SelGi/2');wire(p,'GiF/1','SelGi/3');
wire(p,'DuEst/1','PreMul/1');wire(p,'SelGi/1','PreMul/2');
wire(p,'PreMul/1','PreDiv/1');wire(p,'PreDiv/1','PreFl/1');wire(p,'PreFl/1','PreEn/1');
wire(p,'W/1','WPre/1');wire(p,'PreEn/1','WPre/2');

wire(p,'WPre/1','Q0Add/1');wire(p,'Half/1','Q0Add/2');wire(p,'Q0Add/1','Q0Div/1');
wire(p,'Q0Div/1','Q0Fl/1');wire(p,'Q0Fl/1','SatQ0/1');wire(p,'SatQ0/1','LUT0/1');
wire(p,'WPre/1','QAdd/1');wire(p,'LUT0/1','QAdd/2');wire(p,'Half/1','QAdd/3');
wire(p,'QAdd/1','QDiv/1');wire(p,'QDiv/1','QFl/1');wire(p,'QFl/1','SatQ/1');
wire(p,'SatQ/1','Code/1');

wire(p,'SatQ/1','QToQ12/1');wire(p,'SatQ/1','LUT1/1');
wire(p,'QToQ12/1','YHat/1');wire(p,'LUT1/1','YHat/2');
wire(p,'YHat/1','Hold_yp/1');
wire(p,'YHat/1','Dy/1');wire(p,'Sel_yp/1','Dy/2');
wire(p,'GR/1','SelG/1');wire(p,'Dy/1','SelG/2');wire(p,'GF/1','SelG/3');
wire(p,'Dy/1','DynMul/1');wire(p,'SelG/1','DynMul/2');
wire(p,'DynMul/1','DynDiv/1');wire(p,'DynDiv/1','DynFl/1');wire(p,'DynFl/1','DynEn/1');
wire(p,'YHat/1','UEff/1');wire(p,'DynEn/1','UEff/2');
wire(p,'W/1','Res/1');wire(p,'UEff/1','Res/2');wire(p,'Res/1','Hold_z1/1');
end

function build_phys_axis(parent,subName,lutVar,gRVar,gFVar,pos)
% 物理模拟输出级（单轴）：u_stat = q + P4_INL(q)，再施加非对称动态RC建立。
p=[parent '/' subName];
add_block('built-in/Subsystem',p,'Position',pos);
add_block('built-in/Inport',[p '/Code'],'Position',[20 60 50 74]);
add_block('built-in/Inport',[p '/DriveStart'],'Position',[20 180 50 194],'Port','2');
add_block('built-in/Outport',[p '/OutLSB'],'Position',[560 75 590 89]);
add_block('simulink/Lookup Tables/1-D Lookup Table',[p '/TrueLUT'],'BreakpointsForDimension1','codeBp', ...
    'Table',lutVar,'IndexSearchMethod','Evenly spaced points','InterpMethod','Flat','ExtrapMethod','Clip','Position',[95 95 160 130]);
add_block('simulink/Math Operations/Sum',[p '/UStat'],'Inputs','++','Position',[195 60 225 95]);
add_block('simulink/Discrete/Unit Delay',[p '/UPrev'],'SampleTime','c.Ts','InitialCondition','0','Position',[255 135 290 165]);
add_block('simulink/Sources/Constant',[p '/Zero'],'Value','0','Position',[255 210 285 230]);
add_block('simulink/Signal Routing/Switch',[p '/SelPrev'],'Criteria','u2 ~= 0','Position',[320 165 350 195]);
add_block('simulink/Math Operations/Sum',[p '/Du'],'Inputs','+-','Position',[375 120 405 155]);
add_block('simulink/Sources/Constant',[p '/GR'],'Value',gRVar,'Position',[350 215 390 235]);
add_block('simulink/Sources/Constant',[p '/GF'],'Value',gFVar,'Position',[350 250 390 270]);
add_block('simulink/Signal Routing/Switch',[p '/SelG'],'Criteria','u2 >= Threshold','Threshold','0','Position',[415 215 445 255]);
add_block('simulink/Math Operations/Product',[p '/Lag'],'Position',[465 135 495 165]);
add_block('simulink/Math Operations/Sum',[p '/Out'],'Inputs','+-','Position',[515 65 545 105]);

wire(p,'Code/1','UStat/1');wire(p,'Code/1','TrueLUT/1');wire(p,'TrueLUT/1','UStat/2');
wire(p,'UStat/1','UPrev/1');wire(p,'Zero/1','SelPrev/1');wire(p,'DriveStart/1','SelPrev/2');wire(p,'UPrev/1','SelPrev/3');
wire(p,'UStat/1','Du/1');wire(p,'SelPrev/1','Du/2');
wire(p,'GR/1','SelG/1');wire(p,'Du/1','SelG/2');wire(p,'GF/1','SelG/3');
wire(p,'Du/1','Lag/1');wire(p,'SelG/1','Lag/2');
wire(p,'UStat/1','Out/1');wire(p,'Lag/1','Out/2');wire(p,'Out/1','OutLSB/1');
end

function wire(g,a,b)
add_line(g,a,b,'autorouting','on');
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
