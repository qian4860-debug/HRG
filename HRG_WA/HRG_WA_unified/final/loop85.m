function loop85(g,p,mode)
% 第85号整机。所有传感、驱动及诊断均用单独的标量端口。实际闭环只有ADC到DAC的反馈。
% 两个独立测试模型直接复用整机生成函数，保证边带加权、转换器和启动时序一致。
if mode==4
    g.input({'senseX_A','senseY_A','dacX_V','dacY_V','Temp_C','adcX_noise_V','adcY_noise_V'});
    g.sub('Timing',@clock85,p,3);g.sub('FrontEnd',@acquire,p,3);
    g.link('FrontEnd','senseX_A','senseY_A','dacX_V','dacY_V','Timing/1','Timing/2','Temp_C','adcX_noise_V','adcY_noise_V');
    g.sub('Demod',@detect,p,3);
    g.link('Demod','FrontEnd/1','FrontEnd/2','Timing/4','Timing/5','Timing/6','Timing/7','FrontEnd/3','FrontEnd/4','FrontEnd/5','Timing/8');
    for j=[3 9 10],g.op('Terminator',['Skip' num2str(j)],{sprintf('Timing/%d',j)});end
    g.output({'Ix','Iy','Qx','Qy','clips','upperX','upperY','feed_A'},...
        {'Demod/1','Demod/2','Demod/3','Demod/4','Demod/5','Demod/6','Demod/7','Demod/8'});
    return
elseif mode==5
    g.input({'Ix','Iy','Qx','Qy'});g.sub('Timing',@clock85,p,3);
    for j=2:8,g.op('Terminator',['Skip' num2str(j)],{sprintf('Timing/%d',j)});end
    for n={'Ix','Iy','Qx','Qy'}
        g.op('ZeroOrderHold',['Frame' n{1}],n,'SampleTime',num2str(p.Ts*p.frame,17));
    end
    g.sub('Control',@start85,p,3);g.link('Control','FrameIx','FrameIy','FrameQx','FrameQy');
    g.sub('Drive',@drive,p);g.link('Drive','Control/1','Control/2','Control/3','Control/4','Timing/9','Timing/10','Timing/1');
    g.output({'X_V','Y_V','E','S3','az','phi2','lead_rad'},...
        {'Drive/1','Drive/2','Control/5','Control/6','Control/7','Control/8','Control/9'});
    return
end
g.sub('Timing',@clock85,p,mode);g.sub('Condition',@env85,p);
g.sub('Piezo5E',@plant85_head,p,mode);g.sub('Drive',@drive,p);
g.link('Piezo5E','Drive/1','Drive/2','Condition/1','Condition/2','Condition/3',...
    'Timing/1','Timing/2','Timing/3','Condition/4','Condition/5');
g.sub('Acquisition',@acquire,p,mode);
g.link('Acquisition','Piezo5E/1','Piezo5E/2','Drive/1','Drive/2','Timing/1','Timing/2','Condition/3','Condition/6','Condition/7');
g.sub('Demod',@detect,p,mode);
g.link('Demod','Acquisition/1','Acquisition/2','Timing/4','Timing/5','Timing/6','Timing/7','Acquisition/3','Acquisition/4','Acquisition/5','Timing/8');
g.sub('ColdStartup_PRL',@start85,p,mode);
g.link('ColdStartup_PRL','Demod/1','Demod/2','Demod/3','Demod/4');
g.link('Drive','ColdStartup_PRL/1','ColdStartup_PRL/2','ColdStartup_PRL/3','ColdStartup_PRL/4','Timing/9','Timing/10','Timing/1');
g.sub('Witness',@witness,p);
g.link('Witness','Piezo5E/3','Piezo5E/4','Piezo5E/5','Piezo5E/6','Condition/3');
g.output({'ix','iy','qx','qy','E','s3','az','phi2','lead','x','y','vx','vy','clips','temp','upperX','upperY','feed_A'},...
    {'Demod/1','Demod/2','Demod/3','Demod/4','ColdStartup_PRL/5','ColdStartup_PRL/6','ColdStartup_PRL/7',...
    'ColdStartup_PRL/8','ColdStartup_PRL/9','Witness/1','Witness/2','Witness/3','Witness/4','Demod/5','Witness/5','Demod/6','Demod/7','Demod/8'});
end

function env85(g,p)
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

function clock85(g,p,mode)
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
    % 两周期正交投影。1-cos(2πn/1600) 对应载波与±2倍帧频两条旁带的线性组合。
    % Q、I同权，避免将二次谐波混回直流。只在已延迟的读出区间采样。
    g.constant('offset',a.bleedEnd+a.latency);g.sum('n','+-','tick','offset');g.gain('sidePhase','n',2*pi/1600);
    g.op('Trigonometry','side',{'sidePhase'},'Operator','cos');g.sum('Hann','+-','one','side');
    g.prod('Shaped','All','Hann');g.gain('Double','Blanked',2);
    g.block('Constant','Arm','Value','arm85');
    g.op('Switch','BaselineOrBlank',{'Double','Arm','All'},'Threshold','0.5');
    g.op('Switch','Projection',{'Shaped','Arm','BaselineOrBlank'},'Threshold','1.5');win='Projection';
end
g.gain('phase','tick',w*p.Ts);
g.constant('lead',atan(w*p.tauDrive)+.5*w*p.Ts);
g.constant('lag',atan(p.f0/a.fcv)+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5));
g.sum('reference','+-','phase','lag');g.sum('carrier','++','phase','lead');
for n={'reference','carrier'}
    g.op('Trigonometry',['s' n{1}],n,'Operator','sin');
    g.op('Trigonometry',['c' n{1}],n,'Operator','cos');
end
% 同步诊断第一上边带。两轴独立记录同相投影。
g.gain('f5','tick',2*pi*5/p.frame);g.op('Trigonometry','sideSin',{'f5'},'Operator','sin');
g.output({'drive','sense','bleed','sref','cref','window','reset','upper','sinDrv','cosDrv'},...
    [slots {'sreference','creference',win,'begin','sideSin','scarrier','ccarrier'}]);
end

function compare(g,n,a,op,v)
g.constant(['k' n],v);g.op('RelationalOperator',['cmp' n],{a,['k' n]},'Operator',op);
g.op('DataTypeConversion',n,{['cmp' n]},'OutDataTypeStr','double');
end

function cv(g,p)
% 温度经伪电阻的增益和极点同时进入C/V。状态连续传递，温变时不重置。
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

function acquire(g,p,mode)
g.input({'senseX','senseY','dacX','dacY','drive','read','temp','noiseX','noiseY'});
g.block('Constant','Arm','Value','arm85');
for id='XY'
    n=@(t)[t id];g.sub(n('FC'),@sideband85,p,mode);
    g.link(n('FC'),n('sense'),n('dac'),'read','Arm','drive');
    g.sub(n('Piezo_CV_AFE'),@cv,p);g.link(n('Piezo_CV_AFE'),[n('FC') '/1'],'temp');
    afe83_sub(g.s,n('ADC'),'Carrier_ADC16',[40 40 180 120]);g.sizeports(n('ADC'));
    g.link(n('ADC'),n('Piezo_CV_AFE'),n('noise'));
    g.op('Abs',n('Leak'),{[n('FC') '/2']});
end
g.sum('Leak','++','LeakX','LeakY');
g.output({'X_V','Y_V','clipX','clipY','leak_A'},{'ADCX/1','ADCY/1','ADCX/2','ADCY/2','Leak'});
end

function detect(g,p,mode)
g.input({'adcX','adcY','sref','cref','win','first','clipX','clipY','feed','side'});
a=afeConvPara();N=p.frame/(1+(mode>1));
H=2*sqrt((1+(p.f0/a.fcv)^2)*(1+(2*pi*p.f0*p.cp*p.rRead)^2))/(N*p.q0*2*pi*p.f0*a.Rcv);
for id='XY'
    g.prod(['I' id],['adc' id],'sref','win');g.prod(['Q' id],['adc' id],'cref','win');
end
g.sum('Clipped','++','clipX','clipY');
g.prod('Xupper','adcX','side');g.prod('Yupper','adcY','side');
a={'IX','IY','QX','QY','Clipped','Xupper','Yupper','feed'};
scale=[H H H H 1 2/p.frame 2/p.frame 1/p.frame];
for j=1:numel(a)
    z{j}=['Frame' a{j}]; %#ok<AGROW>
    g.sub(z{j},@integrate85,p,scale(j));g.link(z{j},a{j},'first');
end
g.output({'ix','iy','qx','qy','clips','Xside','Yside','feed_A'},z);
end

function integrate85(g,p,scale)
% 第0拍采出前一完整帧，随后清零并计入第0拍本身，防止半帧和样本重用。
g.input({'word','reset'});g.delay('State',p.Ts);g.constant('Zero',0);
g.op('Switch','Restart',{'Zero','reset','State'},'Threshold','.5');g.sum('Total','++','Restart','word');g.wire('Total','State');
g.op('ZeroOrderHold','Decimate',{'State'},'SampleTime',num2str(p.Ts*p.frame,17));
g.gain('Gain','Decimate',scale);g.output({'value'},{'Gain'});
end

function drive(g,p)
g.input({'ix','iy','qx','qy','sinDrv','cosDrv','gate'});
for id='xy'
    n=@(s)[s id];
    for j='iq'
        inp=[j id];g.op('ZeroOrderHold',['hold' inp],{inp},'SampleTime',num2str(p.Ts,17));
    end
    g.prod(n('sinTerm'),n('holdi'),'sinDrv');g.prod(n('cosTerm'),n('holdq'),'cosDrv');
    g.sum(n('mix'),'++',n('sinTerm'),n('cosTerm'));
    g.op('Saturate',n('Limit'),{n('mix')},'LowerLimit','-.48','UpperLimit','.48');
    g.prod(n('command'),n('Limit'),'gate');
    afe83_sub(g.s,n('DAC'),'FastDAC_DEF12',[40 40 180 120]);g.sizeports(n('DAC'));g.link(n('DAC'),n('command'));
    g.prod(n('window'),n('DAC'),'gate');
end
g.output({'X_V','Y_V'},{'windowx','windowy'});
end

function witness(g,p)
x={'x','y','vx','vy','temp'};g.input(x);
for k=1:5
    z{k}=['Frame_' x{k}]; %#ok<AGROW>
    g.op('ZeroOrderHold',z{k},x(k),'SampleTime',num2str(p.Ts*p.frame,17));
end
g.output({'positionX','positionY','speedX','speedY','temperature'},z);
end
