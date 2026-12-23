function in=input89(m,p,mode)
% 固定表头结构下设置角度、能量、Cc、测量误差、扰动和补偿策略，不经工作区输入信号注入。
assert(ismember(p.arm,[0 1 2]) && p.frames==round(p.frames) && p.frames>=1);
in=Simulink.SimulationInput(m);
for t={names89(p),coeff87(p,mode,'X'),coeff87(p,mode,'Y'),fc85_coeffs(p,mode)}
    a=t{1};
    for k=fieldnames(a)',in=in.setVariable(k{1},a.(k{1}),'Workspace',m);end
end
if p.seedOffset~=0
    base=m;if strcmp(m,'WA89_Nav_NonMux'),base=[m '/Carrier'];end
    keys={'ThermalX','ThermalY','NoiseX','NoiseY'};
    for k=1:4
        in=in.setBlockParameter([base '/Condition/Source' keys{k}],'Seed',num2str(85100+k+p.seedOffset));
    end
end
in=in.setModelParameter('SimulationMode','accelerator','StopTime',num2str(p.frames*p.frame*p.Ts,17));
end
