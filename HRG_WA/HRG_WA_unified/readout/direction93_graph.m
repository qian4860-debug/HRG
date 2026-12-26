function direction93_graph(g)
% 标量原生子图，端口及判断顺序与 direction93 对应。
T=1/1700;
g.input({'r80','r480','ready','angleValid','blank'});
g.constant('Zero',0);g.constant('One',1);g.constant('MaxRate',1000);
for a={'ready','angleValid','blank'}
    g.op('DataTypeConversion',[a{1} 'Num'],a,'OutDataTypeStr','double');
end
cmp('OKready','readyNum','==','One');cmp('OKangle','angleValidNum','==','One');
cmp('Clear','blankNum','==','Zero');
for a={'r80','r480'}
    k=a{1};g.op('Abs',['Abs' k],{k});cmp(['OK' k],['Abs' k],'<','MaxRate');
end
logic('Gate','AND','OKready','OKangle','Clear','OKr80','OKr480');
choose('Fast','r80','Gate','Zero');choose('Slow','r480','Gate','Zero');


g.delay('PrevRun',T);g.sum('Increment','++','PrevRun','One');
g.op('Saturate','Cap',{'Increment'},'LowerLimit','0','UpperLimit','1155');
choose('Run','Cap','Gate','Zero');g.wire('Run','PrevRun');
cmp('HadData','PrevRun','>','Zero');cmp('Stopped','Run','==','Zero');
logic('Drop','AND','HadData','Stopped');g.delay('OldGap',T);
cmp('HadGap','OldGap','>','Zero');logic('Gapped','OR','Drop','HadGap');
g.op('DataTypeConversion','GapNum',{'Gapped'},'OutDataTypeStr','double');g.wire('GapNum','OldGap');
g.constant('Cold',300);g.constant('AfterLoss',1155);
cmp('ColdReady','Run','>=','Cold');cmp('ColdWindow','Run','<=','Cold');
cmp('AfterGap','Run','>=','AfterLoss');cmp('IsFirst','GapNum','==','Zero');
g.constant('SpikeLevel',.020);cmp('Excess','Absr480','>','SpikeLevel');
logic('SpikeGate','AND','ColdWindow','Excess','Gate');
choose('Spike','One','SpikeGate','Zero');rolling('Spike',230);
cmp('Settled','SpikeMean','==','Zero');logic('ColdOK','AND','IsFirst','ColdReady','Settled');
logic('Filled','OR','ColdOK','AfterGap');
rolling('Slow',170);rolling('Slow',51,'Near');
rolling('Fast',255);rolling('FastMean',255,'Triangle');
g.gain('WeightFast','TriangleMean',.4);g.gain('WeightNear','NearMean',.6);
g.sum('Mixed','++','WeightFast','WeightNear');
g.sum('Gradient','+-','NearMean','SlowMean');g.gain('Lead','Gradient',.5);
g.sum('Forecast','++','Mixed','Lead');
g.op('Delay','Prior',{'SlowMean'},'DelayLength','425','InitialCondition','0','SampleTime',num2str(T,17));
g.op('Signum','Sense',{'NearMean'});g.op('Abs','Magnitude',{'NearMean'});
g.prod('CheckFast','Sense','TriangleMean');g.prod('CheckSlow','Sense','SlowMean');
g.prod('CheckPrior','Sense','Prior');g.prod('CheckForecast','Sense','Forecast');
g.sum('Difference','+-','Fast','Slow');g.op('Abs','Spread',{'Difference'});
g.constant('MaxDifference',.100);cmp('Consistent','Spread','<','MaxDifference');
g.constant('Startup',.006);g.constant('Reverse',-.006);g.constant('TurnTime',680);
g.constant('TurnLevel',.0065);g.constant('NewLevel',.004);g.constant('Floor',.002);
g.constant('HoldLevel',.003);g.constant('NearLevel',.0055);
cmp('Confident','CheckSlow','>','Startup');cmp('SameFast','CheckFast','>','Zero');
logic('Steady','AND','Confident','SameFast');
cmp('TurnReady','Run','>','TurnTime');cmp('Opposite','CheckPrior','<','Reverse');
cmp('FastTurn','CheckFast','>','Startup');cmp('ClearTurn','CheckForecast','>','TurnLevel');
logic('Turn','AND','TurnReady','Opposite','FastTurn','ClearTurn');
logic('Evidence','OR','Steady','Turn');cmp('Sufficient','Magnitude','>','NewLevel');
logic('Start','AND','Sufficient','Evidence');
cmp('Sustain','CheckForecast','>','HoldLevel');cmp('NearStrong','Magnitude','>','NearLevel');
logic('Robust','AND','NearStrong','Steady');logic('Keeping','OR','Sustain','Robust');
cmp('AboveFloor','Magnitude','>','Floor');
g.delay('Previous',T);cmp('Same','Previous','==','Sense');
logic('Decision','OR','Start','Same');
logic('Accept','AND','Filled','Consistent','AboveFloor','Keeping','Decision');
choose('Candidate','Sense','Accept','Zero');g.wire('Candidate','Previous');
cmp('Stable','Candidate','==','Previous');choose('Publish','Candidate','Stable','Zero');
g.op('Abs','ValidBit',{'Publish'});
g.output({'direction','valid','slow_mrad_s'},{'Publish','ValidBit','SlowMean'});

    function choose(name,x,bit,y)
        g.op('Switch',name,{x,bit,y},'Criteria','u2 ~= 0');
    end
    function cmp(name,x,op,y)
        g.op('RelationalOperator',name,{x,y},'Operator',op);
    end
    function logic(name,op,varargin)
        g.op('Logic',name,varargin,'Operator',op,'Inputs',num2str(numel(varargin)));
    end
    function rolling(x,w,y)
        if nargin<3,y=x;end
        oldTap=[y 'Old'];z=[y 'Accum'];b=[y 'Add'];q=[y 'Sum'];
        g.op('Delay',oldTap,{x},'DelayLength',num2str(w),'InitialCondition','0','SampleTime',num2str(T,17));
        g.delay(z,T);g.sum(b,'++',z,x);g.sum(q,'+-',b,oldTap);g.wire(q,z);g.gain([y 'Mean'],q,1/w);
    end
end
