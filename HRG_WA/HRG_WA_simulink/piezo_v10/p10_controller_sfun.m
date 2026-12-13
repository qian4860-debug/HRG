function p10_controller_sfun(block)
setup(block);
end
function setup(b)
b.NumDialogPrms=1;b.NumInputPorts=2;b.NumOutputPorts=9;
% X/Y 与各截幅标志按独立标量口提供。前两输出为 DAC X/Y，其后各口独立输出诊断。
% 既有 tick 的私有递推状态与窗口时序保持不变，先输出后更新，不将内部历史作信号传递。
for k=1:2, b.InputPort(k).Dimensions=1; b.InputPort(k).DirectFeedthrough=false; end
for k=1:9, b.OutputPort(k).Dimensions=1; end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.Ts 0];
b.RegBlockMethod('PostPropagationSetup',@alloc);
b.RegBlockMethod('InitializeConditions',@init);
b.RegBlockMethod('Outputs',@outputs);b.RegBlockMethod('Update',@update);
end
function alloc(b)
b.NumDworks=1;b.Dwork(1).Name='packed';b.Dwork(1).Dimensions=20;
b.Dwork(1).DatatypeID=0;b.Dwork(1).Complexity='Real';b.Dwork(1).UsedAsDiscState=true;
end
function s=unpack(x)
s=struct('phase',x(1),'freq',x(2),'sumI',x(3:4),'sumQ',x(5:6),'count',x(7),...
'Fc',x(8:9),'Fs',x(10:11),'integ',x(12),'I',x(13:14),'Q',x(15:16),'sat',x(17));
end
function x=pack(s)
x=[s.phase;s.freq;s.sumI;s.sumQ;s.count;s.Fc;s.Fs;s.integ;s.I;s.Q;s.sat;zeros(3,1)];
end
function init(b)
p=b.DialogPrm(1).Data;[s,~,~]=p10_tick([],zeros(2,1),p,1);s.phase=0;s.count=0;s.sumI(:)=0;s.sumQ(:)=0;b.Dwork(1).Data=pack(s);
end
function outputs(b)
p=b.DialogPrm(1).Data;s=unpack(b.Dwork(1).Data);[~,u,d]=p10_tick(s,zeros(2,1),p,1);
b.OutputPort(1).Data=u(1);b.OutputPort(2).Data=u(2);
for k=1:7, b.OutputPort(k+2).Data=d(k); end
end
function update(b)
p=b.DialogPrm(1).Data;[~,~,~,H]=p10_plant_cached(p);
[s,~,~]=p10_tick(unpack(b.Dwork(1).Data),[b.InputPort(1).Data;b.InputPort(2).Data],p,H);b.Dwork(1).Data=pack(s);
end
function [a,b,c,h]=p10_plant_cached(p)
persistent last H
if isempty(last)||~isequal(last,p),[~,~,~,H]=p10_plant(p);last=p;end
a=[];b=[];c=[];h=H;
end
