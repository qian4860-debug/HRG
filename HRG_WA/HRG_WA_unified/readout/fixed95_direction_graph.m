function fixed95_direction_graph(g)
% #95-A Q22 解耦变点方向状态机纯标量原生子图（严格冻结 zThr = 0.08485160462989885）。
% 与 readout/fixed95_direction.m 逐帧比特等价：零总线、零黑盒、零微分踢脚。
T = 1 / 1700;
g.input({'r80', 'r480', 'ready', 'angleValid', 'blank'});
g.constant('Zero', 0);
g.constant('One', 1);
S=2^22; % Q22, mrad/s. Temperature startup invalid data outside signed int24 width fail closed.
g.constant('MaxRate', 2);
for a = {'ready', 'angleValid', 'blank'}
    g.op('DataTypeConversion', [a{1} 'Num'], a, 'OutDataTypeStr', 'double');
end
cmp('OKready', 'readyNum', '==', 'One');
cmp('OKangle', 'angleValidNum', '==', 'One');
cmp('Clear',   'blankNum', '==', 'Zero');
for a = {'r80', 'r480'}
    k = a{1};
    g.op('Abs', ['Abs' k], {k});
    cmp(['OK' k], ['Abs' k], '<', 'MaxRate');
end
logic('Gate', 'AND', 'OKready', 'OKangle', 'Clear', 'OKr80', 'OKr480');
for id={'Fast','Slow'}
    k=id{1}; x='r80'; if strcmp(k,'Slow'),x='r480';end
    choose([k 'OK'],x,'Gate','Zero');
    g.gain([k 'Scale'],[k 'OK'],S);
    g.op('Rounding',[k 'Round'],{[k 'Scale']},'Operator','round');
    g.op('Saturate',k,{[k 'Round']},'LowerLimit','-8388608','UpperLimit','8388607');
end

% 连续有效窗口计数与断测后重置逻辑（严格沿用 #92 安全窗口）
g.delay('PrevRun', T);
g.sum('Increment', '++', 'PrevRun', 'One');
g.op('Saturate', 'CapRun', {'Increment'}, 'LowerLimit', '0', 'UpperLimit', '1155');
choose('Run', 'CapRun', 'Gate', 'Zero');
g.wire('Run', 'PrevRun');

cmp('HadData', 'PrevRun', '>', 'Zero');
g.op('Logic', 'NotGate', {'Gate'}, 'Operator', 'NOT', 'Inputs', '1');
logic('Drop', 'AND', 'HadData', 'NotGate');
g.delay('OldGap', T);
cmp('HadGap', 'OldGap', '>', 'Zero');
logic('Gapped', 'OR', 'Drop', 'HadGap');
g.op('DataTypeConversion', 'GapNum', {'Gapped'}, 'OutDataTypeStr', 'double');
g.wire('GapNum', 'OldGap');

g.constant('FirstWin', 475);
g.constant('FullWin', 1155);
cmp('FirstOK', 'Run', '>=', 'FirstWin');
cmp('FullOK',  'Run', '>=', 'FullWin');
cmp('NoGap',   'GapNum', '==', 'Zero');
logic('ColdOK', 'AND', 'NoGap', 'FirstOK');
logic('Filled', 'OR', 'FullOK', 'ColdOK');

% 严格冻结 zThr = 0.08485160462989885 一致性门限
g.sum('DiffFS', '+-', 'Fast', 'Slow');
g.op('Abs', 'Spread', {'DiffFS'});
g.constant('ZThr', floor(S*0.08485160462989885));
cmp('Agree', 'Spread', '<=', 'ZThr');
logic('Active', 'AND', 'Filled', 'Agree');

% 4 路纯标量滑动平均滤波器（全部为确定性有限长均值，零微分放大）
rolling('Slow', 340, 'Slow');
rolling('Slow',  68, 'Near');
rolling('Fast', 340, 'FastB');
rolling('Fast', 425, 'FastS');
g.gain('WFast', 'FastBMean', 7);
g.gain('WSlow', 'Slow',      3);
g.sum('Urev', '++', 'WFast', 'WSlow');

% 4 个标量状态寄存器（state, lastDir, revAge, cusum）
g.delay('PrevState', T);
g.delay('PrevLastDir', T);
g.block('UnitDelay', 'PrevRevAge', 'SampleTime', num2str(T, 17), 'InitialCondition', '9999');
g.delay('PrevCusum', T);

g.constant('MaxAge', 9999);
g.sum('AgePlus', '++', 'PrevRevAge', 'One');
g.op('Saturate', 'RevAgeInc', {'AgePlus'}, 'LowerLimit', '0', 'UpperLimit', '9999');

% 分支 1：当前 state == 0（保守确认器 + 撤销后快速反向重入）
cmp('IsZeroState', 'PrevState', '==', 'Zero');
g.op('Signum', 'SignSlow', {'SlowMean'});
g.op('Abs', 'AbsSlow', {'SlowMean'});
g.prod('ProdFastS', 'SignSlow', 'FastSMean');
g.prod('ProdSlowS', 'SignSlow', 'Slow');
g.constant('ThrSlow',  floor(S*0.0068));
g.constant('ThrFastS', floor(S*0.0040));
cmp('SignNZ',    'SignSlow',  '~=', 'Zero');
cmp('SlowBig',   'AbsSlow',   '>',  'ThrSlow');
cmp('FastSBig',  'ProdFastS', '>',  'ThrFastS');
cmp('SameSignS', 'ProdSlowS', '>',  'Zero');
logic('EnterStd', 'AND', 'SignNZ', 'SlowBig', 'FastSBig', 'SameSignS');

g.gain('OppDir', 'PrevLastDir', -1);
g.prod('RevFastP', 'OppDir', 'FastBMean');
g.prod('RevNearP', 'OppDir', 'NearMean');
g.prod('RevSlowP', 'OppDir', 'Slow');
g.constant('MaxRevAge',  600);
g.constant('ThrRevFast', floor(S*0.0060));
g.constant('ThrRevNear', floor(S*0.0040));
cmp('HasLast',   'PrevLastDir', '~=', 'Zero');
cmp('InRevWin',  'RevAgeInc',   '<=', 'MaxRevAge');
cmp('RevFastOK', 'RevFastP',    '>',  'ThrRevFast');
cmp('RevNearOK', 'RevNearP',    '>',  'ThrRevNear');
cmp('RevSlowOK', 'RevSlowP',    '>',  'Zero');
logic('EnterRev', 'AND', 'HasLast', 'InRevWin', 'RevFastOK', 'RevNearOK', 'RevSlowOK');
logic('EnterAny', 'OR',  'EnterStd', 'EnterRev');

choose('StRevOrZero',   'OppDir', 'EnterRev', 'Zero');
choose('StZeroBranch',  'SignSlow', 'EnterStd', 'StRevOrZero');
choose('LdRevOrKeep',   'OppDir', 'EnterRev', 'PrevLastDir');
choose('LdZeroBranch',  'SignSlow', 'EnterStd', 'LdRevOrKeep');
choose('AgeZeroBranch', 'MaxAge', 'EnterAny', 'RevAgeInc');

% 分支 2：当前 state ~= 0（独立单侧 Page-CUSUM 快速撤销器）
g.constant('KRef', round(10*S*0.0052));
g.constant('HThr', floor(10*S*0.38));
g.prod('AlignedU', 'PrevState', 'Urev');
g.sum('Deficit', '+-', 'KRef', 'AlignedU');
g.sum('CusumAdd', '++', 'PrevCusum', 'Deficit');
g.op('MinMax', 'CusumClip', {'CusumAdd', 'Zero'}, 'Function', 'max', 'Inputs', '2');
cmp('Revoke', 'CusumClip', '>', 'HThr');

choose('StNonZ',  'Zero',      'Revoke', 'PrevState');
choose('LdNonZ',  'PrevState', 'Revoke', 'PrevLastDir');
choose('AgeNonZ', 'Zero',      'Revoke', 'RevAgeInc');
choose('CusNonZ', 'Zero',      'Revoke', 'CusumClip');

% 合并 state==0 与 state~=0 分支
choose('StAct',  'StZeroBranch',  'IsZeroState', 'StNonZ');
choose('LdAct',  'LdZeroBranch',  'IsZeroState', 'LdNonZ');
choose('AgeAct', 'AgeZeroBranch', 'IsZeroState', 'AgeNonZ');
choose('CusAct', 'Zero',          'IsZeroState', 'CusNonZ');

% 非 Active 时置零状态与 CUSUM，并在 ~Gate 时清空 lastDir
choose('LdInact', 'PrevLastDir', 'Gate', 'Zero');
choose('StOut',   'StAct',  'Active', 'Zero');
choose('LdOut',   'LdAct',  'Active', 'LdInact');
choose('AgeOut',  'AgeAct', 'Active', 'MaxAge');
choose('CusOut',  'CusAct', 'Active', 'Zero');

g.wire('StOut',  'PrevState');
g.wire('LdOut',  'PrevLastDir');
g.wire('AgeOut', 'PrevRevAge');
g.wire('CusOut', 'PrevCusum');

g.op('Abs', 'ValidBit', {'StOut'});
g.gain('ReportSlow','SlowMean',1/S);
g.output({'direction', 'valid', 'slow_mrad_s'}, {'StOut', 'ValidBit', 'ReportSlow'});

    function choose(name, x, bit, y)
        g.op('Switch', name, {x, bit, y}, 'Criteria', 'u2 ~= 0');
    end
    function cmp(name, x, op, y)
        g.op('RelationalOperator', name, {x, y}, 'Operator', op);
    end
    function logic(name, op, varargin)
        g.op('Logic', name, varargin, 'Operator', op, 'Inputs', num2str(numel(varargin)));
    end
    function rolling(x, w, y)
        oldTap = [y 'Old']; z = [y 'Accum']; b = [y 'Add']; q = [y 'Sum'];
        g.op('Delay', oldTap, {x}, 'DelayLength', num2str(w), 'InitialCondition', '0', 'SampleTime', num2str(T, 17));
        g.delay(z, T);
        g.sum(b, '++', z, x);
        g.sum(q, '+-', b, oldTap);
        g.wire(q, z);
        g.constant([y 'Len'],w);
        g.op('Product',[y 'Quot'],{q,[y 'Len']},'Inputs','*/');
        g.op('Rounding',[y 'Mean'],{[y 'Quot']},'Operator','round');
    end
end
