function models = tdm_build(outDir)
% Generate the two native Simulink block diagrams and save their default data.
arguments
    outDir (1,:) char = fullfile(fileparts(mfilename('fullpath')), 'models')
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(fileparts(mfilename('fullpath'))))),'tools','wa82'));
if ~isfolder(outDir), mkdir(outDir); end
models = {'hrg_tdm_separate', 'hrg_tdm_shared'};
for k = 1:numel(models)
    m = models{k};
    wa82_parameters(m,outDir,struct('c',tdm_config(k==2)));
end
end
