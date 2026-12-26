function in=input91(m,p,mode,caseId)
assert(endsWith(m,['N' num2str(p.n91)]),'建图时钟与参数必须一致');
assert(ismember(p.arm,[0 1 2]) && p.frames==round(p.frames) && p.frames>=1);
in=Simulink.SimulationInput(m);
% 导航模型必须单独加载本机资格，缺省拦截，不能从补偿表反推是否允许发布。
if contains(m,'Nav') || contains(m,'Trim')
    qualified=0;
    if nargin>=4 && isscalar(caseId) && ismember(caseId,1:35)
        qualified=support91(caseId);
    end
    in=in.setVariable('qualified91',qualified,'Workspace',m);
end
for t={names91(p),coeff90(p,mode,'X'),coeff90(p,mode,'Y'),fc85_coeffs(p,mode)}
    a=t{1};
    for k=fieldnames(a)',in=in.setVariable(k{1},a.(k{1}),'Workspace',m);end
end
if isfield(p,'seedOffset') && p.seedOffset~=0
    base=m;if contains(m,'Nav') || contains(m,'Trim'),base=[m '/Carrier'];end
    keys={'ThermalX','ThermalY','NoiseX','NoiseY'};
    for k=1:4
        in=in.setBlockParameter([base '/Condition/Source' keys{k}],'Seed',num2str(85100+k+p.seedOffset));
    end
end
in=in.setModelParameter('SimulationMode','accelerator','StopTime',num2str(p.frames*p.frame*p.Ts,17));
end
