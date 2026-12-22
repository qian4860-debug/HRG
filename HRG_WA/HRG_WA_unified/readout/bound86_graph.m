function bound86_graph(g,T)
% 相邻报文的独立旁证。接受端在每个已接收包上更新状态，坏包截断配对。
g.input({'cm_mHz','witness_mHz','valid','accepted','ref_t1','witnessDeltaBudget_mHz'});
g.constant('Zero',0);g.constant('One',1);g.constant('Two',2);g.constant('Three',3);
g.constant('Unbounded',-1);g.constant('Period',425);g.constant('Range',900);
g.constant('BudgetMax',1800);g.constant('ClockMax',2^52);
cmp=@(nm,a,op,b)g.op('RelationalOperator',nm,{a,b},'Operator',op);
sel=@(nm,yes,test,no)g.op('Switch',nm,{yes,test,no},'Criteria','u2 ~= 0');
allOf=@(nm,list)g.op('Logic',nm,list,'Operator','AND','Inputs',num2str(numel(list)));
cmp('Packet','accepted','==','One');cmp('Healthy','valid','==','One');
g.op('Abs','MagCm',{'cm_mHz'});g.op('Abs','MagW',{'witness_mHz'});
cmp('BoundedCm','MagCm','<=','Range');cmp('BoundedW','MagW','<=','Range');
cmp('BudgetSigned','witnessDeltaBudget_mHz','>=','Zero');
cmp('BudgetOK','witnessDeltaBudget_mHz','<=','BudgetMax');
cmp('ClockStart','ref_t1','>=','Zero');cmp('ClockEnd','ref_t1','<=','ClockMax');
allOf('Quality',{'Healthy','BoundedCm','BoundedW','BudgetSigned','BudgetOK','ClockStart','ClockEnd'});
sel('ValidNow','One','Quality','Zero');
g.sum('Difference','+-','cm_mHz','witness_mHz');
from={'ref_t1','Difference','ValidNow'};to={'Time','Residual','Quality'};
for j=1:3
    old=g.delay(['Last' to{j}],T);
    g.wire(sel(['Accept' to{j}],from{j},'Packet',old),old);
end
g.sum('Stride','+-','ref_t1','LastTime');cmp('Adjacent','Stride','==','Period');
cmp('LastOK','LastQuality','==','One');
allOf('UsablePair',{'Packet','Quality','Adjacent','LastOK'});
g.sum('Delta','+-','Difference','LastResidual');g.op('Abs','Disagreement',{'Delta'});
g.sum('Upper','++','Disagreement','witnessDeltaBudget_mHz');
sel('Certified','Upper','UsablePair','Unbounded');sel('Publish','One','UsablePair','Zero');
sel('Evidence','Disagreement','UsablePair','Zero');
sel('WaitOrBad','Two','Quality','One');sel('Cause','Three','UsablePair','WaitOrBad');
sel('OnPacket','Cause','Packet','Zero');
g.output({'U_mHz','usable','residual_mHz','reason'},{'Certified','Publish','Evidence','OnPacket'});
end
