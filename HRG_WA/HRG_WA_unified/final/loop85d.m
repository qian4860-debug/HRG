function loop85d(g,p,mode)
% 第85D号整机载波闭环（三模式共用纯标量结构）：
% 1. FastDAC_DEF12_Gated：槽门控二阶带通误差反馈，消除TDM 75%空窗振铃与带内折叠；
% 2. 5.44 MHz 闭环一阶数字全通滤波器 AllPassX/Y：由内生双源热观测器 Thermal 在线实时更新系数
%    （目标总相移 -24 deg，快速收敛 <= 11 拍，无真值温度输入）；
% 3. CV_Pilot85D 仅做标量幅值比校正，相位由 AllPass 100% 闭环承担；
% 4. 模式精确动态 PRL（Continuous 0.50 / TDM 0.25）消除全温帧时延滑移。
g.sub('Timing',@clock85d,p,mode);
g.sub('Condition',@env85d,p);
g.sub('Piezo5E',@plant85_head,p,mode);
g.sub('Drive',@drive85d,p);
g.link('Piezo5E','Drive/1','Drive/2','Condition/1','Condition/2','Condition/3',...
    'Timing/1','Timing/2','Timing/3','Condition/4','Condition/5');
g.sub('Acquisition',@acquire85d,p,mode);
g.sub('Demod',@detect85d,p,mode);
g.sub('CV_Pilot',@cv85d_pilot,p);
g.sub('ColdStartup_PRL',@start85,p,mode);
g.sub('Thermal',@thermo85d_graph,mode);
g.sub('Witness',@witness85d,p);

% 帧率一拍延迟 + 5.44 MHz 零阶保持，将内生全通系数无代数环闭环送回 Acquisition!
Tframe=p.Ts*p.frame;
c=thermo86_params(mode);
p0=exp(-2*pi*c.fcv/c.fsADC);w0=(2*pi/c.fsADC)*(c.f0+c.df25);
lag0=atan2(-p0*sin(w0),1-p0*cos(w0));targ0=(24*pi/180)+lag0;
g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);
apNom=(1-g0)/(1+g0);
g.block('UnitDelay','AP_FrameZ','SampleTime',num2str(Tframe,17),'InitialCondition',num2str(apNom,17));
g.wire('Thermal/5','AP_FrameZ');
g.op('ZeroOrderHold','AP_Fast',{'AP_FrameZ'},'SampleTime',num2str(p.Ts,17));

g.link('Acquisition','Piezo5E/1','Piezo5E/2','Drive/1','Drive/2','Timing/1','Timing/2',...
    'Condition/3','Condition/6','Condition/7','AP_Fast');
g.link('Demod','Acquisition/1','Acquisition/2','Timing/4','Timing/5','Timing/6','Timing/7',...
    'Acquisition/3','Acquisition/4','Acquisition/5','Timing/8');
g.link('CV_Pilot','Demod/1','Demod/2','Demod/3','Demod/4','Witness/5');
g.link('ColdStartup_PRL','CV_Pilot/1','CV_Pilot/2','CV_Pilot/3','CV_Pilot/4');
g.link('Thermal','ColdStartup_PRL/8','ColdStartup_PRL/7','ColdStartup_PRL/6','ColdStartup_PRL/5');
g.link('Drive','ColdStartup_PRL/1','ColdStartup_PRL/2','ColdStartup_PRL/3','ColdStartup_PRL/4',...
    'Timing/9','Timing/10','Timing/1');
g.link('Witness','Piezo5E/3','Piezo5E/4','Piezo5E/5','Piezo5E/6','Condition/3');

g.output({'ix','iy','qx','qy','E','s3','az','phi2','lead','x','y','vx','vy','clips','temp',...
    'upperX','upperY','feed_A','cvGain','cvLag','cvValid',...
    'temp86','q86','common86','thermalOK','ap86','uE86','phase86'},...
    {'CV_Pilot/1','CV_Pilot/2','CV_Pilot/3','CV_Pilot/4','ColdStartup_PRL/5','ColdStartup_PRL/6',...
    'ColdStartup_PRL/7','ColdStartup_PRL/8','ColdStartup_PRL/9','Witness/1','Witness/2','Witness/3',...
    'Witness/4','Demod/5','Witness/5','Demod/6','Demod/7','Demod/8',...
    'CV_Pilot/5','CV_Pilot/6','CV_Pilot/7',...
    'Thermal/1','Thermal/2','Thermal/3','Thermal/4','Thermal/5','Thermal/6','Thermal/7'});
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

function clock85d(g,p,mode)
a=afeConvPara();w=2*pi*p.f0;
g.constant('one',1);g.constant('length',p.frame);g.delay('tick',p.Ts);g.sum('inc','++','tick','one');
g.op('Math','wrap',{'inc','length'},'Operator','mod');g.wire('wrap','tick');
compare(g,'begin','tick','<',1);
if mode==1
    g.gain('off','tick',0);g.sum('on','++','one','off');slots={'on','on','off'};win='on';
else
    afe83_sub(g.s,'Slots','TDM_Switch_Bleed',[40 40 240 130]);g.sizeports('Slots');g.link('Slots','tick');
    g.sum('Discharge','++','Slots/2','Slots/4');slots={'Slots/1','Slots/3','Discharge'};
    compare(g,'start','tick','>=',a.bleedEnd+a.latency);
    compare(g,'endRead','tick','<',a.readEnd+a.latency);
    compare(g,'late','tick','>=',a.validStart+a.latency);
    g.prod('All','start','endRead');g.prod('Blanked','late','endRead');
    g.constant('offset',a.bleedEnd+a.latency);g.sum('n','+-','tick','offset');g.gain('sidePhase','n',2*pi/1600);
    g.op('Trigonometry','side',{'sidePhase'},'Operator','cos');g.sum('Hann','+-','one','side');
    g.prod('Shaped','All','Hann');g.gain('Double','Blanked',2);
    g.block('Constant','Arm','Value','arm85');
    g.op('Switch','BaselineOrBlank',{'Double','Arm','All'},'Threshold','0.5');
    g.op('Switch','Projection',{'Shaped','Arm','BaselineOrBlank'},'Threshold','1.5');win='Projection';
end
g.gain('phase','tick',w*p.Ts);
g.constant('lead',atan(w*p.tauDrive)+.5*w*p.Ts);
% 闭环全通将 C/V 相移全温锁定至固定 -24 deg，故解调基准使用精确常数 24 deg！
g.constant('lag',(24*pi/180)+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5));
g.sum('reference','+-','phase','lag');g.sum('carrier','++','phase','lead');
for n={'reference','carrier'}
    g.op('Trigonometry',['s' n{1}],n,'Operator','sin');
    g.op('Trigonometry',['c' n{1}],n,'Operator','cos');
end
g.gain('f5','tick',2*pi*5/p.frame);g.op('Trigonometry','sideSin',{'f5'},'Operator','sin');
g.output({'drive','sense','bleed','sref','cref','window','reset','upper','sinDrv','cosDrv'},...
    [slots {'sreference','creference',win,'begin','sideSin','scarrier','ccarrier'}]);
end

function compare(g,n,a,op,v)
g.constant(['k' n],v);g.op('RelationalOperator',['cmp' n],{a,['k' n]},'Operator',op);
g.op('DataTypeConversion',n,{['cmp' n]},'OutDataTypeStr','double');
end

function cv(g,p)
a=afeConvPara();g.input({'ampere','temp_C'});
g.constant('T0',25);g.sum('Delta','+-','temp_C','T0');g.gain('TC','Delta',a.tempco);
g.constant('One',1);g.sum('Rratio','++','One','TC');g.constant('Exponent',-2*pi*a.fcv*p.Ts);
g.op('Product','Argument',{'Exponent','Rratio'},'Inputs','*/');
g.op('Math','Pole',{'Argument'},'Operator','exp');
g.sum('Area','+-','One','Pole');g.prod('Charge','ampere','Rratio','Area');
g.gain('Signal','Charge',a.Rcv);g.delay('State',p.Ts);g.prod('Decay','State','Pole');
g.sum('CV','++','Decay','Signal');g.wire('CV','State');
g.op('Saturate','Rail',{'CV'},'LowerLimit','-1.5','UpperLimit','1.5');g.output({'volts'},{'Rail'});
end

function acquire85d(g,p,mode)
g.input({'senseX','senseY','dacX','dacY','drive','read','temp','noiseX','noiseY','apCoeff'});
g.block('Constant','Arm','Value','arm85');
for id='XY'
    n=@(t)[t id];g.sub(n('FC'),@sideband85,p,mode);
    g.link(n('FC'),n('sense'),n('dac'),'read','Arm','drive');
    g.sub(n('Piezo_CV_AFE'),@cv,p);g.link(n('Piezo_CV_AFE'),[n('FC') '/1'],'temp');
    afe83_sub(g.s,n('ADC'),'Carrier_ADC16',[40 40 180 120]);g.sizeports(n('ADC'));
    g.link(n('ADC'),n('Piezo_CV_AFE'),n('noise'));
    % 5.44 MHz 闭环一阶数字全通滤波器直接串联在 ADC 与解调之间！
    g.sub(n('AllPass'),@allpass86_graph,p.fs);
    g.link(n('AllPass'),[n('ADC') '/1'],'apCoeff');
    g.op('Abs',n('Leak'),{[n('FC') '/2']});
end
g.sum('Leak','++','LeakX','LeakY');
g.output({'X_V','Y_V','clipX','clipY','leak_A'},{'AllPassX/1','AllPassY/1','ADCX/2','ADCY/2','Leak'});
end

function detect85d(g,p,mode)
g.input({'adcX','adcY','sref','cref','win','first','clipX','clipY','feed','side'});
a=afeConvPara();N=p.frame/(1+(mode>1));
H=2*sqrt((1+(p.f0/a.fcv)^2)*(1+(2*pi*p.f0*p.cp*p.rRead)^2))/(N*p.q0*2*pi*p.f0*a.Rcv);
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
g.input({'ix','iy','qx','qy','sinDrv','cosDrv','gate'});
for id='xy'
    n=@(s)[s id];
    for j='iq'
        inp=[j id];g.op('ZeroOrderHold',['hold' inp],{inp},'SampleTime',num2str(p.Ts,17));
    end
    g.prod(n('sinTerm'),n('holdi'),'sinDrv');g.prod(n('cosTerm'),n('holdq'),'cosDrv');
    g.sum(n('mix'),'++',n('sinTerm'),n('cosTerm'));
    g.op('Saturate',n('Limit'),{n('mix')},'LowerLimit','-.48','UpperLimit','.48');
    % 直接接入槽门控带通误差反馈 FastDAC_DEF12_Gated（消除TDM空窗EF振铃）！
    g.sub(n('DAC'),@dac85d_gated_graph);
    g.link(n('DAC'),n('Limit'),'gate');
end
g.output({'X_V','Y_V'},{'DACx/1','DACy/1'});
end

function witness85d(g,p)
x={'x','y','vx','vy','temp'};g.input(x);
for k=1:5
    z{k}=['Frame_' x{k}]; %#ok<AGROW>
    g.op('ZeroOrderHold',z{k},x(k),'SampleTime',num2str(p.Ts*p.frame,17));
end
g.output({'positionX','positionY','speedX','speedY','temperature'},z);
end
