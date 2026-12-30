function build95_models
% 在完整工程副本中按依赖顺序重建十一份原生模型。
% Explicit rebuild only, in a scratch copy of the full project.
% run95() never calls this function.
build95_pipe;build95_trim;build95_aaf;build95_af1g;
build95_fixed_dac;build95_fixed_direction;build95_control;
build95_fixed_mainpilot;build95_fixed_readout;
build95_fixed_nav;build95_thermal;
end
