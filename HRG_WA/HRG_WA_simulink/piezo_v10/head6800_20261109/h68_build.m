function models = h68_build(outDir, models, configs, inspect, includeAdcDither, observeAngles)
% 生成三份 6800 Hz 原生 Simulink 模型，并把默认参数写入模型工作区。
% 只使用原生 Gain/Sum/Delay/Switch 等块，不生成 MATLAB Function 或 S-Function。
% Generate native Simulink diagrams and save their default model workspace.
arguments
    outDir (1,:) char = fullfile(fileparts(mfilename('fullpath')), 'models')
    models (1,:) cell = {'hrg_6800_continuous', 'hrg_6800_tdm_shared', 'hrg_6800_tdm_separate'}
    configs (1,:) cell = {}
    inspect (1,1) logical = false
    includeAdcDither (1,1) logical = false
    observeAngles (1,1) logical = false
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(fileparts(mfilename('fullpath'))))),'tools','wa82'));
if isempty(configs)
    modes = {'continuous','tdm_shared','tdm_separate'};
    configs = cellfun(@h68_config,modes,'UniformOutput',false);
end
assert(numel(models)==numel(configs),'Provide one configuration for each model name.');
if ~isfolder(outDir), mkdir(outDir); end
% 每个实验以独立标量 SLX 为拓扑源。检查结构选项，防止名称与求解图不一致。
for k=1:numel(models)
    m=models{k};
    flags=[contains(m,'inspect') || contains(m,'matched_') || contains(m,'readout_mismatch') || contains(m,'timing_study'), ...
        contains(m,'dither') || startsWith(m,{'hrg_dq_','hrg_periodic_','hrg_adc_','hrg_timing_'}), ...
        contains(m,'matched_angles') || startsWith(m,{'hrg_rc_','hrg_dq_','hrg_periodic_','hrg_joint_','hrg_adc_','hrg_timing_'})];
    assert(isequal(flags,[inspect includeAdcDither observeAngles]),'请选用与观察口及抖动配置匹配的原图 %s。',m);
    wa82_parameters(m,outDir,struct('c',configs{k}));
end
end
