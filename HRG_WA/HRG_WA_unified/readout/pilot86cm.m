function pilot86cm(g,T)
% 监督支路以采集脉冲推进，58 个报文周期。计数器与模拟采样锁存分离。
% 这是回放时序自检，不是身份认证。
g.input({'edge'});
g.op('DataTypeConversion','Sample',{'edge'},'OutDataTypeStr','double');
g.delay('Sequence',T);g.sum('Index','++','Sequence','Sample');g.wire('Index','Sequence');
g.constant('Period',29);g.constant('Two',2);g.constant('Base',.07);g.constant('MinusOne',-1);
g.gain('Scatter','Index',11);
g.op('Math','Ramp',{'Scatter','Period'},'Operator','mod');
g.gain('Level','Ramp',.004);g.sum('Magnitude','++','Base','Level');
g.op('Math','Parity',{'Index','Two'},'Operator','mod');g.gain('Bipolar','Parity',2);
g.sum('Polarity','++','Bipolar','MinusOne');g.prod('Code','Magnitude','Polarity');
g.output({'cmd_mHz'},{'Code'});
end
