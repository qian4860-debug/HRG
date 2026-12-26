function in=input92(m,p,phase,f,scenario)
% 未显式指定合格记录不允许发布。正常试验用 "clean"。
if nargin<5,scenario="missing";end
assert(p.n91==f.n && isscalar(phase) && isfinite(phase));
assert(endsWith(m,['N' num2str(f.n)]) && startsWith(m,'WA92_Nav'));
assert(p.frames>0 && p.frames==round(p.frames) && p.frame==4*p.n91);
if strcmp(scenario,'wrong')
    if f.center==50,alt=29;else,alt=2;end
    other=case91(f.n,alt,0);p.splitCal=other.splitCal;p.slopeCal=other.slopeCal;scenario="clean";
end
mode=2;
in=Simulink.SimulationInput(m);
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
a=names92(p,phase,f,scenario);
for k=fieldnames(a)',in=in.setVariable(k{1},a.(k{1}),'Workspace',m);end
in=in.setModelParameter('SimulationMode','accelerator','StopTime',num2str(p.frames*p.frame*p.Ts,17));
end
