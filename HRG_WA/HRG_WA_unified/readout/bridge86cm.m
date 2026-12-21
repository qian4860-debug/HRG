function bridge86cm(g,T,useWitness,mode,witnessWindow)
% 共模上游探针仿真台。对称的两个子采样覆盖主锁存，旁证在探针之前独立获取。
% mode 仅进入被测链。0 健康，1 探针后共同保持，2 探针前共同保持。
% 判定仅在 packet 帧有效，计数从零开始，本接口采用零到达延时。
if nargin<2,T=1/1700;end
if nargin<3,useWitness=true;end
if nargin<4,mode='0';end
if nargin<5,witnessWindow=.08;end
g.input({'common','witness','packet'});
g.sub('Supervisor',@pilot86cm,T);g.link('Supervisor','packet');
g.sub('Measurement',@source,T,mode);g.link('Measurement','common','Supervisor/1');
g.sub('Decision',@monitor86cm,T,useWitness,witnessWindow);
g.link('Decision','Measurement/1','Measurement/2','witness','Supervisor/1','packet');
for j=4:5,g.op('Terminator',['Err' num2str(j)],{['Decision/' num2str(j)]});end
g.output({'mean_mHz','valid','count','cmd','response','reason'},...
    {'Decision/1','Decision/2','Measurement/3','Supervisor/1','Measurement/1','Decision/3'});
end

function source(g,T,mode)
g.input({'signal','code'});
g.block('Constant','One','Value','1','SampleTime',num2str(T,17));g.constant('Two',2);
g.delay('Counter',T);g.sum('Inc','++','Counter','One');g.wire('Inc','Counter');
g.block('Constant','FaultSite','Value',mode);
g.constant('Start',1360);g.constant('Stop',2720);
g.op('RelationalOperator','After',{'Counter','Start'},'Operator','>=');
g.op('RelationalOperator','Before',{'Counter','Stop'},'Operator','<');
g.op('Logic','Gate',{'After','Before'},'Operator','AND','Inputs','2');
g.op('RelationalOperator','A',{'FaultSite','One'},'Operator','==');
g.op('RelationalOperator','B',{'FaultSite','Two'},'Operator','==');
g.op('Logic','Latch',{'A','Gate'},'Operator','AND','Inputs','2');
g.op('Logic','Input',{'B','Gate'},'Operator','AND','Inputs','2');
hold86(g,'Sensor','signal','Input',T);
for j=1:2
    k=num2str(j);signs={'++','+-'};
    g.sum(['Apply' k],signs{j},'Sensor','code');
    g.gain(['LSB' k],['Apply' k],1000);
    g.op('Rounding',['Round' k],{['LSB' k]},'Operator','round');
    g.gain(['Sample' k],['Round' k],.001);
    hold86(g,['Fork' k],['Sample' k],'Latch',T);
end
g.output({'plus','minus','tick'},{'Fork1','Fork2','Counter'});
end

function hold86(g,n,x,flag,T)
g.delay([n 'Memory'],T);
g.op('Switch',n,{[n 'Memory'],flag,x},'Criteria','u2 ~= 0');
g.wire(n,[n 'Memory']);
end
