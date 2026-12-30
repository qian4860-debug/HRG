function fixed95_dac_graph(g, p, outAll)
% #95-A Q24 V, Q22 e, Q22 coefficient, exact Q44 product, analog RC unchanged.
% 第94号防饱和门控整形 DAC 纯标量原生子图（支持 14b AD9707 / 16b / 20b DAC11001B）。
% 复用 ModelWorkspace 参数：v94_dacFS, v94_dacPos, v94_dacNeg, v94_dacMode, v94_dacA1, v91_decay, v91_area。
% mode=0: 裸取整(round); mode=1: 1阶防饱和门控误差传递(ef1_aw); mode=2: 2阶防饱和谐振带通误差反馈(def2_res_aw)。
if nargin < 3, outAll = true; end
g.input({'command_V', 'gate'});
g.constant('Zero', 0);
g.constant('Half', 0.5);
g.op('RelationalOperator', 'GateOn', {'gate', 'Half'}, 'Operator', '>=');

% 抗饱和预处理：输入电压先映射到物理码字范围再叠加有界误差反馈
g.gain('VScale','command_V',2^24);
g.op('Rounding','VRnd',{'VScale'},'Operator','round');
g.op('Saturate','VCode',{'VRnd'},'LowerLimit','-8388608','UpperLimit','8388607');
g.gain('VIn','VCode',2^-24);
g.op('Gain', 'LSBraw', {'VIn'}, 'Gain', 'v94_dacFS', 'Multiplication', 'Element-wise(K.*u)');
g.op('Saturate', 'LSBlim', {'LSBraw'}, 'LowerLimit', 'v94_dacNeg', 'UpperLimit', 'v94_dacPos');

g.delay('R1', p.Ts);
g.delay('R2', p.Ts);
g.delay('Held', p.Ts);

g.op('Gain', 'A1Raw', {'R1'}, 'Gain', 'round(v94_dacA1*2^22)', 'Multiplication', 'Element-wise(K.*u)');
g.op('Rounding','A1Times',{'A1Raw'},'Operator','round');
g.gain('A1R1','A1Times',2^-22);
g.sum('FB2', '+-', 'A1R1', 'R2');
g.block('Constant', 'ModeConst', 'Value', 'v94_dacMode');
g.op('Switch', 'FB12', {'FB2', 'ModeConst', 'R1'}, 'Threshold', '1.5');
g.op('Switch', 'FBsel', {'FB12', 'ModeConst', 'Zero'}, 'Threshold', '0.5');

g.sum('Req', '++', 'LSBlim', 'FBsel');
g.op('Rounding', 'Nearest', {'Req'}, 'Operator', 'round');
g.op('Saturate', 'Qact', {'Nearest'}, 'LowerLimit', 'v94_dacNeg', 'UpperLimit', 'v94_dacPos');
g.op('Switch', 'Code', {'Qact', 'GateOn', 'Zero'}, 'Criteria', 'u2 ~= 0');

% 量化残差防饱和钳位 + 关窗严格冻结
g.sum('RemRaw', '+-', 'Req', 'Qact');
g.op('Saturate', 'E1', {'RemRaw'}, 'LowerLimit', '-0.5', 'UpperLimit', '0.5');
g.op('Saturate', 'E2', {'RemRaw'}, 'LowerLimit', '-1.5', 'UpperLimit', '1.5');
g.op('Switch', 'E12', {'E2', 'ModeConst', 'E1'}, 'Threshold', '1.5');
g.op('Switch', 'Esel', {'E12', 'ModeConst', 'Zero'}, 'Threshold', '0.5');

g.op('Switch', 'NextR1', {'Esel', 'GateOn', 'R1'}, 'Criteria', 'u2 ~= 0');
g.wire('NextR1', 'R1');
g.op('Switch', 'R2act', {'R1', 'ModeConst', 'Zero'}, 'Threshold', '1.5');
g.op('Switch', 'NextR2', {'R2act', 'GateOn', 'R2'}, 'Criteria', 'u2 ~= 0');
g.wire('NextR2', 'R2');

% 模拟 RC 重建与跨槽余尾（与 dac91 物理一致）
g.op('Gain', 'Volt', {'Code'}, 'Gain', '1/v94_dacFS', 'Multiplication', 'Element-wise(K.*u)');
g.sum('ErrRC', '+-', 'Held', 'Volt');
g.op('Gain', 'Tail', {'ErrRC'}, 'Gain', 'v91_decay', 'Multiplication', 'Element-wise(K.*u)');
g.sum('AtEnd', '++', 'Volt', 'Tail');
g.wire('AtEnd', 'Held');
g.op('Gain', 'Area', {'ErrRC'}, 'Gain', 'v91_area', 'Multiplication', 'Element-wise(K.*u)');
g.sum('Average', '++', 'Volt', 'Area');

if outAll
    g.output({'voltage_V', 'code_LSB', 'carry_LSB'}, {'Average', 'Code', 'NextR1'});
else
    g.output({'V'}, {'Average'});
end
end
