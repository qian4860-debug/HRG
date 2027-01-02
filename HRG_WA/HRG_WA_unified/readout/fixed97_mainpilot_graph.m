function fixed97_mainpilot_graph(g,p)
% #97 偶次防互调双音 (6,12) + 单击大阶跃双阈值自适应极点反演纯标量原生子图。
% 10 路标量输出：前 8 路与 #95/#96 完全同序同量纲，端口 9=帧内饱和计数，端口 10=寄存器最大绝对字。
w0=2*pi*p.f0/p.fs;
g.input({'IA1','QA1','IA2','QA2','IB1','QB1','IB2','QB2','T_hat','enabled'});
g.constant('Tref',25);
g.constant('Zero',0);
g.constant('Half',0.5);
g.constant('LimT',70);

g.sum('dT','+-','T_hat','Tref');
g.op('Abs','AbsDT',{'dT'});
g.op('RelationalOperator','TempOKb',{'AbsDT','LimT'},'Operator','<=');
g.op('DataTypeConversion','TempOK',{'TempOKb'},'OutDataTypeStr','double');
g.op('Switch','dTuse',{'dT','TempOK','Zero'},'Threshold','0.5');

g.op('RelationalOperator','RdyB',{'enabled','Half'},'Operator','>=');
g.op('DataTypeConversion','Rdy',{'RdyB'},'OutDataTypeStr','double');

for id='AB'
    g.sub(['Solve' id],@solve97_ch_graph,p,id);
    g.link(['Solve' id],['I' id '1'],['Q' id '1'],['I' id '2'],['Q' id '2'],'dTuse');
end

g.prod('Valid','Rdy','TempOK','SolveA/3','SolveB/3');

for id='AB'
    g.sub(['Track' id],@adaptive97_track_graph,p,id,w0);
    g.link(['Track' id],['Solve' id '/1'],'Valid','Rdy');
    g.sub(['SmoothTau' id],@smooth97_tau_graph);
    g.link(['SmoothTau' id],['Solve' id '/2'],'Valid','Rdy');
end

g.sum('DiffRad','+-','TrackA/2','TrackB/2');
o=fixed95_math(g);
rawDiff=o.shift(o.mul(1000,'DiffRad'),8);
g.constant('Lo24',-2^23); g.constant('Hi24',2^23-1);
g.op('RelationalOperator','UDiff',{rawDiff,'Lo24'},'Operator','<');
g.op('RelationalOperator','ODiff',{rawDiff,'Hi24'},'Operator','>');
g.op('Logic','SDiffb',{'UDiff','ODiff'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','SDiff',{'SDiffb'},'OutDataTypeStr','double');
q=o.i24(rawDiff);
g.op('Abs','PkDiff',{q});
g.gain('DiffMrad',q,2^-16);

g.constant('TauTrip',2.0);
g.op('Abs','AbsTauA',{'SmoothTauA/1'});
g.op('Abs','AbsTauB',{'SmoothTauB/1'});
g.op('RelationalOperator','OverA',{'AbsTauA','TauTrip'},'Operator','>');
g.op('RelationalOperator','OverB',{'AbsTauB','TauTrip'},'Operator','>');
g.op('Logic','AlarmB',{'OverA','OverB'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','DelayAlarm',{'AlarmB'},'OutDataTypeStr','double');

g.op('RelationalOperator','FastAb',{'TrackA/3','Half'},'Operator','>');
g.op('RelationalOperator','FastBb',{'TrackB/3','Half'},'Operator','>');
g.op('Logic','FastB',{'FastAb','FastBb'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','FastMode',{'FastB'},'OutDataTypeStr','double');

g.sum('SatTotal','+++','SolveA/4','SolveB/4','SDiff');
g.op('MinMax','PeakWord',{'SolveA/5','SolveB/5','TrackA/4','TrackB/4','SmoothTauA/2','SmoothTauB/2','PkDiff'},...
    'Function','max','Inputs','7');

g.output({'fcA','fcB','diff_mrad','tauA_ns','tauB_ns','valid','delayAlarm','fastMode','satCount','peakWord'},...
    {'TrackA/1','TrackB/1','DiffMrad','SmoothTauA/1','SmoothTauB/1','Valid','DelayAlarm','FastMode','SatTotal','PeakWord'});
end

function solve97_ch_graph(g,p,id)
g.input({'I1','Q1','I2','Q2','dT'});
[df,tau,ok,sat,pk]=fixed97_main_channel(fixed95_math(g),p,id,'I1','Q1','I2','Q2','dT');
g.output({'dfQ11','delayQ11','accepted','sat','peak'},{df,tau,ok,sat,pk});
end

function adaptive97_track_graph(g,p,id,w0)
fc0=p.(['fc' id '0']);
thrMed=floor(0.00035*fc0*2^11);
thrBig=floor(0.00055*fc0*2^11);

g.input({'x','valid','rdy'});
g.constant('Fc0',0);
g.constant('Zero',0);
g.constant('One',1);
g.constant('Two',2);
g.constant('Four',4);
g.constant('Eight',8);
g.constant('Ten',10);
g.constant('ThrMedP',thrMed);
g.constant('ThrMedN',-thrMed);
g.constant('ThrBig',thrBig);
g.constant('AlphaSlow',1/32);
g.constant('AlphaFast',0.5);
g.constant('AlphaJump',0.875);

g.block('UnitDelay','StateS','InitialCondition','0','SampleTime','-1');
g.block('UnitDelay','PosHit','InitialCondition','0','SampleTime','-1');
g.block('UnitDelay','NegHit','InitialCondition','0','SampleTime','-1');
g.block('UnitDelay','FastRem','InitialCondition','0','SampleTime','-1');

g.sum('Err','+-','x','StateS');
g.op('Abs','AbsErr',{'Err'});
g.op('RelationalOperator','IsBig',{'AbsErr','ThrBig'},'Operator','>');
g.op('RelationalOperator','IsPos',{'Err','ThrMedP'},'Operator','>');
g.op('RelationalOperator','IsNeg',{'Err','ThrMedN'},'Operator','<');

g.sum('PosPlus','++','PosHit','One');
g.op('MinMax','PosCap',{'PosPlus','Four'},'Function','min','Inputs','2');
g.op('Switch','PosAct',{'PosCap','IsPos','Zero'},'Criteria','u2 ~= 0');

g.sum('NegPlus','++','NegHit','One');
g.op('MinMax','NegCap',{'NegPlus','Four'},'Function','min','Inputs','2');
g.op('Switch','NegAct',{'NegCap','IsNeg','Zero'},'Criteria','u2 ~= 0');

g.op('RelationalOperator','HitPos2',{'PosAct','Two'},'Operator','>=');
g.op('RelationalOperator','HitNeg2',{'NegAct','Two'},'Operator','>=');
g.op('Logic','Trig2',{'HitPos2','HitNeg2'},'Operator','OR','Inputs','2');

g.sum('FastMinus','+-','FastRem','One');
g.op('MinMax','FastDec',{'FastMinus','Zero'},'Function','max','Inputs','2');
g.op('Switch','FastTrig2',{'Ten','Trig2','FastDec'},'Criteria','u2 ~= 0');
g.op('Switch','FastAct',{'Eight','IsBig','FastTrig2'},'Criteria','u2 ~= 0');

g.op('RelationalOperator','UseFast',{'FastAct','Zero'},'Operator','>');
g.op('Switch','AlphaBase',{'AlphaFast','UseFast','AlphaSlow'},'Criteria','u2 ~= 0');
g.op('Switch','Alpha',{'AlphaJump','IsBig','AlphaBase'},'Criteria','u2 ~= 0');

g.prod('StepS','Alpha','Err');
g.sum('RawAct','++','StateS','StepS');
g.op('Rounding','SAct',{'RawAct'},'Operator','round');

g.op('Switch','SVal',{'SAct','valid','StateS'},'Threshold','0.5');
g.op('Switch','PosVal',{'PosAct','valid','PosHit'},'Threshold','0.5');
g.op('Switch','NegVal',{'NegAct','valid','NegHit'},'Threshold','0.5');
g.op('Switch','FastVal',{'FastAct','valid','FastRem'},'Threshold','0.5');

g.op('Switch','SOut',{'SVal','rdy','Fc0'},'Threshold','0.5');
g.op('Switch','PosOut',{'PosVal','rdy','Zero'},'Threshold','0.5');
g.op('Switch','NegOut',{'NegVal','rdy','Zero'},'Threshold','0.5');
g.op('Switch','FastOut',{'FastVal','rdy','Zero'},'Threshold','0.5');

g.wire('SOut','StateS');
g.wire('PosOut','PosHit');
g.wire('NegOut','NegHit');
g.wire('FastOut','FastRem');

o=fixed95_math(g);
[~,coeff]=fixed95_poly(2*pi*fc0/p.fs,w0);
dx=o.div(o.mul('SOut',2^19),round(fc0*2^8));
phi=o.shift(o.mul(fixed95_horner(o,dx,round(coeff*2^24)),dx),22);
fc=o.add(round(fc0*256),o.shift('SOut',3));
g.gain('OutputHz',fc,2^-8);
g.op('RelationalOperator','FastFlagB',{'FastOut','Zero'},'Operator','>');
g.op('DataTypeConversion','FastFlag',{'FastFlagB'},'OutDataTypeStr','double');
g.op('Abs','PeakS',{'SOut'});

g.output({'s','phi','fastFlag','peakS'},{'OutputHz',phi,'FastFlag','PeakS'});
end

function smooth97_tau_graph(g)
g.input({'x','valid','rdy'});
g.constant('Zero',0);
g.block('UnitDelay','Prev','InitialCondition','0','SampleTime','-1');
g.sum('Err','+-','x','Prev');
g.gain('Inc','Err',1/32);
g.sum('RawUpd','++','Prev','Inc');
g.op('Rounding','Upd',{'RawUpd'},'Operator','round');
g.op('Switch','Val',{'Upd','valid','Prev'},'Threshold','0.5');
g.op('Switch','Out',{'Val','rdy','Zero'},'Threshold','0.5');
g.wire('Out','Prev');
g.gain('DelayNS','Out',2^-9);
g.op('Abs','PeakTau',{'Out'});
g.output({'y','peakTau'},{'DelayNS','PeakTau'});
end
