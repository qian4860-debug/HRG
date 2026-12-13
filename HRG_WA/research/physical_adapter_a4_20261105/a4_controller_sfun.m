function a4_controller_sfun(b)
% 控制器按旧状态先发布独立 DAC 电压和诊断，本拍 ADC 只在 Update 消费。所有跨模块物理口均为独立标量，DWork 仅存本模块状态。
b.NumDialogPrms=2;b.NumInputPorts=4;b.NumOutputPorts=25;
b.SetPreCompInpPortInfoToDynamic;b.SetPreCompOutPortInfoToDynamic;
for j=1:4
    b.InputPort(j).Dimensions=1;b.InputPort(j).DatatypeID=0;
    b.InputPort(j).Complexity='Real';b.InputPort(j).DirectFeedthrough=false;
end
for j=1:25
    b.OutputPort(j).Dimensions=1;b.OutputPort(j).DatatypeID=0;b.OutputPort(j).Complexity='Real';
end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.Ts 0];
b.RegBlockMethod('PostPropagationSetup',@alloc);b.RegBlockMethod('InitializeConditions',@init);
b.RegBlockMethod('Outputs',@out);b.RegBlockMethod('Update',@update);
end
function alloc(b)
b.NumDworks=1;b.Dwork(1).Name='controller';b.Dwork(1).Dimensions=165;
b.Dwork(1).DatatypeID=0;b.Dwork(1).Complexity='Real';b.Dwork(1).UsedAsDiscState=true;
end
function init(b),b.Dwork(1).Data=sn_state('init',b.DialogPrm(1).Data);end
function out(b)
s=sn_state('unpack',b.Dwork(1).Data);p=b.DialogPrm(1).Data;c=b.DialogPrm(2).Data;
u=a4_drive(s,p,c); d=a4_observe(s,p);
b.OutputPort(1).Data=u(1);b.OutputPort(2).Data=u(2);
for j=1:23, b.OutputPort(j+2).Data=d(j); end
end
function update(b)
s=a4_tick_scalar(sn_state('unpack',b.Dwork(1).Data),b.InputPort(1).Data,b.InputPort(2).Data,...
    b.InputPort(3).Data,b.InputPort(4).Data,b.DialogPrm(1).Data,b.DialogPrm(2).Data);
b.Dwork(1).Data=sn_state('pack',s);
end
