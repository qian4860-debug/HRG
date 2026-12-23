function loop90_87opt(g,p)
% 第90号 #87-Opt：彻底拆除 7 帧因果 FIR (balance87)，实现“零控制环延迟后台共相预对齐复比值换向自校准”原生标量闭环。
% 1. 保护空窗 (tick=2800) 内支持 Gray 0132 (4翻转) 与 0312 (h=-4, 0.5x斜率噪益) 四态切换；
% 2. Piezo_CV_AFEB 支持运行期实时老化漂移注入 (v90_driftG, v90_driftFc, t > v90_driftT0)；
% 3. OnlineRatioEQ：仅在换向边沿以共相预对齐无奇点能量加权法慢速更新复比值 r = H_A/H_B，
%    直接将 B 链实时标齐至 A 链参考面 (w_A=1, w_B=r_hat)，零额外环路帧延迟、零 +5.03 dB 白噪惩罚！
mode=2;
g.sub('Timing',@clock90_opt,p);
g.sub('Selection',@schedule90_87opt,p);g.link('Selection','Timing/11');
g.sub('Condition',@env85d,p);
g.sub('Piezo5E',@plant87_head,p,mode);
g.sub('Drive',@drive85d,p);
g.link('Piezo5E','Drive/1','Drive/2','Condition/1','Condition/2','Condition/3',...
    'Timing/1','Timing/2','Timing/3','Condition/4','Condition/5','Selection/1','Selection/5','Selection/6');
g.sub('Acquisition',@acquire90_87opt,p,mode);
g.sub('Demod',@detect89,p,mode);
g.sub('OnlineRatioEQ',@online_ratio_eq,p);
g.sub('CV_Pilot',@cv85d_pilot,p);
g.sub('ColdStartup_PRL',@start85,p,mode);
g.sub('Thermal',@thermo90_graph,mode);
g.sub('ThermalEQ',@thermo90_eq_min,p);
g.sub('Witness',@witness85d,p);

Tframe=p.Ts*p.frame;
c=thermo86_params(mode);
p0=exp(-2*pi*c.fcv/c.fsADC);w0=(2*pi/c.fsADC)*(c.f0+c.df25);
lag0=atan2(-p0*sin(w0),1-p0*cos(w0));targ0=(24*pi/180)+lag0;
g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);
apNom=(1-g0)/(1+g0);
g.block('UnitDelay','AP_FrameZ','SampleTime',num2str(Tframe,17),'InitialCondition',num2str(apNom,17));
g.wire('Thermal/5','AP_FrameZ');
g.op('ZeroOrderHold','AP_Fast',{'AP_FrameZ'},'SampleTime',num2str(p.Ts,17));

g.link('ThermalEQ','Thermal/1','Thermal/4');
eqNames={'AlpA','BetA','AlpB','BetB','Rep'};
eqInit={'v89_alphaA','v89_betaA','v89_alphaB','v89_betaB','v89_repole'};
for k=1:5
    zName=[eqNames{k} '_Z'];fName=[eqNames{k} '_Fast'];
    g.block('UnitDelay',zName,'SampleTime',num2str(Tframe,17),'InitialCondition',eqInit{k});
    g.wire(['ThermalEQ/' num2str(k)],zName);
    g.op('ZeroOrderHold',fName,{zName},'SampleTime',num2str(p.Ts,17));
end

g.link('Acquisition','Piezo5E/1','Piezo5E/2','Drive/1','Drive/2','Timing/1','Timing/2',...
    'Condition/3','Condition/6','Condition/7','AP_Fast','Selection/2','Selection/3','Selection/4',...
    'AlpA_Fast','BetA_Fast','AlpB_Fast','BetB_Fast','Rep_Fast');
g.link('Demod','Acquisition/1','Acquisition/2','Timing/4','Timing/5','Timing/6','Timing/7',...
    'Acquisition/3','Acquisition/4','Acquisition/5','Timing/8','Timing/11');

% Aligned 在第 2805 拍即提前翻至下一帧的 swap_{k+1}，故经 ZOH + 1 帧 UnitDelay 精确对齐 Demod 刚积分完毕的第 k 帧 swap_k！
g.op('ZeroOrderHold','SwapNext',{'Acquisition/6'},'SampleTime',num2str(Tframe,17));
g.block('UnitDelay','SwapFrame','SampleTime',num2str(Tframe,17),'InitialCondition','0');
g.wire('SwapNext','SwapFrame');
g.block('UnitDelay','Phi2_Prev','SampleTime',num2str(Tframe,17),'InitialCondition','0');
g.wire('ColdStartup_PRL/8','Phi2_Prev');
g.link('OnlineRatioEQ','Demod/1','Demod/2','Demod/3','Demod/4','SwapFrame','Phi2_Prev');

g.link('CV_Pilot','OnlineRatioEQ/1','OnlineRatioEQ/2','OnlineRatioEQ/3','OnlineRatioEQ/4','Witness/5');
g.link('ColdStartup_PRL','CV_Pilot/1','CV_Pilot/2','CV_Pilot/3','CV_Pilot/4');
g.link('Thermal','ColdStartup_PRL/8','ColdStartup_PRL/7','ColdStartup_PRL/6','ColdStartup_PRL/5');
g.link('Drive','ColdStartup_PRL/1','ColdStartup_PRL/2','ColdStartup_PRL/3','ColdStartup_PRL/4',...
    'Timing/9','Timing/10','Timing/1','Selection/2');
g.link('Witness','Piezo5E/3','Piezo5E/4','Piezo5E/5','Piezo5E/6','Condition/3');

g.output({'ix','iy','qx','qy','E','s3','az','phi2','lead','x','y','vx','vy','clips','temp',...
    'upperX','upperY','feed_A','cvGain','cvLag','cvValid',...
    'temp86','q86','common86','thermalOK','ap86','uE86','phase86','rHatRe','rHatIm'},...
    {'CV_Pilot/1','CV_Pilot/2','CV_Pilot/3','CV_Pilot/4','ColdStartup_PRL/5','ColdStartup_PRL/6',...
    'ColdStartup_PRL/7','ColdStartup_PRL/8','ColdStartup_PRL/9','Witness/1','Witness/2','Witness/3',...
    'Witness/4','Demod/5','Witness/5','Demod/6','Demod/7','Demod/8',...
    'CV_Pilot/5','CV_Pilot/6','CV_Pilot/7',...
    'Thermal/1','Thermal/2','Thermal/3','Thermal/4','Thermal/5','Thermal/6','Thermal/7',...
    'OnlineRatioEQ/5','OnlineRatioEQ/6'});
end

function online_ratio_eq(g,p)
% 零环路延迟后台共相预对齐复比值自校准器 (1700 Hz 帧率纯标量实现)：
% 在换向边沿估计 r = H_A / H_B，用后台慢 IIR (alpha=1/32) 平滑，直接对当前帧 B 链分量乘以 r_hat，
% 保持 A 链为参考 (w_A=1)，零控制群延迟、零白噪放大！
T=p.frame*p.Ts;
g.input({'ix','iy','qx','qy','swap','phi2_z1'});
g.constant('Zero',0);g.constant('One',1);g.constant('Half',0.5);

% 1. 共相预对齐角 delta = 0.5 * LP(wrap(phi2_z1 - phi2_z2))
g.delay('Phi2_z2',T);g.wire('phi2_z1','Phi2_z2');
g.sum('Dphi','+-','phi2_z1','Phi2_z2');
g.op('Trigonometry','SD',{'Dphi'},'Operator','sin');
g.op('Trigonometry','CD',{'Dphi'},'Operator','cos');
g.op('Trigonometry','WrapD',{'SD','CD'},'Operator','atan2');
g.delay('DphiLP',T);g.sum('Derr','+-','WrapD','DphiLP');
g.gain('Dstep','Derr',1/32);g.sum('Dnext','++','DphiLP','Dstep');g.wire('Dnext','DphiLP');
g.gain('Delta','Dnext',0.5);
g.op('Trigonometry','CosD',{'Delta'},'Operator','cos');
g.op('Trigonometry','SinD',{'Delta'},'Operator','sin');

% 2. 寄存上一帧原始 (ix,iy,qx,qy) 与 swap，并将上一帧前向旋转 exp(+j*Delta) 对齐至当前帧共相
for s={'ix','iy','qx','qy','swap'}
    g.delay([s{1} '_p'],T);g.wire(s{1},[s{1} '_p']);
end
for ax={'x','y'}
    a=ax{1};
    g.prod(['pIc' a],['i' a '_p'],'CosD');g.prod(['pQs' a],['q' a '_p'],'SinD');
    g.sum(['tI' a],'+-',['pIc' a],['pQs' a]);
    g.prod(['pIs' a],['i' a '_p'],'SinD');g.prod(['pQc' a],['q' a '_p'],'CosD');
    g.sum(['tQ' a],'++',['pIs' a],['pQc' a]);
end

% 3. 识别换向边沿与能量门 (E_now > 0.25 & E_prev > 0.25 & swap ~= swap_p)
g.sum('SwapDiff','+-','swap','swap_p');g.op('Abs','IsEdge',{'SwapDiff'});
g.prod('Ix2','ix','ix');g.prod('Iy2','iy','iy');g.prod('Qx2','qx','qx');g.prod('Qy2','qy','qy');
g.sum('Enow','++++','Ix2','Iy2','Qx2','Qy2');
g.prod('pIx2','ix_p','ix_p');g.prod('pIy2','iy_p','iy_p');g.prod('pQx2','qx_p','qx_p');g.prod('pQy2','qy_p','qy_p');
g.sum('Eprev','++++','pIx2','pIy2','pQx2','pQy2');
g.constant('Emin',0.25);
g.op('RelationalOperator','OkNow',{'Enow','Emin'},'Operator','>');
g.op('RelationalOperator','OkPrev',{'Eprev','Emin'},'Operator','>');
g.op('RelationalOperator','OkEdge',{'IsEdge','Half'},'Operator','>');
g.op('Logic','ValidBool',{'OkNow','OkPrev','OkEdge'},'Operator','AND','Inputs','3');
g.op('DataTypeConversion','ValidNum',{'ValidBool'},'OutDataTypeStr','double');

% 4. 按换向方向 (swap==1: 0->1; swap==0: 1->0) 绑定两对同轴 A/B 复观测
% 0->1: A1=tX_prev, B1=X_now; A2=Y_now, B2=tY_prev
% 1->0: A1=X_now,   B1=tX_prev; A2=tY_prev, B2=Y_now
g.op('Switch','A1i',{'tIx','swap','ix'},'Threshold','0.5');
g.op('Switch','A1q',{'tQx','swap','qx'},'Threshold','0.5');
g.op('Switch','B1i',{'ix','swap','tIx'},'Threshold','0.5');
g.op('Switch','B1q',{'qx','swap','tQx'},'Threshold','0.5');
g.op('Switch','A2i',{'iy','swap','tIy'},'Threshold','0.5');
g.op('Switch','A2q',{'qy','swap','tQy'},'Threshold','0.5');
g.op('Switch','B2i',{'tIy','swap','iy'},'Threshold','0.5');
g.op('Switch','B2q',{'tQy','swap','qy'},'Threshold','0.5');

% 无奇点能量加权复比值 r_inst = (A1*conj(B1) + A2*conj(B2)) / (|B1|^2 + |B2|^2)
g.prod('n1r1','A1i','B1i');g.prod('n1r2','A1q','B1q');g.sum('n1r','++','n1r1','n1r2');
g.prod('n1i1','A1q','B1i');g.prod('n1i2','A1i','B1q');g.sum('n1i','+-','n1i1','n1i2');
g.prod('n2r1','A2i','B2i');g.prod('n2r2','A2q','B2q');g.sum('n2r','++','n2r1','n2r2');
g.prod('n2i1','A2q','B2i');g.prod('n2i2','A2i','B2q');g.sum('n2i','+-','n2i1','n2i2');
g.sum('NumRe','++','n1r','n2r');g.sum('NumIm','++','n1i','n2i');
g.prod('b1r2','B1i','B1i');g.prod('b1i2','B1q','B1q');g.prod('b2r2','B2i','B2i');g.prod('b2i2','B2q','B2q');
g.sum('DenRaw','++++','b1r2','b1i2','b2r2','b2i2');
g.op('Saturate','DenSafe',{'DenRaw'},'LowerLimit','0.1','UpperLimit','1e6');
g.op('Product','RreInst',{'NumRe','DenSafe'},'Inputs','*/');
g.op('Product','RimInst',{'NumIm','DenSafe'},'Inputs','*/');
g.op('Saturate','RreClip',{'RreInst'},'LowerLimit','0.5','UpperLimit','1.5');
g.op('Saturate','RimClip',{'RimInst'},'LowerLimit','-0.5','UpperLimit','0.5');

% 5. 后台慢 IIR 平滑 (仅在 ValidNum==1 更新，alpha=1/32，零代数环使用上一帧估计值校正当前帧!)
g.block('UnitDelay','RreZ','SampleTime',num2str(T,17),'InitialCondition','1');
g.block('UnitDelay','RimZ','SampleTime',num2str(T,17),'InitialCondition','0');
g.sum('ErrRe','+-','RreClip','RreZ');g.sum('ErrIm','+-','RimClip','RimZ');
g.gain('GainRe','ErrRe',1/32);g.gain('GainIm','ErrIm',1/32);
g.prod('StepRe','GainRe','ValidNum');g.prod('StepIm','GainIm','ValidNum');
g.sum('RreNext','++','RreZ','StepRe');g.sum('RimNext','++','RimZ','StepIm');
g.wire('RreNext','RreZ');g.wire('RimNext','RimZ');

% 6. 零延迟当前帧预均衡：当 v90_onlineSwap==1 时对来自 B 链的那一轴乘以 (RreZ + j*RimZ)
g.block('Constant','On','Value','v90_onlineSwap');
g.op('Switch','UseRe',{'RreZ','On','One'},'Threshold','0.5');
g.op('Switch','UseIm',{'RimZ','On','Zero'},'Threshold','0.5');
% 计算 X*r 和 Y*r，根据 swap==1 (X来自B) / swap==0 (Y来自B) 无延迟选通输出
g.prod('Xr1','ix','UseRe');g.prod('Xr2','qx','UseIm');g.sum('XeqI','+-','Xr1','Xr2');
g.prod('Xr3','ix','UseIm');g.prod('Xr4','qx','UseRe');g.sum('XeqQ','++','Xr3','Xr4');
g.prod('Yr1','iy','UseRe');g.prod('Yr2','qy','UseIm');g.sum('YeqI','+-','Yr1','Yr2');
g.prod('Yr3','iy','UseIm');g.prod('Yr4','qy','UseRe');g.sum('YeqQ','++','Yr3','Yr4');

g.op('Switch','OutIx',{'XeqI','swap','ix'},'Threshold','0.5');
g.op('Switch','OutQx',{'XeqQ','swap','qx'},'Threshold','0.5');
g.op('Switch','OutIy',{'iy','swap','YeqI'},'Threshold','0.5');
g.op('Switch','OutQy',{'qy','swap','YeqQ'},'Threshold','0.5');

g.output({'outIx','outIy','outQx','outQy','rHatRe','rHatIm'},{'OutIx','OutIy','OutQx','OutQy','UseRe','UseIm'});
end

function schedule90_87opt(g,p)
% Mode 2 保护空窗 (tick=2800) 切换，支持 0132 (Gray) 与 0312 (h=-4) 两种满秩四态序。
g.input({'tick'});g.constant('one',1);g.constant('two',2);g.constant('four',4);
g.constant('last',2799);g.op('RelationalOperator','Inc',{'tick','last'},'Operator','==');
g.op('DataTypeConversion','step',{'Inc'},'OutDataTypeStr','double');
g.delay('frame',p.Ts);g.sum('total','++','frame','step');g.wire('total','frame');
g.op('Math','state',{'frame','four'},'Operator','mod');
g.op('Math','low',{'state','two'},'Operator','mod');
for key={'cross','role','binary','stopSwap'}
    g.block('Constant',key{1},'Value',['v87_' key{1}]);
end
g.block('Constant','use0312','Value','v90_order0312');
g.op('RelationalOperator','active',{'frame','stopSwap'},'Operator','<');
g.op('RelationalOperator','high',{'state','two'},'Operator','>=');
g.op('DataTypeConversion','run',{'active'},'OutDataTypeStr','double');
g.op('DataTypeConversion','msb',{'high'},'OutDataTypeStr','double');
g.sum('diff','+-','msb','low');g.op('Abs','gray',{'diff'});
g.op('Switch','orderStd',{'low','binary','gray'},'Threshold','.5');

% 0312 映射: state 0->(0,0), 1->(1,1), 2->(0,1), 3->(1,0) => role0312=low, chain0312=(state==1 | state==2)
g.op('RelationalOperator','ge1',{'state','one'},'Operator','>=');
g.op('RelationalOperator','le2',{'state','two'},'Operator','<=');
g.op('Logic','mid',{'ge1','le2'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','chain0312',{'mid'},'OutDataTypeStr','double');

g.op('Switch','RoleRaw',{'low','use0312','msb'},'Threshold','0.5');
g.op('Switch','ChainRaw',{'chain0312','use0312','orderStd'},'Threshold','0.5');

g.prod('RoleNow','RoleRaw','role','run');
g.prod('ChainNow','ChainRaw','cross','run');
for n={'Role','Chain'}
    k=n{1};g.delay(['last' k],p.Ts);g.wire([k 'Now'],['last' k]);
    g.sum(['change' k],'+-',[k 'Now'],['last' k]);
end
g.sum('edge','++','changeRole','changeChain');
g.output({'roleBit','electronics','pickX','pickY','injX','injY'},...
    {'RoleNow','ChainNow','one','one','edge','edge'});
end

function acquire90_87opt(g,p,mode)
g.input({'senseX','senseY','dacX','dacY','drive','read','temp','noiseX','noiseY','apCoeff','swap','pickX','pickY',...
    'alpA','betA','alpB','betB','repole'});
g.block('Constant','Arm','Value','arm85');
for id='XY'
    n=@(t)[t id];g.sub(n('FC'),@sideband85,p,mode);
    g.link(n('FC'),n('sense'),n('dac'),'read','Arm','drive');
    g.op('Abs',n('Leak'),{[n('FC') '/2']});
end
g.sum('Leak','++','LeakX','LeakY');
g.op('Terminator','UnusedX',{'pickX'});g.op('Terminator','UnusedY',{'pickY'});
g.op('Switch','CurrentA',{'FCY/1','swap','FCX/1'},'Threshold','.5');
g.op('Switch','CurrentB',{'FCX/1','swap','FCY/1'},'Threshold','.5');

branch87opt(g,p,'A','noiseX','alpA','betA');
branch87opt(g,p,'B','noiseY','alpB','betB');

g.op('Delay','Aligned',{'swap'},'DelayLength','5+v89_align','InitialCondition','0','SampleTime',num2str(p.Ts,17));
g.op('Switch','AxisX',{'AllPassB','Aligned','AllPassA'},'Threshold','.5');
g.op('Switch','AxisY',{'AllPassA','Aligned','AllPassB'},'Threshold','.5');
g.output({'X_V','Y_V','clipX','clipY','leak_A','swapAligned'},{'AxisX','AxisY','ADCA/2','ADCB/2','Leak','Aligned'});
end

function branch87opt(g,p,id,noise,alpIn,betIn)
n=@(t)[t id];
g.sub(n('Piezo_CV_AFE'),@cv90_drift,p,id);g.link(n('Piezo_CV_AFE'),n('Current'),'temp');
afe83_sub(g.s,n('ADC'),'Carrier_ADC16',[40 40 180 120]);g.sizeports(n('ADC'));
g.link(n('ADC'),n('Piezo_CV_AFE'),noise);
g.sub(n('Skew'),@lag89,p,['v89_skew' id]);g.link(n('Skew'),[n('ADC') '/1']);
g.sub(n('Deskew'),@lag89,p,['v89_fix' id]);g.link(n('Deskew'),n('Skew'));
g.sub(n('Equalize'),@filter90,p);g.link(n('Equalize'),n('Deskew'),alpIn,betIn,'repole');
g.sub(n('AllPass'),@allpass86_graph,p.fs);g.link(n('AllPass'),n('Equalize'),'apCoeff');
end

function cv90_drift(g,p,id)
% 与 loop89 cv 物理同源；对 B 链可选注入运行期实时老化斜坡 (t > v90_driftT0 经 0.5 s 平滑漂移 v90_driftG / v90_driftFc)
a=afeConvPara();g.input({'ampere','temp_C'});
g.constant('T0',25);g.sum('Delta','+-','temp_C','T0');sgn=1;if id=='B',sgn=-1;end
g.op('Gain','TC',{'Delta'},'Gain',sprintf('0.002%+d*v87_tc',sgn),'Multiplication','Element-wise(K.*u)');
g.constant('One',1);g.sum('Rratio','++','One','TC');
key='v87_pa';if id=='B',key='v87_pb';end
if id=='B'
    g.delay('Time',p.Ts);g.constant('dt',p.Ts);g.sum('Tnext','++','Time','dt');g.wire('Tnext','Time');
    g.block('Constant','Tstart','Value','v90_driftT0');
    g.sum('Elapsed','+-','Time','Tstart');g.gain('NormT','Elapsed',2.0);
    g.op('Saturate','Ramp01',{'NormT'},'LowerLimit','0','UpperLimit','1');
    g.op('Gain','Dfc',{'Ramp01'},'Gain','v90_driftFc','Multiplication','Element-wise(K.*u)');
    g.op('Gain','Dg',{'Ramp01'},'Gain','v90_driftG','Multiplication','Element-wise(K.*u)');
    g.block('Constant','FcBase','Value',key);g.sum('FcLive','++','FcBase','Dfc');
    g.gain('Exponent','FcLive',-2*pi*p.Ts);
    g.sum('GainScale','++','One','Dg');
    g.op('Gain','GainLive',{'GainScale'},'Gain','v87_gB','Multiplication','Element-wise(K.*u)');
else
    g.block('Constant','Exponent','Value',['-2*pi*' key '/5440000']);
end
g.op('Product','Argument',{'Exponent','Rratio'},'Inputs','*/');
g.op('Math','Pole',{'Argument'},'Operator','exp');
g.sum('Area','+-','One','Pole');g.prod('Charge','ampere','Rratio','Area');
g.gain('Nominal','Charge',a.Rcv);
if id=='B'
    g.prod('Signal','Nominal','GainLive');
else
    g.op('Gain','Signal',{'Nominal'},'Gain','v87_gA','Multiplication','Element-wise(K.*u)');
end
g.delay('State',p.Ts);g.prod('Decay','State','Pole');
g.sum('CV','++','Decay','Signal');g.wire('CV','State');
g.op('Saturate','Rail',{'CV'},'LowerLimit','-1.5','UpperLimit','1.5');g.output({'volts'},{'Rail'});
end

function thermo90_eq_min(g,p)
g.input({'temp86','thermalOK'});
g.constant('Tref',25);g.constant('One',1);g.constant('Zero',0);
g.sum('DeltaRaw','+-','temp86','Tref');
g.op('Saturate','DeltaClip',{'DeltaRaw'},'LowerLimit','-75','UpperLimit','70');
g.op('Switch','DeltaUse',{'DeltaClip','thermalOK','Zero'},'Threshold','0.5');
g.gain('NomDrift','DeltaUse',0.002);g.sum('Rnom','++','One','NomDrift');
g.constant('ExpNom',-2*pi*20000*p.Ts);
g.op('Product','ArgNom',{'ExpNom','Rnom'},'Inputs','*/');
g.op('Math','Pnom',{'ArgNom'},'Operator','exp');
g.sum('OneMinusPnom','+-','One','Pnom');g.prod('NumNom','Rnom','OneMinusPnom');
outs=cell(1,4);
for j=1:2
    if j==1,id='A';else,id='B';end
    g.op('Gain',['Drift' id],{'DeltaUse'},'Gain',['v90_tc' id],'Multiplication','Element-wise(K.*u)');
    g.sum(['R' id],'++','One',['Drift' id]);
    g.block('Constant',['Fc' id],'Value',['v90_fc' id '0']);
    g.gain(['Exp' id],['Fc' id],-2*pi*p.Ts);
    g.op('Product',['Arg' id],{['Exp' id],['R' id]},'Inputs','*/');
    g.op('Math',['P' id],{['Arg' id]},'Operator','exp');
    g.sum(['OmP' id],'+-','One',['P' id]);
    g.block('Constant',['G' id],'Value',['v90_g' id '0']);
    g.prod(['Den' id],['G' id],['R' id],['OmP' id]);
    g.op('Product',['AlpDyn' id],{'NumNom',['Den' id]},'Inputs','*/');
    g.prod(['BetPos' id],['AlpDyn' id],['P' id]);
    g.gain(['BetDyn' id],['BetPos' id],-1);
    g.block('Constant',['DynOn' id],'Value','v90_dynEq');
    g.block('Constant',['AlpStat' id],'Value',['v89_alpha' id]);
    g.block('Constant',['BetStat' id],'Value',['v89_beta' id]);
    g.op('Switch',['AlpOut' id],{['AlpDyn' id],['DynOn' id],['AlpStat' id]},'Threshold','0.5');
    g.op('Switch',['BetOut' id],{['BetDyn' id],['DynOn' id],['BetStat' id]},'Threshold','0.5');
    outs{2*j-1}=['AlpOut' id];outs{2*j}=['BetOut' id];
end
g.block('Constant','DynOnR','Value','v90_dynEq');
g.block('Constant','RepStat','Value','v89_repole');
g.op('Switch','RepOut',{'Pnom','DynOnR','RepStat'},'Threshold','0.5');
g.output({'alphaA','betaA','alphaB','betaB','repole'},[outs {'RepOut'}]);
end

function clock90_opt(g,p)
a=afeConvPara();w=2*pi*p.f0;
g.constant('one',1);g.constant('length',p.frame);g.delay('tick',p.Ts);g.sum('inc','++','tick','one');
g.op('Math','wrap',{'inc','length'},'Operator','mod');g.wire('wrap','tick');
compare(g,'begin','tick','<',1);
afe83_sub(g.s,'Slots','TDM_Switch_Bleed',[40 40 240 130]);g.sizeports('Slots');g.link('Slots','tick');
g.sum('Discharge','++','Slots/2','Slots/4');slots={'Slots/1','Slots/3','Discharge'};
compare(g,'start','tick','>=',a.bleedEnd+a.latency);
compare(g,'endRead','tick','<',a.readEnd+a.latency);
compare(g,'late','tick','>=',a.validStart+a.latency);
g.prod('All','start','endRead');g.prod('Blanked','late','endRead');
g.block('Constant','offset','Value','1205+v89_align');g.sum('n','+-','tick','offset');g.gain('sidePhase','n',2*pi/1600);
g.op('Trigonometry','side',{'sidePhase'},'Operator','cos');g.sum('Hann','+-','one','side');
g.prod('Shaped','All','Hann');g.gain('Double','Blanked',2);
g.block('Constant','Arm','Value','arm85');
g.op('Switch','BaselineOrBlank',{'Double','Arm','All'},'Threshold','0.5');
g.op('Switch','Projection',{'Shaped','Arm','BaselineOrBlank'},'Threshold','1.5');win='Projection';
g.gain('phase','tick',w*p.Ts);
g.block('Constant','lead','Value',sprintf('%.17g+v90_phiTrim',atan(w*p.tauDrive)+.5*w*p.Ts));
g.block('Constant','lag','Value',sprintf('%.17g+%.17g*v89_align',(24*pi/180)+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5),w*p.Ts));
g.sum('reference','+-','phase','lag');g.sum('carrier','++','phase','lead');
for n={'reference','carrier'}
    g.op('Trigonometry',['s' n{1}],n,'Operator','sin');
    g.op('Trigonometry',['c' n{1}],n,'Operator','cos');
end
g.gain('f5','tick',2*pi*5/p.frame);g.op('Trigonometry','sideSin',{'f5'},'Operator','sin');
g.output({'drive','sense','bleed','sref','cref','window','reset','upper','sinDrv','cosDrv','count'},...
    [slots {'sreference','creference',win,'begin','sideSin','scarrier','ccarrier','tick'}]);
end

function compare(g,n,a,op,v)
if strcmp(n,'begin'),g.constant(['k' n],v);else,g.block('Constant',['k' n],'Value',[num2str(v) '+v89_align']);end
g.op('RelationalOperator',['cmp' n],{a,['k' n]},'Operator',op);
g.op('DataTypeConversion',n,{['cmp' n]},'OutDataTypeStr','double');
end
function env85d(g,p)
g.block('Constant','Rate','Value','omega85');g.block('Constant','Split','Value','split85');
g.block('Constant','Initial','Value','temp85');
g.delay('Ramp',p.Ts);g.block('Constant','Increment','Value','rateT85');
g.sum('Rise','++','Ramp','Increment');g.wire('Rise','Ramp');g.sum('Temp_C','++','Initial','Ramp');
names={'ThermalX','ThermalY','NoiseX','NoiseY'};
for k=1:4
    n=names{k};g.block('RandomNumber',['Source' n],'Seed',num2str(85100+k),'SampleTime',num2str(p.Ts,17),'Variance','1');
    if k<=2,key='heat85';else,key='adc85';end
    g.op('Gain',n,{['Source' n]},'Gain',key,'Multiplication','Element-wise(K.*u)');
end
g.output({'rad_s','split_Hz','temperature','noise_ax','noise_ay','inputX_V','inputY_V'},[{'Rate','Split','Temp_C'} names]);
end
function lag89(g,p,key)
g.input({'Sample'});g.block('Constant','Ticks','Value',key);
g.delay('Late1',p.Ts);g.wire('Sample','Late1');g.delay('Late2',p.Ts);g.wire('Late1','Late2');
g.op('Switch','Fine',{'Late1','Ticks','Sample'},'Threshold','.5');
g.op('Switch','Shift',{'Late2','Ticks','Fine'},'Threshold','1.5');
g.output({'Aligned'},{'Shift'});
end
function filter90(g,p)
g.input({'u','alpha','beta','repole'});
g.delay('Last',p.Ts);g.wire('u','Last');g.delay('Memory',p.Ts);
g.prod('Now','u','alpha');g.prod('Prior','Last','beta');g.prod('Common','Memory','repole');
g.sum('Output','+++','Now','Prior','Common');g.wire('Output','Memory');
g.output({'v'},{'Output'});
end
function detect89(g,p,mode)
g.input({'adcX','adcY','sref','cref','win','first','clipX','clipY','feed','side','clock'});
a=afeConvPara();N=p.frame/(1+(mode>1));
H=2*sqrt((1+(p.f0/a.fcv)^2)*(1+(2*pi*p.f0*p.cp*p.rRead)^2))/(N*p.q0*2*pi*p.f0*a.Rcv);
g.op('Terminator','UnusedClock',{'clock'});
for id='XY',g.prod(['I' id],['adc' id],'sref','win');g.prod(['Q' id],['adc' id],'cref','win');end
g.sum('Clipped','++','clipX','clipY');
g.prod('Xupper','adcX','side');g.prod('Yupper','adcY','side');
names={'IX','IY','QX','QY','Clipped','Xupper','Yupper','feed'};
scale=[H H H H 1 2/p.frame 2/p.frame 1/p.frame];
for j=1:numel(names)
    z{j}=['Frame' names{j}]; %#ok<AGROW>
    g.sub(z{j},@integrate85d,p,scale(j));g.link(z{j},names{j},'first');
end
g.output({'ix','iy','qx','qy','clips','Xside','Yside','feed_A'},z);
end
function integrate85d(g,p,scale)
g.input({'word','reset'});g.delay('State',p.Ts);g.constant('Zero',0);
g.op('Switch','Restart',{'Zero','reset','State'},'Threshold','.5');g.sum('Total','++','Restart','word');g.wire('Total','State');
g.op('ZeroOrderHold','Decimate',{'State'},'SampleTime',num2str(p.Ts*p.frame,17));
g.gain('Gain','Decimate',scale);g.output({'value'},{'Gain'});
end
function drive85d(g,p)
g.input({'ix','iy','qx','qy','sinDrv','cosDrv','gate','swap'});
for id='xy'
    n=@(s)[s id];
    for j='iq',inp=[j id];g.op('ZeroOrderHold',['hold' inp],{inp},'SampleTime',num2str(p.Ts,17));end
    g.prod(n('sinTerm'),n('holdi'),'sinDrv');g.prod(n('cosTerm'),n('holdq'),'cosDrv');
    g.sum(n('mix'),'++',n('sinTerm'),n('cosTerm'));
    g.op('Saturate',n('Limit'),{n('mix')},'LowerLimit','-.48','UpperLimit','.48');
end
for id='xy'
    other=char('x'+'y'-id);key='v87_dA';if id=='y',key='v87_dB';end
    g.op('Switch',['Select' id],{['Limit' other],'swap',['Limit' id]},'Threshold','.5');
    g.sub(['DAC' id],@dac85d_gated_graph);g.link(['DAC' id],['Select' id],'gate');
    trim='v89_txA';if id=='y',trim='v89_txB';end
    g.op('Gain',['Adjust' id],{['DAC' id]},'Gain',trim,'Multiplication','Element-wise(K.*u)');
    g.op('Gain',['Analog' id],{['Adjust' id]},'Gain',key,'Multiplication','Element-wise(K.*u)');
end
g.op('Switch','RouteX',{'Analogy','swap','Analogx'},'Threshold','.5');
g.op('Switch','RouteY',{'Analogx','swap','Analogy'},'Threshold','.5');
g.output({'X_V','Y_V'},{'RouteX','RouteY'});
end
function witness85d(g,p)
x={'x','y','vx','vy','temp'};g.input(x);
for k=1:5,z{k}=['Frame_' x{k}];g.op('ZeroOrderHold',z{k},x(k),'SampleTime',num2str(p.Ts*p.frame,17));end %#ok<AGROW>
g.output({'positionX','positionY','speedX','speedY','temperature'},z);
end
