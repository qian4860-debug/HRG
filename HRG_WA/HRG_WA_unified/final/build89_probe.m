function build89_probe()
% 第89号独立台架，固定 25°C skew 被测件。命令、已知电流、时基及噪声均为独立标量口。
% 图内完成接收、整帧复投影、双 DEF12 及独立电压回读。跨频拟合由 probe89_fit 离线完成。
a=afeConvPara();c=probe89_config("skew",25);m='WA89_Probe';
assert(~bdIsLoaded(m),'请先保存并关闭 %s',m);
new_system(m);shut=onCleanup(@()close_system(m,0));
set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(a.Ts,17),...
    'StopTime',num2str((a.frame-1)*a.Ts,17),'SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
    'SaveOutput','on','OutputSaveName','yout','SaveTime','off');
g=plant83Graph(m);
g.input({'current_A','phase_rad','noiseA_V','noiseB_V','command_V','meterA_V','meterB_V'});
g.sub('FrameClock',@frameClock,a);
for j=1:2
    id=char('A'+j-1);rx=['Rx' id];tx=['Tx' id];
    g.sub(rx,@receiver,a,c.f(j),c.g(j),c.delay(j));
    g.link(rx,'current_A',['noise' id '_V'],'phase_rad','FrameClock/1');
    g.sub(tx,@transmitter,a,c.tx(j));
    g.link(tx,'command_V','FrameClock/2',['meter' id '_V']);
end
g.output({'cvA_V','adcA_V','clipA','IA_V','QA_V','cvB_V','adcB_V','clipB','IB_V','QB_V',...
    'driveA_V','meterOutA_V','overA','driveB_V','meterOutB_V','overB'},...
    {'RxA/1','RxA/2','RxA/3','RxA/4','RxA/5','RxB/1','RxB/2','RxB/3','RxB/4','RxB/5',...
    'TxA/1','TxA/2','TxA/3','TxB/1','TxB/2','TxB/3'});
ports=find_system(m,'SearchDepth',1,'BlockType','Inport');
for k=1:numel(ports)
    set_param(ports{k},'SampleTime',num2str(a.Ts,17),'Interpolate','off');
end
g.finish();set_param(m,'SimulationCommand','update');
save_system(m,fullfile(fileparts(mfilename('fullpath')),[m '.slx']));
end

function frameClock(g,a)
g.delay('Tick',a.Ts);g.constant('Length',a.frame);g.constant('One',1);
g.sum('Next','++','Tick','One');
g.op('Math','Wrap',{'Next','Length'},'Operator','mod');g.wire('Wrap','Tick');
g.constant('Start',0);g.constant('DriveEnd',a.driveEnd);
g.op('RelationalOperator','InFrame',{'Tick','Start'},'Operator','>');
g.op('RelationalOperator','On',{'Tick','DriveEnd'},'Operator','<');
g.op('DataTypeConversion','Keep',{'InFrame'},'OutDataTypeStr','double');
g.op('DataTypeConversion','Enable',{'On'},'OutDataTypeStr','double');
g.output({'continueFrame','driveGate'},{'Keep','Enable'});
end

function receiver(g,a,f,gain,d)
g.input({'input_A','error_V','theta_rad','keep'});
g.sub('Piezo_CV_AFE',@cv,a,f,gain);g.link('Piezo_CV_AFE','input_A');
a.latency=d;g.sub('ADC16',@converter,a);g.link('ADC16','Piezo_CV_AFE','error_V');
g.sub('LockIn',@lockin,a);g.link('LockIn','ADC16/1','theta_rad','keep');
g.output({'cv_V','sample_V','clip','inPhase_V','quadrature_V'},...
    {'Piezo_CV_AFE','ADC16/1','ADC16/2','LockIn/1','LockIn/2'});
end

function cv(g,a,f,gain)
g.input({'current_A'});pole=exp(-2*pi*f/a.fs);
g.gain('Charge','current_A',1-pole);g.gain('Nominal','Charge',a.Rcv);
g.gain('Scale','Nominal',gain);g.delay('State',a.Ts);g.gain('Decay','State',pole);
g.sum('Voltage','++','Scale','Decay');g.wire('Voltage','State');
g.op('Saturate','Rail',{'Voltage'},'LowerLimit',num2str(-a.rail),'UpperLimit',num2str(a.rail));
g.output({'signal_V'},{'Rail'});
end

function lockin(g,a)
% 全帧，当前帧尾读数。相量采用 cos+j*(-sin) 的相关定义。
g.input({'sample_V','theta_rad','keep'});
g.op('Trigonometry','Iref',{'theta_rad'},'Operator','cos');
g.op('Trigonometry','Qref',{'theta_rad'},'Operator','sin');
for id='IQ'
    g.prod([id 'mix'],'sample_V',[id 'ref']);
    g.delay([id 'old'],a.Ts);g.prod([id 'past'],[id 'old'],'keep');
    g.sum([id 'sum'],'++',[id 'past'],[id 'mix']);g.wire([id 'sum'],[id 'old']);
    g.gain([id 'value'],[id 'sum'],(1-2*(id=='Q'))*2/a.frame);
end
g.output({'inPhase_V','quadrature_V'},{'Ivalue','Qvalue'});
end

function transmitter(g,a,gain)
g.input({'command_V','gate','noise_V'});
g.sub('FastDAC_DEF12',@dac85d_gated_graph);g.link('FastDAC_DEF12','command_V','gate');
g.gain('PhysicalGain','FastDAC_DEF12',gain);
a.latency=0;g.sub('ReferenceMeter16',@converter,a);g.link('ReferenceMeter16','PhysicalGain','noise_V');
g.output({'voltage_V','meter_V','clip'},{'PhysicalGain','ReferenceMeter16/1','ReferenceMeter16/2'});
end

function converter(g,a)
afe83_core(g.s,'Carrier_ADC16',a);
end
