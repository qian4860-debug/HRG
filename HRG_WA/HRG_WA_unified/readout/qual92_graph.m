function qual92_graph(g)
% 入参依次为档位、装载频差、装载热斜率、正序/逆序/同步轴差、正交幅比、
% 独立温度计复核斜率、留出最大共模残差和新鲜位。每路为一个标量。
g.input({'Profile_mHz','Loaded_mHz','Loaded_slope','Forward_mHz','Reverse_mHz',...
    'Simultaneous_mHz','Orthogonal_ratio','Verified_slope','Hold_mHz','Fresh'});
g.constant('Zero',0);g.constant('One',1);
cmp('Current','Fresh','==','One');
g.constant('Narrow',50);g.constant('Wide',100);
cmp('Is50','Profile_mHz','==','Narrow');cmp('Is100','Profile_mHz','==','Wide');
logic('Known','OR','Is50','Is100');
diffOK('Tag','Loaded_mHz','Profile_mHz',.05);logic('Matched','AND','Known','Tag');
diffOK('Order','Forward_mHz','Reverse_mHz',.015);
diffOK('Witness','Simultaneous_mHz','Loaded_mHz',.01);
band('Leak','Orthogonal_ratio',0,.001);
diffOK('Slope','Loaded_slope','Verified_slope',.00003);band('Scope','Loaded_slope',-.25,-.10);
logic('Thermal','AND','Scope','Slope');
band('Validation','Hold_mHz',0,2.4);
g.sum('Both','++','Forward_mHz','Reverse_mHz');g.gain('Balanced','Both',.5);
diffOK('Agreement','Balanced','Loaded_mHz',.01);
conditions={'Current','Matched','Order','Witness','Leak','Thermal','Validation','Agreement'};
out=cell(1,8);
for k=1:8
    out{k}=['Flag' num2str(k)];
    g.constant(['B' num2str(k)],2^(k-1));
    g.op('Switch',out{k},{'Zero',conditions{k},['B' num2str(k)]},'Criteria','u2 ~= 0');
end
g.sum('FailureMask','++++++++',out{:});
cmp('AllValid','FailureMask','==','Zero');
g.op('DataTypeConversion','Pass',{'AllValid'},'OutDataTypeStr','double');
g.output({'qualified','reason'},{'Pass','FailureMask'});
    function cmp(name,x,operator,y)
        g.op('RelationalOperator',name,{x,y},'Operator',operator);
    end
    function logic(name,operator,x,y)
        g.op('Logic',name,{x,y},'Operator',operator,'Inputs','2');
    end
    function diffOK(name,x,y,v)
        g.sum([name 'Delta'],'+-',x,y);
        g.op('Abs',[name 'Abs'],{[name 'Delta']});
        g.constant([name 'Limit'],v);
        cmp(name,[name 'Abs'],'<=',[name 'Limit']);
    end
    function band(name,x,lo,hi)
        g.constant([name 'Lo'],lo);g.constant([name 'Hi'],hi);
        cmp([name 'Min'],x,'>=',[name 'Lo']);cmp([name 'Max'],x,'<=',[name 'Hi']);
        logic(name,'AND',[name 'Min'],[name 'Max']);
    end
end
