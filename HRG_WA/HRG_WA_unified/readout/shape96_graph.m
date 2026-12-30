function shape96_graph(g)
% 只作用于温度相关系数。资格信号只读。Q16 摄氏度，步长上限 1/16 度。
g.input({'target','valid'});dt=1/1700;
g.constant('zero',0);g.constant('one',1);g.constant('room',25);g.constant('maxAge',425);
g.delay('AgeZ',dt);g.delay('PrevQ16',dt);
g.sum('AddAge','++','AgeZ','one');g.op('Saturate','LimitAge',{'AddAge'},'LowerLimit','0','UpperLimit','426');
g.op('Switch','Age',{'zero','valid','LimitAge'},'Threshold','.5');g.wire('Age','AgeZ');
g.op('RelationalOperator','Recent',{'Age','maxAge'},'Operator','<=');
g.op('Switch','Held',{'PrevQ16','Recent','zero'},'Criteria','u2 ~= 0');
g.sum('Offset','+-','target','room');
g.op('Saturate','Safe',{'Offset'},'LowerLimit','-66','UpperLimit','61');
g.gain('Scale','Safe',65536);g.op('Rounding','Nearest',{'Scale'},'Operator','round');
g.op('Switch','Next',{'Nearest','valid','Held'},'Threshold','.5');
g.sum('Delta','+-','Next','PrevQ16');
g.op('Saturate','Slew',{'Delta'},'LowerLimit','-4096','UpperLimit','4096');
g.sum('Q16','++','PrevQ16','Slew');g.wire('Q16','PrevQ16');
g.gain('Degrees','Q16',1/65536);g.sum('Temp','++','room','Degrees');
g.output({'degC','code','age'},{'Temp','Q16','Age'});
end
