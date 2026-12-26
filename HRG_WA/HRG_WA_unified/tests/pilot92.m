function [phase,lagA,lagB]=pilot92(p)
% 独立恒温前导试验，25°C 同源测试电流逐链测相。
% 台架由模拟响应生成量化电压，估计器只看到 ADC 样本和标称合格记录。
N=p.n91;w=2*pi/N;idx=(0:4*N-1)';ref=exp(-1i*w*idx);
a=drive(p.pa,p.gA);b=drive(p.pb,p.gB);
a0=drive(18500,1.04);b0=drive(21500,.96);
lagA=angle((ref.'*a)*conj(ref.'*a0));lagB=angle((ref.'*b)*conj(ref.'*b0));
phase=500*(lagA+lagB); % mrad
    function u=drive(f,g)
        pole=exp(-2*pi*f/p.fs);
        h=g*(1-pole)/(1-pole*exp(-1i*w));
        y=.72*real(h*conj(ref));
        assert(max(abs(y))<.99);
        u=round(32768*y)/32768;
    end
end
