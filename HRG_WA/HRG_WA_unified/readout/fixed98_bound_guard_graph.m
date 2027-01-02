function fixed98_bound_guard_graph(g,T,rangeExpr)
% #98 Q16 mHz 定点三源动态共模可信上界纯标量原生子图（零总线/零黑盒，与 fixed98_bound_guard.m 逐帧零差）。
% 10 标量入 -> 8 标量出 (U_mHz, usable, residual_mHz, reason, jointTri, w3Confirmed, satCount, peakWord)。
if nargin<2, T=1/1700; end
if nargin<3, rangeExpr='15000'; end
if isnumeric(rangeExpr), rangeExpr=num2str(rangeExpr,17); end
S=2^16;
g.input({'cm_mHz','witness_mHz','valid','accepted','ref_t1','witnessDeltaBudget_mHz',...
    'w3_mHz','w3_valid','w3_t1','w3_budget_mHz'});
for a={'valid','accepted','w3_valid'}
    g.op('DataTypeConversion',[a{1} 'Num'],a,'OutDataTypeStr','double');
end

g.constant('Zero',0); g.constant('One',1); g.constant('Two',2);
g.constant('Three',3); g.constant('Five',5); g.constant('Unbounded',-1);
g.constant('Period',425); g.constant('ClockMax',2^52);
g.constant('BudMaxQ',round(1800*S));
g.constant('TriMargQ',round(0.05*S));
g.constant('Lo32',-2^31); g.constant('Hi32',2^31-1);
g.block('Constant','RangeRaw','Value',rangeExpr);
g.gain('RangeQ','RangeRaw',S);

cmp=@(nm,a,op,b)g.op('RelationalOperator',nm,{a,b},'Operator',op);
sel=@(nm,yes,test,no)g.op('Switch',nm,{yes,test,no},'Criteria','u2 ~= 0');
allOf=@(nm,list)g.op('Logic',nm,list,'Operator','AND','Inputs',num2str(numel(list)));

% 输入统一量化至 Q16 有符号 32 位整数并监测饱和
inSrc={'cm_mHz','witness_mHz','witnessDeltaBudget_mHz','w3_mHz','w3_budget_mHz'};
inTag={'CmQ','WtQ','BdQ','W3Q','W3bQ'};
satIns=cell(1,5);
for j=1:5
    tg=inTag{j};
    g.gain([tg 'Sc'],inSrc{j},S);
    g.op('Rounding',[tg 'Rnd'],{[tg 'Sc']},'Operator','round');
    cmp([tg 'Lo'],[tg 'Rnd'],'<','Lo32');
    cmp([tg 'Hi'],[tg 'Rnd'],'>','Hi32');
    g.op('Logic',[tg 'Sb'],{[tg 'Lo'],[tg 'Hi']},'Operator','OR','Inputs','2');
    g.op('DataTypeConversion',[tg 'Sat'],{[tg 'Sb']},'OutDataTypeStr','double');
    satIns{j}=[tg 'Sat'];
    g.op('Saturate',tg,{[tg 'Rnd']},'LowerLimit','-2147483648','UpperLimit','2147483647');
end

cmp('Packet','acceptedNum','==','One');
cmp('Healthy','validNum','==','One');
g.op('Abs','MagCm',{'CmQ'}); g.op('Abs','MagW',{'WtQ'}); g.op('Abs','MagW3',{'W3Q'});
cmp('BoundedCm','MagCm','<=','RangeQ');
cmp('BoundedW','MagW','<=','RangeQ');
cmp('BoundedW3','MagW3','<=','RangeQ');
cmp('BudgetSigned','BdQ','>=','Zero');
cmp('BudgetOK','BdQ','<=','BudMaxQ');
cmp('ClockStart','ref_t1','>=','Zero');
cmp('ClockEnd','ref_t1','<=','ClockMax');
allOf('Quality',{'Healthy','BoundedCm','BoundedW','BudgetSigned','BudgetOK','ClockStart','ClockEnd'});

cmp('W3Live','w3_validNum','==','One');
cmp('W3Sync','w3_t1','==','ref_t1');
cmp('W3BudLo','W3bQ','>=','Zero');
cmp('W3BudHi','W3bQ','<=','BudMaxQ');
allOf('W3Good',{'Quality','W3Live','W3Sync','BoundedW3','W3BudLo','W3BudHi'});

sel('ValidNow','One','Quality','Zero');
sel('W3ValidNow','One','W3Good','Zero');
g.sum('Diff12','+-','CmQ','WtQ');
g.sum('Diff13','+-','CmQ','W3Q');
g.sum('Diff23','+-','WtQ','W3Q');

from={'ref_t1','Diff12','ValidNow','Diff13','Diff23','W3ValidNow'};
to={'Time','Res12','Qual','Res13','Res23','W3Qual'};
for j=1:6
    old=g.delay(['Last' to{j}],T);
    g.wire(sel(['Accept' to{j}],from{j},'Packet',old),old);
end

g.sum('Stride','+-','ref_t1','LastTime');
cmp('Adjacent','Stride','==','Period');
cmp('LastOK','LastQual','==','One');
cmp('LastW3OK','LastW3Qual','==','One');
allOf('BasePair',{'Packet','Quality','Adjacent','LastOK'});
allOf('TriPair',{'BasePair','W3Good','LastW3OK'});

g.sum('D12','+-','Diff12','LastRes12'); g.op('Abs','Abs12',{'D12'});
g.sum('D13','+-','Diff13','LastRes13'); g.op('Abs','Abs13',{'D13'});
g.sum('D23','+-','Diff23','LastRes23'); g.op('Abs','Abs23',{'D23'});
g.sum('SumBud','+++','BdQ','W3bQ','TriMargQ');
cmp('Bad13','Abs13','>','SumBud');
cmp('Bad23','Abs23','>','SumBud');
allOf('JointTri',{'TriPair','Bad13','Bad23'});
g.op('Logic','NotJoint',{'JointTri'},'Operator','NOT');
allOf('UsablePair',{'BasePair','NotJoint'});
allOf('W3Confirmed',{'TriPair','NotJoint'});

g.sum('UpperQ','++','Abs12','BdQ');
cmp('SatUpB','UpperQ','>','Hi32');
cmp('SatD12B','Abs12','>','Hi32');
g.op('DataTypeConversion','SatUp',{'SatUpB'},'OutDataTypeStr','double');
g.op('DataTypeConversion','SatD12',{'SatD12B'},'OutDataTypeStr','double');
g.sum('SatTotal','+++++++',satIns{:},'SatUp','SatD12');

g.gain('UpperMHz','UpperQ',1/S);
g.gain('ResMHz','Abs12',1/S);
sel('Certified','UpperMHz','UsablePair','Unbounded');
sel('Publish','One','UsablePair','Zero');
sel('Evidence','ResMHz','BasePair','Zero');
sel('WaitOrBad','Two','Quality','One');
sel('TriOrWait','Five','JointTri','WaitOrBad');
sel('Cause','Three','UsablePair','TriOrWait');
sel('OnPacket','Cause','Packet','Zero');
sel('JointNum','One','JointTri','Zero');
sel('W3ConfNum','One','W3Confirmed','Zero');

sel('PkUpQ','UpperQ','UsablePair','Zero');
g.gain('PkCmS','MagCm',1/256); g.op('Rounding','PkCm',{'PkCmS'},'Operator','round');
g.gain('PkWtS','MagW',1/256); g.op('Rounding','PkWt',{'PkWtS'},'Operator','round');
g.gain('PkUpS','PkUpQ',1/256); g.op('Rounding','PkUp',{'PkUpS'},'Operator','round');
g.op('MinMax','PeakWord',{'PkCm','PkWt','PkUp'},'Function','max','Inputs','3');

g.output({'U_mHz','usable','residual_mHz','reason','jointTri','w3Confirmed','satCount','peakWord'},...
    {'Certified','Publish','Evidence','OnPacket','JointNum','W3ConfNum','SatTotal','PeakWord'});
end
