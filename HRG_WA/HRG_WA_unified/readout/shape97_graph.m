function shape97_graph(g,stepExpr)
% #97 双速热限率执行器纯标量原生子图（Q16 摄氏度，带内部饱和与峰值遥测）。
% stepExpr 可为数值或 ModelWorkspace 变量名（如 'a97apStep' 或 'a97eqStep'）。
if nargin<2,stepExpr='32768';end
if isnumeric(stepExpr),stepExpr=num2str(stepExpr,17);end
dt=1/1700;
g.input({'target','valid'});
g.constant('zero',0);
g.constant('one',1);
g.constant('room',25);
g.constant('maxAge',425);
g.constant('loC',-66);
g.constant('hiC',61);
g.constant('lo24',-8388608);
g.constant('hi24',8388607);
g.block('Constant','StepPos','Value',stepExpr);
g.gain('StepNeg','StepPos',-1);

g.delay('AgeZ',dt);
g.delay('PrevQ16',dt);
g.sum('AddAge','++','AgeZ','one');
g.op('Saturate','LimitAge',{'AddAge'},'LowerLimit','0','UpperLimit','426');
g.op('Switch','Age',{'zero','valid','LimitAge'},'Threshold','0.5');
g.wire('Age','AgeZ');

g.op('RelationalOperator','Recent',{'Age','maxAge'},'Operator','<=');
g.op('Switch','Held',{'PrevQ16','Recent','zero'},'Criteria','u2 ~= 0');

g.sum('Offset','+-','target','room');
g.op('RelationalOperator','UnderC',{'Offset','loC'},'Operator','<');
g.op('RelationalOperator','OverC',{'Offset','hiC'},'Operator','>');
g.op('Logic','OutRangeC',{'UnderC','OverC'},'Operator','OR','Inputs','2');
g.constant('half',0.5);
g.op('RelationalOperator','ValidB',{'valid','half'},'Operator','>=');
g.op('Logic','ClipC',{'ValidB','OutRangeC'},'Operator','AND','Inputs','2');

g.op('Saturate','Safe',{'Offset'},'LowerLimit','-66','UpperLimit','61');
g.gain('Scale','Safe',65536);
g.op('Rounding','Nearest',{'Scale'},'Operator','round');
g.op('Switch','Next',{'Nearest','valid','Held'},'Threshold','0.5');

g.sum('Delta','+-','Next','PrevQ16');
% 动态限幅：min(StepPos, max(StepNeg, Delta))，支持 ModelWorkspace 运行时切换步长
g.op('MinMax','LowCap',{'Delta','StepNeg'},'Function','max','Inputs','2');
g.op('MinMax','Slew',{'LowCap','StepPos'},'Function','min','Inputs','2');
g.sum('RawQ16','++','PrevQ16','Slew');

g.op('RelationalOperator','Under24',{'RawQ16','lo24'},'Operator','<');
g.op('RelationalOperator','Over24',{'RawQ16','hi24'},'Operator','>');
g.op('Logic','SatAny',{'ClipC','Under24','Over24'},'Operator','OR','Inputs','3');
g.op('DataTypeConversion','SatFlag',{'SatAny'},'OutDataTypeStr','double');

g.op('Saturate','Q16',{'RawQ16'},'LowerLimit','-8388608','UpperLimit','8388607');
g.wire('Q16','PrevQ16');
g.op('Abs','PeakWord',{'Q16'});

g.gain('Degrees','Q16',1/65536);
g.sum('Temp','++','room','Degrees');
g.output({'degC','code','age','satFlag','peakWord'},{'Temp','Q16','Age','SatFlag','PeakWord'});
end
