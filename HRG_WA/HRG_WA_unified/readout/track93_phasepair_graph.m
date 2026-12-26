function track93_phasepair_graph(g,p)
% 事后独立见证。每通道在 6.8/20.4 kHz 同帧观测，局部求解相对极点与额外纯时延。
names={'IA','QA','IA3','QA3','IB','QB','IB3','QB3','T_hat'};
g.input(names);g.constant('Tref',25);g.sum('dT','+-','T_hat','Tref');
g.op('Abs','DTmag',{'dT'});g.constant('Limit',70);
g.op('RelationalOperator','InRange',{'DTmag','Limit'},'Operator','<=');
g.op('DataTypeConversion','TempOK',{'InRange'},'OutDataTypeStr','double');
g.constant('Zero',0);g.op('Switch','UsedT',{'dT','TempOK','Zero'},'Threshold','.5');
for id='AB'
    g.sub(['Estimate' id],@channel,p,id);
    g.link(['Estimate' id],['I' id],['Q' id],['I' id '3'],['Q' id '3'],'UsedT');
end
g.prod('GoodPair','EstimateA/4','EstimateB/4','TempOK');
g.sum('DiffRaw','+-','EstimateA/1','EstimateB/1');
g.sum('OnlyCarrier','+-','EstimateA/3','EstimateB/3');
filters={'Diff','DelayA','DelayB','Single','DetA','DetB'};
src={'DiffRaw','EstimateA/2','EstimateB/2','OnlyCarrier','EstimateA/5','EstimateB/5'};
for j=1:numel(filters)
    g.sub(filters{j},@smooth);
    g.link(filters{j},src{j},'GoodPair');
end
g.constant('Trip',2);
for id='AB'
    g.op('Abs',['Magnitude' id],{['Delay' id]});
    g.op('RelationalOperator',['Over' id],{['Magnitude' id],'Trip'},'Operator','>');
end
g.op('Logic','Alarm',{'OverA','OverB'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','TripFlag',{'Alarm'},'OutDataTypeStr','double');
g.output({'diff_mrad','tauA_ns','tauB_ns','single_mrad','valid','delayAlarm','sensitivityA','sensitivityB'},...
    {'Diff','DelayA','DelayB','Single','GoodPair','TripFlag','DetA','DetB'});
end

function channel(g,p,id)
g.input({'I','Q','I3','Q3','dT'});
f=p.(['fc' id '0']);g.constant('One',1);g.gain('Drift','dT',p.(['tc' id]));
g.sum('R','++','One','Drift');g.constant('Base',2*pi*f/p.fs);
g.op('Product','Exponent',{'Base','R'},'Inputs','*/');
g.gain('Neg','Exponent',-1);g.op('Math','Pole',{'Neg'},'Operator','exp');
g.sub('Fundamental',@tone,p,1);g.link('Fundamental','I','Q','Exponent','Pole');
g.sub('Third',@tone,p,3);g.link('Third','I3','Q3','Exponent','Pole');
g.gain('Triple','Fundamental/1',3);g.gain('TripleK','Fundamental/2',3);
g.sum('Rateless','+-','Third/1','Triple');g.sum('Det','+-','Third/2','TripleK');
g.op('Product','FractionalShift',{'Rateless','Det'},'Inputs','*/');
g.prod('PolePhase','FractionalShift','Fundamental/2');
g.sum('ExtraLag','+-','Fundamental/1','PolePhase');
g.gain('NanoSec','ExtraLag',-1e9/(2*pi*p.f0));
g.gain('Corrected','PolePhase',1e3);g.gain('Uncorrected','Fundamental/1',1e3);
g.prod('Healthy','Fundamental/3','Third/3');
g.output({'phase','lag','single','ok','determinant'},...
    {'Corrected','NanoSec','Uncorrected','Healthy','Det'});
end

function tone(g,p,h)
g.input({'I','Q','a','z'});w=2*pi*h*p.f0/p.fs;
g.constant('One',1);g.gain('C','z',cos(w));g.gain('S','z',sin(w));
g.sum('RealPart','+-','One','C');g.gain('ImagPart','S',-1);
g.op('Trigonometry','BaseAngle',{'ImagPart','RealPart'},'Operator','atan2');
g.constant('Floor',.08);
g.op('RelationalOperator','Enough',{'I','Floor'},'Operator','>');
g.op('DataTypeConversion','Available',{'Enough'},'OutDataTypeStr','double');
g.op('Switch','SafeI',{'I','Available','One'},'Threshold','.5');
g.op('Trigonometry','Measured',{'Q','SafeI'},'Operator','atan2');
g.sum('Delta','+-','Measured','BaseAngle');
g.prod('Numerator','a','S');g.prod('S2','S','S');g.prod('R2','RealPart','RealPart');
g.sum('Magnitude','++','R2','S2');
g.op('Product','Sensitivity',{'Numerator','Magnitude'},'Inputs','*/');
g.output({'error','k','ok'},{'Delta','Sensitivity','Available'});
end

function smooth(g)
g.input({'x','valid'});g.block('UnitDelay','Previous','InitialCondition','0','SampleTime','-1');
g.sum('Error','+-','x','Previous');g.gain('Increment','Error',1/32);
g.sum('Update','++','Previous','Increment');
g.op('Switch','State',{'Update','valid','Previous'},'Threshold','.5');
g.wire('State','Previous');g.output({'y'},{'State'});
end
