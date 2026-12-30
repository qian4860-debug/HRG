function build95_fixed_dac()
% 构建独立原生防饱和门控整形 DAC 模型 WA95_Fixed_DAC.slx（零总线纯标量）。
root = fileparts(fileparts(mfilename('fullpath')));
[p, ~, ~] = case92(200, 50, 50);
m = 'WA95_Fixed_DAC';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard = onCleanup(@()close_system(m, 0));
set_param(m, 'Solver', 'FixedStepDiscrete', 'FixedStep', num2str(p.Ts, 17), ...
    'StopTime', '0.05', 'EnableMultiTasking', 'off', 'ReturnWorkspaceOutputs', 'on', ...
    'AlgebraicLoopMsg', 'error', 'SaveTime', 'off', 'SaveOutput', 'on', ...
    'SaveFormat', 'Dataset', 'OutputSaveName', 'yout', ...
    'Description', '#95-A 定点防饱和门控整形DAC（支持14/16/20bit与round/ef1_aw/def2_res_aw，零过载复开尖峰）');
ws = get_param(m, 'ModelWorkspace');
decay = exp(-1 / (p.fs * p.tauDrive));
area  = (p.tauDrive * p.fs) * (1 - decay);
assignin(ws, 'v94_dacFS',   65536);
assignin(ws, 'v94_dacPos',  32767);
assignin(ws, 'v94_dacNeg', -32768);
assignin(ws, 'v94_dacMode', 2);
assignin(ws, 'v94_dacA1',   2 * cos(2*pi / 200));
assignin(ws, 'v91_decay',   decay);
assignin(ws, 'v91_area',    area);

g = plant83Graph(m);
fixed95_dac_graph(g, p, true);
for nm = {'command_V', 'gate'}
    set_param([m '/' nm{1}], 'SampleTime', num2str(p.Ts, 17), 'Interpolate', 'off');
end
g.finish();
set_param(m, 'SimulationCommand', 'update');
save_system(m, fullfile(root, 'final', [m '.slx']));
fprintf('Built %s.slx\n', m);
end
