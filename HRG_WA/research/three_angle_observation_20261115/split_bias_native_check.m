function score=split_bias_native_check(folder,mode,c,L,weights,raw,corrected,caseNumber)
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
% 原生帧级复验。复用电气与控制模型的 Estimate，实时计算 Stokes 角、机体角及漂移积分。
% 冻结系数由离线标定入口在验证频差范围后装载。研究副本沿用全帧有效假设。
model=['hrg_bias_' mode]; outDir=fullfile(folder,'split_bias_models');
if ~isfolder(outDir),mkdir(outDir);end
file=fullfile(outDir,[model '.slx']);
if caseNumber==6
    wa82_parameters(model,outDir,struct('c',c,'L',L,'biasWeights',weights));
end
    load_system(file);closeModel=onCleanup(@() closeIfLoaded(model)); %#ok<NASGU>
in=Simulink.SimulationInput(model);in=in.setVariable('c',c,'Workspace',model);
in=in.setVariable('L',L,'Workspace',model);in=in.setVariable('biasWeights',weights,'Workspace',model);
out=wa82_sim(in); delta=max(abs(out.biasAngles-[raw corrected]),[],1);
assert(all(delta<1e-8));
score=struct('case_index',caseNumber,'frames',size(raw,1),'max_raw_corrected_delta_rad',delta);
end

function closeIfLoaded(name)
if bdIsLoaded(name),close_system(name,0);end
end
