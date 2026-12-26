function dac91(g,p)
% 双极性 1 V 跨度，16 位。关窗后目标置零，保持模拟极点状态和跨槽余尾。
g.input({'command','gate'});g.prod('Drive','command','gate');
g.gain('LSB','Drive',65536);g.op('Rounding','Nearest',{'LSB'},'Operator','round');
g.op('Saturate','Code',{'Nearest'},'LowerLimit','-32768','UpperLimit','32767');
g.gain('Voltage','Code',1/65536);g.delay('Held',p.Ts);
g.sum('Error','+-','Held','Voltage');
g.op('Gain','Tail',{'Error'},'Gain','v91_decay','Multiplication','Element-wise(K.*u)');
g.sum('AtEnd','++','Voltage','Tail');g.wire('AtEnd','Held');
g.op('Gain','Area',{'Error'},'Gain','v91_area','Multiplication','Element-wise(K.*u)');
g.sum('Average','++','Voltage','Area');g.output({'V'},{'Average'});
end
