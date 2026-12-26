function track93_phase_graph(g,p)
% 两路量化见证 I/Q -> 等效极点 -> 折回 25℃ -> 低通状态。
% 只用标称标定，不读实际极点、真实温度、运动输入或机械角。
g.input({'iA','qA','iB','qB','T_hat','enabled'});
g.constant('Tref',25);g.sum('dT','+-','T_hat','Tref');
g.op('Abs','TemperatureMagnitude',{'dT'});
cmp(g,'TempOK','TemperatureMagnitude','<=',70);
cmp(g,'Ready','enabled','==',1);
for id='AB'
    g.sub(['Probe' id],@probe,p,id);
    g.link(['Probe' id],['i' id],['q' id],'dT');
end
g.prod('Paired','Ready','TempOK','ProbeA/2','ProbeB/2');
for id='AB'
    g.sub(['State' id],@track,p,id);
    g.link(['State' id],['Probe' id '/1'],'Paired','Ready');
end
g.sum('Differential','+-','StateA/2','StateB/2');
g.output({'fcA','fcB','diff_mrad','valid'},{'StateA/1','StateB/1','Differential','Paired'});
end

function probe(g,p,id)
g.input({'I','Q','dT'});
f=p.(['fc' id '0']);tc=p.(['tc' id]);w=2*pi*p.f0/p.fs;
cmp(g,'Ilo','I','>=',.34);cmp(g,'Ihi','I','<=',.86);
cmp(g,'Qlo','Q','>=',-.35);cmp(g,'Qhi','Q','<=',-.08);
g.prod('Range','Ilo','Ihi','Qlo','Qhi');
g.constant('SafeI',.6);g.constant('SafeQ',-.2);
g.op('Switch','UseI',{'I','Range','SafeI'},'Threshold','.5');
g.op('Switch','UseQ',{'Q','Range','SafeQ'},'Threshold','.5');
g.op('Product','Ratio',{'UseI','UseQ'},'Inputs','*/');
g.gain('SinTerm','Ratio',-sin(w));g.constant('CosTerm',cos(w));
g.sum('ReciprocalPole','++','CosTerm','SinTerm');
g.op('Math','LogPole',{'ReciprocalPole'},'Operator','log');
g.gain('Hz','LogPole',p.fs/(2*pi));g.constant('One',1);
g.gain('Drift','dT',tc);g.sum('ThermalFactor','++','One','Drift');
g.prod('At25','Hz','ThermalFactor');
cmp(g,'Above','At25','>=',.995*f);cmp(g,'Below','At25','<=',1.005*f);
g.prod('Good','Range','Above','Below');
g.output({'f25','pass'},{'At25','Good'});
end

function track(g,p,id)
g.input({'measured','valid','ready'});
f=p.(['fc' id '0']);w=2*pi*p.f0/p.fs;z=exp(-2*pi*f/p.fs);
g.constant('Nominal',f);
g.block('UnitDelay','Previous','InitialCondition',num2str(f,17),'SampleTime','-1');
g.sum('Error','+-','measured','Previous');g.gain('Increment','Error',1/32);
g.sum('Update','++','Previous','Increment');
g.op('Switch','Accepted',{'Update','valid','Previous'},'Threshold','.5');
g.op('Switch','Usable',{'Accepted','ready','Nominal'},'Threshold','.5');
g.wire('Usable','Previous');
g.gain('Exponent','Usable',-2*pi/p.fs);
g.op('Math','Pole',{'Exponent'},'Operator','exp');
g.gain('Im','Pole',-sin(w));g.gain('RePart','Pole',cos(w));
g.constant('One',1);g.sum('Re','+-','One','RePart');
g.op('Trigonometry','Phase',{'Im','Re'},'Operator','atan2');
g.constant('Phi0',atan2(-z*sin(w),1-z*cos(w)));
g.sum('Residual','+-','Phase','Phi0');g.gain('MilliRad','Residual',1000);
g.output({'baseHz','phase_mrad'},{'Usable','MilliRad'});
end

function cmp(g,n,x,op,v)
g.constant(['k' n],v);
g.op('RelationalOperator',['test' n],{x,['k' n]},'Operator',op);
g.op('DataTypeConversion',n,{['test' n]},'OutDataTypeStr','double');
end
