function bound86b_graph(g,T)
% 第86B号三源正交动态可信上界原生标量子图（与 bound86b.m 逐帧零差）。
% 10 标量入 -> 6 标量出(U_mHz, usable, residual_mHz, reason, jointTri, w3Confirmed)。
g.input({'cm_mHz','witness_mHz','valid','accepted','ref_t1','witnessDeltaBudget_mHz',...
    'w3_mHz','w3_valid','w3_t1','w3_budget_mHz'});
g.constant('Zero',0);g.constant('One',1);g.constant('Two',2);g.constant('Three',3);g.constant('Five',5);
g.constant('Unbounded',-1);g.constant('Period',425);g.constant('Range',900);
g.constant('BudgetMax',1800);g.constant('ClockMax',2^52);g.constant('TriMargin',0.05);
cmp=@(nm,a,op,b)g.op('RelationalOperator',nm,{a,b},'Operator',op);
sel=@(nm,yes,test,no)g.op('Switch',nm,{yes,test,no},'Criteria','u2 ~= 0');
allOf=@(nm,list)g.op('Logic',nm,list,'Operator','AND','Inputs',num2str(numel(list)));

cmp('Packet','accepted','==','One');cmp('Healthy','valid','==','One');
g.op('Abs','MagCm',{'cm_mHz'});g.op('Abs','MagW',{'witness_mHz'});g.op('Abs','MagW3',{'w3_mHz'});
cmp('BoundedCm','MagCm','<=','Range');cmp('BoundedW','MagW','<=','Range');cmp('BoundedW3','MagW3','<=','Range');
cmp('BudgetSigned','witnessDeltaBudget_mHz','>=','Zero');
cmp('BudgetOK','witnessDeltaBudget_mHz','<=','BudgetMax');
cmp('ClockStart','ref_t1','>=','Zero');cmp('ClockEnd','ref_t1','<=','ClockMax');
allOf('Quality',{'Healthy','BoundedCm','BoundedW','BudgetSigned','BudgetOK','ClockStart','ClockEnd'});

cmp('W3Live','w3_valid','==','One');cmp('W3Sync','w3_t1','==','ref_t1');
cmp('W3BudLo','w3_budget_mHz','>=','Zero');cmp('W3BudHi','w3_budget_mHz','<=','BudgetMax');
allOf('W3Good',{'Quality','W3Live','W3Sync','BoundedW3','W3BudLo','W3BudHi'});

sel('ValidNow','One','Quality','Zero');
sel('W3ValidNow','One','W3Good','Zero');
g.sum('Diff12','+-','cm_mHz','witness_mHz');
g.sum('Diff13','+-','cm_mHz','w3_mHz');
g.sum('Diff23','+-','witness_mHz','w3_mHz');

from={'ref_t1','Diff12','ValidNow','Diff13','Diff23','W3ValidNow'};
to={'Time','Res12','Qual','Res13','Res23','W3Qual'};
for j=1:6
    old=g.delay(['Last' to{j}],T);
    g.wire(sel(['Accept' to{j}],from{j},'Packet',old),old);
end

g.sum('Stride','+-','ref_t1','LastTime');cmp('Adjacent','Stride','==','Period');
cmp('LastOK','LastQual','==','One');cmp('LastW3OK','LastW3Qual','==','One');
allOf('BasePair',{'Packet','Quality','Adjacent','LastOK'});
allOf('TriPair',{'BasePair','W3Good','LastW3OK'});

g.sum('D12','+-','Diff12','LastRes12');g.op('Abs','Abs12',{'D12'});
g.sum('D13','+-','Diff13','LastRes13');g.op('Abs','Abs13',{'D13'});
g.sum('D23','+-','Diff23','LastRes23');g.op('Abs','Abs23',{'D23'});
g.sum('SumBud','+++','witnessDeltaBudget_mHz','w3_budget_mHz','TriMargin');
cmp('Bad13','Abs13','>','SumBud');cmp('Bad23','Abs23','>','SumBud');
allOf('JointTri',{'TriPair','Bad13','Bad23'});
g.op('Logic','NotJoint',{'JointTri'},'Operator','NOT');
allOf('UsablePair',{'BasePair','NotJoint'});
allOf('W3Confirmed',{'TriPair','NotJoint'});

g.sum('Upper','++','Abs12','witnessDeltaBudget_mHz');
sel('Certified','Upper','UsablePair','Unbounded');
sel('Publish','One','UsablePair','Zero');
sel('Evidence','Abs12','BasePair','Zero');
sel('WaitOrBad','Two','Quality','One');
sel('TriOrWait','Five','JointTri','WaitOrBad');
sel('Cause','Three','UsablePair','TriOrWait');
sel('OnPacket','Cause','Packet','Zero');
sel('JointNum','One','JointTri','Zero');
sel('W3ConfNum','One','W3Confirmed','Zero');

g.output({'U_mHz','usable','residual_mHz','reason','jointTri','w3Confirmed'},...
    {'Certified','Publish','Evidence','OnPacket','JointNum','W3ConfNum'});
end
