function in=input95_pipe(m,p,b,chip,dm)
% 配置物理表头与转换器预算，开启 0.12 V 双音及在线跟踪。
a=pipe95(chip);
opts=struct('dacBits',14,'dacMode',dm,'adcBits',a.p95_eff,'adcNoiseV',a.p95_noise,'pilotAmp',.12,'track',1);
in=input94(m,p,b,opts);
for k=fieldnames(a)',in=in.setVariable(k{1},a.(k{1}),'Workspace',m);end
end
