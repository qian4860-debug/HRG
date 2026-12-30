function build95_fixed_mainpilot()
% 构建独立原生主链双音 WA95_Fixed_MainPilot.slx（零总线纯标量，严格冻结 zThr）。
root = fileparts(fileparts(mfilename('fullpath')));
m = 'WA95_Fixed_MainPilot';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard = onCleanup(@()close_system(m, 0));
set_param(m, 'Solver', 'FixedStepDiscrete', 'FixedStep', num2str(1/1700, 17), ...
    'StopTime', '18', 'EnableMultiTasking', 'off', 'ReturnWorkspaceOutputs', 'on', ...
    'AlgebraicLoopMsg', 'error', 'SaveTime', 'off', 'SaveOutput', 'on', ...
    'SaveFormat', 'Dataset', 'OutputSaveName', 'yout', ...
    'Description', '#95-A 定点主链双音 CORDIC + 二步定点牛顿反演');
g = plant83Graph(m);
fixed95_mainpilot_graph(g,case93(200,50,1,0));
names = {'IA1','QA1','IA2','QA2','IB1','QB1','IB2','QB2','T_hat','enabled'};
for i = 1:numel(names)
    set_param([m '/' names{i}], 'SampleTime', num2str(1/1700, 17), 'Interpolate', 'off');
end
g.finish();
set_param(m, 'SimulationCommand', 'update');
save_system(m, fullfile(root, 'final', [m '.slx']));
fprintf('Built %s.slx\n', m);
end
