function [fcA,fcB,diff_mrad,tauA_ns,tauB_ns,valid,delayAlarm,fastMode]=...
    track95_aaf(p,nomHz,IA1,QA1,IA2,QA2,IB1,QB1,IB2,QB2,T_hat,enabled)
% 按标称二阶前置滤波器相位逆旋转双音，再估计极点与时延。
% Rotate measured phasors using the nominal cutoff. No access to true mismatch.
validateattributes(nomHz,{'double'},{'scalar','real','positive','finite'});
[IA1,QA1]=rotate95(IA1,QA1,5*p.f0/nomHz);
[IA2,QA2]=rotate95(IA2,QA2,9*p.f0/nomHz);
[IB1,QB1]=rotate95(IB1,QB1,5*p.f0/nomHz);
[IB2,QB2]=rotate95(IB2,QB2,9*p.f0/nomHz);
[fcA,fcB,diff_mrad,tauA_ns,tauB_ns,valid,delayAlarm,fastMode]=...
    track94_mainpilot(p,IA1,QA1,IA2,QA2,IB1,QB1,IB2,QB2,T_hat,enabled);
end

function [a,b]=rotate95(i,q,x)
angle=atan2(sqrt(2)*x,1-x^2);
a=cos(angle)*i-sin(angle)*q;
b=sin(angle)*i+cos(angle)*q;
end
