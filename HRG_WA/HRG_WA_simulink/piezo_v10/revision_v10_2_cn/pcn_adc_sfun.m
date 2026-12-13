function pcn_adc_sfun(b)
% ADC采样接口：两路AFE电压输入，输出两路量化电压和两路截幅标志。
% 初始化预生成固定种子的白噪声序列，避免Outputs被重复求值时推进随机流。
% 噪声在量化前进入真实反馈环，样本索引只在Update推进。
b.NumDialogPrms=1;b.NumInputPorts=2;b.NumOutputPorts=4;
% 两路电压分开输入，分别输出电压和截幅。保持原有交错白噪声样本次序及更新时刻。
for i=1:2, b.InputPort(i).Dimensions=1;b.InputPort(i).DirectFeedthrough=true; end
for i=1:4, b.OutputPort(i).Dimensions=1; end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.Ts 0];
b.RegBlockMethod('Outputs',@outputs);
b.RegBlockMethod('PostPropagationSetup',@work);
b.RegBlockMethod('InitializeConditions',@initialize);
b.RegBlockMethod('Update',@update);
end
function work(b)
p=b.DialogPrm(1).Data;b.NumDworks=2;
b.Dwork(1).Name='NoiseFixture';b.Dwork(1).Dimensions=2*(round(p.duration/p.Ts)+1);
b.Dwork(2).Name='SampleIndex';b.Dwork(2).Dimensions=1;
for k=1:2,b.Dwork(k).DatatypeID=0;b.Dwork(k).Complexity='Real';b.Dwork(k).UsedAsDiscState=true;end
end
function initialize(b)
p=b.DialogPrm(1).Data;stream=RandStream('mt19937ar','Seed',p.noise_seed);
b.Dwork(1).Data=p.noise_rms_V*randn(stream,b.Dwork(1).Dimensions,1);b.Dwork(2).Data=1;
end
function outputs(b)
p=b.DialogPrm(1).Data;k=b.Dwork(2).Data;
for i=1:2
    noise=b.Dwork(1).Data(2*k-2+i);
    [v,~,clip]=pcn_quantize(b.InputPort(i).Data+noise,p.adc_span,p.adc_bits);
    b.OutputPort(i).Data=v; b.OutputPort(i+2).Data=double(clip);
end
end
function update(b)
b.Dwork(2).Data=min(b.Dwork(2).Data+1,b.Dwork(1).Dimensions/2);
end
