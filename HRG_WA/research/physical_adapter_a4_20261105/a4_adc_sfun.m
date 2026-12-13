function a4_adc_sfun(b)
% ADC 仅读取两路模拟电压，输出两路采样和各自的截幅标记。所有跨模块物理口均为独立标量，DWork 仅存本模块状态。
b.NumDialogPrms=2;b.NumInputPorts=2;b.NumOutputPorts=4;
b.SetPreCompInpPortInfoToDynamic;b.SetPreCompOutPortInfoToDynamic;
for j=1:2
    b.InputPort(j).Dimensions=1;b.InputPort(j).DatatypeID=0;
    b.InputPort(j).Complexity='Real';b.InputPort(j).DirectFeedthrough=true;
end
for j=1:4
    b.OutputPort(j).Dimensions=1;b.OutputPort(j).DatatypeID=0;b.OutputPort(j).Complexity='Real';
end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.Ts 0];
b.RegBlockMethod('PostPropagationSetup',@alloc);b.RegBlockMethod('InitializeConditions',@init);
b.RegBlockMethod('Outputs',@out);b.RegBlockMethod('Update',@update);
end
function alloc(b)
b.NumDworks=1;b.Dwork(1).Name='sample';b.Dwork(1).Dimensions=1;
b.Dwork(1).DatatypeID=0;b.Dwork(1).Complexity='Real';b.Dwork(1).UsedAsDiscState=true;
end
function init(b),b.Dwork(1).Data=0;end
function out(b)
p=b.DialogPrm(1).Data;z=b.DialogPrm(2).Data;k=min(size(z.noise,1),b.Dwork(1).Data+1);
[yx,~,cx]=pcn_quantize(b.InputPort(1).Data+z.noise(k,1),p.adc_span,p.adc_bits);
[yy,~,cy]=pcn_quantize(b.InputPort(2).Data+z.noise(k,2),p.adc_span,p.adc_bits);
b.OutputPort(1).Data=yx;b.OutputPort(2).Data=yy;
b.OutputPort(3).Data=double(cx);b.OutputPort(4).Data=double(cy);
end
function update(b),b.Dwork(1).Data=b.Dwork(1).Data+1;end
