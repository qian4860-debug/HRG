function v=wa_carrier_values(p,acc,fx,fy)
% 只在建模或仿真准备阶段将静态标定拆成独立命名的常数。载波不读取控制环状态。
v=struct('wa_acc',acc,'wa_fx',fx,'wa_fy',fy);
for name={'f0','gamma','dgamma','dampingAxis','stiffnessAxis','splitHz','bryan',...
        'detuningHz','temperatureCoeff','referenceTemperature','temperature','omega',...
        'initialEnergy','initialTheta','initialQuadRatio','fullStep'}
    v.(['wa_' name{1}])=p.(name{1});
end
assert(all(structfun(@(x)isnumeric(x) && isreal(x) && isscalar(x) && isfinite(x),v)));
assert(p.f0>0 && p.fullStep>0 && p.initialEnergy>=0);
end
