function in=input8788(m,p,mode)
% 固定表头结构下设置角度、能量、Cc、测量误差、扰动和补偿策略，不经工作区输入信号注入。
assert(ismember(p.arm,[0 1 2]) && p.frames==round(p.frames) && p.frames>=1);
in=Simulink.SimulationInput(m);
for t={names87(p),coeff87(p,mode,'X'),coeff87(p,mode,'Y'),fc85_coeffs(p,mode)}
    a=t{1};
    for k=fieldnames(a)',in=in.setVariable(k{1},a.(k{1}),'Workspace',m);end
end
in=in.setModelParameter('SimulationMode','accelerator','StopTime',num2str(p.frames*p.frame*p.Ts,17));
end
