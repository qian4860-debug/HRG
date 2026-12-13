function sn_quality_sfun(b)
% 只读观察。诊断、质量指标各走单独标量线，局部数组只供沿用的数值函数计算。
b.NumDialogPrms=1; b.NumInputPorts=23; b.NumOutputPorts=11;
for k=1:23, b.InputPort(k).Dimensions=1;b.InputPort(k).DirectFeedthrough=true; end
for k=1:11, b.OutputPort(k).Dimensions=1; end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.Ts 0];b.RegBlockMethod('Outputs',@outputs);
end
function outputs(b)
d=zeros(23,1);
for k=1:23, d(k)=b.InputPort(k).Data; end
y=quality_values(d,b.DialogPrm(1).Data);
for k=1:11, b.OutputPort(k).Data=y(k); end
end
