function timing80_native(project,folder,buildOnly)
% 第80号零脚本免总线纯标准库原生 Simulink 建模与全量 24 夹具冷启动验证脚本。
% 严格遵循 G:\HRG_WA\Gyro\ (SDM/CIC.slx, SDM/IIR.slx) 标量信号范式：
%   1. 零 BusCreator/BusSelector/BusAssignment/BusToVector/Mux/Demux/Selector/Concatenate/
%      DiscreteFir/VectorConcatenate/Reshape/MATLABFcn/S-Function/FromWorkspace；
%   2. 严禁任何 Matrix(K*u) 增益，编译期逐一核验全层次 CompiledPortWidths == 1 且零 Bus: 类型；
%   3. 顶层 6 个显式 1-D 标量输入 -> 13 个显式 1-D 标量输出，完整内置第80号四大升级：
%      - CIC_DualWindow_408: 共享双 204 帧 CIC 同步输出线性趋势 3*H2-H1 与时间对齐箱式 H2+H1；
%      - Reference_Guard_80: 425 帧边缘统一因果状态机（有界斜率干净锚点 + 持续阶跃自动重同步 + 强可观测角箱式双源门控）；
%      - Fisher_Fusion_Guard_80: 独立 I/Q 发布门槛 (s_lin >= hiS) + 冷启动 816 / 恢复 G_rec=680 帧门控；
%      - Direction_Release: 80 ms (136) / 480 ms (816) 标量零阶/一阶矩递推斜率与方向发布。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    buildOnly (1,1) logical=false
end
load_system('simulink');
p76=fullfile(project,'research','prl_serial_soc_20261208');
p79=fullfile(project,'research','reference_guard_20261209');
addpath(folder,p79,'-end');
cal=jsondecode(fileread(fullfile(p76,'timing76_fit.json')));

m='hrg_wa80_native';
slxFile=fullfile(folder,[m '.slx']);
build_wa80_busfree(m,slxFile,cal);
audit=audit_wa80_strict(m,slxFile,6,13);
fprintf('[AUDIT] %s: %d blocks | %d scalar ports | forbidden=0 | bus/mux/fir=0 | matrixGain=0 | all CompiledPortWidths==1\n', ...
    m,audit.blocks_checked,audit.scalar_ports);
if buildOnly
    disp('BUILD80_NATIVE_PASS');
    return;
end

% 冷加载已保存的 .slx 并对全部 24 组跨库夹具逐帧对拍
fxDoc=jsondecode(fileread(fullfile(folder,'timing80_parity_fixtures.json')));
c79Doc=jsondecode(fileread(fullfile(p79,'timing79_cases.json')));
fixtures=fxDoc.fixtures;
nFx=numel(fixtures);

if bdIsLoaded(m), close_system(m,0); end
load_system(slxFile);
gM=onCleanup(@()close_system(m,0)); %#ok<NASGU>

results=cell(nFx,1);
totalFrames=0;
maxErrAll=zeros(1,13);
for i=1:nFx
    if iscell(fixtures), fx=fixtures{i}; else, fx=fixtures(i); end
    [az,s3,ph,fRef,vFlag,raw]=load80_fixture_local(folder,p79,fxDoc.sensors,c79Doc,fx);
    gEn=logical(fx.guard_en);
    gRec=double(fx.g_rec);
    [held,ready,bias,rip,corr,lead,iso,corrob,resync,pred,r80,r480,dirOut]= ...
        split80_estimate(az,s3,ph,fRef,vFlag,raw,cal,gEn,gRec,double(fx.z_thr),double(fx.d_thr));

    nf=numel(az); t=(0:nf-1)';
    ds=Simulink.SimulationData.Dataset;
    ds=ds.addElement(timeseries(az,t),'az4_rad');
    ds=ds.addElement(timeseries(s3,t),'s3_norm');
    ds=ds.addElement(timeseries(ph,t),'phi2_rad');
    ds=ds.addElement(timeseries(fRef,t),'ref_df_mHz');
    ds=ds.addElement(timeseries(vFlag,t),'ref_valid');
    ds=ds.addElement(timeseries(raw,t),'raw_angle_rad');

    in=Simulink.SimulationInput(m);
    in=in.setModelParameter('StopTime',num2str(nf-1));
    in=in.setVariable('guardEn',double(gEn),'Workspace',m);
    in=in.setVariable('gRecFrames',gRec,'Workspace',m);
    o=sim(in.setExternalInput(ds));

    exps={held,double(ready),bias,rip,corr,lead,double(iso),double(corrob),double(resync),pred,r80,r480,dirOut};
    errs=zeros(1,13);
    for cIdx=1:13
        sig=o.yout.getElement(cIdx).Values;
        act=double(sig.Data(:));
        assert(isequal(size(act),size(exps{cIdx})) && all(isfinite(act)),'Shape/NaN error on port %d',cIdx);
        assert(isequal(sig.Time(:),t),'Time grid error on port %d',cIdx);
        errs(cIdx)=max(abs(act-exps{cIdx}));
    end
    maxErrAll=max(maxErrAll,errs);
    tols=[1e-9 0 1e-12 1e-12 1e-11 1e-12 0 0 0 1e-11 1e-7 1e-7 0];
    fprintf('[NATIVE %2d/%2d] %-36s | eHeld=%.2e eRdy=%d eIso=%d eCor=%d eRsy=%d eRate=%.2e eDir=%d\n', ...
        i,nFx,fx.name,errs(1),errs(2),errs(7),errs(8),errs(9),max(errs(11:12)),errs(13));
    assert(all(errs<=tols),'Simulink parity mismatch on %s: %s',fx.name,mat2str(errs));
    totalFrames=totalFrames+nf;
    results{i}=struct('name',fx.name,'frames',nf,'guard_en',gEn,'g_rec',gRec,'max_errors',errs);
end

out=struct('model',m,'audit',audit,'fixtures',nFx,'total_frames',totalFrames, ...
    'max_errors_across_all',maxErrAll,'passed',true,'cases',[results{:}]);
fid=fopen(fullfile(folder,'timing80_native.json'),'w','n','UTF-8'); assert(fid>=0);
cOut=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(out));
clear cOut
fprintf('NATIVE80_ALL_PASS fixtures=%d frames=%d blocks=%d scalar_ports=%d\n', ...
    nFx,totalFrames,audit.blocks_checked,audit.scalar_ports);
end

% =========================================================================
% 严格编译期零总线与全标量结构审计
% =========================================================================
function info=audit_wa80_strict(m,slxFile,nIn,nOut)
if bdIsLoaded(m), close_system(m,0); end
load_system(slxFile);
g=onCleanup(@()close_system(m,0)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
btypes=get_param(bl,'BlockType');
forbidden={'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace', ...
    'BusCreator','BusSelector','BusAssignment','BusToVector', ...
    'Mux','Demux','Selector','Concatenate','DiscreteFir','VectorConcatenate','Reshape'};
badHit=intersect(unique(btypes),forbidden);
assert(isempty(badHit),'检测到禁用模块: %s',strjoin(badHit,', '));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')),'检测到 MATLAB Function!');
gains=find_system(m,'LookUnderMasks','all','BlockType','Gain');
for ii=1:numel(gains)
    assert(strcmp(get_param(gains{ii},'Multiplication'),'Element-wise(K.*u)'),'禁止矩阵增益: %s',gains{ii});
end
rootIns=find_system(m,'SearchDepth',1,'BlockType','Inport');
rootOuts=find_system(m,'SearchDepth',1,'BlockType','Outport');
assert(numel(rootIns)==nIn && numel(rootOuts)==nOut,'顶层端口数量不符');

% 编译期核验全层次每一个端口宽度严格等于 1 且无任何 Bus: 数据类型
feval(m,[],[],[],'compile');
gTerm=onCleanup(@()feval(m,[],[],[],'term')); %#ok<NASGU>
ports=0;
for ii=1:numel(bl)
    pw=get_param(bl{ii},'CompiledPortWidths');
    w=[pw.Inport(:); pw.Outport(:)];
    assert(all(w==1),'非标量连线位于 %s: %s',bl{ii},mat2str(w));
    ports=ports+numel(w);
    pt=get_param(bl{ii},'CompiledPortDataTypes');
    dt=[pt.Inport(:); pt.Outport(:)];
    assert(~any(startsWith(dt,'Bus:')),'检测到 Bus 数据类型位于 %s',bl{ii});
end
clear gTerm
clear g
info=struct('blocks_checked',numel(bl),'scalar_ports',ports, ...
    'root_scalar_inports',nIn,'root_scalar_outports',nOut, ...
    'forbidden_count',0,'matrix_gain_count',0,'non_scalar_port_count',0);
end

% =========================================================================
% 模型总装：hrg_wa80_native.slx (6 标量输入 -> 13 标量输出)
% =========================================================================
function build_wa80_busfree(m,slxFile,cal)
if bdIsLoaded(m), close_system(m,0); end
new_system(m);
g=onCleanup(@()close_system(m,0));

set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399', ...
    'LoadExternalInput','off','SaveOutput','on','OutputSaveName','yout', ...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on', ...
    'Description','第80号零总线纯标量原生模型：Gyro风格CIC/IIR原语，双窗I/Q(线性趋势+箱式)、有界斜率锚点+箱式双源门控参考保护、盲角独立发布门槛、G_rec=680加速恢复与80/480ms标量方向发布。');

wS3=cal.s3; if size(wS3,1)~=5, wS3=wS3'; end
wB2=cal.bias_2d_compact; if size(wB2,1)~=9, wB2=wB2'; end
wNom=wS3(:,2); wSlp=(wS3(:,3)-wS3(:,1))/12;
wB0=wB2(:,2); wB1=(wB2(:,3)-wB2(:,1))/12; wB2q=(wB2(:,3)+wB2(:,1)-2*wB2(:,2))/72;
wA0=cal.ang_ripple_2phi(:); wA1=cal.ang_ripple_dph_2phi(:);

ws=get_param(m,'ModelWorkspace');
assignin(ws,'guardEn',   1);
assignin(ws,'gRecFrames',680);
assignin(ws,'minS',      cal.min_sensitivity);
assignin(ws,'hiS',       cal.taper_high_sensitivity);
assignin(ws,'taperSpan', cal.taper_high_sensitivity-cal.min_sensitivity);
assignin(ws,'sigS3Box',  cal.sigma_s3_frame/sqrt(408));
assignin(ws,'sigRefSq',  cal.sigma_ref_mHz^2);
assignin(ws,'cIQLin',    408/(5*(cal.sigma_s3_frame^2)));
assignin(ws,'jRefConst', 1/(cal.sigma_ref_mHz^2));
assignin(ws,'gateMHz',   1.2);
assignin(ws,'kLead',     cal.k_lead);
assignin(ws,'zThr',      0.08485160462989885);
assignin(ws,'dThr',      0.006774163644984639);
for i=1:5
    assignin(ws,sprintf('wNom_%d',i),wNom(i));
    assignin(ws,sprintf('wSlp_%d',i),wSlp(i));
end
for i=1:9
    assignin(ws,sprintf('wB0_%d',i),wB0(i));
    assignin(ws,sprintf('wB1_%d',i),wB1(i));
    assignin(ws,sprintf('wB2_%d',i),wB2q(i));
end
for i=1:6
    assignin(ws,sprintf('wA0_%d',i),wA0(i));
    assignin(ws,sprintf('wA1_%d',i),wA1(i));
end

inNames={'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad'};
for i=1:6
    blk(m,'built-in/Inport',inNames{i},[20 40+80*(i-1) 50 54+80*(i-1)], ...
        'Port',num2str(i),'PortDimensions','1','SampleTime','1','Interpolate','off');
end

outNames={'held_df_mHz','obs_ready','bias_rate_rad_s','ang_ripple_rad','angle_corr_rad','phi_lead_rad', ...
          'ref_isolated','box_corrob','sc_resync','pred_mHz','rate80_mrad_s','rate480_mrad_s','direction'};
for i=1:13
    blk(m,'built-in/Outport',outNames{i},[1500 30+65*(i-1) 1530 44+65*(i-1)],'Port',num2str(i));
end

% 1. Trig_Basis_Scalar & 2. PRL_IIR64 & 3. Scalar_S3_5
build_sub_trig([m '/Trig_Basis_Scalar'],[130 30 280 250]);
wire(m,'az4_rad/1','Trig_Basis_Scalar/1'); wire(m,'phi2_rad/1','Trig_Basis_Scalar/2');

build_sub_prl_iir64([m '/PRL_IIR64'],[130 310 280 400]);
wire(m,'phi2_rad/1','PRL_IIR64/1'); wire(m,'PRL_IIR64/2','phi_lead_rad/1');

build_sub_s3_5([m '/Scalar_S3_5'],[340 30 480 170]);
wire(m,'s3_norm/1','Scalar_S3_5/1');
wire(m,'Trig_Basis_Scalar/1','Scalar_S3_5/2'); wire(m,'Trig_Basis_Scalar/2','Scalar_S3_5/3');
wire(m,'Trig_Basis_Scalar/3','Scalar_S3_5/4'); wire(m,'Trig_Basis_Scalar/4','Scalar_S3_5/5');

% 4. CIC_DualWindow_408 (同时输出 3*H2-H1 与 H2+H1)
build_sub_cic_dual([m '/CIC_DualWindow_408'],[530 30 690 210]);
wire(m,'Scalar_S3_5/1','CIC_DualWindow_408/1');
wire(m,'Scalar_S3_5/2','CIC_DualWindow_408/2');

% 5. Reference_Guard_80 (425 帧边缘统一因果保护状态机)
build_sub_ref_guard80([m '/Reference_Guard_80'],[740 240 920 440]);
wire(m,'ref_df_mHz/1','Reference_Guard_80/1');
wire(m,'ref_valid/1','Reference_Guard_80/2');
wire(m,'CIC_DualWindow_408/3','Reference_Guard_80/3'); % box_num
wire(m,'CIC_DualWindow_408/4','Reference_Guard_80/4'); % box_den
wire(m,'CIC_DualWindow_408/5','Reference_Guard_80/5'); % warm_iq
wire(m,'Reference_Guard_80/2','ref_isolated/1');
wire(m,'Reference_Guard_80/3','box_corrob/1');
wire(m,'Reference_Guard_80/4','sc_resync/1');
wire(m,'Reference_Guard_80/5','pred_mHz/1');

% 6. Fisher_Fusion_Guard_80 (盲角独立发布门槛 + 冷启动 816 / 恢复 G_rec=680)
build_sub_fisher_guard80([m '/Fisher_Fusion_Guard_80'],[980 30 1160 220]);
wire(m,'CIC_DualWindow_408/1','Fisher_Fusion_Guard_80/1'); % eff_num
wire(m,'CIC_DualWindow_408/2','Fisher_Fusion_Guard_80/2'); % eff_den
wire(m,'CIC_DualWindow_408/5','Fisher_Fusion_Guard_80/3'); % warm_iq
wire(m,'ref_df_mHz/1','Fisher_Fusion_Guard_80/4');
wire(m,'Reference_Guard_80/1','Fisher_Fusion_Guard_80/5'); % ref_allowed_dbl
wire(m,'Fisher_Fusion_Guard_80/1','held_df_mHz/1');
wire(m,'Fisher_Fusion_Guard_80/2','obs_ready/1');

% 7. Scalar_Bias_2D9 & 8. Scalar_AngRipple_2D12 & 9. Causal_Angle_Comp
build_sub_bias_2d9([m '/Scalar_Bias_2D9'],[980 260 1150 450]);
wire(m,'Fisher_Fusion_Guard_80/1','Scalar_Bias_2D9/1');
wire(m,'Trig_Basis_Scalar/1','Scalar_Bias_2D9/2'); wire(m,'Trig_Basis_Scalar/2','Scalar_Bias_2D9/3');
wire(m,'Trig_Basis_Scalar/3','Scalar_Bias_2D9/4'); wire(m,'Trig_Basis_Scalar/4','Scalar_Bias_2D9/5');
wire(m,'Trig_Basis_Scalar/7','Scalar_Bias_2D9/6'); wire(m,'Trig_Basis_Scalar/8','Scalar_Bias_2D9/7');
wire(m,'Trig_Basis_Scalar/9','Scalar_Bias_2D9/8'); wire(m,'Trig_Basis_Scalar/10','Scalar_Bias_2D9/9');
wire(m,'Scalar_Bias_2D9/1','bias_rate_rad_s/1');

build_sub_ang_ripple_2d12([m '/Scalar_AngRipple_2D12'],[980 490 1150 650]);
wire(m,'PRL_IIR64/1','Scalar_AngRipple_2D12/1');
wire(m,'Trig_Basis_Scalar/5','Scalar_AngRipple_2D12/2'); wire(m,'Trig_Basis_Scalar/6','Scalar_AngRipple_2D12/3');
wire(m,'Trig_Basis_Scalar/7','Scalar_AngRipple_2D12/4'); wire(m,'Trig_Basis_Scalar/8','Scalar_AngRipple_2D12/5');
wire(m,'Trig_Basis_Scalar/9','Scalar_AngRipple_2D12/6'); wire(m,'Trig_Basis_Scalar/10','Scalar_AngRipple_2D12/7');
wire(m,'Scalar_AngRipple_2D12/1','ang_ripple_rad/1');

build_sub_causal_angle([m '/Causal_Angle_Comp'],[1210 310 1370 460]);
wire(m,'raw_angle_rad/1','Causal_Angle_Comp/1');
wire(m,'Scalar_Bias_2D9/1','Causal_Angle_Comp/2');
wire(m,'Scalar_AngRipple_2D12/1','Causal_Angle_Comp/3');
wire(m,'Causal_Angle_Comp/1','angle_corr_rad/1');

% 10. Direction_Release (80 ms / 480 ms 标量零阶/一阶矩递推斜率 + 方向发布)
build_sub_dir_release([m '/Direction_Release'],[1210 530 1380 710]);
wire(m,'Causal_Angle_Comp/1','Direction_Release/1');
wire(m,'Fisher_Fusion_Guard_80/2','Direction_Release/2');
wire(m,'Direction_Release/1','rate80_mrad_s/1');
wire(m,'Direction_Release/2','rate480_mrad_s/1');
wire(m,'Direction_Release/3','direction/1');

save_system(m,slxFile);
clear g
end

% ==================== 关键子系统 4: 双窗 CIC (3*H2-H1 & H2+H1) ====================
function build_sub_cic_dual(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
blk(p,'built-in/Inport','res_s3',[20 60 50 74],'Port','1');
blk(p,'built-in/Inport','slope_s3',[20 220 50 234],'Port','2');

build_sub_cic_sum([p '/CIC_Num_204'],[110 45 215 95],204);
blk(p,'Discrete/Delay','Delay_Num_H1',[255 105 305 140],'DelayLength','204','InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Gain','Num_3x',[260 45 305 75],'Gain','3');
blk(p,'Math Operations/Sum','EffNum',[355 50 385 90],'Inputs','+-');
blk(p,'Math Operations/Sum','BoxNum',[355 120 385 160],'Inputs','++');

build_sub_cic_sum([p '/CIC_Den_204'],[110 205 215 255],204);
blk(p,'Discrete/Delay','Delay_Den_H1',[255 265 305 300],'DelayLength','204','InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Gain','Den_3x',[260 205 305 235],'Gain','3');
blk(p,'Math Operations/Sum','EffDen',[355 210 385 250],'Inputs','+-');
blk(p,'Math Operations/Sum','BoxDen',[355 280 385 320],'Inputs','++');

blk(p,'Sources/Constant','OneWarm',[20 380 55 405],'Value','1','SampleTime','1');
build_sub_cic_sum([p '/CIC_Warm_408'],[110 365 215 415],408);
blk(p,'Logic and Bit Operations/Compare To Constant','WarmCmp',[265 375 340 405],'relop','>=','const','408');

outs={'eff_num','eff_den','box_num','box_den','warm_iq'};
srcs={'EffNum/1','EffDen/1','BoxNum/1','BoxDen/1','WarmCmp/1'};
ys=[63 223 133 293 383];
for i=1:5
    blk(p,'built-in/Outport',outs{i},[455 ys(i) 485 ys(i)+14],'Port',num2str(i));
    wire(p,srcs{i},[outs{i} '/1']);
end
wire(p,'res_s3/1','CIC_Num_204/1');
wire(p,'CIC_Num_204/1','Num_3x/1'); wire(p,'CIC_Num_204/1','Delay_Num_H1/1');
wire(p,'Num_3x/1','EffNum/1'); wire(p,'Delay_Num_H1/1','EffNum/2');
wire(p,'CIC_Num_204/1','BoxNum/1'); wire(p,'Delay_Num_H1/1','BoxNum/2');

wire(p,'slope_s3/1','CIC_Den_204/1');
wire(p,'CIC_Den_204/1','Den_3x/1'); wire(p,'CIC_Den_204/1','Delay_Den_H1/1');
wire(p,'Den_3x/1','EffDen/1'); wire(p,'Delay_Den_H1/1','EffDen/2');
wire(p,'CIC_Den_204/1','BoxDen/1'); wire(p,'Delay_Den_H1/1','BoxDen/2');

wire(p,'OneWarm/1','CIC_Warm_408/1'); wire(p,'CIC_Warm_408/1','WarmCmp/1');
end

% ==================== 关键子系统 5: 第80号因果参考保护状态机 ====================
function build_sub_ref_guard80(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
cmp='Logic and Bit Operations/Compare To Constant';
logop='Logic and Bit Operations/Logical Operator';
sumop='Math Operations/Sum'; prod='Math Operations/Product';
gain='Math Operations/Gain'; ab='Math Operations/Abs';
sw='Signal Routing/Switch'; ud='Discrete/Unit Delay';
cast='Signal Attributes/Data Type Conversion';

blk(p,'built-in/Inport','ref_df_mHz',[20 40 50 54],'Port','1');
blk(p,'built-in/Inport','ref_valid', [20 100 50 114],'Port','2');
blk(p,'built-in/Inport','box_num',   [20 220 50 234],'Port','3');
blk(p,'built-in/Inport','box_den',   [20 280 50 294],'Port','4');
blk(p,'built-in/Inport','warm_iq',   [20 340 50 354],'Port','5');

% 常量与模式开关
blk(p,'Sources/Constant','C_Zero',  [100 10 135 32],'Value','0','SampleTime','1');
blk(p,'Sources/Constant','C_One',   [100 45 135 67],'Value','1','SampleTime','1');
blk(p,'Sources/Constant','C_Fifty', [100 80 135 102],'Value','50','SampleTime','1');
blk(p,'Sources/Constant','C_GuardEn',[100 115 160 137],'Value','guardEn','SampleTime','1');
blk(p,cmp,'GuardOn',[190 113 265 139],'relop','>','const','0.5');

% 1. 严格参考有效性 vRaw & 安全值 valSafe
blk(p,cmp,'RefFlagOk',[110 155 180 182],'relop','>','const','0.5');
blk(p,'Math Operations/Bias','RefDf',[110 195 165 222],'Bias','-50');
blk(p,ab,'AbsRefDf',[185 195 215 222]);
blk(p,cmp,'RefInRng',[235 195 300 222],'relop','<=','const','6');
blk(p,logop,'VRaw',[330 165 370 215],'Operator','AND','Inputs','2');
blk(p,sw,'ValSafe',[400 165 440 215],'Criteria','u2 ~= 0');
wire(p,'ref_valid/1','RefFlagOk/1');
wire(p,'ref_df_mHz/1','RefDf/1'); wire(p,'RefDf/1','AbsRefDf/1'); wire(p,'AbsRefDf/1','RefInRng/1');
wire(p,'RefFlagOk/1','VRaw/1'); wire(p,'RefInRng/1','VRaw/2');
wire(p,'ref_df_mHz/1','ValSafe/1'); wire(p,'VRaw/1','ValSafe/2'); wire(p,'C_Fifty/1','ValSafe/3');
wire(p,'C_GuardEn/1','GuardOn/1');

% 2. 精确整数 425 帧边缘脉冲发生器 (k0 >= 637 且 CycCnt == 0)
blk(p,ud,'FrameIdx',[100 430 140 460],'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Bias','FrameInc',[170 430 220 460],'Bias','1');
blk(p,cmp,'At637',[250 430 330 460],'relop','>=','const','637');
blk(p,ud,'CycCnt',[100 495 140 525],'InitialCondition','0','SampleTime','1');
blk(p,cmp,'CycIsZero',[250 495 330 525],'relop','==','const','0');
blk(p,cmp,'CycAt424',[250 545 330 575],'relop','>=','const','424');
blk(p,'Math Operations/Bias','CycInc',[170 545 220 575],'Bias','1');
blk(p,sw,'CycWrap',[360 525 400 575],'Criteria','u2 ~= 0');
blk(p,sw,'CycNext',[430 480 470 530],'Criteria','u2 ~= 0');
blk(p,logop,'Edge',[360 445 400 495],'Operator','AND','Inputs','2');
wire(p,'FrameIdx/1','FrameInc/1'); wire(p,'FrameInc/1','FrameIdx/1');
wire(p,'FrameIdx/1','At637/1');
wire(p,'CycCnt/1','CycIsZero/1'); wire(p,'CycCnt/1','CycAt424/1'); wire(p,'CycCnt/1','CycInc/1');
wire(p,'C_Zero/1','CycWrap/1'); wire(p,'CycAt424/1','CycWrap/2'); wire(p,'CycInc/1','CycWrap/3');
wire(p,'CycWrap/1','CycNext/1'); wire(p,'At637/1','CycNext/2'); wire(p,'C_Zero/1','CycNext/3');
wire(p,'CycNext/1','CycCnt/1');
wire(p,'At637/1','Edge/1'); wire(p,'CycIsZero/1','Edge/2');

% 3. 时间对齐箱式 I/Q (H2+H1) 强可观测自适应门控
blk(p,ab,'AbsBoxDen',[110 275 145 303]);
blk(p,gain,'SBox',[170 275 225 303],'Gain','1/408');
blk(p,cmp,'BoxObs',[250 275 320 303],'relop','>=','const','minS');
blk(p,sw,'SafeBoxDen',[350 250 390 300],'Criteria','u2 ~= 0');
blk(p,prod,'DfBox',[420 220 450 260],'Inputs','*/');
blk(p,'Math Operations/Bias','FBoxRaw',[475 225 525 255],'Bias','50');
blk(p,ab,'AbsDfBox',[475 270 510 298]);
blk(p,cmp,'BoxInRng',[535 270 600 298],'relop','<=','const','6');
blk(p,cmp,'BoxHi',[250 325 325 353],'relop','>=','const','hiS');
blk(p,logop,'BoxStrong',[630 275 670 345],'Operator','AND','Inputs','4');

blk(p,sw,'SafeSBox',[700 275 740 325],'Criteria','u2 ~= 0');
blk(p,'Sources/Constant','C_SigS3Box',[680 350 755 375],'Value','sigS3Box','SampleTime','1');
blk(p,prod,'SigBox',[780 300 810 340],'Inputs','*/');
blk(p,prod,'SigBoxSq',[835 300 865 340]);
blk(p,'Sources/Constant','C_SigRefSq',[810 360 885 385],'Value','sigRefSq','SampleTime','1');
blk(p,sumop,'VarComb',[900 310 930 350],'Inputs','++');
blk(p,'Math Operations/Math Function','SigComb',[955 315 995 345],'Operator','sqrt');
blk(p,gain,'SixSig',[1020 315 1065 345],'Gain','6');
blk(p,'Math Operations/Bias','GateRaw',[1090 315 1145 345],'Bias','0.12');
blk(p,'Discontinuities/Saturation','GateBox',[1170 315 1210 345],'LowerLimit','0.30','UpperLimit','1.20');
blk(p,sumop,'BoxDiff',[1170 230 1200 270],'Inputs','+-');
blk(p,ab,'AbsBoxDiff',[1225 235 1260 265]);
blk(p,'Logic and Bit Operations/Relational Operator','BoxRej',[1290 250 1330 295],'Operator','>');

wire(p,'box_den/1','AbsBoxDen/1'); wire(p,'AbsBoxDen/1','SBox/1');
wire(p,'SBox/1','BoxObs/1'); wire(p,'SBox/1','BoxHi/1');
wire(p,'box_den/1','SafeBoxDen/1'); wire(p,'BoxObs/1','SafeBoxDen/2'); wire(p,'C_One/1','SafeBoxDen/3');
wire(p,'box_num/1','DfBox/1'); wire(p,'SafeBoxDen/1','DfBox/2');
wire(p,'DfBox/1','FBoxRaw/1'); wire(p,'DfBox/1','AbsDfBox/1'); wire(p,'AbsDfBox/1','BoxInRng/1');
wire(p,'warm_iq/1','BoxStrong/1'); wire(p,'BoxObs/1','BoxStrong/2');
wire(p,'BoxInRng/1','BoxStrong/3'); wire(p,'BoxHi/1','BoxStrong/4');
wire(p,'SBox/1','SafeSBox/1'); wire(p,'BoxStrong/1','SafeSBox/2'); wire(p,'C_One/1','SafeSBox/3');
wire(p,'C_SigS3Box/1','SigBox/1'); wire(p,'SafeSBox/1','SigBox/2');
wire(p,'SigBox/1','SigBoxSq/1'); wire(p,'SigBox/1','SigBoxSq/2');
wire(p,'SigBoxSq/1','VarComb/1'); wire(p,'C_SigRefSq/1','VarComb/2');
wire(p,'VarComb/1','SigComb/1'); wire(p,'SigComb/1','SixSig/1');
wire(p,'SixSig/1','GateRaw/1'); wire(p,'GateRaw/1','GateBox/1');
wire(p,'ValSafe/1','BoxDiff/1'); wire(p,'FBoxRaw/1','BoxDiff/2');
wire(p,'BoxDiff/1','AbsBoxDiff/1');
wire(p,'AbsBoxDiff/1','BoxRej/1'); wire(p,'GateBox/1','BoxRej/2');

% 4. 单通道有界斜率干净锚点 + 持续阶跃自动重同步（全部标量寄存器）
blk(p,ud,'Reg_HasAnc',   [520 620 560 650],'InitialCondition','0','SampleTime','1');
blk(p,ud,'Reg_LastAcc',  [520 680 560 710],'InitialCondition','50','SampleTime','1');
blk(p,ud,'Reg_Steps',    [520 740 560 770],'InitialCondition','1','SampleTime','1');
blk(p,ud,'Reg_VHat',     [520 800 560 830],'InitialCondition','0','SampleTime','1');
blk(p,ud,'Reg_Consec',   [520 860 560 890],'InitialCondition','0','SampleTime','1');
blk(p,ud,'Reg_PrevRaw',  [520 920 560 950],'InitialCondition','50','SampleTime','1');
blk(p,ud,'Reg_PrevRawV', [520 980 560 1010],'InitialCondition','0','SampleTime','1');

blk(p,cmp,'HasAncB',[600 620 665 648],'relop','>','const','0.5');
blk(p,'Discontinuities/Saturation','SpCap',[600 800 645 830],'LowerLimit','-0.20','UpperLimit','0.20');
blk(p,prod,'SlopeStep',[685 755 715 795]);
blk(p,sumop,'PredAnc',[750 695 780 735],'Inputs','++');
blk(p,sw,'PredVal',[820 685 860 735],'Criteria','u2 ~= 0');
blk(p,sumop,'ScErr',[900 665 930 705],'Inputs','+-');
blk(p,ab,'AbsScErr',[955 670 990 700]);

blk(p,'Sources/Constant','ScTol',[835 755 890 785],'Value','0.65','SampleTime','1');
blk(p,'Logic and Bit Operations/Relational Operator','ScGtTol',[1020 685 1060 730],'Operator','>');
blk(p,logop,'ScExc',[1090 665 1130 715],'Operator','AND','Inputs','2');

blk(p,cmp,'ConsecGe1',[685 860 755 888],'relop','>=','const','1');
blk(p,cmp,'PrevRawVB',[685 980 755 1008],'relop','>','const','0.5');
blk(p,sumop,'RawStepDiff',[685 920 715 955],'Inputs','+-');
blk(p,ab,'AbsRawStep',[740 923 775 953]);
blk(p,cmp,'RawStepOk',[800 923 870 953],'relop','<=','const','0.65');
blk(p,logop,'RsOk',[910 890 950 960],'Operator','AND','Inputs','3');
blk(p,logop,'NotRsOk',[980 905 1020 935],'Operator','NOT');
blk(p,logop,'ScRej',[1160 710 1200 760],'Operator','AND','Inputs','2');

wire(p,'Reg_HasAnc/1','HasAncB/1');
wire(p,'Reg_VHat/1','SpCap/1');
wire(p,'SpCap/1','SlopeStep/1'); wire(p,'Reg_Steps/1','SlopeStep/2');
wire(p,'Reg_LastAcc/1','PredAnc/1'); wire(p,'SlopeStep/1','PredAnc/2');
wire(p,'PredAnc/1','PredVal/1'); wire(p,'HasAncB/1','PredVal/2'); wire(p,'ValSafe/1','PredVal/3');
wire(p,'ValSafe/1','ScErr/1'); wire(p,'PredVal/1','ScErr/2'); wire(p,'ScErr/1','AbsScErr/1');
wire(p,'AbsScErr/1','ScGtTol/1'); wire(p,'ScTol/1','ScGtTol/2');
wire(p,'HasAncB/1','ScExc/1'); wire(p,'ScGtTol/1','ScExc/2');
wire(p,'Reg_Consec/1','ConsecGe1/1'); wire(p,'Reg_PrevRawV/1','PrevRawVB/1');
wire(p,'ValSafe/1','RawStepDiff/1'); wire(p,'Reg_PrevRaw/1','RawStepDiff/2');
wire(p,'RawStepDiff/1','AbsRawStep/1'); wire(p,'AbsRawStep/1','RawStepOk/1');
wire(p,'ConsecGe1/1','RsOk/1'); wire(p,'PrevRawVB/1','RsOk/2'); wire(p,'RawStepOk/1','RsOk/3');
wire(p,'RsOk/1','NotRsOk/1');
wire(p,'ScExc/1','ScRej/1'); wire(p,'NotRsOk/1','ScRej/2');

% 5. 统一边缘隔离/互证/重同步决策（仅在 GuardOn & VRaw 生效）
blk(p,logop,'ActiveValid',[1260 400 1300 450],'Operator','AND','Inputs','2');
blk(p,cast,'BoxRejD',[1355 255 1410 285],'OutDataTypeStr','double');
blk(p,cast,'ScRejD', [1230 720 1285 750],'OutDataTypeStr','double');
blk(p,sw,'IsoRawD',[1440 440 1480 490],'Criteria','u2 ~= 0');
blk(p,cmp,'IsoRawB',[1505 450 1570 480],'relop','>','const','0.5');
blk(p,logop,'IsoEdgeB',[1600 445 1640 495],'Operator','AND','Inputs','2');
blk(p,logop,'NotBoxRej',[1355 315 1395 345],'Operator','NOT');
blk(p,logop,'CorrobEdgeB',[1600 320 1640 390],'Operator','AND','Inputs','4');
blk(p,logop,'NotBoxStrong',[1355 560 1395 590],'Operator','NOT');
blk(p,logop,'ResyncEdgeB',[1600 560 1640 630],'Operator','AND','Inputs','4');
blk(p,sw,'PredEdge',[1600 660 1640 710],'Criteria','u2 ~= 0');
blk(p,sw,'PredEdge2',[1670 660 1710 710],'Criteria','u2 ~= 0');

wire(p,'GuardOn/1','ActiveValid/1'); wire(p,'VRaw/1','ActiveValid/2');
wire(p,'BoxRej/1','BoxRejD/1'); wire(p,'ScRej/1','ScRejD/1');
wire(p,'BoxRejD/1','IsoRawD/1'); wire(p,'BoxStrong/1','IsoRawD/2'); wire(p,'ScRejD/1','IsoRawD/3');
wire(p,'IsoRawD/1','IsoRawB/1');
wire(p,'ActiveValid/1','IsoEdgeB/1'); wire(p,'IsoRawB/1','IsoEdgeB/2');
wire(p,'BoxRej/1','NotBoxRej/1');
wire(p,'ActiveValid/1','CorrobEdgeB/1'); wire(p,'BoxStrong/1','CorrobEdgeB/2');
wire(p,'NotBoxRej/1','CorrobEdgeB/3'); wire(p,'ScExc/1','CorrobEdgeB/4');
wire(p,'BoxStrong/1','NotBoxStrong/1');
wire(p,'ActiveValid/1','ResyncEdgeB/1'); wire(p,'NotBoxStrong/1','ResyncEdgeB/2');
wire(p,'ScExc/1','ResyncEdgeB/3'); wire(p,'RsOk/1','ResyncEdgeB/4');
% PredEdge: 当 GuardOn=0 -> ValSafe; GuardOn=1 & ~VRaw -> 50; GuardOn=1 & VRaw -> PredVal
wire(p,'PredVal/1','PredEdge/1'); wire(p,'VRaw/1','PredEdge/2'); wire(p,'C_Fifty/1','PredEdge/3');
wire(p,'PredEdge/1','PredEdge2/1'); wire(p,'GuardOn/1','PredEdge2/2'); wire(p,'ValSafe/1','PredEdge2/3');

% 6. 状态更新逻辑（仅在 Edge==1 且 GuardOn==1 时按接受/隔离/缺口更新；其余拍保持）
blk(p,logop,'EdgeActive',[1690 420 1730 470],'Operator','AND','Inputs','2');
blk(p,logop,'AccNow',[1760 460 1800 500],'Operator','NOT');
% 接受时计算新 vHat: (HasAnc & Steps==1) ? 0.5*vHat + 0.5*(val - lastAcc) : 0
blk(p,cmp,'StepsIs1',[1690 760 1755 788],'relop','==','const','1');
blk(p,logop,'ContigAcc',[1780 750 1820 795],'Operator','AND','Inputs','2');
blk(p,sumop,'ValMinusAcc',[1690 815 1720 855],'Inputs','+-');
blk(p,sumop,'VHatBlend',[1760 815 1790 855],'Inputs','++');
blk(p,gain,'VHatHalf',[1815 820 1860 850],'Gain','0.5');
blk(p,sw,'VHatAcc',[1895 795 1935 845],'Criteria','u2 ~= 0');

blk(p,'Math Operations/Bias','StepsPlus1',[1690 890 1745 920],'Bias','1');
blk(p,'Math Operations/Bias','ConsecPlus1',[1690 940 1745 970],'Bias','1');

% 有效边缘下：接受 vs 隔离
blk(p,sw,'N_HasAnc_V',[1980 600 2020 645],'Criteria','u2 ~= 0');
blk(p,sw,'N_LastAcc_V',[1980 660 2020 705],'Criteria','u2 ~= 0');
blk(p,sw,'N_Steps_V',[1980 720 2020 765],'Criteria','u2 ~= 0');
blk(p,sw,'N_VHat_V',[1980 780 2020 825],'Criteria','u2 ~= 0');
blk(p,sw,'N_Consec_V',[1980 840 2020 885],'Criteria','u2 ~= 0');

% 有效边缘 vs 缺口复位 (~VRaw)
blk(p,sw,'N_HasAnc_E',[2060 600 2100 645],'Criteria','u2 ~= 0');
blk(p,sw,'N_LastAcc_E',[2060 660 2100 705],'Criteria','u2 ~= 0');
blk(p,sw,'N_Steps_E',[2060 720 2100 765],'Criteria','u2 ~= 0');
blk(p,sw,'N_VHat_E',[2060 780 2100 825],'Criteria','u2 ~= 0');
blk(p,sw,'N_Consec_E',[2060 840 2100 885],'Criteria','u2 ~= 0');
blk(p,sw,'N_PrevRaw_E',[2060 900 2100 945],'Criteria','u2 ~= 0');
blk(p,sw,'N_PrevRawV_E',[2060 960 2100 1005],'Criteria','u2 ~= 0');

% EdgeActive==1 写入新状态，否则保持原寄存器
blk(p,sw,'D_HasAnc',[2150 600 2190 645],'Criteria','u2 ~= 0');
blk(p,sw,'D_LastAcc',[2150 660 2190 705],'Criteria','u2 ~= 0');
blk(p,sw,'D_Steps',[2150 720 2190 765],'Criteria','u2 ~= 0');
blk(p,sw,'D_VHat',[2150 780 2190 825],'Criteria','u2 ~= 0');
blk(p,sw,'D_Consec',[2150 840 2190 885],'Criteria','u2 ~= 0');
blk(p,sw,'D_PrevRaw',[2150 900 2190 945],'Criteria','u2 ~= 0');
blk(p,sw,'D_PrevRawV',[2150 960 2190 1005],'Criteria','u2 ~= 0');

wire(p,'Edge/1','EdgeActive/1'); wire(p,'GuardOn/1','EdgeActive/2');
wire(p,'IsoEdgeB/1','AccNow/1');
wire(p,'Reg_Steps/1','StepsIs1/1');
wire(p,'HasAncB/1','ContigAcc/1'); wire(p,'StepsIs1/1','ContigAcc/2');
wire(p,'ValSafe/1','ValMinusAcc/1'); wire(p,'Reg_LastAcc/1','ValMinusAcc/2');
wire(p,'Reg_VHat/1','VHatBlend/1'); wire(p,'ValMinusAcc/1','VHatBlend/2'); wire(p,'VHatBlend/1','VHatHalf/1');
wire(p,'VHatHalf/1','VHatAcc/1'); wire(p,'ContigAcc/1','VHatAcc/2'); wire(p,'C_Zero/1','VHatAcc/3');
wire(p,'Reg_Steps/1','StepsPlus1/1'); wire(p,'Reg_Consec/1','ConsecPlus1/1');

wire(p,'C_One/1','N_HasAnc_V/1'); wire(p,'AccNow/1','N_HasAnc_V/2'); wire(p,'Reg_HasAnc/1','N_HasAnc_V/3');
wire(p,'ValSafe/1','N_LastAcc_V/1'); wire(p,'AccNow/1','N_LastAcc_V/2'); wire(p,'Reg_LastAcc/1','N_LastAcc_V/3');
wire(p,'C_One/1','N_Steps_V/1'); wire(p,'AccNow/1','N_Steps_V/2'); wire(p,'StepsPlus1/1','N_Steps_V/3');
wire(p,'VHatAcc/1','N_VHat_V/1'); wire(p,'AccNow/1','N_VHat_V/2'); wire(p,'Reg_VHat/1','N_VHat_V/3');
wire(p,'C_Zero/1','N_Consec_V/1'); wire(p,'AccNow/1','N_Consec_V/2'); wire(p,'ConsecPlus1/1','N_Consec_V/3');

wire(p,'N_HasAnc_V/1','N_HasAnc_E/1'); wire(p,'VRaw/1','N_HasAnc_E/2'); wire(p,'C_Zero/1','N_HasAnc_E/3');
wire(p,'N_LastAcc_V/1','N_LastAcc_E/1'); wire(p,'VRaw/1','N_LastAcc_E/2'); wire(p,'C_Fifty/1','N_LastAcc_E/3');
wire(p,'N_Steps_V/1','N_Steps_E/1'); wire(p,'VRaw/1','N_Steps_E/2'); wire(p,'C_One/1','N_Steps_E/3');
wire(p,'N_VHat_V/1','N_VHat_E/1'); wire(p,'VRaw/1','N_VHat_E/2'); wire(p,'C_Zero/1','N_VHat_E/3');
wire(p,'N_Consec_V/1','N_Consec_E/1'); wire(p,'VRaw/1','N_Consec_E/2'); wire(p,'C_Zero/1','N_Consec_E/3');
wire(p,'ValSafe/1','N_PrevRaw_E/1'); wire(p,'VRaw/1','N_PrevRaw_E/2'); wire(p,'C_Fifty/1','N_PrevRaw_E/3');
wire(p,'C_One/1','N_PrevRawV_E/1'); wire(p,'VRaw/1','N_PrevRawV_E/2'); wire(p,'C_Zero/1','N_PrevRawV_E/3');

wire(p,'N_HasAnc_E/1','D_HasAnc/1'); wire(p,'EdgeActive/1','D_HasAnc/2'); wire(p,'Reg_HasAnc/1','D_HasAnc/3');
wire(p,'N_LastAcc_E/1','D_LastAcc/1'); wire(p,'EdgeActive/1','D_LastAcc/2'); wire(p,'Reg_LastAcc/1','D_LastAcc/3');
wire(p,'N_Steps_E/1','D_Steps/1'); wire(p,'EdgeActive/1','D_Steps/2'); wire(p,'Reg_Steps/1','D_Steps/3');
wire(p,'N_VHat_E/1','D_VHat/1'); wire(p,'EdgeActive/1','D_VHat/2'); wire(p,'Reg_VHat/1','D_VHat/3');
wire(p,'N_Consec_E/1','D_Consec/1'); wire(p,'EdgeActive/1','D_Consec/2'); wire(p,'Reg_Consec/1','D_Consec/3');
wire(p,'N_PrevRaw_E/1','D_PrevRaw/1'); wire(p,'EdgeActive/1','D_PrevRaw/2'); wire(p,'Reg_PrevRaw/1','D_PrevRaw/3');
wire(p,'N_PrevRawV_E/1','D_PrevRawV/1'); wire(p,'EdgeActive/1','D_PrevRawV/2'); wire(p,'Reg_PrevRawV/1','D_PrevRawV/3');

wire(p,'D_HasAnc/1','Reg_HasAnc/1'); wire(p,'D_LastAcc/1','Reg_LastAcc/1');
wire(p,'D_Steps/1','Reg_Steps/1'); wire(p,'D_VHat/1','Reg_VHat/1');
wire(p,'D_Consec/1','Reg_Consec/1'); wire(p,'D_PrevRaw/1','Reg_PrevRaw/1'); wire(p,'D_PrevRawV/1','Reg_PrevRawV/1');

% 7. 边缘锁存输出 (在 Edge 拍即时生效，并在 425 帧区间内保持)
blk(p,cast,'IsoEdgeD',[1750 180 1805 210],'OutDataTypeStr','double');
blk(p,cast,'CorEdgeD',[1750 240 1805 270],'OutDataTypeStr','double');
blk(p,cast,'RsyEdgeD',[1750 300 1805 330],'OutDataTypeStr','double');
blk(p,ud,'Reg_IsoH', [1880 120 1920 150],'InitialCondition','0','SampleTime','1');
blk(p,ud,'Reg_CorH', [1880 180 1920 210],'InitialCondition','0','SampleTime','1');
blk(p,ud,'Reg_RsyH', [1880 240 1920 270],'InitialCondition','0','SampleTime','1');
blk(p,ud,'Reg_PrdH', [1880 300 1920 330],'InitialCondition','50','SampleTime','1');
blk(p,sw,'CurIsoD', [1970 140 2010 190],'Criteria','u2 ~= 0');
blk(p,sw,'CurCorD', [1970 210 2010 260],'Criteria','u2 ~= 0');
blk(p,sw,'CurRsyD', [1970 280 2010 330],'Criteria','u2 ~= 0');
blk(p,sw,'CurPrdD', [1970 350 2010 400],'Criteria','u2 ~= 0');

blk(p,cmp,'CurIsoB',[2040 150 2105 180],'relop','>','const','0.5');
blk(p,cmp,'CurCorB',[2040 220 2105 250],'relop','>','const','0.5');
blk(p,cmp,'CurRsyB',[2040 290 2105 320],'relop','>','const','0.5');
blk(p,logop,'OutIsoB',[2140 145 2180 195],'Operator','AND','Inputs','3');
blk(p,logop,'OutCorB',[2140 215 2180 265],'Operator','AND','Inputs','3');
blk(p,logop,'OutRsyB',[2140 285 2180 335],'Operator','AND','Inputs','3');
blk(p,logop,'NotOutIso',[2210 90 2250 120],'Operator','NOT');
blk(p,logop,'RefAllowB',[2280 80 2320 130],'Operator','AND','Inputs','2');
blk(p,cast,'RefAllowD',[2350 90 2405 120],'OutDataTypeStr','double');
blk(p,cast,'OutIsoD',  [2240 155 2295 185],'OutDataTypeStr','double');
blk(p,cast,'OutCorD',  [2240 225 2295 255],'OutDataTypeStr','double');
blk(p,cast,'OutRsyD',  [2240 295 2295 325],'OutDataTypeStr','double');

outs={'ref_allowed_dbl','ref_isolated','box_corrob','sc_resync','pred_mHz'};
srcs={'RefAllowD/1','OutIsoD/1','OutCorD/1','OutRsyD/1','CurPrdD/1'};
ys=[98 163 233 303 368];
for i=1:5
    blk(p,'built-in/Outport',outs{i},[2460 ys(i) 2490 ys(i)+14],'Port',num2str(i));
    wire(p,srcs{i},[outs{i} '/1']);
end

wire(p,'IsoEdgeB/1','IsoEdgeD/1'); wire(p,'CorrobEdgeB/1','CorEdgeD/1'); wire(p,'ResyncEdgeB/1','RsyEdgeD/1');
wire(p,'IsoEdgeD/1','CurIsoD/1'); wire(p,'Edge/1','CurIsoD/2'); wire(p,'Reg_IsoH/1','CurIsoD/3');
wire(p,'CorEdgeD/1','CurCorD/1'); wire(p,'Edge/1','CurCorD/2'); wire(p,'Reg_CorH/1','CurCorD/3');
wire(p,'RsyEdgeD/1','CurRsyD/1'); wire(p,'Edge/1','CurRsyD/2'); wire(p,'Reg_RsyH/1','CurRsyD/3');
wire(p,'PredEdge2/1','CurPrdD/1'); wire(p,'Edge/1','CurPrdD/2'); wire(p,'Reg_PrdH/1','CurPrdD/3');
wire(p,'CurIsoD/1','Reg_IsoH/1'); wire(p,'CurCorD/1','Reg_CorH/1');
wire(p,'CurRsyD/1','Reg_RsyH/1'); wire(p,'CurPrdD/1','Reg_PrdH/1');

wire(p,'CurIsoD/1','CurIsoB/1'); wire(p,'CurCorD/1','CurCorB/1'); wire(p,'CurRsyD/1','CurRsyB/1');
wire(p,'CurIsoB/1','OutIsoB/1'); wire(p,'VRaw/1','OutIsoB/2'); wire(p,'GuardOn/1','OutIsoB/3');
wire(p,'CurCorB/1','OutCorB/1'); wire(p,'VRaw/1','OutCorB/2'); wire(p,'GuardOn/1','OutCorB/3');
wire(p,'CurRsyB/1','OutRsyB/1'); wire(p,'VRaw/1','OutRsyB/2'); wire(p,'GuardOn/1','OutRsyB/3');
wire(p,'OutIsoB/1','NotOutIso/1');
wire(p,'VRaw/1','RefAllowB/1'); wire(p,'NotOutIso/1','RefAllowB/2');
wire(p,'RefAllowB/1','RefAllowD/1');
wire(p,'OutIsoB/1','OutIsoD/1'); wire(p,'OutCorB/1','OutCorD/1'); wire(p,'OutRsyB/1','OutRsyD/1');
end

% ==================== 关键子系统 6: Fisher 融合 + 盲角门槛 + 加速恢复 ====================
function build_sub_fisher_guard80(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
cmp='Logic and Bit Operations/Compare To Constant';
logop='Logic and Bit Operations/Logical Operator';
cast='Signal Attributes/Data Type Conversion';

blk(p,'built-in/Inport','eff_num',        [20  60 50  74],'Port','1');
blk(p,'built-in/Inport','eff_den',        [20 140 50 154],'Port','2');
blk(p,'built-in/Inport','warm_iq',        [20 220 50 234],'Port','3');
blk(p,'built-in/Inport','ref_df_mHz',     [20 380 50 394],'Port','4');
blk(p,'built-in/Inport','ref_allowed_dbl',[20 440 50 454],'Port','5');

blk(p,'Sources/Constant','One',      [80  15 110  38],'Value','1','SampleTime','1');
blk(p,'Sources/Constant','Zero',     [80 280 110 303],'Value','0','SampleTime','1');
blk(p,'Sources/Constant','Const50',  [80 320 110 343],'Value','50','SampleTime','1');
blk(p,'Sources/Constant','Const816', [80 500 120 523],'Value','816','SampleTime','1');
blk(p,'Sources/Constant','ConstGRec',[80 540 155 563],'Value','gRecFrames','SampleTime','1');
blk(p,'Sources/Constant','ConstGEn', [80 580 145 603],'Value','guardEn','SampleTime','1');
blk(p,cmp,'GEnB',[180 578 245 605],'relop','>','const','0.5');
blk(p,logop,'NotGEnB',[270 578 310 605],'Operator','NOT');
wire(p,'ConstGEn/1','GEnB/1'); wire(p,'GEnB/1','NotGEnB/1');

blk(p,'Math Operations/Abs', 'AbsDen',[110 135 145 163]);
blk(p,'Math Operations/Gain','SBar',  [170 135 225 163],'Gain','1/408');
blk(p,cmp,'ObsIQ', [255 135 330 163],'relop','>=','const','minS');
blk(p,cmp,'HiIQ',  [255 170 330 198],'relop','>=','const','hiS');
blk(p,logop,'StandFloor',[355 170 395 215],'Operator','OR','Inputs','2');
blk(p,'Signal Routing/Switch','SafeDen',[365 110 405 160],'Criteria','u2 ~= 0');
blk(p,'Math Operations/Product','DfIQ',[435 65 465 105],'Inputs','*/');
blk(p,'Math Operations/Bias','FIQRaw',[495 70 545 100],'Bias','50');
blk(p,'Math Operations/Abs', 'AbsDfIQ',[495 120 530 148]);
blk(p,cmp,'InRngIQ',[555 120 620 148],'relop','<=','const','6');
blk(p,logop,'IQValid',[655 60 695 120],'Operator','AND','Inputs','3');
blk(p,logop,'IQStandOk',[715 150 755 195],'Operator','AND','Inputs','2');
blk(p,'Signal Routing/Switch','FIQSafe',[730 70 770 120],'Criteria','u2 ~= 0');

blk(p,'Math Operations/Bias','SMinusMin',[255 225 320 253],'Bias','-minS');
blk(p,'Math Operations/Gain','AlphaRaw', [345 225 415 253],'Gain','1/taperSpan');
blk(p,'Discontinuities/Saturation','AlphaSat',[440 225 480 253],'LowerLimit','0','UpperLimit','1');
blk(p,'Math Operations/Product','SBarSq',[345 275 375 305]);
blk(p,'Math Operations/Product','JIQPre',[510 235 540 275]);
blk(p,'Math Operations/Gain','JIQGain',[565 240 630 270],'Gain','cIQLin');
blk(p,'Signal Routing/Switch','JIQRaw',[730 230 770 280],'Criteria','u2 ~= 0');

blk(p,cmp,'RefFlagOk',[130 435 200 463],'relop','>','const','0.5');
blk(p,'Math Operations/Bias','RefDf',[130 375 190 403],'Bias','-50');
blk(p,'Math Operations/Abs','AbsRefDf',[215 375 250 403]);
blk(p,cmp,'RefInRng',[275 375 340 403],'relop','<=','const','6');
blk(p,logop,'RefRawOk',[375 390 415 440],'Operator','AND','Inputs','2');
blk(p,'Signal Routing/Switch','RefSafe',[450 385 490 435],'Criteria','u2 ~= 0');

blk(p,'Math Operations/Sum','InnovDiff',[810 355 840 390],'Inputs','+-');
blk(p,'Math Operations/Abs','AbsInnov',[865 357 900 387]);
blk(p,cmp,'InnovLe',[925 357 1000 387],'relop','<=','const','gateMHz');
blk(p,logop,'NotIQ',[925 305 965 335],'Operator','NOT');
blk(p,logop,'InnovOk',[1030 325 1070 370],'Operator','OR','Inputs','2');
blk(p,logop,'RefUse',[1100 370 1140 415],'Operator','AND','Inputs','2');
blk(p,'Sources/Constant','JRefVal',[1085 440 1150 465],'Value','jRefConst','SampleTime','1');
blk(p,'Signal Routing/Switch','JRef',[1180 380 1220 430],'Criteria','u2 ~= 0');

% 第80号独立发布门槛：仅当 RefUse 或 IQStandOk (s_lin >= hiS) 时保留 J_IQ
blk(p,logop,'AllowJIQ',[1100 245 1140 290],'Operator','OR','Inputs','2');
blk(p,'Signal Routing/Switch','JIQEff',[1180 230 1220 280],'Criteria','u2 ~= 0');

blk(p,'Math Operations/Sum','JTot',[1265 240 1295 280],'Inputs','++');
blk(p,cmp,'HasJ',[1325 305 1390 333],'relop','>','const','0');
blk(p,'Signal Routing/Switch','SafeJ',[1415 245 1455 295],'Criteria','u2 ~= 0');
blk(p,'Math Operations/Product','TermIQ',[1265 110 1295 145]);
blk(p,'Math Operations/Product','TermRef',[1265 170 1295 205]);
blk(p,'Math Operations/Sum','NumFused',[1335 135 1365 175],'Inputs','++');
blk(p,'Math Operations/Product','FFused',[1485 150 1515 195],'Inputs','*/');
blk(p,'Math Operations/Bias','FusedDf',[1545 215 1595 245],'Bias','-50');
blk(p,'Math Operations/Abs','AbsFDf',[1620 215 1655 245]);
blk(p,cmp,'FInRng',[1680 215 1745 245],'relop','<=','const','6');
blk(p,logop,'Trusted',[1775 180 1815 235],'Operator','AND','Inputs','2');

% 冷启动 816 / 故障后恢复 gRecFrames 计数器（零延迟环，逐拍精确匹配 guard80.py）
blk(p,'Discrete/Unit Delay','PrevRun',   [1870 115 1910 145],'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Bias','RunPlus1', [1940 115 1990 145],'Bias','1');
blk(p,'Signal Routing/Switch','RunCnt',  [2020  70 2060 120],'Criteria','u2 ~= 0');
blk(p,cmp,'HitCold816',[2095 115 2165 145],'relop','>=','const','816');
blk(p,'Discrete/Unit Delay','PrevWarmed',[2100  25 2140  55],'InitialCondition','0','SampleTime','1');
blk(p,cmp,'PrevWarmedB',[2165  25 2230  55],'relop','>','const','0.5');
blk(p,logop,'NextWarmedB',[2260  55 2300 100],'Operator','OR','Inputs','2');
blk(p,cast,'NextWarmedD',[2330  62 2385  92],'OutDataTypeStr','double');
blk(p,logop,'UseFastRec',[2260 130 2300 175],'Operator','AND','Inputs','2');
blk(p,'Signal Routing/Switch','ReqFrames',[2335 130 2375 180],'Criteria','u2 ~= 0');
blk(p,'Logic and Bit Operations/Relational Operator','ReadyBool',[2420  85 2460 135],'Operator','>=');
blk(p,cast,'ReadyDbl',[2490  95 2545 125],'OutDataTypeStr','double');

blk(p,'Signal Routing/Switch','HoldF',[1870 215 1910 265],'Criteria','u2 ~= 0');
blk(p,'Discrete/Unit Delay',  'PrevF',[1945 285 1995 315],'InitialCondition','50','SampleTime','1');

blk(p,'built-in/Outport','held_df_mHz',[2590 233 2620 247],'Port','1');
blk(p,'built-in/Outport','obs_ready',  [2590 103 2620 117],'Port','2');

wire(p,'eff_den/1','AbsDen/1'); wire(p,'AbsDen/1','SBar/1');
wire(p,'SBar/1','ObsIQ/1'); wire(p,'SBar/1','HiIQ/1');
wire(p,'HiIQ/1','StandFloor/1'); wire(p,'NotGEnB/1','StandFloor/2');
wire(p,'eff_den/1','SafeDen/1'); wire(p,'ObsIQ/1','SafeDen/2'); wire(p,'One/1','SafeDen/3');
wire(p,'eff_num/1','DfIQ/1'); wire(p,'SafeDen/1','DfIQ/2');
wire(p,'DfIQ/1','FIQRaw/1'); wire(p,'DfIQ/1','AbsDfIQ/1'); wire(p,'AbsDfIQ/1','InRngIQ/1');
wire(p,'warm_iq/1','IQValid/1'); wire(p,'ObsIQ/1','IQValid/2'); wire(p,'InRngIQ/1','IQValid/3');
wire(p,'IQValid/1','IQStandOk/1'); wire(p,'StandFloor/1','IQStandOk/2');
wire(p,'FIQRaw/1','FIQSafe/1'); wire(p,'IQValid/1','FIQSafe/2'); wire(p,'Const50/1','FIQSafe/3');

wire(p,'SBar/1','SMinusMin/1'); wire(p,'SMinusMin/1','AlphaRaw/1'); wire(p,'AlphaRaw/1','AlphaSat/1');
wire(p,'SBar/1','SBarSq/1'); wire(p,'SBar/1','SBarSq/2');
wire(p,'AlphaSat/1','JIQPre/1'); wire(p,'SBarSq/1','JIQPre/2'); wire(p,'JIQPre/1','JIQGain/1');
wire(p,'JIQGain/1','JIQRaw/1'); wire(p,'IQValid/1','JIQRaw/2'); wire(p,'Zero/1','JIQRaw/3');

wire(p,'ref_allowed_dbl/1','RefFlagOk/1');
wire(p,'ref_df_mHz/1','RefDf/1'); wire(p,'RefDf/1','AbsRefDf/1'); wire(p,'AbsRefDf/1','RefInRng/1');
wire(p,'RefFlagOk/1','RefRawOk/1'); wire(p,'RefInRng/1','RefRawOk/2');
wire(p,'ref_df_mHz/1','RefSafe/1'); wire(p,'RefRawOk/1','RefSafe/2'); wire(p,'Const50/1','RefSafe/3');

wire(p,'RefSafe/1','InnovDiff/1'); wire(p,'FIQSafe/1','InnovDiff/2');
wire(p,'InnovDiff/1','AbsInnov/1'); wire(p,'AbsInnov/1','InnovLe/1');
wire(p,'IQValid/1','NotIQ/1');
wire(p,'NotIQ/1','InnovOk/1'); wire(p,'InnovLe/1','InnovOk/2');
wire(p,'RefRawOk/1','RefUse/1'); wire(p,'InnovOk/1','RefUse/2');
wire(p,'JRefVal/1','JRef/1'); wire(p,'RefUse/1','JRef/2'); wire(p,'Zero/1','JRef/3');

wire(p,'RefUse/1','AllowJIQ/1'); wire(p,'IQStandOk/1','AllowJIQ/2');
wire(p,'JIQRaw/1','JIQEff/1'); wire(p,'AllowJIQ/1','JIQEff/2'); wire(p,'Zero/1','JIQEff/3');

wire(p,'JIQEff/1','JTot/1'); wire(p,'JRef/1','JTot/2');
wire(p,'JTot/1','HasJ/1');
wire(p,'JTot/1','SafeJ/1'); wire(p,'HasJ/1','SafeJ/2'); wire(p,'One/1','SafeJ/3');
wire(p,'JIQEff/1','TermIQ/1'); wire(p,'FIQSafe/1','TermIQ/2');
wire(p,'JRef/1','TermRef/1'); wire(p,'RefSafe/1','TermRef/2');
wire(p,'TermIQ/1','NumFused/1'); wire(p,'TermRef/1','NumFused/2');
wire(p,'NumFused/1','FFused/1'); wire(p,'SafeJ/1','FFused/2');
wire(p,'FFused/1','FusedDf/1'); wire(p,'FusedDf/1','AbsFDf/1'); wire(p,'AbsFDf/1','FInRng/1');
wire(p,'HasJ/1','Trusted/1'); wire(p,'FInRng/1','Trusted/2');

wire(p,'PrevRun/1','RunPlus1/1');
wire(p,'RunPlus1/1','RunCnt/1'); wire(p,'Trusted/1','RunCnt/2'); wire(p,'Zero/1','RunCnt/3');
wire(p,'RunCnt/1','PrevRun/1'); wire(p,'RunCnt/1','HitCold816/1');
wire(p,'PrevWarmed/1','PrevWarmedB/1');
wire(p,'PrevWarmedB/1','NextWarmedB/1'); wire(p,'HitCold816/1','NextWarmedB/2');
wire(p,'NextWarmedB/1','NextWarmedD/1'); wire(p,'NextWarmedD/1','PrevWarmed/1');
wire(p,'PrevWarmedB/1','UseFastRec/1'); wire(p,'GEnB/1','UseFastRec/2');
wire(p,'ConstGRec/1','ReqFrames/1'); wire(p,'UseFastRec/1','ReqFrames/2'); wire(p,'Const816/1','ReqFrames/3');
wire(p,'RunCnt/1','ReadyBool/1'); wire(p,'ReqFrames/1','ReadyBool/2');
wire(p,'ReadyBool/1','ReadyDbl/1'); wire(p,'ReadyDbl/1','obs_ready/1');

wire(p,'FFused/1','HoldF/1'); wire(p,'Trusted/1','HoldF/2'); wire(p,'PrevF/1','HoldF/3');
wire(p,'HoldF/1','PrevF/1'); wire(p,'HoldF/1','held_df_mHz/1');
end

% ==================== 关键子系统 10: 标量零阶/一阶矩递推斜率与方向发布 ====================
function build_sub_dir_release(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
blk(p,'built-in/Inport','Angle',[20 88 50 102],'Port','1');
blk(p,'built-in/Inport','Ready',[20 518 50 532],'Port','2');
add_slope(p,'Fast',136,40);
add_slope(p,'Slow',816,280);
blk(p,'Math Operations/Sum','Disagree',[1020 120 1060 180],'Inputs','+-');
blk(p,'Math Operations/Abs','AbsSpread',[1100 130 1140 170]);
blk(p,'Logic and Bit Operations/Compare To Constant','Agree',[1190 128 1310 172],'relop','<=','const','zThr');
blk(p,'Math Operations/Abs','AmpSlow',[1100 330 1140 370]);
blk(p,'Logic and Bit Operations/Compare To Constant','Strong',[1190 328 1310 372],'relop','>','const','dThr');
blk(p,'Logic and Bit Operations/Compare To Constant','ReadyB',[1190 510 1280 545],'relop','>','const','0.5');
blk(p,'Logic and Bit Operations/Logical Operator','Release',[1370 225 1420 305],'Operator','AND','Inputs','3');
blk(p,'Math Operations/Sign','Polarity',[1370 70 1410 110]);
blk(p,'Sources/Constant','ZeroDir',[1370 420 1410 455],'Value','0','SampleTime','1');
blk(p,'Signal Routing/Switch','Publish',[1490 215 1540 288],'Criteria','u2 ~= 0');

blk(p,'built-in/Outport','rate80',   [1640  45 1670  59],'Port','1');
blk(p,'built-in/Outport','rate480',  [1640 475 1670 489],'Port','2');
blk(p,'built-in/Outport','direction',[1640 245 1670 259],'Port','3');

wire(p,'Fast_Rate/1','Disagree/1'); wire(p,'Slow_Rate/1','Disagree/2');
wire(p,'Disagree/1','AbsSpread/1'); wire(p,'AbsSpread/1','Agree/1');
wire(p,'Slow_Rate/1','AmpSlow/1'); wire(p,'AmpSlow/1','Strong/1');
wire(p,'Ready/1','ReadyB/1');
wire(p,'Agree/1','Release/1'); wire(p,'Strong/1','Release/2'); wire(p,'ReadyB/1','Release/3');
wire(p,'Slow_Rate/1','Polarity/1');
wire(p,'Polarity/1','Publish/1'); wire(p,'Release/1','Publish/2'); wire(p,'ZeroDir/1','Publish/3');
wire(p,'Fast_Rate/1','rate80/1'); wire(p,'Slow_Rate/1','rate480/1'); wire(p,'Publish/1','direction/1');
end

function add_slope(p,prefix,w,y)
blk(p,'Discrete/Delay',[prefix '_Exp'],[105 y+60 175 y+95],'DelayLength',num2str(w),'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Sum',[prefix '_Sum'],[265 y 305 y+70],'Inputs','+-+');
blk(p,'Discrete/Unit Delay',[prefix '_LastSum'],[375 y+85 430 y+120],'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Gain',[prefix '_Drop'],[260 y+155 325 y+190],'Gain',num2str(w));
blk(p,'Math Operations/Sum',[prefix '_Mom'],[525 y+90 565 y+160],'Inputs','+-+');
blk(p,'Discrete/Unit Delay',[prefix '_LastMom'],[635 y+150 690 y+185],'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Gain',[prefix '_Half'],[525 y 595 y+40],'Gain',sprintf('%.17g',0.5*(w-1)));
blk(p,'Math Operations/Sum',[prefix '_Wgt'],[730 y 770 y+55],'Inputs','+-');
blk(p,'Math Operations/Gain',[prefix '_Rate'],[825 y 955 y+45],'Gain',sprintf('%.17g',1700e3*12/(w*(w*w-1))));

wire(p,'Angle/1',[prefix '_Exp/1']);
wire(p,'Angle/1',[prefix '_Sum/1']); wire(p,[prefix '_Exp/1'],[prefix '_Sum/2']); wire(p,[prefix '_LastSum/1'],[prefix '_Sum/3']);
wire(p,[prefix '_Sum/1'],[prefix '_LastSum/1']);
wire(p,[prefix '_Exp/1'],[prefix '_Drop/1']);
wire(p,[prefix '_LastSum/1'],[prefix '_Mom/1']); wire(p,[prefix '_Drop/1'],[prefix '_Mom/2']); wire(p,[prefix '_LastMom/1'],[prefix '_Mom/3']);
wire(p,[prefix '_Mom/1'],[prefix '_LastMom/1']);
wire(p,[prefix '_Sum/1'],[prefix '_Half/1']);
wire(p,[prefix '_Half/1'],[prefix '_Wgt/1']); wire(p,[prefix '_Mom/1'],[prefix '_Wgt/2']);
wire(p,[prefix '_Wgt/1'],[prefix '_Rate/1']);
end

% ==================== 复用自第76号的纯标量基础子系统 ====================
function build_sub_trig(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
blk(p,'built-in/Inport','az4',[20 80 50 94],'Port','1');
blk(p,'built-in/Inport','phi2',[20 260 50 274],'Port','2');
blk(p,'Math Operations/Gain','TwiceA',[90 140 130 170],'Gain','2');
blk(p,'Math Operations/Trigonometric Function','Trig_CosA',[170 40 210 68],'Operator','cos');
blk(p,'Math Operations/Trigonometric Function','Trig_SinA',[170 85 210 113],'Operator','sin');
blk(p,'Math Operations/Trigonometric Function','Trig_Cos2A',[170 135 210 163],'Operator','cos');
blk(p,'Math Operations/Trigonometric Function','Trig_Sin2A',[170 180 210 208],'Operator','sin');
blk(p,'Math Operations/Trigonometric Function','Trig_CosP',[170 235 210 263],'Operator','cos');
blk(p,'Math Operations/Trigonometric Function','Trig_SinP',[170 280 210 308],'Operator','sin');
blk(p,'Math Operations/Product','Mul_cAcP',[270 220 300 248]);
blk(p,'Math Operations/Product','Mul_cAsP',[270 260 300 288]);
blk(p,'Math Operations/Product','Mul_sAcP',[270 300 300 328]);
blk(p,'Math Operations/Product','Mul_sAsP',[270 340 300 368]);
outs={'cosA','sinA','cos2A','sin2A','cosP','sinP','cAcP','cAsP','sAcP','sAsP'};
srcs={'Trig_CosA/1','Trig_SinA/1','Trig_Cos2A/1','Trig_Sin2A/1','Trig_CosP/1','Trig_SinP/1', ...
      'Mul_cAcP/1','Mul_cAsP/1','Mul_sAcP/1','Mul_sAsP/1'};
for i=1:10
    blk(p,'built-in/Outport',outs{i},[370 30+38*(i-1) 400 44+38*(i-1)],'Port',num2str(i));
    wire(p,srcs{i},[outs{i} '/1']);
end
wire(p,'az4/1','Trig_CosA/1'); wire(p,'az4/1','Trig_SinA/1'); wire(p,'az4/1','TwiceA/1');
wire(p,'TwiceA/1','Trig_Cos2A/1'); wire(p,'TwiceA/1','Trig_Sin2A/1');
wire(p,'phi2/1','Trig_CosP/1'); wire(p,'phi2/1','Trig_SinP/1');
wire(p,'Trig_CosA/1','Mul_cAcP/1'); wire(p,'Trig_CosP/1','Mul_cAcP/2');
wire(p,'Trig_CosA/1','Mul_cAsP/1'); wire(p,'Trig_SinP/1','Mul_cAsP/2');
wire(p,'Trig_SinA/1','Mul_sAcP/1'); wire(p,'Trig_CosP/1','Mul_sAcP/2');
wire(p,'Trig_SinA/1','Mul_sAsP/1'); wire(p,'Trig_SinP/1','Mul_sAsP/2');
end

function build_sub_prl_iir64(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
blk(p,'built-in/Inport','phi2_rad',[20 80 50 94],'Port','1');
blk(p,'Discrete/Unit Delay','PrevPhi2',[90 120 125 150],'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Sum','RawDiff',[165 75 195 115],'Inputs','+-');
blk(p,'Math Operations/Trigonometric Function','SinD',[230 55 270 85],'Operator','sin');
blk(p,'Math Operations/Trigonometric Function','CosD',[230 105 270 135],'Operator','cos');
blk(p,'Math Operations/Trigonometric Function','WrapAtan2',[310 75 355 115],'Operator','atan2');
blk(p,'Sources/Constant','OneConst',[230 180 260 205],'Value','1','SampleTime','1');
blk(p,'Discrete/Unit Delay','AfterFirst',[300 175 335 205],'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Product','GatedDiff',[400 85 430 125]);
blk(p,'Math Operations/Sum','IIR_Err',[475 85 505 125],'Inputs','+-');
blk(p,'Math Operations/Gain','IIR_Alpha',[535 90 590 120],'Gain','1/64');
blk(p,'Math Operations/Sum','IIR_Acc',[625 90 655 130],'Inputs','++');
blk(p,'Discrete/Unit Delay','IIR_State',[625 170 660 200],'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Gain','GainKLead',[715 155 775 185],'Gain','kLead');
blk(p,'built-in/Outport','dph2_filt',[825 95 855 109],'Port','1');
blk(p,'built-in/Outport','phi_lead_rad',[825 163 855 177],'Port','2');
wire(p,'phi2_rad/1','RawDiff/1'); wire(p,'phi2_rad/1','PrevPhi2/1'); wire(p,'PrevPhi2/1','RawDiff/2');
wire(p,'RawDiff/1','SinD/1'); wire(p,'RawDiff/1','CosD/1');
wire(p,'SinD/1','WrapAtan2/1'); wire(p,'CosD/1','WrapAtan2/2');
wire(p,'OneConst/1','AfterFirst/1');
wire(p,'WrapAtan2/1','GatedDiff/1'); wire(p,'AfterFirst/1','GatedDiff/2');
wire(p,'GatedDiff/1','IIR_Err/1'); wire(p,'IIR_State/1','IIR_Err/2');
wire(p,'IIR_Err/1','IIR_Alpha/1');
wire(p,'IIR_Alpha/1','IIR_Acc/1'); wire(p,'IIR_State/1','IIR_Acc/2');
wire(p,'IIR_Acc/1','IIR_State/1'); wire(p,'IIR_Acc/1','dph2_filt/1');
wire(p,'IIR_Acc/1','GainKLead/1'); wire(p,'GainKLead/1','phi_lead_rad/1');
end

function build_sub_s3_5(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
ins={'s3','cosA','sinA','cos2A','sin2A'};
for i=1:5
    blk(p,'built-in/Inport',ins{i},[20 30+60*(i-1) 50 44+60*(i-1)],'Port',num2str(i));
end
blk(p,'Sources/Constant','Nom0',[120 30 185 55],'Value','wNom_1','SampleTime','1');
blk(p,'Sources/Constant','Slp0',[120 330 185 355],'Value','wSlp_1','SampleTime','1');
blk(p,'Math Operations/Sum','NomSum',[340 80 375 210],'Inputs','+++++','IconShape','rectangular');
blk(p,'Math Operations/Sum','SlpSum',[340 360 375 490],'Inputs','+++++','IconShape','rectangular');
wire(p,'Nom0/1','NomSum/1'); wire(p,'Slp0/1','SlpSum/1');
for i=2:5
    gn=sprintf('GN_%d',i); gs=sprintf('GS_%d',i);
    blk(p,'Math Operations/Gain',gn,[150 30+50*(i-1) 230 58+50*(i-1)],'Gain',sprintf('wNom_%d',i));
    blk(p,'Math Operations/Gain',gs,[150 330+50*(i-1) 230 358+50*(i-1)],'Gain',sprintf('wSlp_%d',i));
    wire(p,[ins{i} '/1'],[gn '/1']); wire(p,[gn '/1'],sprintf('NomSum/%d',i));
    wire(p,[ins{i} '/1'],[gs '/1']); wire(p,[gs '/1'],sprintf('SlpSum/%d',i));
end
blk(p,'Math Operations/Sum','ResS3',[440 60 470 105],'Inputs','+-');
wire(p,'s3/1','ResS3/1'); wire(p,'NomSum/1','ResS3/2');
blk(p,'built-in/Outport','res_s3',[530 75 560 89],'Port','1');
blk(p,'built-in/Outport','slope_s3',[530 415 560 429],'Port','2');
wire(p,'ResS3/1','res_s3/1'); wire(p,'SlpSum/1','slope_s3/1');
end

function build_sub_cic_sum(p,pos,L)
add_block('built-in/Subsystem',p,'Position',pos);
blk(p,'built-in/Inport','u',[20 50 50 64],'Port','1');
blk(p,'Discrete/Delay','CombDelay',[100 95 145 130],'DelayLength',num2str(L),'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Sum','CombDiff',[190 45 220 85],'Inputs','+-');
blk(p,'Math Operations/Sum','IntSum',[270 50 300 90],'Inputs','++');
blk(p,'Discrete/Unit Delay','IntState',[270 125 305 155],'InitialCondition','0','SampleTime','1');
blk(p,'built-in/Outport','y',[365 63 395 77],'Port','1');
wire(p,'u/1','CombDiff/1'); wire(p,'u/1','CombDelay/1'); wire(p,'CombDelay/1','CombDiff/2');
wire(p,'CombDiff/1','IntSum/1'); wire(p,'IntState/1','IntSum/2');
wire(p,'IntSum/1','IntState/1'); wire(p,'IntSum/1','y/1');
end

function build_sub_bias_2d9(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
ins={'held_df','cosA','sinA','cos2A','sin2A','cAcP','cAsP','sAcP','sAsP'};
for i=1:9
    blk(p,'built-in/Inport',ins{i},[20 20+50*(i-1) 50 34+50*(i-1)],'Port',num2str(i));
end
prefixes={'wB0','wB1','wB2'}; sumNames={'SumB0','SumB1','SumB2'};
for grp=1:3
    yOff=(grp-1)*440;
    blk(p,'Sources/Constant',sprintf('C%d_1',grp),[140 20+yOff 210 42+yOff],'Value',sprintf('%s_1',prefixes{grp}),'SampleTime','1');
    blk(p,'Math Operations/Sum',sumNames{grp},[360 50+yOff 395 360+yOff],'Inputs','+++++++++','IconShape','rectangular');
    wire(p,sprintf('C%d_1/1',grp),[sumNames{grp} '/1']);
    for i=2:9
        gn=sprintf('G%d_%d',grp,i);
        blk(p,'Math Operations/Gain',gn,[160 20+45*(i-1)+yOff 245 45+45*(i-1)+yOff],'Gain',sprintf('%s_%d',prefixes{grp},i));
        wire(p,[ins{i} '/1'],[gn '/1']); wire(p,[gn '/1'],sprintf('%s/%d',sumNames{grp},i));
    end
end
blk(p,'Math Operations/Bias','Df50',[440 20 500 50],'Bias','-50');
blk(p,'Math Operations/Product','QTerm',[540 500 570 535]);
blk(p,'Math Operations/Sum','LTerm',[610 450 640 485],'Inputs','++');
blk(p,'Math Operations/Product','STerm',[680 350 710 385]);
blk(p,'Math Operations/Sum','BiasOut',[750 200 780 240],'Inputs','++');
blk(p,'built-in/Outport','bias_rate_rad_s',[835 213 865 227],'Port','1');
wire(p,'held_df/1','Df50/1');
wire(p,'SumB2/1','QTerm/1'); wire(p,'Df50/1','QTerm/2');
wire(p,'SumB1/1','LTerm/1'); wire(p,'QTerm/1','LTerm/2');
wire(p,'LTerm/1','STerm/1'); wire(p,'Df50/1','STerm/2');
wire(p,'SumB0/1','BiasOut/1'); wire(p,'STerm/1','BiasOut/2');
wire(p,'BiasOut/1','bias_rate_rad_s/1');
end

function build_sub_ang_ripple_2d12(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
ins={'dph2_filt','cosP','sinP','cAcP','cAsP','sAcP','sAsP'};
for i=1:7
    blk(p,'built-in/Inport',ins{i},[20 20+55*(i-1) 50 34+55*(i-1)],'Port',num2str(i));
end
blk(p,'Math Operations/Sum','SumR0',[310 50 345 260],'Inputs','++++++','IconShape','rectangular');
blk(p,'Math Operations/Sum','SumR1',[310 320 345 530],'Inputs','++++++','IconShape','rectangular');
for i=1:6
    g0=sprintf('GA0_%d',i); g1=sprintf('GA1_%d',i);
    blk(p,'Math Operations/Gain',g0,[145 35+40*(i-1) 230 60+40*(i-1)],'Gain',sprintf('wA0_%d',i));
    blk(p,'Math Operations/Gain',g1,[145 305+40*(i-1) 230 330+40*(i-1)],'Gain',sprintf('wA1_%d',i));
    wire(p,[ins{i+1} '/1'],[g0 '/1']); wire(p,[g0 '/1'],sprintf('SumR0/%d',i));
    wire(p,[ins{i+1} '/1'],[g1 '/1']); wire(p,[g1 '/1'],sprintf('SumR1/%d',i));
end
blk(p,'Math Operations/Product','TermDph',[415 390 445 430]);
blk(p,'Math Operations/Sum','RipSum',[505 160 535 200],'Inputs','++');
blk(p,'built-in/Outport','ang_ripple_rad',[590 173 620 187],'Port','1');
wire(p,'dph2_filt/1','TermDph/1'); wire(p,'SumR1/1','TermDph/2');
wire(p,'SumR0/1','RipSum/1'); wire(p,'TermDph/1','RipSum/2');
wire(p,'RipSum/1','ang_ripple_rad/1');
end

function build_sub_causal_angle(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
blk(p,'built-in/Inport','raw_angle',[20 40 50 54],'Port','1');
blk(p,'built-in/Inport','bias_rate',[20 120 50 134],'Port','2');
blk(p,'built-in/Inport','ang_ripple',[20 200 50 214],'Port','3');
blk(p,'Math Operations/Gain','StepBias',[95 112 155 142],'Gain','1/1700');
blk(p,'Discrete/Unit Delay','PrevStep',[185 112 225 142],'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Sum','BiasAcc',[265 112 295 152],'Inputs','++');
blk(p,'Discrete/Unit Delay','AccDel',[265 180 305 210],'InitialCondition','0','SampleTime','1');
blk(p,'Math Operations/Sum','AngCorr',[365 55 395 115],'Inputs','+--');
blk(p,'built-in/Outport','angle_corr_rad',[450 78 480 92],'Port','1');
wire(p,'bias_rate/1','StepBias/1'); wire(p,'StepBias/1','PrevStep/1');
wire(p,'PrevStep/1','BiasAcc/1'); wire(p,'AccDel/1','BiasAcc/2'); wire(p,'BiasAcc/1','AccDel/1');
wire(p,'raw_angle/1','AngCorr/1'); wire(p,'ang_ripple/1','AngCorr/2'); wire(p,'BiasAcc/1','AngCorr/3');
wire(p,'AngCorr/1','angle_corr_rad/1');
end

function blk(parent,type,name,pos,varargin)
if ~startsWith(type,'built-in/'), type=['simulink/' type]; end
add_block(type,[parent '/' name],'Position',pos,varargin{:});
end

function wire(parent,src,dst)
add_line(parent,src,dst,'autorouting','on');
end

function [az,s3,ph,fRef,vFlag,raw]=load80_fixture_local(folder,p79,sens80,c79Doc,fx)
if strcmp(fx.source,'holdout79')
    meta=jsondecode(fileread(fullfile(p79,[fx.dataset '.json'])));
    nf=meta.frames;
    fid=fopen(fullfile(p79,[fx.dataset '.bin']),'rb','ieee-le'); assert(fid>=0);
    c=onCleanup(@()fclose(fid)); rawD=fread(fid,nf*3*12,'double'); clear c
    arr=reshape(rawD,nf,3,12);
    az=arr(:,1,fx.row); s3=arr(:,2,fx.row); ph=arr(:,3,fx.row);
    raw=-unwrap(az)/(4*meta.B); raw=raw-raw(1);
    ev=c79Doc.cases(fx.case_id); src=c79Doc.sensors(ev.sensor);
    ix=double(src.index(:)); p=double(src.phase(:));
    if strcmp(ev.kind,'absent'), p(:)=NaN;
    elseif startsWith(ev.kind,'gap'), p(ix>=3*1700 & ix<5*1700)=NaN; end
    if ev.amp~=0
        k=find(ix>=ev.event,1,'first');
        if strcmp(ev.kind,'step'), p(k:end)=p(k:end)+ev.amp/1000.0;
        else, p(k)=p(k)+ev.amp/1000.0; end
    end
    isAbsent=strcmp(ev.kind,'absent');
else
    meta=jsondecode(fileread(fullfile(folder,[fx.dataset '.json'])));
    nf=meta.frames;
    fid=fopen(fullfile(folder,[fx.dataset '.bin']),'rb','ieee-le'); assert(fid>=0);
    c=onCleanup(@()fclose(fid)); rawD=fread(fid,nf*3*12,'double'); clear c
    arr=reshape(rawD,nf,3,12);
    az=arr(:,1,fx.row); s3=arr(:,2,fx.row); ph=arr(:,3,fx.row);
    raw=-unwrap(az)/(4*meta.B); raw=raw-raw(1);
    if strcmp(fx.source,'new80_b1'), s=sens80.b1_base;
    elseif strcmp(fx.source,'new80_real_pulse'), s=sens80.b2_real_pulse;
    else, s=sens80.b3_real_step; end
    ix=double(s.index(:)); p=double(s.phase(:));
    if fx.amp_mrad~=0
        k3=find(ix>=3.0*1700,1,'first'); k7=find(ix>=7.25*1700,1,'first');
        if strcmp(fx.kind,'step')
            p(k3:end)=p(k3:end)+fx.amp_mrad/1000.0; p(k7:end)=p(k7:end)-fx.amp_mrad/1000.0;
        else
            p(k3)=p(k3)+fx.amp_mrad/1000.0; p(k7)=p(k7)-fx.amp_mrad/1000.0;
        end
    end
    isAbsent=false;
end
fRef=50.0*ones(nf,1);
for j=2:numel(ix)
    fRef(ix(j)+1:min(nf,ix(j)+425))=(p(j)-p(j-1))*1700e3/(2*pi*425);
end
if isAbsent, fRef(:)=NaN; end
vFlag=double(isfinite(fRef));
fRef(~isfinite(fRef))=50.0;
end
