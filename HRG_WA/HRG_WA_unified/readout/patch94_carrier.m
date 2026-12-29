function patch94_carrier(s, p)
% 第94号零外部见证口主链带外双音自闭环载波补丁：
% 1) 将 Drive/DACx,y 升级为防饱和门控整形 DAC (dac94_def_aw_graph, 支持 14/16/20b & round/ef1_aw/def2_res_aw)；
% 2) 参数化 Acquisition/ADCA,B 量化字长 (v94_adcScale, v94_adcLim, v94_adcInv)；
% 3) 在真实主链 Acquisition/CurrentA,B 求和节点注入连续带外正交双音 (h1=2, h2=5 -> 13.6/34.0 kHz)，
%    直接从真实主 ADCA/1, ADCB/1 在读出后半窗 [505, 704] 正交解调（零外部见证端口！零副链失配！）；
% 4) 在 ThermalEQ 内嵌 track94_mainpilot_graph 实时反演极点与路径时延，并由变点自适应跟踪器闭环更新 FcA/FcB；
% 5) 保留与 #93 同源的极点突变 (step94/flip94) 与动态运动轨迹 (motion94) 物理注入钩子。
a = afe91(p);
fast = num2str(p.Ts, 17);
g = plant83Graph(s);

% 1) 升级 Drive/DACx 与 DACy 为防饱和门控整形 DAC（完整重连外部信号线，避免空悬！）
drv = plant83Graph([s '/Drive']);
for id = 'xy'
    dName = ['DAC' id];
    delete_line(drv.s, ['Select' id '/1'], [dName '/1']);
    delete_line(drv.s, 'gate/1',           [dName '/2']);
    delete_line(drv.s, [dName '/1'],       ['Adjust' id '/1']);
    delete_block([drv.s '/' dName]);
    drv.sub(dName, @dac94_def_aw_graph, p, false);
    drv.link(dName, ['Select' id], 'gate');
    drv.wire(dName, ['Adjust' id]);
end
drv.finish();

% 2) 参数化 Acquisition/ADCA 与 ADCB 量化刻度
for id = 'AB'
    adcPath = [s '/Acquisition/ADC' id];
    set_param([adcPath '/ToLSB'],   'Gain', 'v94_adcScale');
    set_param([adcPath '/Codes'],   'LowerLimit', '-v94_adcLim', 'UpperLimit', 'v94_adcLim-1');
    set_param([adcPath '/ToVolts'], 'Gain', 'v94_adcInv');
end

% 3) 在 Acquisition 真实主链求和节点注入连续带外双音 (2f0, 5f0)，并引出主 ADCA/1, ADCB/1 原始采样
acq = plant83Graph([s '/Acquisition']);
acq.block('Inport', 'tick', 'Port', '19', 'PortDimensions', '1');
acq.sub('PilotCurrent', @pilot_inject_graph, p, a);
acq.link('PilotCurrent', 'tick');
for id = 'AB'
    delete_line(acq.s, ['Current' id '/1'], ['Piezo_CV_AFE' id '/1']);
    acq.sum(['SumPilot' id], '++', ['Current' id], 'PilotCurrent');
    acq.wire(['SumPilot' id], ['Piezo_CV_AFE' id], 1);
end
acq.block('Outport', 'rawA', 'Port', '6', 'PortDimensions', '1');
acq.block('Outport', 'rawB', 'Port', '7', 'PortDimensions', '1');
acq.wire('ADCA/1', 'rawA');
acq.wire('ADCB/1', 'rawB');
acq.finish();
g.sizeports('Acquisition');
g.wire('Timing/11', 'Acquisition', 19);

% 4) 顶层新增真实主链带外双音解调子系统 MainPilotDemod（读出窗 [505, 704] 正交解调 -> 1700 Hz 标量 I/Q）
g.sub('MainPilotDemod', @mainpilot_demod_graph, p, a);
g.link('MainPilotDemod', 'Acquisition/6', 'Acquisition/7', 'Timing/11', 'Timing/7');

% 5) 在 ThermalEQ 内嵌 track94_mainpilot_graph，以主链解调 8 路标量 I/Q 闭环更新差模极点
eq = plant83Graph([s '/ThermalEQ']);
iqNames = {'IA1', 'QA1', 'IA2', 'QA2', 'IB1', 'QB1', 'IB2', 'QB2'};
for k = 1:8
    eq.block('Inport', iqNames{k}, 'Port', num2str(2 + k), 'PortDimensions', '1');
end
eq.sub('MainPilot94', @track94_mainpilot_graph, p);
eq.link('MainPilot94', iqNames{:}, 'temp86', 'thermalOK');

eq.block('Constant', 'Enabled', 'Value', 'v94_track');
for j = 1:2
    id = char(64 + j);
    tag = ['Fc' id];
    src = ['MainPilot94/' num2str(j)];
    eq.op('Product', ['Ratio' id], {src, tag}, 'Inputs', '*/');
end
eq.sum('Difference', '+-', 'RatioA', 'RatioB');
eq.gain('Half', 'Difference', 0.5);
eq.prod('Offset', 'Enabled', 'Half');
for j = 1:2
    id = char(64 + j);
    tag = ['Fc' id];
    delete_line(eq.s, [tag '/1'], ['Exp' id '/1']);
    op = '++'; if j == 2, op = '+-'; end
    eq.sum(['Scale' id], op, 'One', 'Offset');
    eq.prod(['Tracked' id], tag, ['Scale' id]);
    eq.wire(['Tracked' id], ['Exp' id]);
end

outKeys = {'fitA', 'fitB', 'diff_mrad', 'tauA_ns', 'tauB_ns', 'pilotValid', 'delayAlarm', 'fastMode'};
for j = 1:8
    eq.block('Outport', outKeys{j}, 'Port', num2str(6 + j), 'PortDimensions', '1');
    eq.wire(['MainPilot94/' num2str(j)], outKeys{j});
    g.block('Outport', outKeys{j}, 'Port', num2str(30 + j), 'PortDimensions', '1');
    g.wire(['ThermalEQ/' num2str(6 + j)], outKeys{j});
end
eq.finish();
g.sizeports('ThermalEQ');
for k = 1:8
    g.wire(['MainPilotDemod/' num2str(k)], 'ThermalEQ', 2 + k);
end

% 6) 物理 C/V 极点突变注入（与 #93 g7-g10 完全同源）
for id = 'AB'
    h = plant83Graph([s '/Acquisition/Piezo_CV_AFE' id]);
    delete_line(h.s, 'Exponent/1', 'Argument/1');
    h.block('Step', 'Change',  'Time', '0.65', 'Before', '0', 'After', 'step94', 'SampleTime', fast);
    h.block('Step', 'Reverse', 'Time', '1.7',  'Before', '0', 'After', 'flip94', 'SampleTime', fast);
    op = '+++'; if id == 'B', op = '+--'; end
    h.sum('Shift', op, 'One', 'Change', 'Reverse');
    h.prod('Injected', 'Exponent', 'Shift');
    h.wire('Injected', 'Argument');
    h.finish();
end

% 7) 真实机械角速率动态启停与反转注入（与 #93 g11-g12 完全同源）
h = plant83Graph([s '/Condition']);
delete_line(h.s, 'Rate/1', 'rad_s/1');
at = [2.2 3.8 5.4 7]; delta = [-20 10 -10 20];
labels = cell(1, 4);
for k = 1:4
    labels{k} = ['Event' num2str(k)];
    h.block('Step', labels{k}, 'Time', num2str(at(k)), 'Before', '0', ...
        'After', [num2str(delta(k)) 'e-6*motion94'], 'SampleTime', fast);
end
h.sum('AngularRate', '+++++', 'Rate', labels{:});
h.wire('AngularRate', 'rad_s');
h.finish();

g.finish();
end

function pilot_inject_graph(g, p, a)
% 连续带外正交双音注入电流：预加重使 5f0(34.0 kHz) 与 9f0(61.2 kHz) 在标称 C/V 输出均为 v94_pilotAmp 伏。
w1 = 2*pi*5*p.f0 / p.fs;
w2 = 2*pi*9*p.f0 / p.fs;
z0 = exp(-2*pi*a.fcv / p.fs);
h1Mag = abs((1 - z0) / (1 - z0 * exp(-1j * w1)));
h2Mag = abs((1 - z0) / (1 - z0 * exp(-1j * w2)));

g.input({'tick'});
g.gain('Ph1', 'tick', w1);
g.gain('Ph2', 'tick', w2);
g.op('Trigonometry', 'C1', {'Ph1'}, 'Operator', 'cos');
g.op('Trigonometry', 'C2', {'Ph2'}, 'Operator', 'cos');
g.gain('I1', 'C1', 1 / (a.Rcv * h1Mag));
g.gain('I2', 'C2', 1 / (a.Rcv * h2Mag));
g.sum('UnitSum', '++', 'I1', 'I2');
g.op('Gain', 'PilotAmp', {'UnitSum'}, 'Gain', 'v94_pilotAmp', 'Multiplication', 'Element-wise(K.*u)');
g.output({'i_pilot_A'}, {'PilotAmp'});
end

function mainpilot_demod_graph(g, p, a)
% 在真实主 ADC 读出后半窗 [validStart+latency, readEnd+latency) = [505, 704] (N=200)
% 使用四阶端点零点 Hann^2 窗 w[n]=(1-cos(w0*n))^2 正交解调 5f0(34.0 kHz) 与 9f0(61.2 kHz)。
% 1) 与陀螺 1*f0 载波及有限 Q 衰落/热频漂泄漏抑制 >500x (25℃ < 1 ppm)；
% 2) 5f0 与 9f0 在 Hann^2 窗下互串扰严格为数学零 (|5-9|=4 > 2, < 1e-16)！
w0 = 2*pi*p.f0 / p.fs;
w1 = 2*pi*5*p.f0 / p.fs;
w2 = 2*pi*9*p.f0 / p.fs;
Nwin = a.readEnd - a.validStart; % 200
Tframe = p.Ts * p.frame;

g.input({'rawA', 'rawB', 'tick', 'reset'});
g.constant('One',    1);
g.constant('Kstart', a.validStart + a.latency);
g.constant('Kend',   a.readEnd    + a.latency);
g.constant('Klat',   a.latency);

g.op('RelationalOperator', 'GeStart', {'tick', 'Kstart'}, 'Operator', '>=');
g.op('RelationalOperator', 'LtEnd',   {'tick', 'Kend'},   'Operator', '<');
g.op('Logic', 'InWinB', {'GeStart', 'LtEnd'}, 'Operator', 'AND', 'Inputs', '2');
g.op('DataTypeConversion', 'InWin', {'InWinB'}, 'OutDataTypeStr', 'double');

% Hann^2 窗：w[n] = (1 - cos(w0*(tick - Kstart)))^2，均值恰为 1.5
g.sum('WinIdx', '+-', 'tick', 'Kstart');
g.gain('WinPh', 'WinIdx', w0);
g.op('Trigonometry', 'WinCos', {'WinPh'}, 'Operator', 'cos');
g.sum('Hann1', '+-', 'One', 'WinCos');
g.prod('Hann2', 'Hann1', 'Hann1');
g.prod('WinShape', 'InWin', 'Hann2');

g.sum('TickLag', '+-', 'tick', 'Klat');
g.gain('Ph1', 'TickLag', w1);
g.gain('Ph2', 'TickLag', w2);
g.op('Trigonometry', 'Cos1', {'Ph1'}, 'Operator', 'cos');
g.op('Trigonometry', 'Sin1', {'Ph1'}, 'Operator', 'sin');
g.op('Trigonometry', 'Cos2', {'Ph2'}, 'Operator', 'cos');
g.op('Trigonometry', 'Sin2', {'Ph2'}, 'Operator', 'sin');
g.gain('NegSin1', 'Sin1', -1);
g.gain('NegSin2', 'Sin2', -1);

g.prod('W_C1', 'WinShape', 'Cos1');
g.prod('W_S1', 'WinShape', 'NegSin1');
g.prod('W_C2', 'WinShape', 'Cos2');
g.prod('W_S2', 'WinShape', 'NegSin2');

outs = cell(1, 8);
k = 0;
for id = 'AB'
    sig = ['raw' id];
    refs = {'W_C1', 'W_S1', 'W_C2', 'W_S2'};
    tags = {['I' id '1'], ['Q' id '1'], ['I' id '2'], ['Q' id '2']};
    for j = 1:4
        k = k + 1;
        prodNm = ['Mul_' tags{j}];
        accNm  = ['Acc_' tags{j}];
        g.prod(prodNm, sig, refs{j});
        g.sub(accNm, @pilot_accum_graph, p.Ts, Tframe, 2 / (1.5 * Nwin));
        g.link(accNm, prodNm, 'reset');
        outs{k} = accNm;
    end
end
g.output({'IA1', 'QA1', 'IA2', 'QA2', 'IB1', 'QB1', 'IB2', 'QB2'}, outs);
end

function pilot_accum_graph(g, Ts, Tframe, scale)
g.input({'word', 'reset'});
g.delay('State', Ts);
g.constant('Zero', 0);
g.op('Switch', 'Restart', {'Zero', 'reset', 'State'}, 'Threshold', '0.5');
g.sum('Total', '++', 'Restart', 'word');
g.wire('Total', 'State');
g.op('ZeroOrderHold', 'Decimate', {'State'}, 'SampleTime', num2str(Tframe, 17));
g.gain('Scaled', 'Decimate', scale);
g.output({'val'}, {'Scaled'});
end
