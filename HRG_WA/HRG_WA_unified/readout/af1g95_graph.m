function af1g95_graph(g,p)
% 构建四位误差反馈、抽取保持及 PCM 分支，输出电压与过载标志。
% Behavioral, decoded four-bit symbols. No assumptions about serializer pins.
% EF2 NTF=(1-z^-1)^2 off overload. Three CIC-equivalent 10-point boxcars,
% phase-0 x10 decimation, ZOH back to the carrier solver. Delay 18 ticks.
g.input({'CV_V','noise_V'}); g.sum('Input_V','++','CV_V','noise_V');
g.sub('DeltaSigma4',@modulator,p); g.link('DeltaSigma4','Input_V');
src='DeltaSigma4/1';
for j=1:3
    name=['CombAverage' num2str(j)]; g.sub(name,@boxcar,p); g.link(name,src); src=name;
end
g.op('ZeroOrderHold','Down10',{src},'SampleTime',num2str(10*p.Ts,17));
g.op('ZeroOrderHold','RestoreClock',{'Down10'},'SampleTime',num2str(p.Ts,17));
omega=2*pi*p.f0/p.fs;
g.gain('NormalizeCarrier','RestoreClock',(10*sin(omega/2)/sin(10*omega/2))^4);
g.sub('PCM',@pcm,p); g.link('PCM','Input_V');
g.block('Constant','Mode','Value','af1g95_enabled');
g.op('Switch','Select',{'NormalizeCarrier','Mode','PCM/1'},'Threshold','.5');
g.op('Switch','Overload',{'DeltaSigma4/2','Mode','PCM/2'},'Threshold','.5');
g.output({'adc_V','clip'},{'Select','Overload'});
end

function modulator(g,p)
g.input({'signal_V'}); g.delay('Error1',p.Ts); g.delay('Error2',p.Ts);
g.wire('Error1','Error2'); g.gain('Twice','Error1',2);
g.sum('Shape','++-','signal_V','Twice','Error2');
g.gain('ToSteps','Shape',8); g.op('Rounding','Floor',{'ToSteps'},'Operator','floor');
g.op('Saturate','Signed4',{'Floor'},'LowerLimit','-8','UpperLimit','7');
g.constant('Half',.5); g.sum('Midrise','++','Signed4','Half');
g.gain('Decode','Midrise',1/8);
g.sum('Error','+-','Shape','Decode');
% Limit feedback on overdrive. Clip counts are per raw converter tick.
g.op('Saturate','ErrorLimit',{'Error'},'LowerLimit','-.0625','UpperLimit','.0625');
g.wire('ErrorLimit','Error1');
g.op('RelationalOperator','Overflow',{'Floor','Signed4'},'Operator','~=');
g.op('DataTypeConversion','Clip',{'Overflow'},'OutDataTypeStr','double');
g.output({'decoded_V','clipped'},{'Decode','Clip'});
end

function boxcar(g,p)
g.input({'sample'}); taps={'sample'};
for k=1:9
    n=['Z' num2str(k)]; g.delay(n,p.Ts); g.wire(taps{end},n); taps{end+1}=n; %#ok<AGROW>
end
g.sum('Total',repmat('+',1,10),taps{:}); g.gain('Mean','Total',.1);
g.output({'average'},{'Mean'});
end

function pcm(g,p)
g.input({'signal_V'});
g.op('Gain','Scale',{'signal_V'},'Gain','af1g95_pcmScale','Multiplication','Element-wise(K.*u)');
g.op('Rounding','Nearest',{'Scale'},'Operator','round');
g.op('Saturate','Codes',{'Nearest'},'LowerLimit','-af1g95_pcmScale','UpperLimit','af1g95_pcmScale-1');
g.op('Gain','Decode',{'Codes'},'Gain','1/af1g95_pcmScale','Multiplication','Element-wise(K.*u)');
g.op('RelationalOperator','Overflow',{'Nearest','Codes'},'Operator','~=');
g.op('DataTypeConversion','Clip',{'Overflow'},'OutDataTypeStr','double');
for n={'Decode','Clip'}
    g.op('Delay',[n{1} 'Z'],n,'DelayLength','5','InitialCondition','0','SampleTime',num2str(p.Ts,17));
end
g.output({'sample_V','clipped'},{'DecodeZ','ClipZ'});
end
