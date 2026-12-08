function timing75_native(folder)
% 第75号零脚本纯标准库原生 Simulink 模型 (hrg_ramp75_native.slx)。
% 实现：零斜坡滞后双半窗一阶线性趋势 I/Q(S3) (3*H2 - H1) + Fisher 可观测度融合 +
%       双源新息故障剔除 + 816 帧保护 + 9 项 (4θ,2φ) 偏置率 + 严格因果校正方位角积分。
% 输入 6 维 [az4(rad), S3, phi2(rad), ref_f(mHz), ref_valid(0/1), raw_angle(rad)]，
% 输出 4 维 [held_f(mHz), ready(0/1), bias_rate(rad/s), angle_corr(rad)]。
% 全程零 MATLAB Function / S-Function / FromWorkspace；冷加载 40,800 帧双向斜坡与共模漂移对拍。
arguments
    folder (1,:) char = fileparts(mfilename('fullpath'))
end
p74=fullfile(fileparts(folder),'obs_split_comp_20261208');
cal=jsondecode(fileread(fullfile(p74,'timing74_fit.json')));
wS3=cal.s3; if size(wS3,1)~=5, wS3=wS3'; end
wB2=cal.bias_2d_compact; if size(wB2,1)~=9, wB2=wB2'; end

m='hrg_ramp75_native'; file=fullfile(folder,[m '.slx']);
if bdIsLoaded(m), close_system(m,0); end
load_system('simulink'); new_system(m);
guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','40799', ...
    'SaveOutput','on','OutputSaveName','yout','SaveFormat','Array','ReturnWorkspaceOutputs','on', ...
    'Description','第75号纯标准库原生模型：零斜坡滞后线性趋势(3*H2-H1) + Fisher融合 + 2D(4θ,2φ) + 因果校正角积分。');

ws=get_param(m,'ModelWorkspace');
assignin(ws,'minS',cal.min_sensitivity);
assignin(ws,'taperSpan',cal.taper_high_sensitivity-cal.min_sensitivity);
% 线性趋势端点估计方差 = 5 * 箱式方差 -> J_IQ 系数按 1/5 定标
assignin(ws,'cIQLin',408/(5*(cal.sigma_s3_frame^2)));
assignin(ws,'jRefConst',1/(cal.sigma_ref_mHz^2));
assignin(ws,'gateMHz',1.2);
assignin(ws,'nomS3',wS3(:,2)');
assignin(ws,'slopeS3',((wS3(:,3)-wS3(:,1))/12)');
assignin(ws,'b0_2d',wB2(:,2)');
assignin(ws,'b1_2d',((wB2(:,3)-wB2(:,1))/12)');
assignin(ws,'b2_2d',((wB2(:,3)+wB2(:,1)-2*wB2(:,2))/72)');
% 单一 408 抽头 FIR 直接实现 3*H2 - H1：前 204 拍权重 +3，后 204 拍权重 -1！
assignin(ws,'linFir',[3*ones(1,204), -ones(1,204)]);

% === 1. 输入拆分与 9 项 (4θ, 2φ) 原生三角基 ===
node('In6','built-in/Inport',[20 200 50 214],{},'PortDimensions','6','SampleTime','1','Interpolate','off');
node('DemuxIn','Signal Routing/Demux',[80 100 85 340],{'In6'},'Outputs','6');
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

% === 2. 零斜坡滞后线性趋势 I/Q(S3) 通道 (FIR: [3*ones(1,204), -ones(1,204)]) ===
node('NomS3','Math Operations/Gain',[410 120 475 150],{'Basis5'},'Gain','nomS3','Multiplication','Matrix(K*u)');
node('SlopeS3','Math Operations/Gain',[410 180 475 210],{'Basis5'},'Gain','slopeS3','Multiplication','Matrix(K*u)');
node('ResS3','Math Operations/Sum',[510 110 540 145],{'DemuxIn/2','NomS3'},'Inputs','+-');

fir='Discrete/Discrete FIR Filter';
cmp='Logic and Bit Operations/Compare To Constant';
cast='Signal Attributes/Data Type Conversion';

node('Cnt408',fir,[580 20 650 52],{'One'},'Coefficients','ones(1,408)');
node('NumLin',fir,[580 110 650 142],{'ResS3'},'Coefficients','linFir');
node('DenLin',fir,[580 180 650 212],{'SlopeS3'},'Coefficients','linFir');
node('WarmIQ',cmp,[690 20 755 52],{'Cnt408'},'relop','>=','const','408');
node('AbsDen','Math Operations/Abs',[680 210 715 238],{'DenLin'});
node('SBar','Math Operations/Gain',[745 210 795 238],{'AbsDen'},'Gain','1/408');
node('ObsIQ',cmp,[820 210 895 238],{'SBar'},'relop','>=','const','minS');
node('SafeDen','Signal Routing/Switch',[925 170 965 220],{'DenLin','ObsIQ','One'},'Criteria','u2 ~= 0');
node('DfIQ','Math Operations/Product',[995 115 1025 155],{'NumLin','SafeDen'},'Inputs','*/');
node('FIQRaw','Math Operations/Bias',[1055 120 1105 150],{'DfIQ'},'Bias','50');
node('AbsDfIQ','Math Operations/Abs',[1055 168 1090 194],{'DfIQ'});
node('InRngIQ',cmp,[1115 168 1175 194],{'AbsDfIQ'},'relop','<=','const','6');
node('IQValid','Logic and Bit Operations/Logical Operator',[1205 80 1245 140],{'WarmIQ','ObsIQ','InRngIQ'},'Operator','AND','Inputs','3');
node('FIQSafe','Signal Routing/Switch',[1280 110 1320 160],{'FIQRaw','IQValid','Const50'},'Criteria','u2 ~= 0');

% === 3. 局部 Fisher 信息 (5x 方差定标) + 新息故障剔除 ===
node('SMinusMin','Math Operations/Bias',[825 265 890 295],{'SBar'},'Bias','-minS');
node('AlphaRaw','Math Operations/Gain',[915 265 980 295],{'SMinusMin'},'Gain','1/taperSpan');
node('AlphaSat','Discontinuities/Saturation',[1005 265 1045 295],{'AlphaRaw'},'UpperLimit','1','LowerLimit','0');
node('SBarSq','Math Operations/Product',[915 315 945 345],{'SBar','SBar'});
node('JIQPre','Math Operations/Product',[1075 280 1105 320],{'AlphaSat','SBarSq'});
node('JIQGain','Math Operations/Gain',[1135 285 1195 315],{'JIQPre'},'Gain','cIQLin');
node('JIQ','Signal Routing/Switch',[1280 270 1320 320],{'JIQGain','IQValid','Zero'},'Criteria','u2 ~= 0');

node('RefFlagOk',cmp,[420 500 485 528],{'DemuxIn/5'},'relop','>','const','0.5');
node('RefDf','Math Operations/Bias',[420 545 480 573],{'DemuxIn/4'},'Bias','-50');
node('AbsRefDf','Math Operations/Abs',[505 545 540 573],{'RefDf'});
node('RefInRng',cmp,[565 545 625 573],{'AbsRefDf'},'relop','<=','const','6');
node('RefRawOk','Logic and Bit Operations/Logical Operator',[660 510 700 555],{'RefFlagOk','RefInRng'},'Operator','AND','Inputs','2');
node('RefSafe','Signal Routing/Switch',[735 520 775 570],{'DemuxIn/4','RefRawOk','Const50'},'Criteria','u2 ~= 0');

node('InnovDiff','Math Operations/Sum',[1355 480 1385 515],{'RefSafe','FIQSafe'},'Inputs','+-');
node('AbsInnov','Math Operations/Abs',[1410 482 1445 512],{'InnovDiff'});
node('InnovLe',cmp,[1470 482 1545 512],{'AbsInnov'},'relop','<=','const','gateMHz');
node('NotIQ','Logic and Bit Operations/Logical Operator',[1470 435 1510 465],{'IQValid'},'Operator','NOT');
node('InnovOk','Logic and Bit Operations/Logical Operator',[1575 450 1615 495],{'NotIQ','InnovLe'},'Operator','OR','Inputs','2');
node('RefUse','Logic and Bit Operations/Logical Operator',[1645 490 1685 535],{'RefRawOk','InnovOk'},'Operator','AND','Inputs','2');
node('JRefVal','Sources/Constant',[1630 560 1690 585],{},'Value','jRefConst','SampleTime','1');
node('JRef','Signal Routing/Switch',[1720 500 1760 550],{'JRefVal','RefUse','Zero'},'Criteria','u2 ~= 0');

% === 4. Fisher 融合 + 816 帧保护 ===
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

% === 5. 2D 偏置率 + 严格因果校正方位角积分 (angle_corr = raw_angle - sum_{0..k-1} bias/1700) ===
node('B0','Math Operations/Gain',[2000 540 2070 572],{'Basis9'},'Gain','b0_2d','Multiplication','Matrix(K*u)');
node('B1','Math Operations/Gain',[2000 595 2070 627],{'Basis9'},'Gain','b1_2d','Multiplication','Matrix(K*u)');
node('B2','Math Operations/Gain',[2000 650 2070 682],{'Basis9'},'Gain','b2_2d','Multiplication','Matrix(K*u)');
node('HeldDf','Math Operations/Bias',[2460 400 2515 430],{'HoldF'},'Bias','-50');
node('QTerm','Math Operations/Product',[2550 640 2580 675],{'B2','HeldDf'});
node('LTerm','Math Operations/Sum',[2610 595 2640 630],{'B1','QTerm'},'Inputs','++');
node('STerm','Math Operations/Product',[2670 575 2700 610],{'LTerm','HeldDf'});
node('BiasRate','Math Operations/Sum',[2730 545 2760 580],{'B0','STerm'},'Inputs','++');

node('BiasStep','Math Operations/Gain',[2790 545 2845 580],{'BiasRate'},'Gain','1/1700');
node('BiasPrev','Discrete/Unit Delay',[2875 545 2920 580],{'BiasStep'},'InitialCondition','0','SampleTime','1');
node('BiasAcc','Math Operations/Sum',[2955 545 2985 580],{'BiasPrev',''},'Inputs','++');
node('AccDelay','Discrete/Unit Delay',[2955 610 3000 640],{'BiasAcc'},'InitialCondition','0','SampleTime','1');
add_line(m,'AccDelay/1','BiasAcc/2','autorouting','on');
node('AngCorr','Math Operations/Sum',[3030 480 3060 520],{'DemuxIn/6','BiasAcc'},'Inputs','+-');

node('OutMux','Signal Routing/Mux',[3110 180 3115 520],{'HoldF','ReadyOut','BiasRate','AngCorr'},'Inputs','4');
node('Out4','built-in/Outport',[3155 343 3185 357],{'OutMux'});

save_system(m,file); clear guard
load_system(file); guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','Type','Block');
assert(~any(ismember(get_param(bl,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));

% 5 组冷启动对拍：24 s ±1.0 mHz/s 双向三角斜坡 (36.5625° & 9.375° 盲角) + 12 s 共模 +200 mHz 漂移 + 故障注入
cases={
    struct('name','ramp1p0_tri_36p5625','file','timing75_b1_ramp','nf',40800,'field','profile','val','ramp_1p0_tri','ang',36.5625,'pol',1,'fault','clean')
    struct('name','ramp1p0_tri_blind9p375','file','timing75_b1_ramp','nf',40800,'field','profile','val','ramp_1p0_tri','ang',9.375,'pol',0,'fault','clean')
    struct('name','ramp1p0_tri_fault_stealth','file','timing75_b1_ramp','nf',40800,'field','profile','val','ramp_1p0_tri','ang',19.125,'pol',0,'fault','stealth_5mrad')
    struct('name','df0_200mHz_19p125','file','timing75_b2_commondrift','nf',20400,'field','df0_mHz','val',200,'ang',19.125,'pol',1,'fault','clean')
    struct('name','df0_200mHz_blind9p375','file','timing75_b2_commondrift','nf',20400,'field','df0_mHz','val',200,'ang',9.375,'pol',0,'fault','clean')
};

results=[]; totalF=0;
for k=1:numel(cases)
    cs=cases{k};
    meta=jsondecode(fileread(fullfile(folder,[cs.file '.json'])));
    rows=meta.rows;
    if ischar(cs.val)
        j=find(strcmp({rows.(cs.field)},cs.val) & [rows.angle]==cs.ang & [rows.polarity]==cs.pol,1);
    else
        j=find([rows.(cs.field)]==cs.val & [rows.angle]==cs.ang & [rows.polarity]==cs.pol,1);
    end
    assert(~isempty(j),'Native75 case not found');
    nf=cs.nf;
    fp=fopen(fullfile(folder,[cs.file '.bin']),'r','ieee-le'); assert(fp>=0);
    g=onCleanup(@()fclose(fp));
    assert(fseek(fp,(j-1)*nf*3*8,'bof')==0);
    x3=fread(fp,[nf 3],'double'); clear g
    rawAng=-unwrap(x3(:,1))/(4*meta.B);

    t=(0:nf-1)';
    if nf==40800
        ts=t/1700;
        truth=round((45+max(0,min(10,ts-2))-max(0,min(10,ts-12)))*4)/4;
    else
        truth=round((45+0.5*(t/1700))*4)/4;
    end
    refF=make_ref(truth,cs.fault);
    refV=double(isfinite(refF)); refIn=refF; refIn(~isfinite(refIn))=0;

    [fM,okM,bM,aM]=split75_estimate(x3(:,1),x3(:,2),x3(:,3),refF,rawAng,cal,true,1.2);
    in=Simulink.SimulationInput(m);
    in=in.setModelParameter('StopTime',num2str(nf-1));
    o=sim(in.setExternalInput([t x3 refIn refV rawAng]));
    y=o.yout;
    assert(isequal(size(y),[nf 4]));
    eF=max(abs(y(:,1)-fM)); eOk=max(abs(y(:,2)-double(okM)));
    eB=max(abs(y(:,3)-bM)); eA=max(abs(y(:,4)-aM));
    av=100*mean(y(3401:end,2));
    fprintf('NATIVE75 %-25s | errF=%.2e mHz | errOk=%d | errB=%.2e | errAng=%.2e rad | av=%.1f%%\n', ...
        cs.name,eF,eOk,eB,eA,av);
    assert(eF<1e-9 && eOk==0 && eB<1e-12 && eA<1e-11,'原生Simulink 75对拍失败');
    totalF=totalF+nf;
    results=[results; struct('name',cs.name,'frames',nf,'max_err_held_mHz',eF,'max_err_ready',eOk, ...
        'max_err_bias_rad_s',eB,'max_err_ang_rad',eA,'avail_pct',av)]; %#ok<AGROW>
end
out=struct('model',m,'blocks_checked',numel(bl),'total_frames',totalF,'cases',results,'passed',true);
fid=fopen(fullfile(folder,'timing75_native.json'),'w','n','UTF-8'); assert(fid>=0);
cOut=onCleanup(@()fclose(fid)); fprintf(fid,'%s\n',jsonencode(out)); clear cOut
disp('NATIVE75_ALL_PASS');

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

function refF=make_ref(truth,fault)
HZ=1700; N=numel(truth);
idx=213:425:N;
ph=[0;cumsum(truth(1:end-1))]*(2*pi/(1000*HZ));
rngS=RandStream('mt19937ar','Seed',759901);
vals=ph(idx)+30e-6*randn(rngS,numel(idx),1);
if strcmp(fault,'stealth_5mrad'), vals(25)=vals(25)+0.005; end
refF=nan(N,1);
for k=2:numel(idx)
    f=(vals(k)-vals(k-1))*HZ*1000/(2*pi*425);
    refF(idx(k):min(N,idx(k)+424))=f;
end
end
