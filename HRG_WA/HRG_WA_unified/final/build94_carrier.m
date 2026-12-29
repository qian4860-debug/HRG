function build94_carrier(n)
% 构建第94号零外部见证口主链带外双音载波整机 WA94_M2_N200.slx（零总线纯标量）。
if nargin < 1, n = 200; end
root = fileparts(fileparts(mfilename('fullpath')));
[p, ~] = case93(n, 50, 1, 0);
src = sprintf('WA92_EF_N%d', n);
m   = sprintf('WA94_M2_N%d', n);
assert(~bdIsLoaded(src) && ~bdIsLoaded(m));
scratch = tempname; mkdir(scratch);
tmp = fullfile(scratch, [m '.slx']);
copyfile(which([src '.slx']), tmp);
load_system(tmp);
closeNew = onCleanup(@()close_system(m, 0));

ws = get_param(m, 'ModelWorkspace');
assignin(ws, 'v94_dacFS',    65536);
assignin(ws, 'v94_dacPos',   32767);
assignin(ws, 'v94_dacNeg',  -32768);
assignin(ws, 'v94_dacMode',  2);
assignin(ws, 'v94_dacA1',    2 * cos(2*pi / n));
assignin(ws, 'v94_adcScale', 32768);
assignin(ws, 'v94_adcLim',   32768);
assignin(ws, 'v94_adcInv',   1 / 32768);
assignin(ws, 'v94_pilotAmp', 0.12);
assignin(ws, 'v94_track',    0);
assignin(ws, 'step94',       0);
assignin(ws, 'flip94',       0);
assignin(ws, 'motion94',     0);

set_param(m, 'Solver', 'FixedStepDiscrete', 'FixedStep', num2str(p.Ts, 17), 'StopTime', '2.2', ...
    'EnableMultiTasking', 'off', 'AlgebraicLoopMsg', 'error', 'ReturnWorkspaceOutputs', 'on', ...
    'SaveTime', 'off', 'SaveOutput', 'on', 'SaveFormat', 'Dataset', 'OutputSaveName', 'yout', ...
    'Description', '#94 M2 零外部见证口主链带外双音自闭环 + 防饱和D-EF12 + 参数化ADC');

patch94_carrier(m, p);
set_param(m, 'SimulationCommand', 'update');
save_system(m);
clear closeNew
copyfile(tmp, fullfile(root, 'final', [m '.slx']));
delete(tmp); rmdir(scratch); rehash;
fprintf('Built %s.slx\n', m);
end
