function s=names85(p)
% 单次试验可更换的标量。角速率rad/s，split为Hz，温度每拍变化，噪声为每采样RMS。
s=struct('omega85',p.omega,'split85',p.splitHz,'temp85',p.tempC,'rateT85',p.tempRate*p.Ts,...
    'heat85',p.thermalRMS,'adc85',p.adcRms,'arm85',p.arm,'fcTrim',p.trim,'prlLead',p.prl);
end
