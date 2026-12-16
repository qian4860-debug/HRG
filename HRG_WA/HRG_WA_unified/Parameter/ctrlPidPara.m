function p=ctrlPidPara()
% 三阶读出低通的数字系数。模拟原型 (s+1)(s²+s+1)，双线性变换带预畸变。
% 输入采样率为载波抽取后的 fs/R，a1、a2 在差分方程中取负反馈。
a=afeConvPara(); p.fs=a.fs/a.R; p.cutoff=a.iirCutoff;
k=tan(pi*p.cutoff/p.fs);d=1+k+k*k;
p.b0=k*k/d;p.b1=2*p.b0;p.b2=p.b0;
p.a1=2*(k*k-1)/d;p.a2=(1-k+k*k)/d;
p.c0=k/(1+k);p.c1=p.c0;p.d1=(k-1)/(k+1);
% 可选控制器参数。连续极点供双精度机理评估，Q24移位档供后续定点试验。
p.energyRadS=2*pi*10; p.quadRadS=2*pi*4;
p.q24EnergyShift=5; p.q24QuadShift=6;
end
