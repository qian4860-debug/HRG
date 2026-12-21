function qualify85b(s)
% 仅修改原活动度的计分输入。若同端点的主动探针持续通过，且两段相邻差近似一致，
% 允许每包不超过4 mHz的稳定斜率。所有失锁、错位、超范围、回读和计数错误仍优先拒绝。
g=plant83Graph(s);
g.sum('PriorSlope','+-','prevFreq','twoBack');g.sum('Curvature','+-','difference','PriorSlope');
g.op('Abs','Deviation',{'Curvature'});g.constant('MaxSlope',4);
g.op('RelationalOperator','Ramp',{'Deviation','quietLimit'},'Operator','<=');
g.op('RelationalOperator','Limited',{'absDelta','MaxSlope'},'Operator','<=');
g.op('Logic','Explained',{'Ramp','Limited','history2','active','pilot','matches'},'Operator','AND','Inputs','6');
g.op('Logic','Unexplained',{'Explained'},'Operator','NOT');
g.op('Logic','CountLarge',{'Unexplained','largeDelta'},'Operator','AND','Inputs','2');
delete_line(s,'largeDelta/1','increment/2');g.wire('CountLarge','increment',2);g.finish();
end
