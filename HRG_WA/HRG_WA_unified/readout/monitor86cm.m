function monitor86cm(g,T,useWitness,witnessWindow)
% 测量支路不读注入位置或故障时刻。两相反号探针须位于待检锁存之前。
% 诊断优先级为探针不符、独立旁证不符、恢复首包。状态只在采集事件推进。
if nargin<4,witnessWindow=.08;end
assert(isscalar(witnessWindow) && isfinite(witnessWindow) && witnessWindow>0);
g.input({'positive','negative','witness','command','sample'});
g.sum('Total','++','positive','negative');g.gain('Mean','Total',.5);
g.sum('Diff','+-','positive','negative');g.gain('Readback','Diff',.5);
g.sum('Error','+-','Readback','command');g.op('Abs','AbsErr',{'Error'});
g.constant('Tolerance',.0018);g.op('RelationalOperator','Match',{'AbsErr','Tolerance'},'Operator','<=');
g.sum('Independent','+-','Mean','witness');g.op('Abs','AbsWitness',{'Independent'});
g.constant('Window',witnessWindow);g.op('RelationalOperator','Agree',{'AbsWitness','Window'},'Operator','<=');
g.constant('Bypass',double(~useWitness));g.constant('Zero',0);g.constant('One',1);
g.constant('Two',2);g.constant('Three',3);
g.op('RelationalOperator','NoWitness',{'Bypass','One'},'Operator','==');
g.op('Logic','Vote',{'NoWitness','Agree'},'Operator','OR','Inputs','2');
g.op('Logic','Clean',{'Vote','Match'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','GoodNow',{'Clean'},'OutDataTypeStr','double');
g.sum('Reject','+-','One','GoodNow');g.delay('BadLast',T);
g.op('Switch','Latch',{'Reject','sample','BadLast'},'Criteria','u2 ~= 0');g.wire('Latch','BadLast');
g.op('Switch','Recovery',{'Three','BadLast','Zero'},'Criteria','u2 ~= 0');
g.op('Switch','Upstream',{'Recovery','Vote','Two'},'Criteria','u2 ~= 0');
g.op('Switch','Position',{'Upstream','Match','One'},'Criteria','u2 ~= 0');
g.op('Switch','Code',{'Position','sample','Zero'},'Criteria','u2 ~= 0');
g.op('RelationalOperator','Clear',{'Code','Zero'},'Operator','==');
g.op('Switch','Usable',{'One','Clear','Zero'},'Criteria','u2 ~= 0');
g.output({'cm_mHz','valid','reason','pilotError','witnessError'},{'Mean','Usable','Code','Error','Independent'});
end
