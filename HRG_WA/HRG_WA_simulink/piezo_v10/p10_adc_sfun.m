function p10_adc_sfun(b)
% 两路独立的 ADC 采样和量化。通道增益放在前一级，输出单位 V。
b.NumDialogPrms=1;b.NumInputPorts=2;b.NumOutputPorts=2;
for k=1:2
    b.InputPort(k).Dimensions=1; b.InputPort(k).DirectFeedthrough=true;
    b.OutputPort(k).Dimensions=1;
end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.Ts 0];b.RegBlockMethod('Outputs',@out);
end
function out(b)
p=b.DialogPrm(1).Data;lsb=p.adc_span/2^p.adc_bits;
for k=1:2
    y=max(-p.adc_span/2,min(p.adc_span/2-lsb,b.InputPort(k).Data));
    b.OutputPort(k).Data=round(y/lsb)*lsb;
end
end
