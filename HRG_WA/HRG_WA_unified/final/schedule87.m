function schedule87(g,p,single,mode)
% 与物理电极共用一把拍钟。四态按角色、电子链两位编码，默认 00→01→11→10。
% 连续模式允许启动后冻结在正接。单链保留实际五拍转换延时，不复制隐藏模拟状态。
g.input({'tick'});g.constant('one',1);g.constant('two',2);g.constant('four',4);
% 两种分时在末保护槽的首拍预切，连续版在帧边界硬切。
g.constant('last',3199-400*(mode~=1));g.op('RelationalOperator','Inc',{'tick','last'},'Operator','==');
g.op('DataTypeConversion','step',{'Inc'},'OutDataTypeStr','double');
g.delay('frame',p.Ts);g.sum('total','++','frame','step');g.wire('total','frame');
g.op('Math','state',{'frame','four'},'Operator','mod');
g.op('Math','low',{'state','two'},'Operator','mod');
for key={'cross','role','binary','stopSwap'}
    g.block('Constant',key{1},'Value',['v87_' key{1}]);
end
g.op('RelationalOperator','active',{'frame','stopSwap'},'Operator','<');
g.op('RelationalOperator','high',{'state','two'},'Operator','>=');
g.op('DataTypeConversion','run',{'active'},'OutDataTypeStr','double');
g.op('DataTypeConversion','msb',{'high'},'OutDataTypeStr','double');
g.sum('diff','+-','msb','low');g.op('Abs','gray',{'diff'});
g.op('Switch','order',{'low','binary','gray'},'Threshold','.5');
g.prod('RoleNow','msb','role','run');g.prod('ChainNow','order','cross','run');
if ~single
    for n={'Role','Chain'}
        k=n{1};g.delay(['last' k],p.Ts);g.wire([k 'Now'],['last' k]);
        g.sum(['change' k],'+-',[k 'Now'],['last' k]);
    end
    g.sum('edge','++','changeRole','changeChain');
end
if single
    % 仅在1200至2799取样，其他时段输入断开，等效匹配负载不改变表头端接。
    for k=[1200 2000 2800]
        l=num2str(k);g.constant(['k' l],k);
        g.op('RelationalOperator',['hit' l],{'tick',['k' l]},'Operator','>=');
        g.op('DataTypeConversion',['pass' l],{['hit' l]},'OutDataTypeStr','double');
    end
    g.sum('muxX','+-','pass1200','pass2000');g.sum('muxY','+-','pass2000','pass2800');
    for n='XY'
        g.delay(['prior' n],p.Ts);g.wire(['mux' n],['prior' n]);
        g.sum(['event' n],'+-',['mux' n],['prior' n]);
    end
else
    for n='XY',g.gain(['mux' n],'one',1);g.gain(['event' n],'edge',1);end
end
g.output({'roleBit','electronics','pickX','pickY','injX','injY'},...
    {'RoleNow','ChainNow','muxX','muxY','eventX','eventY'});
end
