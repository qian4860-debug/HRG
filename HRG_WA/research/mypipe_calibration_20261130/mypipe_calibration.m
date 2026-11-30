function out = mypipe_calibration(action, varargin)
% MYPIPE_CALIBRATION 用已知输入做流水线 ADC 前景数字校准。
% mypipe_calibration('demo') 运行 2255 和 2217 的独立仿真。
% model = mypipe_calibration('fit', Dtrain, xTrain, bits)
% [通过 out.x 和 out.code 取结果] out = mypipe_calibration('apply', D, model)
% D 每行是一笔样本，各列为对齐后的一级到末级自然码（从 0 开始）。
% xTrain 为已知校准输入，以差分满量程 Vpp 归一化，范围 [-0.5,0.5)。
% fit 可额外接收 spec，含 gains、centers 和 outputBits。
% gains 是差分量程归一化后的级间增益，centers 是逐级重建值表。
% bits 需与已确认的 Virtuoso 逐级码宽一致。demo 采用设计候选。
if nargin == 0
    action = 'demo';
end
switch lower(action)
    case 'demo'
        out = runDemo();
    case 'fit'
        out = fitWeights(varargin{:});
    case 'apply'
        out = decode(varargin{:});
    otherwise
        error('mypipe:UnknownAction', 'Use demo, fit, or apply.');
end
end

function result = runDemo()
% 每个工程分别训练和保存参数。训练为已知均匀输入，验证为独立相干正弦。
profiles = {[4 3 3 3 3 3], [4 4 4 4 4]};
chips = {'2255', '2217'};
for p = 1:numel(profiles)
    bits = profiles{p};
    outputBits = sum(bits) - numel(bits) + 1;
    rng(41 + p, 'twister');
    stages = numel(bits) - 1;
    plant.gainError = linspace(0.0035, -0.002, stages);
    plant.offset = linspace(0.0004, -0.0003, stages);
    plant.apertureOffset = 7e-5;
    plant.inputNoiseRms = 0.28 / 2^outputBits;
    plant.dacError = cell(1, stages);
    for j = 1:stages
        plant.dacError{j} = 0.0011 * randn(2^bits(j), 1);
    end
    % 理想转换整码检查可帮助发现数字重构的极性、边界及 off-by-one。
    ideal = plant;
    ideal.gainError(:) = 0;
    ideal.offset(:) = 0;
    ideal.apertureOffset = 0;
    ideal.inputNoiseRms = 0;
    ideal.dacError = cellfun(@(a) zeros(size(a)), plant.dacError, ...
        'UniformOutput', false);
    count = 2^outputBits;
    exact = (0:count-1)';
    ref = (exact + 0.37) / count - 0.5;
    [idealCodes, idealValid] = samplePipeline(ref, bits, ideal);
    nominal = makeNominal(bits);
    idealOut = decode(idealCodes, nominal);
    assert(all(idealValid) && isequal(idealOut.code, exact), 'Ideal code check failed.');

    ref = ((0:131071)' + 0.5) / 131072 - 0.5;
    [trainD, trainValid] = samplePipeline(ref, bits, plant);
    trainD = trainD(trainValid, :);
    cal = fitWeights(trainD, ref(trainValid), bits);

    rng(440 + p, 'twister');
    m = 16384;
    k = 173;
    x = 0.476 * sin(2*pi*k*(0:m-1)'/m + 0.31);
    [testD, valid] = samplePipeline(x, bits, plant);
    assert(all(valid), 'Clipping or residue overload in holdout.');
    base = decode(testD, nominal);
    corrected = decode(testD, cal);
    before = assess(x, base, k, outputBits);
    after = assess(x, corrected, k, outputBits);
    assert(after.rmseLsb < before.rmseLsb && after.sndrDb > before.sndrDb, ...
        'Calibration did not improve the holdout.');
    fprintf('LTC%s-model %d-bit, valid train %d, holdout %d\n', ...
        chips{p}, outputBits, nnz(trainValid), m);
    fprintf('  RMS %.3f -> %.3f LSB, SNDR %.2f -> %.2f dB, SFDR %.2f -> %.2f dBc\n', ...
        before.rmseLsb, after.rmseLsb, before.sndrDb, after.sndrDb, ...
        before.sfdrDbc, after.sfdrDbc);
    fprintf('  holdout rows with untrained stage codes (nominal fallback): %d\n', ...
        nnz(~corrected.covered));
    result(p).profile = chips{p}; %#ok<AGROW>
    result(p).before = before;
    result(p).after = after;
    result(p).fit = cal;
    result(p).trainValid = nnz(trainValid);
    result(p).holdoutCovered = nnz(corrected.covered);
end
end

function model = makeNominal(bits, spec)
validateattributes(bits, {'numeric'}, {'vector','integer','finite','>=',2,'<=',8});
bits = double(bits(:)');
model.bits = bits;
model.levels = 2.^bits;
if nargin < 2
    spec.gains = model.levels(1:end-1)/2;
    spec.centers = arrayfun(@(n) ((0:n-1)' + 0.5)/n - 0.5, ...
        model.levels, 'UniformOutput', false);
    spec.outputBits = sum(bits) - numel(bits) + 1;
end
validateattributes(spec.outputBits, {'numeric'}, {'scalar','integer','>=',1,'<=',24});
assert(numel(spec.centers) == numel(bits) && numel(spec.gains) == numel(bits)-1, ...
    'Provide one DAC table per stage and one gain per residue stage.');
assert(all(isfinite(spec.gains(:)) & spec.gains(:) > 0), 'Normalize gain polarity first.');
for j = 1:numel(bits)
    validateattributes(spec.centers{j}, {'numeric'}, ...
        {'vector','real','finite','numel',model.levels(j)});
    spec.centers{j} = spec.centers{j}(:);
end
model.centers = spec.centers;
model.outputBits = spec.outputBits;
model.products = [1 cumprod(spec.gains(:)')];
model.bias = 0;
model.correction = cellfun(@(a) zeros(a,1), num2cell(model.levels), ...
    'UniformOutput', false);
model.observed = cellfun(@(a) true(a,1), num2cell(model.levels), ...
    'UniformOutput', false);
end

function model = fitWeights(d, reference, bits, varargin)
% 名义位权 + 每级逐码修正。岭正则把稀有或未出现的码拉向名义权重。
% 已知校准电压提供增益和零点基准。校准电压须排除过量程与无效帧。
model = makeNominal(bits, varargin{:});
validateattributes(reference, {'numeric'}, {'vector','real','finite','>=',-0.5,'<',0.5});
reference = double(reference(:));
assert(size(d,1) == numel(reference) && numel(reference) >= 128, ...
    'Use at least 128 aligned, valid, known-reference samples.');
assert(max(reference)-min(reference) >= 0.7, 'Training span must cover at least 70%% FS.');
base = decode(d, model);
sampleCount = size(d,1);
levels = model.levels;
address = double(d) + [0 cumsum(levels(1:end-1))] + 1;
indices = repmat((1:sampleCount)', 1, numel(levels));
features = sparse(indices(:), address(:), 1, sampleCount, sum(levels));
% 截距用已知输入的平均值估计。正则项使逐级表的共同偏置自由度稳定。
design = [sparse(ones(sampleCount,1)), features];
ridge = [sparse(sum(levels),1), sqrt(4)*speye(sum(levels))];
parameters = [design; ridge] \ [reference - base.x; zeros(sum(levels),1)];
model.bias = parameters(1);
model.correction = mat2cell(parameters(2:end), levels, 1)';
for j = 1:numel(levels)
    codeCounts = accumarray(double(d(:,j))+1, 1, [levels(j),1]);
    model.observed{j} = codeCounts >= 8;
    model.correction{j}(~model.observed{j}) = 0;
end
end

function out = decode(d, model)
% 仅用粗码、末级码和冻结的系数，可部署到 LUT + 加法器。
validateattributes(d, {'numeric'}, {'2d','real','nonempty','integer','finite'});
assert(size(d,2) == numel(model.bits), 'Stage code column count does not match model.');
x = zeros(size(d,1),1) + model.bias;
covered = true(size(x));
for j = 1:numel(model.bits)
    level = model.levels(j);
    digit = double(d(:,j));
    assert(all(digit >= 0 & digit < level), 'Stage code outside supported range.');
    q = model.centers{j}(digit+1);
    x = x + q/model.products(j) + model.correction{j}(digit+1);
    covered = covered & model.observed{j}(digit+1);
end
count = 2^model.outputBits;
out.x = x;
out.code = min(count-1, max(0, floor((x+0.5)*count)));
out.covered = covered;
out.saturated = x < -0.5 | x >= 0.5;
end

function [d, valid] = samplePipeline(x, bits, plant)
% 注入首级/级间增益、DAC 逐码误差、失调及输入噪声。
% 残差越界需标记。后端数字校准无法恢复已被裁切的样本。
u = x + plant.apertureOffset + plant.inputNoiseRms * randn(size(x));
d = zeros(numel(x), numel(bits));
valid = true(size(x));
for j = 1:numel(bits)
    levels = 2^bits(j);
    valid = valid & (u >= -0.5 & u < 0.5);
    d(:,j) = min(levels-1, max(0, floor((u+0.5)*levels)));
    if j < numel(bits)
        center = (d(:,j)+0.5)/levels - 0.5;
        q = center + plant.dacError{j}(d(:,j)+1);
        u = (levels/2) * (1+plant.gainError(j)) .* (u-q) + plant.offset(j);
    end
end
end

function metric = assess(x, decoded, toneBin, bits)
% 频谱采用实际整数输出码，输入误差采用饱和后的码中心。
count = 2^bits;
y = (decoded.code + 0.5) / count - 0.5;
metric.rmseLsb = sqrt(mean((y-x).^2)) * count;
bins = abs(fft(y-mean(y))).^2;
tail = bins(2:numel(y)/2+1);
tail(end) = tail(end)/2;
signal = tail(toneBin);
tail(toneBin) = 0;
metric.sndrDb = 10*log10(signal/sum(tail));
metric.sfdrDbc = 10*log10(signal/max(tail));
end
