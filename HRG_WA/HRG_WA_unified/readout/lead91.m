function lead91(g)
% 只外推可用的热观测值。170 帧差商乘 0.100 s 等于两端差，省去乘除。
% 双 170 帧滑窗直流群延时 169 帧，后级系数寄存再延 1 帧。
N=170;dt=1/1700;
g.input({'temp','valid'});
g.block('Constant','Enable','Value','v91_lead');
g.constant('Half',0.5);g.constant('One',1);g.constant('Zero',0);g.constant('Need',N+1);
g.op('RelationalOperator','Good',{'valid','Half'},'Operator','>=');
g.delay('PreviousRun',dt);
g.sum('Increment','++','PreviousRun','One');
g.op('Saturate','Count',{'Increment'},'LowerLimit','0','UpperLimit',num2str(N+1));
g.op('Switch','Run',{'Count','Good','Zero'},'Criteria','u2 ~= 0');
g.wire('Run','PreviousRun');
g.op('RelationalOperator','Ready',{'Run','Need'},'Operator','>=');
g.op('RelationalOperator','Requested',{'Enable','Half'},'Operator','>=');
g.op('Logic','Use',{'Ready','Requested'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','Flag',{'Use'},'OutDataTypeStr','double');

g.op('Delay','Past',{'temp'},'DelayLength',num2str(N),'InitialCondition','0','SampleTime',num2str(dt,17));
g.sum('Change','+-','temp','Past');
% ±25 °C/s 对应 0.100 s 内 ±2.5 °C。量程沿用 thermo90 的 [-41,86] °C 有效区。
g.op('Saturate','RateBound',{'Change'},'LowerLimit','-2.5','UpperLimit','2.5');
g.sum('Ahead','++','temp','RateBound');
g.op('Saturate','TempBound',{'Ahead'},'LowerLimit','-41','UpperLimit','86');
g.op('Switch','Choose',{'TempBound','Use','temp'},'Criteria','u2 ~= 0');
g.output({'T_use','active'},{'Choose','Flag'});
end
