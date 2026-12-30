function build95_fixed_direction()
% 构建独立原生解耦变点方向状态机 WA95_Fixed_Direction.slx（零总线纯标量，严格冻结 zThr）。
root = fileparts(fileparts(mfilename('fullpath')));
m = 'WA95_Fixed_Direction';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard = onCleanup(@()close_system(m, 0));
set_param(m, 'Solver', 'FixedStepDiscrete', 'FixedStep', num2str(1/1700, 17), ...
    'StopTime', '18', 'EnableMultiTasking', 'off', 'ReturnWorkspaceOutputs', 'on', ...
    'AlgebraicLoopMsg', 'error', 'SaveTime', 'off', 'SaveOutput', 'on', ...
    'SaveFormat', 'Dataset', 'OutputSaveName', 'yout', ...
    'Description', '#95-A 定点解耦Page-CUSUM方向状态机（严格冻结zThr=0.0848516，零微分踢脚）');
g = plant83Graph(m);
fixed95_direction_graph(g);
names = {'r80', 'r480', 'ready', 'angleValid', 'blank'};
for i = 1:numel(names)
    set_param([m '/' names{i}], 'SampleTime', num2str(1/1700, 17), 'Interpolate', 'off');
end
g.finish();
set_param(m, 'SimulationCommand', 'update');
save_system(m, fullfile(root, 'final', [m '.slx']));
fprintf('Built %s.slx\n', m);
end
