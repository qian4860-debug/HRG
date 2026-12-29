function build94_nav(n)
% 构建第94号全通闭环导航整机 WA94_Nav_N200.slx（零外部见证端口，0 输入 / 76 纯标量输出）。
if nargin < 1, n = 200; end
root = fileparts(fileparts(mfilename('fullpath')));
[p, ~] = case93(n, 50, 1, 0);
src = sprintf('WA92_NavEF_N%d', n);
m   = sprintf('WA94_Nav_N%d', n);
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

set_param(m, 'Description', '#94 全通闭环导航整机：零外部见证口主链双音 + 防饱和D-EF12 + 解耦Page-CUSUM方向机');
patch94_carrier([m '/Carrier'], p);

g = plant83Graph(m);
g.sizeports('Carrier');
outKeys = {'fitA', 'fitB', 'diff_mrad', 'tauA_ns', 'tauB_ns', 'pilotValid', 'delayAlarm', 'fastMode'};
for k = 1:8
    g.block('Outport', outKeys{k}, 'Port', num2str(68 + k), 'PortDimensions', '1');
    g.wire(['Carrier/' num2str(30 + k)], outKeys{k});
end

sources = {'Guard/4', 'Guard/5', 'Guard/2', 'Guard/7', 'Guard/27'};
targets = {'motion', 'motionValid', 'slow'};
for k = 1:5, delete_line(m, sources{k}, ['Motion92/' num2str(k)]); end
for k = 1:3, delete_line(m, ['Motion92/' num2str(k)], [targets{k} '/1']); end
delete_block([m '/Motion92']);
g.sub('Motion94', @direction94_graph);
g.link('Motion94', sources{:});
for k = 1:3, g.wire(['Motion94/' num2str(k)], targets{k}); end
g.finish();

set_param(m, 'SimulationCommand', 'update');
save_system(m);
clear closeNew
copyfile(tmp, fullfile(root, 'final', [m '.slx']));
delete(tmp); rmdir(scratch); rehash;
fprintf('Built %s.slx\n', m);
end
