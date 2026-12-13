function wl82_navigation(b)
% 每个物理量接独立标量端口。DWork 是估计器私有状态，不作为外部接口。
b.NumDialogPrms=1;b.NumInputPorts=6;b.NumOutputPorts=4;
for k=1:6,b.InputPort(k).Dimensions=1;b.InputPort(k).DirectFeedthrough=true;end
for k=1:4,b.OutputPort(k).Dimensions=1;end
b.SampleTimes=[b.DialogPrm(1).Data.head.Ts 0];
b.SimStateCompliance='DefaultSimState';
b.RegBlockMethod('PostPropagationSetup',@post);b.RegBlockMethod('InitializeConditions',@init);
b.RegBlockMethod('Outputs',@outputs);b.RegBlockMethod('Update',@update);
end
function post(b)
b.NumDworks=1;b.Dwork(1).Name='GeometricNavigation';b.Dwork(1).Dimensions=10;
b.Dwork(1).DatatypeID=0;b.Dwork(1).Complexity='Real';b.Dwork(1).UsedAsDiscState=true;
end
function init(b)
s=zeros(10,1);s(7)=-1;b.Dwork(1).Data=s;
end
function [s,y]=advance(b)
[s,y]=wl82_nav_tick(b.CurrentTime,b.InputPort(1).Data,b.InputPort(2).Data,...
 b.InputPort(3).Data,b.InputPort(4).Data,b.InputPort(5).Data,b.InputPort(6).Data,...
 b.Dwork(1).Data,b.DialogPrm(1).Data);
end
function outputs(b)
[~,y]=advance(b);for j=1:4,b.OutputPort(j).Data=y(j);end
end
function update(b)
[s,~]=advance(b);b.Dwork(1).Data=s;
end
