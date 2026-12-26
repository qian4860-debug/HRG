function loop91(g,p,mode)
% M2 固定双链。全部时间尺度随转换频率离散，机械/转换时基共用。
if nargin<3,mode=2;end
g.sub('Timing',@clock90,p,mode);
g.sub('Selection',@fixed91);
g.sub('Condition',@env85d,p);
g.sub('Piezo5E',@plant87_head,p,mode);
g.sub('Drive',@drive85d,p);
% 单表热频漂斜率映射：仅作用于表头谐振子频漂入口，C/V 仍接收真实物理温度 Condition/3
g.sub('UnitSlope',@unit_slope90);g.link('UnitSlope','Condition/3');
g.link('Piezo5E','Drive/1','Drive/2','Condition/1','Condition/2','UnitSlope/1',...
    'Timing/1','Timing/2','Timing/3','Condition/4','Condition/5','Selection/1','Selection/5','Selection/6');
g.sub('Acquisition',@acquire90,p,mode);
g.sub('Demod',@detect89,p,mode);
g.sub('CV_Pilot',@cv85d_pilot,p);
g.sub('ColdStartup_PRL',@start85,p,mode);
g.sub('Thermal',@thermo91_graph,mode,p.fs);
g.sub('ThermalEQ',@thermo90_eq,p);
g.sub('Witness',@witness85d,p);

% 帧率一拍延迟 + 转换速率 ZOH，无代数环闭环反馈 AP 系数、动态 filter90 系数与 Cp(T) 相移微调
Tframe=p.Ts*p.frame;
c=thermo86_params(mode);c.fsADC=p.fs;
p0=exp(-2*pi*c.fcv/c.fsADC);w0=(2*pi/c.fsADC)*(c.f0+c.df25);
lag0=atan2(-p0*sin(w0),1-p0*cos(w0));targ0=(24*pi/180)+lag0;
g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);
apNom=(1-g0)/(1+g0);
g.block('UnitDelay','AP_FrameZ','SampleTime',num2str(Tframe,17),'InitialCondition',num2str(apNom,17));
g.wire('Thermal/5','AP_FrameZ');
g.op('ZeroOrderHold','AP_Fast',{'AP_FrameZ'},'SampleTime',num2str(p.Ts,17));

g.block('Constant','UseForecast','Value','v91_eqLead');
g.op('Switch','EQ_temp',{'Thermal/8','UseForecast','Thermal/1'},'Threshold','.5');
g.link('ThermalEQ','EQ_temp','Thermal/4');
eqNames={'AlpA','BetA','AlpB','BetB','Rep','PhiCp'};
eqInit={'v89_alphaA','v89_betaA','v89_alphaB','v89_betaB','v89_repole','0'};
for k=1:6
    zName=[eqNames{k} '_Z'];fName=[eqNames{k} '_Fast'];
    g.block('UnitDelay',zName,'SampleTime',num2str(Tframe,17),'InitialCondition',eqInit{k});
    g.wire(['ThermalEQ/' num2str(k)],zName);
    g.op('ZeroOrderHold',fName,{zName},'SampleTime',num2str(p.Ts,17));
end
g.link('Timing','PhiCp_Fast');

g.link('Acquisition','Piezo5E/1','Piezo5E/2','Drive/1','Drive/2','Timing/1','Timing/2',...
    'Condition/3','Condition/6','Condition/7','AP_Fast','Selection/2','Selection/3','Selection/4',...
    'AlpA_Fast','BetA_Fast','AlpB_Fast','BetB_Fast','Rep_Fast');
g.link('Demod','Acquisition/1','Acquisition/2','Timing/4','Timing/5','Timing/6','Timing/7',...
    'Acquisition/3','Acquisition/4','Acquisition/5','Timing/8','Timing/11');
g.sub('Balance',@balance89,p);
g.link('Balance','Demod/1','Demod/2','Demod/3','Demod/4');
g.link('CV_Pilot','Balance/1','Balance/2','Balance/3','Balance/4','Witness/5');
g.link('ColdStartup_PRL','CV_Pilot/1','CV_Pilot/2','CV_Pilot/3','CV_Pilot/4');
g.link('Thermal','ColdStartup_PRL/8','ColdStartup_PRL/7','ColdStartup_PRL/6','ColdStartup_PRL/5');
g.link('Drive','ColdStartup_PRL/1','ColdStartup_PRL/2','ColdStartup_PRL/3','ColdStartup_PRL/4',...
    'Timing/9','Timing/10','Timing/1','Selection/2');
g.link('Witness','Piezo5E/3','Piezo5E/4','Piezo5E/5','Piezo5E/6','Condition/3');

g.output({'ix','iy','qx','qy','E','s3','az','phi2','lead','x','y','vx','vy','clips','temp',...
    'upperX','upperY','feed_A','cvGain','cvLag','cvValid',...
    'temp86','q86','common86','thermalOK','ap86','uE86','phase86','predC','active'},...
    {'CV_Pilot/1','CV_Pilot/2','CV_Pilot/3','CV_Pilot/4','ColdStartup_PRL/5','ColdStartup_PRL/6',...
    'ColdStartup_PRL/7','ColdStartup_PRL/8','ColdStartup_PRL/9','Witness/1','Witness/2','Witness/3',...
    'Witness/4','Demod/5','Witness/5','Demod/6','Demod/7','Demod/8',...
    'CV_Pilot/5','CV_Pilot/6','CV_Pilot/7',...
    'Thermal/1','Thermal/2','Thermal/3','Thermal/4','Thermal/5','Thermal/6','Thermal/7','Thermal/8','Thermal/9'});
end

function thermo90_eq(g,p)
% 基于内生温度 temp86 实时更新双链因果均衡系数 (alphaA,betaA,alphaB,betaB,repole) 及 Mode 3 Cp(T) 读出相移补偿。
% 仅使用 2 点隔离温标得到的物理标量 (fc0,g0,tc) 与在线 temp86，零真值温度、零代数环。
g.input({'temp86','thermalOK'});
g.constant('Tref',25);g.constant('One',1);g.constant('Zero',0);
g.sum('DeltaRaw','+-','temp86','Tref');
g.op('Saturate','DeltaClip',{'DeltaRaw'},'LowerLimit','-75','UpperLimit','70');
g.op('Switch','DeltaUse',{'DeltaClip','thermalOK','Zero'},'Threshold','0.5');

% 名义参考通道 R_nom(T) = 1 + 0.002*dT, p_nom(T) = exp(-2*pi*20000*Ts / R_nom)
g.gain('NomDrift','DeltaUse',0.002);g.sum('Rnom','++','One','NomDrift');
g.constant('ExpNom',-2*pi*20000*p.Ts);
g.op('Product','ArgNom',{'ExpNom','Rnom'},'Inputs','*/');
g.op('Math','Pnom',{'ArgNom'},'Operator','exp');
g.sum('OneMinusPnom','+-','One','Pnom');
g.prod('NumNom','Rnom','OneMinusPnom');

% A/B 两通道精确零极点逆映射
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
    % v90_dynEq==0 时无缝退回静态 v89 系数（保持 #89 完全后向兼容）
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

% Mode 3 宽温 Cp(T) 读出相移自适应补偿: atan(w*Cp0*(1+cpTc*dT)*rRead) - atan(w*Cp0*rRead)
w=2*pi*p.f0;
g.op('Gain','CpDrift',{'DeltaUse'},'Gain','v90_cpTc','Multiplication','Element-wise(K.*u)');
g.sum('CpRatio','++','One','CpDrift');
g.gain('TanCp','CpRatio',w*p.cp*p.rRead);
g.op('Trigonometry','AtanCp',{'TanCp'},'Operator','atan');
g.constant('AtanCp0',atan(w*p.cp*p.rRead));
g.sum('PhiCpRaw','+-','AtanCp','AtanCp0');
g.block('Constant','AdaptOn','Value','v90_bleedAdapt');
g.op('Switch','PhiCpOut',{'PhiCpRaw','AdaptOn','Zero'},'Threshold','0.5');

g.output({'alphaA','betaA','alphaB','betaB','repole','phiCp'},[outs {'RepOut','PhiCpOut'}]);
end

function env85d(g,p)
g.block('Constant','Rate','Value','omega85');g.block('Constant','Split','Value','split85');
g.block('Constant','Initial','Value','temp85');
g.delay('Ramp',p.Ts);g.block('Constant','Increment','Value','rateT85');
g.sum('Rise','++','Ramp','Increment');g.wire('Rise','Ramp');g.sum('Temp_C','++','Initial','Ramp');
names={'ThermalX','ThermalY','NoiseX','NoiseY'};
for k=1:4
    n=names{k};
    g.block('RandomNumber',['Source' n],'Seed',num2str(85100+k),'SampleTime',num2str(p.Ts,17),'Variance','1');
    if k<=2,key='heat85';else,key='adc85';end
    g.op('Gain',n,{['Source' n]},'Gain',key,'Multiplication','Element-wise(K.*u)');
end
g.output({'rad_s','split_Hz','temperature','noise_ax','noise_ay','inputX_V','inputY_V'},...
    [{'Rate','Split','Temp_C'} names]);
end

function clock90(g,p,mode)
a=afe91(p);w=2*pi*p.f0;
g.input({'phiCp'});
g.constant('one',1);g.constant('length',p.frame);g.delay('tick',p.Ts);g.sum('inc','++','tick','one');
g.op('Math','wrap',{'inc','length'},'Operator','mod');g.wire('wrap','tick');
compare(g,'begin','tick','<',1);
if mode==1
    g.gain('off','tick',0);g.sum('on','++','one','off');slots={'on','on','off'};win='on';
else
    afe83_sub(g.s,'Slots','TDM_Switch_Bleed',[40 40 240 130],a);g.sizeports('Slots');g.link('Slots','tick');
    g.sum('Discharge','++','Slots/2','Slots/4');slots={'Slots/1','Slots/3','Discharge'};
    compare(g,'start','tick','>=',a.bleedEnd+a.latency);
    compare(g,'endRead','tick','<',a.readEnd+a.latency);
    compare(g,'late','tick','>=',a.validStart+a.latency);
    g.prod('All','start','endRead');g.prod('Blanked','late','endRead');
    g.block('Constant','offset','Value',[num2str(a.bleedEnd+a.latency) '+v89_align']);g.sum('n','+-','tick','offset');g.gain('sidePhase','n',4*pi/p.frame);
    g.op('Trigonometry','side',{'sidePhase'},'Operator','cos');g.sum('Hann','+-','one','side');
    g.prod('Shaped','All','Hann');g.gain('Double','Blanked',2);
    g.block('Constant','Arm','Value','arm85');
    g.op('Switch','BaselineOrBlank',{'Double','Arm','All'},'Threshold','0.5');
    g.op('Switch','Projection',{'Shaped','Arm','BaselineOrBlank'},'Threshold','1.5');win='Projection';
end
g.gain('phase','tick',w*p.Ts);
% 载波驱动公共相位微调归零 (v90_phiTrim)：从源头消除对称环路残余共相偏置
g.block('Constant','lead','Value',sprintf('%.17g+v90_phiTrim',atan(w*p.tauDrive)+.5*w*p.Ts));
g.block('Constant','lagBase','Value',sprintf('%.17g+%.17g*v89_align',(24*pi/180)+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5),w*p.Ts));
g.sum('lag','++','lagBase','phiCp');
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
if strcmp(n,'begin')
    g.constant(['k' n],v);
else
    g.block('Constant',['k' n],'Value',[num2str(v) '+v89_align']);
end
g.op('RelationalOperator',['cmp' n],{a,['k' n]},'Operator',op);
g.op('DataTypeConversion',n,{['cmp' n]},'OutDataTypeStr','double');
end

function cv(g,p,id)
a=afe91(p);g.input({'ampere','temp_C'});
g.constant('T0',25);g.sum('Delta','+-','temp_C','T0');sgn=1;if id=='B',sgn=-1;end
g.op('Gain','TC',{'Delta'},'Gain',sprintf('0.002%+d*v87_tc',sgn),'Multiplication','Element-wise(K.*u)');
g.constant('One',1);g.sum('Rratio','++','One','TC');key='v87_pa';if id=='B',key='v87_pb';end
g.block('Constant','Exponent','Value',['-2*pi*' key '/' num2str(p.fs)]);
g.op('Product','Argument',{'Exponent','Rratio'},'Inputs','*/');
g.op('Math','Pole',{'Argument'},'Operator','exp');
g.sum('Area','+-','One','Pole');g.prod('Charge','ampere','Rratio','Area');
g.gain('Nominal','Charge',a.Rcv);
g.op('Gain','Signal',{'Nominal'},'Gain',['v87_g' id],'Multiplication','Element-wise(K.*u)');g.delay('State',p.Ts);g.prod('Decay','State','Pole');
g.sum('CV','++','Decay','Signal');g.wire('CV','State');
g.op('Saturate','Rail',{'CV'},'LowerLimit','-1.5','UpperLimit','1.5');g.output({'volts'},{'Rail'});
end

function acquire90(g,p,mode)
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
g.op('Switch','RawA',{'FCY/1','swap','FCX/1'},'Threshold','.5');
g.op('Switch','RawB',{'FCX/1','swap','FCY/1'},'Threshold','.5');
% 2x2 物理非对角电流串扰注入（默认 v90_xAB=v90_xBA=0）
g.op('Gain','XtalkAB',{'RawB'},'Gain','v90_xAB','Multiplication','Element-wise(K.*u)');
g.op('Gain','XtalkBA',{'RawA'},'Gain','v90_xBA','Multiplication','Element-wise(K.*u)');
g.sum('CurrentA','++','RawA','XtalkAB');
g.sum('CurrentB','++','RawB','XtalkBA');

branch90(g,p,'A','noiseX','alpA','betA');
branch90(g,p,'B','noiseY','alpB','betB');

% 因果 2x2 MIMO 解耦矩阵（默认单位阵 v90_m11=m22=1, m12=m21=0）
g.op('Gain','M11',{'EqualizeA'},'Gain','v90_m11','Multiplication','Element-wise(K.*u)');
g.op('Gain','M12',{'EqualizeB'},'Gain','v90_m12','Multiplication','Element-wise(K.*u)');
g.op('Gain','M21',{'EqualizeA'},'Gain','v90_m21','Multiplication','Element-wise(K.*u)');
g.op('Gain','M22',{'EqualizeB'},'Gain','v90_m22','Multiplication','Element-wise(K.*u)');
g.sum('DecA','++','M11','M12');
g.sum('DecB','++','M21','M22');

g.sub('AllPassA',@allpass86_graph,p.fs);g.link('AllPassA','DecA','apCoeff');
g.sub('AllPassB',@allpass86_graph,p.fs);g.link('AllPassB','DecB','apCoeff');

g.op('Delay','Aligned',{'swap'},'DelayLength','5+v89_align','InitialCondition','0','SampleTime',num2str(p.Ts,17));
g.op('Switch','AxisX',{'AllPassB','Aligned','AllPassA'},'Threshold','.5');
g.op('Switch','AxisY',{'AllPassA','Aligned','AllPassB'},'Threshold','.5');
g.output({'X_V','Y_V','clipX','clipY','leak_A'},{'AxisX','AxisY','ADCA/2','ADCB/2','Leak'});
end

function branch90(g,p,id,noise,alpIn,betIn)
n=@(t)[t id];
g.sub(n('Piezo_CV_AFE'),@cv,p,id);g.link(n('Piezo_CV_AFE'),n('Current'),'temp');
afe83_sub(g.s,n('ADC'),'Carrier_ADC16',[40 40 180 120],afe91(p));g.sizeports(n('ADC'));
g.link(n('ADC'),n('Piezo_CV_AFE'),noise);
g.sub(n('Skew'),@lag89,p,['v89_skew' id]);g.link(n('Skew'),[n('ADC') '/1']);
g.sub(n('Deskew'),@lag89,p,['v89_fix' id]);g.link(n('Deskew'),n('Skew'));
g.sub(n('Equalize'),@filter90,p);g.link(n('Equalize'),n('Deskew'),alpIn,betIn,'repole');
end

function lag89(g,p,key)
g.input({'Sample'});g.block('Constant','Ticks','Value',key);
g.delay('Late1',p.Ts);g.wire('Sample','Late1');
g.delay('Late2',p.Ts);g.wire('Late1','Late2');
g.op('Switch','Fine',{'Late1','Ticks','Sample'},'Threshold','.5');
g.op('Switch','Shift',{'Late2','Ticks','Fine'},'Threshold','1.5');
g.output({'Aligned'},{'Shift'});
end

function filter90(g,p)
% 动态标量系数快拍递推滤波器：v[n] = alpha*u[n] + beta*u[n-1] + repole*v[n-1]，支持 temp86 在线追踪！
g.input({'u','alpha','beta','repole'});
g.delay('Last',p.Ts);g.wire('u','Last');
g.delay('Memory',p.Ts);
g.prod('Now','u','alpha');
g.prod('Prior','Last','beta');
g.prod('Common','Memory','repole');
g.sum('Output','+++','Now','Prior','Common');g.wire('Output','Memory');
g.output({'v'},{'Output'});
end

function detect89(g,p,mode)
g.input({'adcX','adcY','sref','cref','win','first','clipX','clipY','feed','side','clock'});
a=afe91(p);N=p.frame/(1+(mode>1));
H=2*sqrt((1+(p.f0/a.fcv)^2)*(1+(2*pi*p.f0*p.cp*p.rRead)^2))/(N*p.q0*2*pi*p.f0*a.Rcv);
g.op('Terminator','UnusedClock',{'clock'});
for id='XY'
    g.prod(['I' id],['adc' id],'sref','win');g.prod(['Q' id],['adc' id],'cref','win');
end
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
    for j='iq'
        inp=[j id];g.op('ZeroOrderHold',['hold' inp],{inp},'SampleTime',num2str(p.Ts,17));
    end
    g.prod(n('sinTerm'),n('holdi'),'sinDrv');g.prod(n('cosTerm'),n('holdq'),'cosDrv');
    g.sum(n('mix'),'++',n('sinTerm'),n('cosTerm'));
    g.op('Saturate',n('Limit'),{n('mix')},'LowerLimit','-.48','UpperLimit','.48');
end
for id='xy'
    other=char('x'+'y'-id);key='v87_dA';if id=='y',key='v87_dB';end
    g.op('Switch',['Select' id],{['Limit' other],'swap',['Limit' id]},'Threshold','.5');
    g.sub(['DAC' id],@dac91,p);g.link(['DAC' id],['Select' id],'gate');
    trim='v89_txA';if id=='y',trim='v89_txB';end
    g.op('Gain',['Adjust' id],{['DAC' id]},'Gain',trim,'Multiplication','Element-wise(K.*u)');
    g.op('Gain',['Analog' id],{['Adjust' id]},'Gain',key,'Multiplication','Element-wise(K.*u)');
end
g.op('Switch','RouteX',{'Analogy','swap','Analogx'},'Threshold','.5');
g.op('Switch','RouteY',{'Analogx','swap','Analogy'},'Threshold','.5');
g.output({'X_V','Y_V'},{'RouteX','RouteY'});
end

function unit_slope90(g)
g.input({'temp_C'});
g.constant('T25',25);g.sum('dT','+-','temp_C','T25');
g.op('Gain','Scaled',{'dT'},'Gain','v90_tSlope/(-0.17)','Multiplication','Element-wise(K.*u)');
g.sum('Tmech','++','T25','Scaled');
g.output({'tempMech_C'},{'Tmech'});
end

function witness85d(g,p)
x={'x','y','vx','vy','temp'};g.input(x);
for k=1:5
    z{k}=['Frame_' x{k}]; %#ok<AGROW>
    g.op('ZeroOrderHold',z{k},x(k),'SampleTime',num2str(p.Ts*p.frame,17));
end
g.output({'positionX','positionY','speedX','speedY','temperature'},z);
end

function fixed91(g)
% 原 87 表头保留端口，固定驱检与固定电子路由。
g.constant('Off',0);g.constant('On',1);
g.output({'role','cross','A','B','injX','injY'},{'Off','Off','On','On','Off','Off'});
end
