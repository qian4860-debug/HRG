function in=input90(m,p,mode)
% 第90号统一 Simulink.SimulationInput 构造器（兼容三模式 Joint、Nav_NonMux、87Opt、88Opt）。
assert(ismember(p.arm,[0 1 2]) && p.frames==round(p.frames) && p.frames>=1);
in=Simulink.SimulationInput(m);
for t={names90(p),coeff90(p,mode,'X'),coeff90(p,mode,'Y'),fc85_coeffs(p,mode)}
    a=t{1};
    for k=fieldnames(a)',in=in.setVariable(k{1},a.(k{1}),'Workspace',m);end
end
if isfield(p,'seedOffset') && p.seedOffset~=0
    base=m;if contains(m,'Nav'),base=[m '/Carrier'];end
    keys={'ThermalX','ThermalY','NoiseX','NoiseY'};
    for k=1:4
        in=in.setBlockParameter([base '/Condition/Source' keys{k}],'Seed',num2str(85100+k+p.seedOffset));
    end
end
in=in.setModelParameter('SimulationMode','accelerator','StopTime',num2str(p.frames*p.frame*p.Ts,17));
end
