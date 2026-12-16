function p=waReadoutPara()
% 第83号冻结的判别条件。相邻两个 425 帧物理区间，时间戳均为零基右端点。
% 允许的共模中心频率变化上界，单位 mHz/相邻区间。负值代表没有可验证的上界。
p.origin=212; % 初次积分的起点，可配置采集时钟相位
p.fs=1700; p.N=425; p.maxAge=20;
p.jump=0.65; p.boxBound=0.45; p.phaseFloor=0.30;
p.commonBound=-1; p.dynamicSigma=0.05; p.trendCap=0.20;
p.kHi=4.862807312187413e-5; p.kMin=2.4314036560937066e-5;
p.sigmaS3=1.3901216331396085e-5; p.sigmaRef=0.02700948948471319;
p.axis4=4*10.6*pi/180; p.minCos=0.85;
end
