function p101_envelope_sfun(b)
b.NumDialogPrms=1;b.NumInputPorts=0;b.NumOutputPorts=6;
% 独立输出 Ix、Iy、Qx、Qy、虚拟进动和电压，保留包络的四个内部递推分量。
for k=1:6, b.OutputPort(k).Dimensions=1; b.OutputPort(k).SamplingMode='Sample'; end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.envTs 0];
b.RegBlockMethod('PostPropagationSetup',@alloc);b.RegBlockMethod('InitializeConditions',@init);
b.RegBlockMethod('Outputs',@outputs);b.RegBlockMethod('Update',@update);
end
function alloc(b)
b.NumDworks=1;b.Dwork(1).Name='complex_envelope';b.Dwork(1).Dimensions=4;b.Dwork(1).DatatypeID=0;b.Dwork(1).Complexity='Real';b.Dwork(1).UsedAsDiscState=true;
end
function init(b)
p=b.DialogPrm(1).Data;b.Dwork(1).Data=[p.initial_fraction*[cos(p.theta0);sin(p.theta0)];0;0];
end
function outputs(b)
x=b.Dwork(1).Data;p=b.DialogPrm(1).Data;[~,v]=p101_envelope_rhs(x(1:2)+1i*x(3:4),p);
b.OutputPort(1).Data=x(1); b.OutputPort(2).Data=x(2);
b.OutputPort(3).Data=-x(3); b.OutputPort(4).Data=-x(4);
b.OutputPort(5).Data=p.virtual_rate; b.OutputPort(6).Data=v;
end
function update(b)
x=b.Dwork(1).Data;p=b.DialogPrm(1).Data;x=p101_envelope_step(x(1:2)+1i*x(3:4),p);b.Dwork(1).Data=[real(x);imag(x)];
end
