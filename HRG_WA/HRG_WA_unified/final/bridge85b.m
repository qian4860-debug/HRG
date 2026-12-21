function bridge85b(g,k,scale)
% 第85B号。信号源隔离在 Transducer，分叉前故障不反馈真实温度给判决器。
T=1/1700;g.input({'az','s3','phase','gain','stimulus_C','pilotOK'});
g.sub('Dynamics',@build85b_bias,k);g.link('Dynamics','az','s3','phase','gain');
g.sub('Clocks',@clocks,T);
g.sub('Transducer',@source,T);g.link('Transducer','stimulus_C');
g.sub('Witness',@witness,T);g.link('Witness','gain');
g.sub('Probe',@bridge86cm,T,true,'freeze86',.65);
g.link('Probe','Transducer/1','Witness/1','Clocks/4');
g.gain('S3_sign','s3',-scale);g.gain('Phase_sign','phase',-1);
g.constant('Unity',1);g.sum('Shift','+-','gain','Unity');g.op('Abs','Excursion',{'Shift'});
g.constant('Limit',.00086);g.op('RelationalOperator','Inside',{'Excursion','Limit'},'Operator','<=');
g.op('Abs','AbsoluteS3',{'s3'});g.constant('Ceiling',.025);
g.op('RelationalOperator','Linear',{'AbsoluteS3','Ceiling'},'Operator','<=');
g.op('DataTypeConversion','Bit',{'pilotOK'},'OutDataTypeStr','boolean');
g.op('Logic','Support',{'Inside','Linear','Bit'},'Operator','AND','Inputs','3');
g.op('DataTypeConversion','Pass',{'Support'},'OutDataTypeStr','boolean');
g.output({'az_rad','stokes','phi_rad','df_mHz','valid','raw_rad','strobe','seq','t0','t1','status',...
    'cm_mHz','cm_valid','cm_t1','count','check_mHz','response_mHz','bias','reason','domain'},...
    {'az','S3_sign','Phase_sign','Clocks/2','Clocks/3','Dynamics/1','Clocks/4','Clocks/5','Clocks/6','Clocks/1',...
    'Clocks/3','Probe/1','Probe/2','Clocks/1','Probe/3','Probe/4','Probe/5','Dynamics/2','Probe/6','Pass'});
end

function source(g,T)
% 独立模拟共模源，温度仅作环境驱动。取前425帧中心处频率，线性温变时等价于箱式均值。
g.input({'Temp_C'});g.constant('Room',25);g.sum('Delta','+-','Temp_C','Room');
g.gain('Resonance','Delta',-170);g.constant('Nominal',200.00011);g.sum('Signal','++','Nominal','Resonance');
lag(g,'First','Signal',212,T);g.delay('Older',T);g.wire('First','Older');
g.sum('Pair','++','First','Older');g.gain('Centroid','Pair',.5);g.output({'observed_mHz'},{'Centroid'});
end

function witness(g,T)
% 导频估计含1帧延迟和1/8低通，直流群延迟合计8帧。用相同采集中心进行交叉判断。
g.input({'GainCV'});g.constant('Unity',1);g.sum('Deviation','+-','GainCV','Unity');
k=thermometer86();g.constant('K1',k(1));prev='K1';
for j=2:numel(k)
    v=num2str(j);g.constant(['K' v],k(j));g.prod(['Term' v],prev,'Deviation');
    g.sum(['Value' v],'++',['Term' v],['K' v]);prev=['Value' v];
end
lag(g,'First',prev,204,T);g.delay('Older',T);g.wire('First','Older');
g.sum('Pair','++','First','Older');g.gain('Centroid','Pair',.5);g.output({'thermal_mHz'},{'Centroid'});
end

function lag(g,n,src,count,T)
g.op('Delay',n,{src},'DelayLength',num2str(count),'InitialCondition','0','SampleTime',num2str(T,17));
end

function clocks(g,T)
g.block('Constant','One','Value','1','SampleTime',num2str(T,17));
for name={'Tick'}
    n=name{1};g.delay(n,T);g.sum(['Inc' n],'++',n,'One');g.wire(['Inc' n],n);
end
g.constant('N',425);g.constant('Offset',212);g.sum('Left','+-','Tick','N');
g.sum('Grid','+-','Tick','Offset');g.op('Math','Remainder',{'Grid','N'},'Operator','mod');
g.constant('First',637);g.constant('Zero',0);
g.op('RelationalOperator','Complete',{'Tick','First'},'Operator','>=');
g.op('RelationalOperator','Aligned',{'Remainder','Zero'},'Operator','==');
g.op('Logic','Header',{'Complete','Aligned'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','Packet',{'Header'},'OutDataTypeStr','double');
g.delay('OldSeq',T);g.sum('Index','++','Packet','OldSeq');g.wire('Index','OldSeq');
g.gain('Phase','Tick',2*pi*1.2*T);
g.op('Trigonometry','Drift',{'Phase'},'Operator','sin');g.gain('Jitter','Drift',.002);
g.constant('Nominal',50);g.sum('Reference','++','Nominal','Jitter');
g.output({'tick','frequency','valid','packet','sequence','left'},{'Tick','Reference','One','Packet','Index','Left'});
end
