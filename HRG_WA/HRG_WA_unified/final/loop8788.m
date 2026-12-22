function loop8788(g,p,mode,single)
% 第87/88号。保持85D的槽门控反馈和热全通。先路由再进入各自的有状态电路。
% 共享版本仅有一个C/V积分器、一个ADC和一条全通链。表头未选端按等效端接。
g.sub('Timing',@clock85d,p,mode);
g.sub('Selection',@schedule87,p,single,mode);g.link('Selection','Timing/11');
g.sub('Condition',@env85d,p);
g.sub('Piezo5E',@plant87_head,p,mode);
g.sub('Drive',@drive85d,p);
g.link('Piezo5E','Drive/1','Drive/2','Condition/1','Condition/2','Condition/3',...
    'Timing/1','Timing/2','Timing/3','Condition/4','Condition/5','Selection/1','Selection/5','Selection/6');
g.sub('Acquisition',@acquire87,p,mode,single);
g.sub('Demod',@detect85d,p,mode,single);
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
    'Condition/3','Condition/6','Condition/7','AP_Fast','Selection/2','Selection/3','Selection/4');
g.link('Demod','Acquisition/1','Acquisition/2','Timing/4','Timing/5','Timing/6','Timing/7',...
    'Acquisition/3','Acquisition/4','Acquisition/5','Timing/8','Timing/11');
g.sub('Balance',@balance87,p);
g.link('Balance','Demod/1','Demod/2','Demod/3','Demod/4');
g.link('CV_Pilot','Balance/1','Balance/2','Balance/3','Balance/4','Witness/5');
g.link('ColdStartup_PRL','CV_Pilot/1','CV_Pilot/2','CV_Pilot/3','CV_Pilot/4');
g.link('Thermal','ColdStartup_PRL/8','ColdStartup_PRL/7','ColdStartup_PRL/6','ColdStartup_PRL/5');
g.link('Drive','ColdStartup_PRL/1','ColdStartup_PRL/2','ColdStartup_PRL/3','ColdStartup_PRL/4',...
    'Timing/9','Timing/10','Timing/1','Selection/2');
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
g.output({'drive','sense','bleed','sref','cref','window','reset','upper','sinDrv','cosDrv','count'},...
    [slots {'sreference','creference',win,'begin','sideSin','scarrier','ccarrier','tick'}]);
end

function compare(g,n,a,op,v)
g.constant(['k' n],v);g.op('RelationalOperator',['cmp' n],{a,['k' n]},'Operator',op);
g.op('DataTypeConversion',n,{['cmp' n]},'OutDataTypeStr','double');
end

function cv(g,p,id)
a=afeConvPara();g.input({'ampere','temp_C'});
g.constant('T0',25);g.sum('Delta','+-','temp_C','T0');sgn=1;if id=='B',sgn=-1;end
g.op('Gain','TC',{'Delta'},'Gain',sprintf('0.002%+d*v87_tc',sgn),'Multiplication','Element-wise(K.*u)');
g.constant('One',1);g.sum('Rratio','++','One','TC');key='v87_pa';if id=='B',key='v87_pb';end
g.block('Constant','Exponent','Value',['-2*pi*' key '/5440000']);
g.op('Product','Argument',{'Exponent','Rratio'},'Inputs','*/');
g.op('Math','Pole',{'Argument'},'Operator','exp');
g.sum('Area','+-','One','Pole');g.prod('Charge','ampere','Rratio','Area');
g.gain('Nominal','Charge',a.Rcv);
g.op('Gain','Signal',{'Nominal'},'Gain',['v87_g' id],'Multiplication','Element-wise(K.*u)');g.delay('State',p.Ts);g.prod('Decay','State','Pole');
g.sum('CV','++','Decay','Signal');g.wire('CV','State');
g.op('Saturate','Rail',{'CV'},'LowerLimit','-1.5','UpperLimit','1.5');g.output({'volts'},{'Rail'});
end

function acquire87(g,p,mode,single)
g.input({'senseX','senseY','dacX','dacY','drive','read','temp','noiseX','noiseY','apCoeff','swap','pickX','pickY'});
g.block('Constant','Arm','Value','arm85');
for id='XY'
    n=@(t)[t id];g.sub(n('FC'),@sideband85,p,mode);
    g.link(n('FC'),n('sense'),n('dac'),'read','Arm','drive');
    g.op('Abs',n('Leak'),{[n('FC') '/2']});
end
if single
    g.prod('FeedX','LeakX','pickX');g.prod('FeedY','LeakY','pickY');g.sum('Leak','++','FeedX','FeedY');
    g.op('Terminator','Off',{'swap'});g.op('Terminator','UnusedNoise',{'noiseY'});
    g.prod('PortX','FCX/1','pickX');g.prod('PortY','FCY/1','pickY');
    g.sum('CurrentA','++','PortX','PortY');
    branch(g,p,'A','noiseX');g.constant('Zero',0);
    outputs={'AllPassA','AllPassA','ADCA/2','Zero','Leak'};
else
    g.sum('Leak','++','LeakX','LeakY');
    g.op('Terminator','UnusedX',{'pickX'});g.op('Terminator','UnusedY',{'pickY'});
    g.op('Switch','CurrentA',{'FCY/1','swap','FCX/1'},'Threshold','.5');
    g.op('Switch','CurrentB',{'FCX/1','swap','FCY/1'},'Threshold','.5');
    branch(g,p,'A','noiseX');branch(g,p,'B','noiseY');
    g.op('Delay','Aligned',{'swap'},'DelayLength','5','InitialCondition','0','SampleTime',num2str(p.Ts,17));
    g.op('Switch','AxisX',{'AllPassB','Aligned','AllPassA'},'Threshold','.5');
    g.op('Switch','AxisY',{'AllPassA','Aligned','AllPassB'},'Threshold','.5');
    outputs={'AxisX','AxisY','ADCA/2','ADCB/2','Leak'};
end
g.output({'X_V','Y_V','clipX','clipY','leak_A'},outputs);
end

function branch(g,p,id,noise)
n=@(t)[t id];g.sub(n('Piezo_CV_AFE'),@cv,p,id);g.link(n('Piezo_CV_AFE'),n('Current'),'temp');
afe83_sub(g.s,n('ADC'),'Carrier_ADC16',[40 40 180 120]);g.sizeports(n('ADC'));
g.link(n('ADC'),n('Piezo_CV_AFE'),noise);
g.sub(n('AllPass'),@allpass86_graph,p.fs);g.link(n('AllPass'),[n('ADC') '/1'],'apCoeff');
end

function detect85d(g,p,mode,single)
g.input({'adcX','adcY','sref','cref','win','first','clipX','clipY','feed','side','clock'});
a=afeConvPara();N=p.frame/(1+(mode>1));
H=2*sqrt((1+(p.f0/a.fcv)^2)*(1+(2*pi*p.f0*p.cp*p.rRead)^2))/(N*p.q0*2*pi*p.f0*a.Rcv);
projected=isfield(p,'level');
if projected
    g.op('Terminator','UnusedWin',{'win'});g.op('Terminator','UnusedSin',{'sref'});
    g.op('Terminator','UnusedCos',{'cref'});
    g.sub('MemoryReject',@projection88,p,mode);g.link('MemoryReject','clock');
    g.block('Constant','Order','Value','v88_level');
    g.op('Switch','InPhase',{'MemoryReject/3','Order','MemoryReject/1'},'Threshold','1.5');
    g.op('Switch','InQuad',{'MemoryReject/4','Order','MemoryReject/2'},'Threshold','1.5');
    g.constant('factor',1);
elseif single
    % 单轴800点正好一周期，Hann的二次谐波为零。保持与双轴相同的相干增益。
    g.op('Terminator','OldWindow',{'win'});g.constant('firstX',1205);
    g.sum('time','+-','clock','firstX');g.gain('phase','time',2*pi/800);
    g.op('Trigonometry','cw',{'phase'},'Operator','cos');
    g.op('Gain','Shape',{'cw'},'Gain','v87_taper','Multiplication','Element-wise(K.*u)');
    g.constant('one',1);g.sum('weight','+-','one','Shape');g.gain('factor','weight',2);
else
    g.op('Terminator','UnusedClock',{'clock'});
end
for id='XY'
    key='win';
    if single
        lo=1205+800*(id=='Y');compare(g,['Open' id],'clock','>=',lo);
        compare(g,['End' id],'clock','<',lo+800);
        key=['Valid' id];g.prod(key,['Open' id],['End' id],'factor');
    end
    if projected
        g.prod(['I' id],['adc' id],'InPhase',key);g.prod(['Q' id],['adc' id],'InQuad',key);
    else
        g.prod(['I' id],['adc' id],'sref',key);g.prod(['Q' id],['adc' id],'cref',key);
    end
end
g.sum('Clipped','++','clipX','clipY');
if single
    for id='XY',g.prod([id 'upper'],['adc' id],'side',['Open' id],['End' id]);end
else
    g.prod('Xupper','adcX','side');g.prod('Yupper','adcY','side');
end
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
    g.sub(['DAC' id],@dac85d_gated_graph);g.link(['DAC' id],['Select' id],'gate');
    g.op('Gain',['Analog' id],{['DAC' id]},'Gain',key,'Multiplication','Element-wise(K.*u)');
end
g.op('Switch','RouteX',{'Analogy','swap','Analogx'},'Threshold','.5');
g.op('Switch','RouteY',{'Analogx','swap','Analogy'},'Threshold','.5');
g.output({'X_V','Y_V'},{'RouteX','RouteY'});
end

function witness85d(g,p)
x={'x','y','vx','vy','temp'};g.input(x);
for k=1:5
    z{k}=['Frame_' x{k}]; %#ok<AGROW>
    g.op('ZeroOrderHold',z{k},x(k),'SampleTime',num2str(p.Ts*p.frame,17));
end
g.output({'positionX','positionY','speedX','speedY','temperature'},z);
end
