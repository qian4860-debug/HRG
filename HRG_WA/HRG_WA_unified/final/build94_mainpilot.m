function build94_mainpilot()
% 构建独立主链带外正交双音(13.6/34.0 kHz)非线性反演与变点自适应观测器 WA94_MainPilot_DualTone.slx。
root = fileparts(fileparts(mfilename('fullpath')));
[p, ~, ~] = case92(200, 50, 50);
m = 'WA94_MainPilot_DualTone';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard = onCleanup(@()close_system(m, 0));
set_param(m, 'Solver', 'FixedStepDiscrete', 'FixedStep', num2str(1/1700, 17), ...
    'StopTime', '4', 'EnableMultiTasking', 'off', 'ReturnWorkspaceOutputs', 'on', ...
    'AlgebraicLoopMsg', 'error', 'SaveTime', 'off', 'SaveOutput', 'on', ...
    'SaveFormat', 'Dataset', 'OutputSaveName', 'yout', ...
    'Description', '第94号主链带外正交双音(2f0/5f0)两步牛顿反演与变点自适应极点观测器');
g = plant83Graph(m);
track94_mainpilot_graph(g, p);
names = {'IA1', 'QA1', 'IA2', 'QA2', 'IB1', 'QB1', 'IB2', 'QB2', 'T_hat', 'enabled'};
for k = 1:numel(names)
    set_param([m '/' names{k}], 'SampleTime', num2str(1/1700, 17), 'Interpolate', 'off');
end
g.finish();
set_param(m, 'SimulationCommand', 'update');
save_system(m, fullfile(root, 'final', [m '.slx']));
fprintf('Built %s.slx\n', m);
end
