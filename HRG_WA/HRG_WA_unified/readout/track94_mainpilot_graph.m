function track94_mainpilot_graph(g, p)
% 第94号主链带外正交双音(h1=5, h2=9 -> 34.0/61.2 kHz + Hann^2窗)两步牛顿非线性反演 + 变点自适应遗忘观测器纯标量原生子图。
% 与 readout/track94_mainpilot.m 逐帧比特等价：零总线、零黑盒、零矩阵增益。
h1 = 5; h2 = 9;
if isfield(p, 'pilotH1'), h1 = p.pilotH1; end
if isfield(p, 'pilotH2'), h2 = p.pilotH2; end
w1 = 2*pi*h1*p.f0 / p.fs;
w2 = 2*pi*h2*p.f0 / p.fs;
w0 = 2*pi*p.f0 / p.fs;
ratio = h2 / h1;

g.input({'IA1', 'QA1', 'IA2', 'QA2', 'IB1', 'QB1', 'IB2', 'QB2', 'T_hat', 'enabled'});
g.constant('Tref', 25);
g.constant('Zero', 0);
g.constant('Half', 0.5);
g.constant('LimT', 70);

g.sum('dT', '+-', 'T_hat', 'Tref');
g.op('Abs', 'AbsDT', {'dT'});
g.op('RelationalOperator', 'TempOKb', {'AbsDT', 'LimT'}, 'Operator', '<=');
g.op('DataTypeConversion', 'TempOK', {'TempOKb'}, 'OutDataTypeStr', 'double');
g.op('Switch', 'dTuse', {'dT', 'TempOK', 'Zero'}, 'Threshold', '0.5');

g.op('RelationalOperator', 'RdyB', {'enabled', 'Half'}, 'Operator', '>=');
g.op('DataTypeConversion', 'Rdy', {'RdyB'}, 'OutDataTypeStr', 'double');

for id = 'AB'
    g.sub(['Solve' id], @solve_ch_graph, p, id, w1, w2, h1, ratio);
    g.link(['Solve' id], ['I' id '1'], ['Q' id '1'], ['I' id '2'], ['Q' id '2'], 'dTuse');
end

g.prod('Valid', 'Rdy', 'TempOK', 'SolveA/3', 'SolveB/3');

for id = 'AB'
    g.sub(['Track' id], @adaptive_track_graph, p, id, w0);
    g.link(['Track' id], ['Solve' id '/1'], 'Valid', 'Rdy');
    g.sub(['SmoothTau' id], @smooth_tau_graph);
    g.link(['SmoothTau' id], ['Solve' id '/2'], 'Valid', 'Rdy');
end

g.sum('DiffRad', '+-', 'TrackA/2', 'TrackB/2');
g.gain('DiffMrad', 'DiffRad', 1000);

g.constant('TauTrip', 2.0);
g.op('Abs', 'AbsTauA', {'SmoothTauA'});
g.op('Abs', 'AbsTauB', {'SmoothTauB'});
g.op('RelationalOperator', 'OverA', {'AbsTauA', 'TauTrip'}, 'Operator', '>');
g.op('RelationalOperator', 'OverB', {'AbsTauB', 'TauTrip'}, 'Operator', '>');
g.op('Logic', 'AlarmB', {'OverA', 'OverB'}, 'Operator', 'OR', 'Inputs', '2');
g.op('DataTypeConversion', 'DelayAlarm', {'AlarmB'}, 'OutDataTypeStr', 'double');

g.op('RelationalOperator', 'FastAb', {'TrackA/3', 'Half'}, 'Operator', '>');
g.op('RelationalOperator', 'FastBb', {'TrackB/3', 'Half'}, 'Operator', '>');
g.op('Logic', 'FastB', {'FastAb', 'FastBb'}, 'Operator', 'OR', 'Inputs', '2');
g.op('DataTypeConversion', 'FastMode', {'FastB'}, 'OutDataTypeStr', 'double');

g.output({'fcA', 'fcB', 'diff_mrad', 'tauA_ns', 'tauB_ns', 'valid', 'delayAlarm', 'fastMode'}, ...
    {'TrackA/1', 'TrackB/1', 'DiffMrad', 'SmoothTauA', 'SmoothTauB', 'Valid', 'DelayAlarm', 'FastMode'});
end

function solve_ch_graph(g, p, id, w1, w2, h1, ratio)
fc0 = p.(['fc' id '0']);
tc  = p.(['tc' id]);
g.input({'I1', 'Q1', 'I2', 'Q2', 'dT'});
g.constant('Zero', 0);
g.constant('One', 1);
g.constant('SafeI', 0.1);
g.constant('MinAmp', 0.02);
g.constant('MaxAmp', 0.85);
g.constant('Fc0', fc0);

% 幅度合法检查
g.prod('I1sq', 'I1', 'I1'); g.prod('Q1sq', 'Q1', 'Q1');
g.sum('M1sq', '++', 'I1sq', 'Q1sq'); g.op('Math', 'Amp1', {'M1sq'}, 'Operator', 'sqrt');
g.prod('I2sq', 'I2', 'I2'); g.prod('Q2sq', 'Q2', 'Q2');
g.sum('M2sq', '++', 'I2sq', 'Q2sq'); g.op('Math', 'Amp2', {'M2sq'}, 'Operator', 'sqrt');

cmp_d(g, 'Lo1', 'Amp1', '>=', 'MinAmp');
cmp_d(g, 'Hi1', 'Amp1', '<=', 'MaxAmp');
cmp_d(g, 'Lo2', 'Amp2', '>=', 'MinAmp');
cmp_d(g, 'Hi2', 'Amp2', '<=', 'MaxAmp');
g.prod('OkMag', 'Lo1', 'Hi1', 'Lo2', 'Hi2');

g.op('Switch', 'sI1', {'I1', 'OkMag', 'SafeI'}, 'Threshold', '0.5');
g.op('Switch', 'sQ1', {'Q1', 'OkMag', 'Zero'},  'Threshold', '0.5');
g.op('Switch', 'sI2', {'I2', 'OkMag', 'SafeI'}, 'Threshold', '0.5');
g.op('Switch', 'sQ2', {'Q2', 'OkMag', 'Zero'},  'Threshold', '0.5');

g.op('Trigonometry', 'Phi1m', {'sQ1', 'sI1'}, 'Operator', 'atan2');
g.op('Trigonometry', 'Phi2m', {'sQ2', 'sI2'}, 'Operator', 'atan2');

% 标称离散极点 a0(T) = (2*pi*fc0/fs) / (1 + tc*dT)
g.gain('Drift', 'dT', tc);
g.sum('R', '++', 'One', 'Drift');
g.constant('Abase', 2*pi*fc0 / p.fs);
g.op('Product', 'a0', {'Abase', 'R'}, 'Inputs', '*/');

g.sub('P1_0', @pole_phi_sens_graph, w1); g.link('P1_0', 'a0');
g.sub('P2_0', @pole_phi_sens_graph, w2); g.link('P2_0', 'a0');

g.sum('RawD1', '+-', 'Phi1m', 'P1_0/1');
g.sum('RawD2', '+-', 'Phi2m', 'P2_0/1');
g.sub('WrapD1', @wrap_pi_graph); g.link('WrapD1', 'RawD1');
g.sub('WrapD2', @wrap_pi_graph); g.link('WrapD2', 'RawD2');

g.gain('RatP1', 'P1_0/1', ratio); g.sum('NomComb', '+-', 'P2_0/1', 'RatP1');
g.gain('RatD1', 'WrapD1', ratio); g.sum('DelComb', '+-', 'WrapD2', 'RatD1');
g.sum('TargetComb', '++', 'NomComb', 'DelComb');

% 两步展开牛顿迭代（纯前馈标量 DAG，无代数环）
g.sub('Newton1', @newton_step_graph, w1, w2, ratio);
g.link('Newton1', 'a0', 'TargetComb');
g.sub('Newton2', @newton_step_graph, w1, w2, ratio);
g.link('Newton2', 'Newton1', 'TargetComb');

g.prod('aR', 'Newton2', 'R');
g.gain('F25Raw', 'aR', p.fs / (2*pi));

% 回推纯路径时延 tau_ns
g.sub('P1_f', @pole_phi_sens_graph, w1); g.link('P1_f', 'Newton2');
g.sum('TauRadRaw', '+-', 'Phi1m', 'P1_f/1');
g.sub('TauRad', @wrap_pi_graph); g.link('TauRad', 'TauRadRaw');
g.gain('TauRaw', 'TauRad', -1e9 / (2*pi*h1*p.f0));

% +-10% 合法极点区间保护
g.constant('FcLo', 0.90 * fc0);
g.constant('FcHi', 1.10 * fc0);
cmp_d(g, 'AboveLo', 'F25Raw', '>=', 'FcLo');
cmp_d(g, 'BelowHi', 'F25Raw', '<=', 'FcHi');
g.prod('OkAll', 'OkMag', 'AboveLo', 'BelowHi');

g.op('Switch', 'F25Out', {'F25Raw', 'OkAll', 'Fc0'},  'Threshold', '0.5');
g.op('Switch', 'TauOut', {'TauRaw', 'OkAll', 'Zero'}, 'Threshold', '0.5');
g.output({'f25', 'tau_ns', 'ok'}, {'F25Out', 'TauOut', 'OkAll'});
end

function newton_step_graph(g, w1, w2, ratio)
g.input({'a', 'targetComb'});
g.sub('P1', @pole_phi_sens_graph, w1); g.link('P1', 'a');
g.sub('P2', @pole_phi_sens_graph, w2); g.link('P2', 'a');
g.gain('RatP1', 'P1/1', ratio); g.sum('Comb', '+-', 'P2/1', 'RatP1');
g.sum('Gval', '+-', 'Comb', 'targetComb');
g.gain('RatK1', 'P1/2', ratio); g.sum('Dgda', '+-', 'P2/2', 'RatK1');
g.op('Product', 'StepRaw', {'Gval', 'Dgda'}, 'Inputs', '*/');
g.gain('MaxStep', 'a',  0.20);
g.gain('MinStep', 'a', -0.20);
g.op('MinMax', 'CapHi', {'StepRaw', 'MaxStep'}, 'Function', 'min', 'Inputs', '2');
g.op('MinMax', 'Step',  {'CapHi',   'MinStep'}, 'Function', 'max', 'Inputs', '2');
g.sum('ANext', '+-', 'a', 'Step');
g.output({'aNext'}, {'ANext'});
end

function pole_phi_sens_graph(g, w)
g.input({'a'});
g.constant('One', 1);
g.gain('NegA', 'a', -1);
g.op('Math', 'Z', {'NegA'}, 'Operator', 'exp');
g.gain('Zcos', 'Z', cos(w));
g.gain('Zsin', 'Z', sin(w));
g.sum('Re', '+-', 'One', 'Zcos');
g.gain('Im', 'Zsin', -1);
g.op('Trigonometry', 'Phi', {'Im', 'Re'}, 'Operator', 'atan2');
g.prod('Re2', 'Re', 'Re');
g.prod('Im2', 'Im', 'Im');
g.sum('Den', '++', 'Re2', 'Im2');
g.op('Product', 'Dphida', {'Zsin', 'Den'}, 'Inputs', '*/');
g.output({'phi', 'dphida'}, {'Phi', 'Dphida'});
end

function wrap_pi_graph(g)
g.input({'x'});
g.op('Trigonometry', 'S', {'x'}, 'Operator', 'sin');
g.op('Trigonometry', 'C', {'x'}, 'Operator', 'cos');
g.op('Trigonometry', 'Y', {'S', 'C'}, 'Operator', 'atan2');
g.output({'y'}, {'Y'});
end

function adaptive_track_graph(g, p, id, w0)
fc0 = p.(['fc' id '0']);
thr = 0.0004 * fc0;
z0 = exp((-2*pi/p.fs) * fc0);
phi0 = atan2(-z0*sin(w0), 1 - z0*cos(w0));

g.input({'x', 'valid', 'rdy'});
g.constant('Fc0', fc0);
g.constant('Zero', 0);
g.constant('One', 1);
g.constant('Two', 2);
g.constant('Four', 4);
g.constant('Ten', 10);
g.constant('ThrPos',  thr);
g.constant('ThrNeg', -thr);
g.constant('AlphaSlow', 1/32);
g.constant('AlphaFast', 0.5);

g.block('UnitDelay', 'StateS',  'InitialCondition', num2str(fc0, 17), 'SampleTime', '-1');
g.block('UnitDelay', 'PosHit',  'InitialCondition', '0', 'SampleTime', '-1');
g.block('UnitDelay', 'NegHit',  'InitialCondition', '0', 'SampleTime', '-1');
g.block('UnitDelay', 'FastRem', 'InitialCondition', '0', 'SampleTime', '-1');

g.sum('Err', '+-', 'x', 'StateS');
g.op('RelationalOperator', 'IsPos', {'Err', 'ThrPos'}, 'Operator', '>');
g.op('RelationalOperator', 'IsNeg', {'Err', 'ThrNeg'}, 'Operator', '<');

g.sum('PosPlus', '++', 'PosHit', 'One');
g.op('MinMax', 'PosCap', {'PosPlus', 'Four'}, 'Function', 'min', 'Inputs', '2');
g.op('Switch', 'PosAct', {'PosCap', 'IsPos', 'Zero'}, 'Criteria', 'u2 ~= 0');

g.sum('NegPlus', '++', 'NegHit', 'One');
g.op('MinMax', 'NegCap', {'NegPlus', 'Four'}, 'Function', 'min', 'Inputs', '2');
g.op('Switch', 'NegAct', {'NegCap', 'IsNeg', 'Zero'}, 'Criteria', 'u2 ~= 0');

g.op('RelationalOperator', 'HitPos2', {'PosAct', 'Two'}, 'Operator', '>=');
g.op('RelationalOperator', 'HitNeg2', {'NegAct', 'Two'}, 'Operator', '>=');
g.op('Logic', 'TrigFast', {'HitPos2', 'HitNeg2'}, 'Operator', 'OR', 'Inputs', '2');

g.sum('FastMinus', '+-', 'FastRem', 'One');
g.op('MinMax', 'FastDec', {'FastMinus', 'Zero'}, 'Function', 'max', 'Inputs', '2');
g.op('Switch', 'FastAct', {'Ten', 'TrigFast', 'FastDec'}, 'Criteria', 'u2 ~= 0');

g.op('RelationalOperator', 'UseFast', {'FastAct', 'Zero'}, 'Operator', '>');
g.op('Switch', 'Alpha', {'AlphaFast', 'UseFast', 'AlphaSlow'}, 'Criteria', 'u2 ~= 0');
g.prod('StepS', 'Alpha', 'Err');
g.sum('SAct', '++', 'StateS', 'StepS');

% valid==1 时更新，否则保持；rdy==0 时复位到标称初值
g.op('Switch', 'SVal',    {'SAct',    'valid', 'StateS'},  'Threshold', '0.5');
g.op('Switch', 'PosVal',  {'PosAct',  'valid', 'PosHit'},  'Threshold', '0.5');
g.op('Switch', 'NegVal',  {'NegAct',  'valid', 'NegHit'},  'Threshold', '0.5');
g.op('Switch', 'FastVal', {'FastAct', 'valid', 'FastRem'}, 'Threshold', '0.5');

g.op('Switch', 'SOut',    {'SVal',    'rdy', 'Fc0'},  'Threshold', '0.5');
g.op('Switch', 'PosOut',  {'PosVal',  'rdy', 'Zero'}, 'Threshold', '0.5');
g.op('Switch', 'NegOut',  {'NegVal',  'rdy', 'Zero'}, 'Threshold', '0.5');
g.op('Switch', 'FastOut', {'FastVal', 'rdy', 'Zero'}, 'Threshold', '0.5');

g.wire('SOut',    'StateS');
g.wire('PosOut',  'PosHit');
g.wire('NegOut',  'NegHit');
g.wire('FastOut', 'FastRem');

% 计算基频相移增量 phi(s) - phi(fc0)
g.gain('ExpArg', 'SOut', -2*pi / p.fs);
g.op('Math', 'Z', {'ExpArg'}, 'Operator', 'exp');
g.gain('Zcos', 'Z', cos(w0));
g.gain('Zsin', 'Z', -sin(w0));
g.sum('Re', '+-', 'One', 'Zcos');
g.op('Trigonometry', 'PhiNow', {'Zsin', 'Re'}, 'Operator', 'atan2');
g.constant('Phi0', phi0);
g.sum('PhiDelta', '+-', 'PhiNow', 'Phi0');

g.op('RelationalOperator', 'FastFlagB', {'FastOut', 'Zero'}, 'Operator', '>');
g.op('DataTypeConversion', 'FastFlag', {'FastFlagB'}, 'OutDataTypeStr', 'double');

g.output({'s', 'phi', 'fastFlag'}, {'SOut', 'PhiDelta', 'FastFlag'});
end

function smooth_tau_graph(g)
g.input({'x', 'valid', 'rdy'});
g.constant('Zero', 0);
g.block('UnitDelay', 'Prev', 'InitialCondition', '0', 'SampleTime', '-1');
g.sum('Err', '+-', 'x', 'Prev');
g.gain('Inc', 'Err', 1/32);
g.sum('Upd', '++', 'Prev', 'Inc');
g.op('Switch', 'Val', {'Upd', 'valid', 'Prev'}, 'Threshold', '0.5');
g.op('Switch', 'Out', {'Val', 'rdy',   'Zero'}, 'Threshold', '0.5');
g.wire('Out', 'Prev');
g.output({'y'}, {'Out'});
end

function cmp_d(g, n, x, op, y)
g.op('RelationalOperator', ['cmp_' n], {x, y}, 'Operator', op);
g.op('DataTypeConversion', n, {['cmp_' n]}, 'OutDataTypeStr', 'double');
end
