function in = input94(m, p, b, opts)
% 第94号零外部见证口仿真输入配置器（WA94_M2_N200 与 WA94_Nav_N200 共用，0 个外部输入端口！）。
if nargin < 4 || isempty(opts), opts = struct(); end
g = b.id; n = p.n91;
in = input91(m, p, 2);

if startsWith(m, 'WA94_Nav')
    scenario = "clean";
    if isfield(opts, 'scenario'), scenario = opts.scenario; end
    cfg = names92(p, b.phase, frozen92(n, b.unit), scenario);
    for key = fieldnames(cfg)'
        in = in.setVariable(key{1}, cfg.(key{1}), 'Workspace', m);
    end
end

% DAC 参数默认 16b def2_res_aw（可切换 14b/16b/20b 与 mode=0/1/2）
dacBits = 16; if isfield(opts, 'dacBits'), dacBits = opts.dacBits; end
dacMode = 2;  if isfield(opts, 'dacMode'), dacMode = opts.dacMode; end
in = in.setVariable('v94_dacFS',   2^dacBits,           'Workspace', m);
in = in.setVariable('v94_dacPos',  2^(dacBits-1) - 1,   'Workspace', m);
in = in.setVariable('v94_dacNeg', -2^(dacBits-1),       'Workspace', m);
in = in.setVariable('v94_dacMode', dacMode,             'Workspace', m);
in = in.setVariable('v94_dacA1',   2 * cos(2*pi / n),   'Workspace', m);

% ADC 参数默认 16b span=2V（可切换 14b/16b/20b 与实测 mypipe2217/2255+CIC 等效噪声）
adcBits = 16; if isfield(opts, 'adcBits'), adcBits = opts.adcBits; end
adcSpan = 2.0;
in = in.setVariable('v94_adcScale', 2^adcBits / adcSpan, 'Workspace', m);
in = in.setVariable('v94_adcLim',   2^(adcBits - 1),     'Workspace', m);
in = in.setVariable('v94_adcInv',   adcSpan / 2^adcBits, 'Workspace', m);
if isfield(opts, 'adcNoiseV')
    in = in.setVariable('adc85', opts.adcNoiseV, 'Workspace', m);
end

% 主链带外双音 (13.6/34.0 kHz) 注入幅度与闭环差模跟踪开关
pilotAmp = 0.12; if isfield(opts, 'pilotAmp'), pilotAmp = opts.pilotAmp; end
trackOn  = 0;    if isfield(opts, 'track'),    trackOn  = opts.track;    end
in = in.setVariable('v94_pilotAmp', pilotAmp, 'Workspace', m);
in = in.setVariable('v94_track',    trackOn,  'Workspace', m);

% 物理极点突变与动态角速率注入（同 #93 g7-g12，可由 opts.step/flip 覆写）
aStep = 0; aFlip = 0;
if g == 7, aStep = 0.0006; aFlip = -2 * aStep; end
if g == 8, aStep = -0.0006; end
if g == 9, aStep = 0.0006; end
if isfield(opts, 'step'), aStep = opts.step; end
if isfield(opts, 'flip'), aFlip = opts.flip; end
in = in.setVariable('step94',   aStep,            'Workspace', m);
in = in.setVariable('flip94',   aFlip,            'Workspace', m);
in = in.setVariable('motion94', double(g > 10),   'Workspace', m);
end
