function a4_plant_sfun(b)
% 压电模型的 12 个内部状态与两路真值仅供观察，端口 11、12 进入 ADC。所有跨模块物理口均为独立标量，DWork 仅存本模块状态。
b.NumDialogPrms=2;b.NumInputPorts=2;b.NumOutputPorts=14;
b.SetPreCompInpPortInfoToDynamic;b.SetPreCompOutPortInfoToDynamic;
for j=1:2
    b.InputPort(j).Dimensions=1;b.InputPort(j).DatatypeID=0;
    b.InputPort(j).Complexity='Real';b.InputPort(j).DirectFeedthrough=false;
end
for j=1:14
    b.OutputPort(j).Dimensions=1;b.OutputPort(j).DatatypeID=0;b.OutputPort(j).Complexity='Real';
end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.Ts 0];
b.RegBlockMethod('PostPropagationSetup',@alloc);b.RegBlockMethod('InitializeConditions',@init);
b.RegBlockMethod('Outputs',@out);b.RegBlockMethod('Update',@update);
end
function alloc(b)
b.NumDworks=1;b.Dwork(1).Name='plant';b.Dwork(1).Dimensions=14;
b.Dwork(1).DatatypeID=0;b.Dwork(1).Complexity='Real';b.Dwork(1).UsedAsDiscState=true;
end
function init(b)
z=b.DialogPrm(2).Data;b.Dwork(1).Data=[z.x0;0;0];
end
function out(b)
v=b.Dwork(1).Data;z=b.DialogPrm(2).Data;k=min(numel(z.segment),v(13)+1);j=z.segment(k);
for i=1:12, b.OutputPort(i).Data=v(i); end
b.OutputPort(13).Data=z.omega(j);b.OutputPort(14).Data=v(14);
end
function update(b)
v=b.Dwork(1).Data;z=b.DialogPrm(2).Data;p=b.DialogPrm(1).Data;k=min(numel(z.segment),v(13)+1);j=z.segment(k);
b.Dwork(1).Data=[z.Ad(:,:,j)*v(1:12)+z.Bd(:,:,j)*[b.InputPort(1).Data;b.InputPort(2).Data];v(13)+1;v(14)+z.omega(j)*p.Ts];
end
