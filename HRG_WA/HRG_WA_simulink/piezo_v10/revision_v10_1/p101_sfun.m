function p101_sfun(b)
b.NumDialogPrms=2;b.NumInputPorts=4;b.NumOutputPorts=20;
% X/Y 与各截幅标志按独立标量口提供。前两输出为 DAC X/Y，其后各口独立输出诊断。
% 既有 tick 的私有递推状态与窗口时序保持不变，先输出后更新，不将内部历史作信号传递。
for k=1:4, b.InputPort(k).Dimensions=1; b.InputPort(k).DirectFeedthrough=false; end
for k=1:20, b.OutputPort(k).Dimensions=1; end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.Ts 0];
b.RegBlockMethod('PostPropagationSetup',@alloc);b.RegBlockMethod('InitializeConditions',@init);
b.RegBlockMethod('Outputs',@outputs);b.RegBlockMethod('Update',@update);
end
function alloc(b)
b.NumDworks=1;b.Dwork(1).Name='controller';b.Dwork(1).Dimensions=35;
b.Dwork(1).DatatypeID=0;b.Dwork(1).Complexity='Real';b.Dwork(1).UsedAsDiscState=true;
end
function init(b),b.Dwork(1).Data=p101_state('init',b.DialogPrm(1).Data);end
function outputs(b)
[~,u,d]=p101_tick(p101_state('unpack',b.Dwork(1).Data),zeros(4,1),b.DialogPrm(1).Data,b.DialogPrm(2).Data);
b.OutputPort(1).Data=u(1);b.OutputPort(2).Data=u(2);
for k=1:18, b.OutputPort(k+2).Data=d(k); end
end
function update(b)
[s,~,~]=p101_tick(p101_state('unpack',b.Dwork(1).Data),[b.InputPort(1).Data;b.InputPort(2).Data;b.InputPort(3).Data;b.InputPort(4).Data],b.DialogPrm(1).Data,b.DialogPrm(2).Data);
b.Dwork(1).Data=p101_state('pack',s);
end
