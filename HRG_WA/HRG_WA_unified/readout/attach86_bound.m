function attach86_bound(s,T)
% 在原生 84C 模型或同构 Guard 子系统增加 4 个标量输入及 4 个输出。
% 只修改建图目标。独立旁证与相位和 S3 分离，拒判先于锚点提交及方向判定。
if nargin<2,T=1;end
g=plant83Graph(s);
nin=numel(find_system(s,'SearchDepth',1,'BlockType','Inport'));
nout=numel(find_system(s,'SearchDepth',1,'BlockType','Outport'));
for j=1:4
    ins={'witness_mHz','witness_valid','witness_t1','witness_budget_mHz'};
    outs={'U_mHz','bound_usable','bound_residual_mHz','bound_reason'};
    g.block('Inport',ins{j},'PortDimensions','1','Port',num2str(nin+j),'Position',[35 1100+55*j 65 1114+55*j]);
    g.block('Outport',outs{j},'Port',num2str(nout+j),'Position',[1050 1100+55*j 1080 1114+55*j]);
end
g.sub('WitnessGate',@quality);
g.sub('Bound',@bound86_graph,T);
set_param([s '/WitnessGate'],'Position',[390 1100 585 1270]);
set_param([s '/Bound'],'Position',[715 1100 918 1330]);
connect(s,'WitnessGate',{'Health/1','witness_valid/1','witness_t1/1','ref_t1/1'});
connect(s,'Bound',{'common_mHz/1','witness_mHz/1','WitnessGate/1','Receiver/5','ref_t1/1','witness_budget_mHz/1'});
for j=1:4,connect(s,outs{j},{['Bound/' num2str(j)]});end
d=[s '/Separate'];h=plant83Graph(d);
delete_line(d,'common/1','double/1');delete_block([d '/common']);
h.block('Inport','Uncertainty','Port','11','PortDimensions','1');
h.wire('Uncertainty','double');
h.block('Inport','WitnessOK','Port','12','PortDimensions','1');
add_line(s,'Bound/1','Separate/11','autorouting','on');
add_line(s,'Bound/2','Separate/12','autorouting','on');
% 大事件直接代入 U。弱区必须同时具备已校核的独立旁证，否则保持事件、拒绝定类。
h.op('RelationalOperator','WitnessLive',{'WitnessOK','one'},'Operator','==');
h.op('Logic','Trust',{'strong','WitnessLive'},'Operator','OR','Inputs','2');
h.op('Logic','Admissible',{'observable','Trust'},'Operator','AND','Inputs','2');
delete_line(d,'observable/1','test/2');h.wire('Admissible','test',2);
% 小事件保留 84C 检出门，分类距离差 Lipschitz 常数为 2，故需额外 4U/|c| 间距。
h.op('Product','CommonMargin',{h.gain('FourU','Uncertainty',4),'safeAbsC'},'Inputs','*/');
v=[d '/ShortPulse'];k=plant83Graph(v);
k.block('Inport','Required','Port','10','PortDimensions','1');
k.block('Inport','Certified','Port','11','PortDimensions','1');
h.wire('CommonMargin','ShortPulse',10);h.wire('Admissible','ShortPulse',11);
delete_line(v,'observable/1','gate/2');k.wire('Certified','gate',2);
delete_line(v,'sep/1','margin/2');
k.op('MinMax','Separation',{'sep','Required'},'Inputs','2','Function','max');
k.wire('Separation','margin',2);
k.finish();h.finish();set_param(s,'ZoomFactor','FitSystem');
end
function connect(s,name,x)
for j=1:numel(x),add_line(s,x{j},[name '/' num2str(j)],'autorouting','on');end
end
function quality(g)
g.input({'health','valid','witness_t1','ref_t1'});
g.constant('One',1);
g.op('RelationalOperator','Live',{'valid','One'},'Operator','==');
g.op('RelationalOperator','Sync',{'witness_t1','ref_t1'},'Operator','==');
g.op('RelationalOperator','Fresh',{'health','One'},'Operator','==');
g.op('Logic','Both',{'Fresh','Live','Sync'},'Operator','AND','Inputs','3');
g.op('DataTypeConversion','Bit',{'Both'},'OutDataTypeStr','double');
g.output({'validPair'},{'Bit'});
end
