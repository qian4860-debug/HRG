function cap=timing56_reference_capture(bits,delay_s,seed)
% 独立参考夹具。在 ADC 输入端给两路送入已知相位的 6800 Hz 电压参考。
% delay_s 为夹具的物理采样偏移，正值表示晚采。输出只含记录、时基和转换器元数据。
arguments
    bits (1,1) double {mustBeMember(bits,[12,16])}
    delay_s (1,2) double {mustBeFinite}
    seed (1,1) double {mustBeInteger,mustBeNonnegative}
end
fs=5440000; f=6800; span=2; lsb=span/2^bits;
% 各块采足四个载波周期。已知的源相位步进让量化栅格在不同记录上重新对齐。
perBlock=3200; blocks=8; k=(0:perBlock-1)'; t=k/fs;
phase=(0:blocks-1)'*.317+[.21,-.48];
codes=zeros(perBlock,2,blocks);
rs=RandStream('mt19937ar','Seed',seed);
for b=1:blocks
    ideal=[.62,.53].*cos(2*pi*f*(t+delay_s)+phase(b,:))+[.018,-.012];
    % 注入独立均匀参考测量噪声，取 ADC 引脚端 100 µV RMS。
    raw=ideal+100e-6*sqrt(12)*(rand(rs,perBlock,2)-.5);
    codes(:,:,b)=min(2^(bits-1)-1,max(-2^(bits-1),round(raw/lsb)));
end
cap=struct('codes',codes,'sample_rate_Hz',fs,'frequency_Hz',f,'phase_rad',phase,...
    'adc_bits',bits,'span_Vpp',span,'reference_locked',true);
end
