function timing74_native(folder)
% 第74号零脚本纯标准库原生 Simulink 观测与融合支路 (hrg_split74_native.slx)。
% 每步 1 帧 (1/1700 s)，输入 5 维向量 [az4(rad), S3, phi2(rad), ref_f(mHz), ref_valid(0/1)]。
% 输出 3 维向量 [保持频差 held(mHz), 可用标志 ready(0/1), 2D静止偏置率 bias_rate(rad/s)]。
% 全程零 MATLAB Function / S-Function / FromWorkspace；冷加载多工况对拍并核验误差 < 1e-9 mHz。
arguments
    folder (1,:) char = fileparts(mfilename('fullpath'))
end
m='hrg_split74_native'; file=fullfile(folder,[m '.slx']);
if bdIsLoaded(m), close_system(m,0); end
load_system('simulink'); new_system(m);
guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399', ...
    'SaveOutput','on','OutputSaveName','yout','SaveFormat','Array','ReturnWorkspaceOutputs','on', ...
    'Description','第74号纯标准库原生模型：2D (4θ,2φ) 9项交叉基 + Fisher可观测度融合 + 双源新息故障剔除 + 816帧保护。');

cal=jsondecode(fileread(fullfile(folder,'timing74_fit.json')));
wS3=cal.s3; if size(wS3,1)~=5, wS3=wS3'; end
wB2=cal.bias_2d_compact; if size(wB2,1)~=9, wB2=wB2'; end

ws=get_param(m,'ModelWorkspace');
assignin(ws,'minS',cal.min_sensitivity);
assignin(ws,'taperSpan',cal.taper_high_sensitivity-cal.min_sensitivity);
assignin(ws,'cIQ',408/(cal.sigma_s3_frame^2));
assignin(ws,'jRefConst',1/(cal.sigma_ref_mHz^2));
assignin(ws,'gateMHz',1.2);
assignin(ws,'nomS3',wS3(:,2)');
assignin(ws,'slopeS3',((wS3(:,3)-wS3(:,1))/12)');
assignin(ws,'b0_2d',wB2(:,2)');
assignin(ws,'b1_2d',((wB2(:,3)-wB2(:,1))/12)');
assignin(ws,'b2_2d',((wB2(:,3)+wB2(:,1)-2*wB2(:,2))/72)');

% === 1. 输入拆分与 9 项 (4θ, 2φ) 原生三角基 ===
node('In5','built-in/Inport',[20 200 50 214],{},'PortDimensions','5','SampleTime','1','Interpolate','off');
node('DemuxIn','Signal Routing/Demux',[80 120 85 300],{'In5'},'Outputs','5');
node('One','Sources/Constant',[180 20 210 45],{},'Value','1','SampleTime','1');
node('Zero','Sources/Constant',[180 60 210 85],{},'Value','0','SampleTime','1');
node('Const50','Sources/Constant',[180 100 210 125],{},'Value','50','SampleTime','1');
node('TwiceA','Math Operations/Gain',[130 220 165 250],{'DemuxIn/1'},'Gain','2');

node('CosA','Math Operations/Trigonometric Function',[200 140 240 168],{'DemuxIn/1'},'Operator','cos');
node('SinA','Math Operations/Trigonometric Function',[200 180 240 208],{'DemuxIn/1'},'Operator','sin');
node('Cos2A','Math Operations/Trigonometric Function',[200 220 240 248],{'TwiceA'},'Operator','cos');
node('Sin2A','Math Operations/Trigonometric Function',[200 260 240 288],{'TwiceA'},'Operator','sin');
node('CosP','Math Operations/Trigonometric Function',[200 310 240 338],{'DemuxIn/3'},'Operator','cos');
node('SinP','Math Operations/Trigonometric Function',[200 350 240 378],{'DemuxIn/3'},'Operator','sin');

node('CaCp','Math Operations/Product',[280 300 310 328],{'CosA','CosP'});
node('CaSp','Math Operations/Product',[280 338 310 366],{'CosA','SinP'});
node('SaCp','Math Operations/Product',[280 376 310 404],{'SinA','CosP'});
node('SaSp','Math Operations/Product',[280 414 310 442],{'SinA','SinP'});

node('Basis5','Signal Routing/Mux',[340 120 345 270],{'One','CosA','SinA','Cos2A','Sin2A'},'Inputs','5');
node('Basis9','Signal Routing/Mux',[360 290 365 460],{'One','CosA','SinA','Cos2A','Sin2A','CaCp','CaSp','SaCp','SaSp'},'Inputs','9');

% === 2. I/Q(S3) 408帧因果滑窗通道 ===
node('NomS3','Math Operations/Gain',[410 120 475 150],{'Basis5'},'Gain','nomS3','Multiplication','Matrix(K*u)');
node('SlopeS3','Math Operations/Gain',[410 180 475 210],{'Basis5'},'Gain','slopeS3','Multiplication','Matrix(K*u)');
node('ResS3','Math Operations/Sum',[510 110 540 145],{'DemuxIn/2','NomS3'},'Inputs','+-');

fir='Discrete/Discrete FIR Filter';
cmp='Logic and Bit Operations/Compare To Constant';
cast='Signal Attributes/Data Type Conversion';

node('Cnt408',fir,[580 20 650 52],{'One'},'Coefficients','ones(1,408)');
node('Num408',fir,[580 110 650 142],{'ResS3'},'Coefficients','ones(1,408)');
node('Den408',fir,[580 180 650 212],{'SlopeS3'},'Coefficients','ones(1,408)');
node('WarmIQ',cmp,[690 20 755 52],{'Cnt408'},'relop','>=','const','408');
node('AbsDen','Math Operations/Abs',[680 210 715 238],{'Den408'});
node('SBar','Math Operations/Gain',[745 210 795 238],{'AbsDen'},'Gain','1/408');
node('ObsIQ',cmp,[820 210 895 238],{'SBar'},'relop','>=','const','minS');
node('SafeDen','Signal Routing/Switch',[925 170 965 220],{'Den408','ObsIQ','One'},'Criteria','u2 ~= 0');
node('DfIQ','Math Operations/Product',[995 115 1025 155],{'Num408','SafeDen'},'Inputs','*/');
node('FIQRaw','Math Operations/Bias',[1055 120 1105 150],{'DfIQ'},'Bias','50');
node('AbsDfIQ','Math Operations/Abs',[1055 168 1090 194],{'DfIQ'});
node('InRngIQ',cmp,[1115 168 1175 194],{'AbsDfIQ'},'relop','<=','const','6');
node('IQValid','Logic and Bit Operations/Logical Operator',[1205 80 1245 140],{'WarmIQ','ObsIQ','InRngIQ'},'Operator','AND','Inputs','3');
node('FIQSafe','Signal Routing/Switch',[1280 110 1320 160],{'FIQRaw','IQValid','Const50'},'Criteria','u2 ~= 0');

% === 3. 局部 Fisher 信息 J_IQ (软锥平滑) ===
node('SMinusMin','Math Operations/Bias',[825 265 890 295],{'SBar'},'Bias','-minS');
node('AlphaRaw','Math Operations/Gain',[915 265 980 295],{'SMinusMin'},'Gain','1/taperSpan');
node('AlphaSat','Discontinuities/Saturation',[1005 265 1045 295],{'AlphaRaw'},'UpperLimit','1','LowerLimit','0');
node('SBarSq','Math Operations/Product',[915 315 945 345],{'SBar','SBar'});
node('JIQPre','Math Operations/Product',[1075 280 1105 320],{'AlphaSat','SBarSq'});
node('JIQGain','Math Operations/Gain',[1135 285 1195 315],{'JIQPre'},'Gain','cIQ');
node('JIQ','Signal Routing/Switch',[1280 270 1320 320],{'JIQGain','IQValid','Zero'},'Criteria','u2 ~= 0');

% === 4. 独立差相参考 + 双源新息故障剔除 ===
node('RefFlagOk',cmp,[420 500 485 528],{'DemuxIn/5'},'relop','>','const','0.5');
node('RefDf','Math Operations/Bias',[420 545 480 573],{'DemuxIn/4'},'Bias','-50');
node('AbsRefDf','Math Operations/Abs',[505 545 540 573],{'RefDf'});
node('RefInRng',cmp,[565 545 625 573],{'AbsRefDf'},'relop','<=','const','6');
node('RefRawOk','Logic and Bit Operations/Logical Operator',[660 510 700 555],{'RefFlagOk','RefInRng'},'Operator','AND','Inputs','2');
node('RefSafe','Signal Routing/Switch',[735 520 775 570],{'DemuxIn/4','RefRawOk','Const50'},'Criteria','u2 ~= 0');

node('InnovDiff','Math Operations/Sum',[1355 480 1385 515],{'RefSafe','FIQSafe'},'Inputs','+-');
node('AbsInnov','Math Operations/Abs',[1410 482 1445 512],{'InnovDiff'});
node('InnovLe','Logic and Bit Operations/Compare To Constant',[1470 482 1545 512],{'AbsInnov'},'relop','<=','const','gateMHz');
node('NotIQ','Logic and Bit Operations/Logical Operator',[1470 435 1510 465],{'IQValid'},'Operator','NOT');
node('InnovOk','Logic and Bit Operations/Logical Operator',[1575 450 1615 495],{'NotIQ','InnovLe'},'Operator','OR','Inputs','2');
node('RefUse','Logic and Bit Operations/Logical Operator',[1645 490 1685 535],{'RefRawOk','InnovOk'},'Operator','AND','Inputs','2');
node('JRefVal','Sources/Constant',[1630 560 1690 585],{},'Value','jRefConst','SampleTime','1');
node('JRef','Signal Routing/Switch',[1720 500 1760 550],{'JRefVal','RefUse','Zero'},'Criteria','u2 ~= 0');

% === 5. Fisher 加权融合 + 816 帧保护门控 ===
node('JTot','Math Operations/Sum',[1800 320 1830 360],{'JIQ','JRef'},'Inputs','++');
node('HasJ',cmp,[1860 390 1920 418],{'JTot'},'relop','>','const','0');
node('SafeJTot','Signal Routing/Switch',[1945 330 1985 380],{'JTot','HasJ','One'},'Criteria','u2 ~= 0');
node('TermIQ','Math Operations/Product',[1800 180 1830 215],{'JIQ','FIQSafe'});
node('TermRef','Math Operations/Product',[1800 245 1830 280],{'JRef','RefSafe'});
node('NumFused','Math Operations/Sum',[1870 205 1900 245],{'TermIQ','TermRef'},'Inputs','++');
node('FFused','Math Operations/Product',[2015 215 2045 260],{'NumFused','SafeJTot'},'Inputs','*/');
node('FusedDf','Math Operations/Bias',[2075 290 2125 320],{'FFused'},'Bias','-50');
node('AbsFusedDf','Math Operations/Abs',[2145 290 2180 320],{'FusedDf'});
node('FusedInRng',cmp,[2205 290 2265 320],{'AbsFusedDf'},'relop','<=','const','6');
node('Trusted','Logic and Bit Operations/Logical Operator',[2295 250 2335 305],{'HasJ','FusedInRng'},'Operator','AND','Inputs','2');

node('GoodDbl',cast,[2370 150 2420 180],{'Trusted'},'OutDataTypeStr','double');
node('Hist816',fir,[2450 150 2520 180],{'GoodDbl'},'Coefficients','ones(1,816)');
node('ReadyBool',cmp,[2550 150 2620 180],{'Hist816'},'relop','>=','const','816');
node('ReadyOut',cast,[2650 150 2700 180],{'ReadyBool'},'OutDataTypeStr','double');

node('HoldF','Signal Routing/Switch',[2380 245 2420 295],{'FFused','Trusted',''},'Criteria','u2 ~= 0');
node('PrevF','Discrete/Unit Delay',[2455 315 2510 345],{'HoldF'},'InitialCondition','50','SampleTime','1');
add_line(m,'PrevF/1','HoldF/3','autorouting','on');

% === 6. 2D 9 项霍纳偏置率输出 (rad/s) ===
node('B0','Math Operations/Gain',[2000 540 2070 572],{'Basis9'},'Gain','b0_2d','Multiplication','Matrix(K*u)');
node('B1','Math Operations/Gain',[2000 595 2070 627],{'Basis9'},'Gain','b1_2d','Multiplication','Matrix(K*u)');
node('B2','Math Operations/Gain',[2000 650 2070 682],{'Basis9'},'Gain','b2_2d','Multiplication','Matrix(K*u)');
node('HeldDf','Math Operations/Bias',[2460 400 2515 430],{'HoldF'},'Bias','-50');
node('QTerm','Math Operations/Product',[2550 640 2580 675],{'B2','HeldDf'});
node('LTerm','Math Operations/Sum',[2610 595 2640 630],{'B1','QTerm'},'Inputs','++');
node('STerm','Math Operations/Product',[2670 575 2700 610],{'LTerm','HeldDf'});
node('BiasRate','Math Operations/Sum',[2730 545 2760 580],{'B0','STerm'},'Inputs','++');

node('OutMux','Signal Routing/Mux',[2810 180 2815 420],{'HoldF','ReadyOut','BiasRate'},'Inputs','3');
node('Out3','built-in/Outport',[2855 293 2885 307],{'OutMux'});

save_system(m,file); clear guard
% 冷加载并严格核验零脚本 / 零黑盒约束
load_system(file); guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','Type','Block');
assert(~any(ismember(get_param(bl,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));

% 8 条代表性冷启动对拍：复现(45/50/55)、双盲角(9.375°/54.375°)、参考三类故障注入、留出角(19.125°)
t=(0:20399)';
cases={
    struct('name','replay_25_45mHz','block',1,'angle',25.3125,'split',45,'pol',1,'fault','clean')
    struct('name','replay_36_55mHz','block',1,'angle',36.5625,'split',55,'pol',0,'fault','clean')
    struct('name','blind_9p375_55mHz','block',4,'angle',9.375,'split',55,'pol',0,'fault','clean')
    struct('name','blind_54p375_55mHz','block',4,'angle',54.375,'split',55,'pol',1,'fault','clean')
    struct('name','holdout_19_55mHz','block',5,'angle',19.125,'split',55,'pol',-1,'fault','clean')
    struct('name','fault_drop_obs','block',1,'angle',36.5625,'split',55,'pol',0,'fault','drop')
    struct('name','fault_jump_obs','block',1,'angle',36.5625,'split',55,'pol',0,'fault','jump_0p2')
    struct('name','fault_stealth5mrad_obs','block',1,'angle',36.5625,'split',55,'pol',0,'fault','stealth_5mrad')
};

results=[];
for k=1:numel(cases)
    cs=cases{k};
    meta=jsondecode(fileread(fullfile(folder,sprintf('timing74_b%d.json',cs.block))));
    rows=meta.rows;
    j=find([rows.angle]==cs.angle & [rows.split]==cs.split & [rows.polarity]==cs.pol,1);
    assert(~isempty(j),'Case row not found');
    fp=fopen(fullfile(folder,sprintf('timing74_b%d.bin',cs.block)),'r','ieee-le'); assert(fp>=0);
    g=onCleanup(@()fclose(fp));
    assert(fseek(fp,(j-1)*20400*3*8,'bof')==0);
    x3=fread(fp,[20400 3],'double'); clear g

    % 构造与 Python 同源的参考输入（从保存的参考或按确定性规则生成）
    truth=50*ones(20400,1); truth(8501:end)=cs.split;
    refF=make_ref_for_native(truth,cs.fault);
    refValid=double(isfinite(refF));
    refIn=refF; refIn(~isfinite(refIn))=0;

    [fMat,okMat,bMat]=split74_estimate(x3(:,1),x3(:,2),x3(:,3),refF,cal,'fisher_2D',1.2);
    in=Simulink.SimulationInput(m);
    o=sim(in.setExternalInput([t x3 refIn refValid]));
    y=o.yout;
    assert(isequal(size(y),[20400 3]));
    errF=max(abs(y(:,1)-fMat));
    errOk=max(abs(y(:,2)-double(okMat)));
    errB=max(abs(y(:,3)-bMat));
    availPost=100*mean(y(8501:end,2));
    fprintf('NATIVE74 %-22s | errF=%.2e mHz | errOk=%d | errB=%.2e rad/s | availPost=%.1f%%\n', ...
        cs.name,errF,errOk,errB,availPost);
    assert(errF<1e-9 && errOk==0 && errB<1e-12,'原生Simulink与MATLAB参考失配');
    results=[results; struct('name',cs.name,'max_err_held_mHz',errF,'max_err_ready',errOk, ...
        'max_err_bias_rad_s',errB,'avail_post_pct',availPost)]; %#ok<AGROW>
end

out=struct('model',m,'blocks_checked',numel(bl),'total_frames',numel(cases)*20400,'cases',results,'passed',true);
fid=fopen(fullfile(folder,'timing74_native.json'),'w','n','UTF-8'); assert(fid>=0);
cOut=onCleanup(@()fclose(fid)); fprintf(fid,'%s\n',jsonencode(out)); clear cOut
disp('NATIVE74_ALL_PASS');

    function node(name,lib,pos,inputs,varargin)
        if ~startsWith(lib,'built-in/'), lib=['simulink/' lib]; end
        add_block(lib,[m '/' name],'Position',pos,varargin{:});
        for ii=1:numel(inputs)
            src=inputs{ii}; if isempty(src), continue; end
            if ~contains(src,'/'), src=[src '/1']; end
            add_line(m,src,[name '/' num2str(ii)],'autorouting','on');
        end
    end
end

function refF=make_ref_for_native(truth,fault)
% 与 split74.py 同周期(425帧, 起点212)的确定性参考激励，用于 Simulink vs MATLAB 冷启动零差对拍
HZ=1700; N=numel(truth);
idx=213:425:N; % 1-based equivalent of 0-based 212:425:N-1
ph=[0;cumsum(truth(1:end-1))]*(2*pi/(1000*HZ));
rngS=RandStream('mt19937ar','Seed',749901);
vals=ph(idx)+30e-6*randn(rngS,numel(idx),1);
if strcmp(fault,'drop'), vals(21)=NaN;
elseif strcmp(fault,'jump_0p2'), vals(21)=vals(21)+0.2;
elseif strcmp(fault,'stealth_5mrad'), vals(21)=vals(21)+0.005;
end
refF=50*ones(N,1);
for k=2:numel(idx)
    f=(vals(k)-vals(k-1))*HZ*1000/(2*pi*425);
    eIdx=min(N,idx(k)+424);
    refF(idx(k):eIdx)=f;
end
end
