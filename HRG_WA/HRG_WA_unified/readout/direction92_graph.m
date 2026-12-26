function direction92_graph(g)
% 标量原生子图，端口及判断顺序与 direction92 对应。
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
rolling('Fast',425);rolling('Slow',340);

g.delay('PrevRun',T);g.sum('Increment','++','PrevRun','One');
g.op('Saturate','Cap',{'Increment'},'LowerLimit','0','UpperLimit','1155');
choose('Run','Cap','Gate','Zero');g.wire('Run','PrevRun');
cmp('HadData','PrevRun','>','Zero');cmp('Stopped','Run','==','Zero');
logic('Drop','AND','HadData','Stopped');g.delay('OldGap',T);
cmp('HadGap','OldGap','>','Zero');logic('Gapped','OR','Drop','HadGap');
g.op('DataTypeConversion','GapNum',{'Gapped'},'OutDataTypeStr','double');g.wire('GapNum','OldGap');
g.constant('Cold',475);g.constant('AfterLoss',1155);
choose('Needed','AfterLoss','Gapped','Cold');cmp('Filled','Run','>=','Needed');

g.op('Signum','Sense',{'SlowMean'});
g.op('Abs','Magnitude',{'SlowMean'});
g.prod('CheckFast','Sense','FastMean');g.prod('CheckRaw','Sense','Slow');
g.sum('Difference','+-','Fast','Slow');g.op('Abs','Spread',{'Difference'});
g.constant('StartMin',.006774163644984639);g.constant('StayMin',.005);
g.constant('FastStart',.002);g.constant('FastStay',-.002);g.constant('MaxDiff',.08485160462989885);
cmp('StartSlow','Magnitude','>','StartMin');cmp('StartFast','CheckFast','>','FastStart');
cmp('StaySlow','Magnitude','>','StayMin');cmp('StayFast','CheckFast','>','FastStay');
g.delay('Previous',T);cmp('Same','Previous','==','Sense');
logic('Enter','AND','StartSlow','StartFast');logic('Stay','AND','StaySlow','StayFast','Same');
logic('Evidence','OR','Enter','Stay');
cmp('Consistent','Spread','<=','MaxDiff');cmp('NoReverse','CheckRaw','>','Zero');
logic('Accept','AND','Filled','Consistent','NoReverse','Evidence');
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
    function rolling(x,w)
        oldTap=[x 'Old'];z=[x 'Accum'];b=[x 'Add'];q=[x 'Sum'];
        g.op('Delay',oldTap,{x},'DelayLength',num2str(w),'InitialCondition','0','SampleTime',num2str(T,17));
        g.delay(z,T);g.sum(b,'++',z,x);g.sum(q,'+-',b,oldTap);g.wire(q,z);g.gain([x 'Mean'],q,1/w);
    end
end
