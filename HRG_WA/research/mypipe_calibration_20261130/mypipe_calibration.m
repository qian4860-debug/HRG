function out = mypipe_calibration(action, varargin)
% MYPIPE_CALIBRATION 流水线 ADC 前景校准。每行对应同一输入孔径，各列从首级到末级。
% D 是从 0 开始的自然序号码；标定输入单位为差分满量程 Vpp，零点居中。
% fit(D,x,bits[,spec]) 和 apply(D,model) 保留原调用。详见第 64 号报告。
if nargin == 0
    action = 'demo';
end
switch lower(action)
    case 'demo'
        out = mypipe_calibration_demo();
    case 'nominal'
        out = nominal(varargin{:});
    case 'fit'
        out = fitWeights(varargin{:});
    case 'apply'
        out = decode(varargin{:});
    case {'plant','simulate'}
        out = mypipe_stage_model(action,varargin{:});
    case {'quantize','applyfixed','export'}
        out = mypipe_lut(action,varargin{:});
    case 'capture'
        out = readCapture(varargin{:});
    case 'score'
        out = scoreRecord(varargin{:});
    otherwise
        error('mypipe:UnknownAction','未知的校准操作。');
end
end

function model = nominal(bits,spec)
% centers 是各级信号坐标下的重建值，gains 是归一化残差斜率。实测传入实际合法码表。
validateattributes(bits,{'numeric'},{'vector','real','finite','integer','>=',1,'<=',8});
bits = double(bits(:)');
capacity = 2.^bits;
if nargin < 2
    spec.gains = capacity(1:end-1)/2;
    spec.centers = arrayfun(@(n) ((0:n-1)' + 0.5)/n - 0.5,capacity,'UniformOutput',false);
    spec.outputBits = sum(bits) - numel(bits) + 1;
end
validateattributes(spec.outputBits,{'numeric'},{'scalar','integer','>=',1,'<=',24});
assert(iscell(spec.centers) && numel(spec.centers)==numel(bits) && ...
    isnumeric(spec.gains) && isreal(spec.gains) && numel(spec.gains)==numel(bits)-1 && ...
    all(isfinite(spec.gains(:)) & spec.gains(:)>0),'检查每级码表、级间斜率和极性。');
model.bits = bits;
model.gains = double(spec.gains(:)');
model.products = [1 cumprod(model.gains)];
assert(all(isfinite(model.products) & model.products>0),'级间增益累积溢出。');
model.centers = cell(1,numel(bits));
for j = 1:numel(bits)
    c = spec.centers{j};
    validateattributes(c,{'numeric'},{'real','finite','nonempty','vector'});
    assert(numel(c)>=2 && numel(c)<=capacity(j),'有效地址数超出所给码宽。');
    model.centers{j} = double(c(:));
end
model.levels = cellfun(@numel,model.centers);
model.outputBits = double(spec.outputBits);
model.bias = 0;
model.correction = cellfun(@(c) zeros(size(c)),model.centers,'UniformOutput',false);
model.observed = cellfun(@(c) true(size(c)),model.centers,'UniformOutput',false);
model.schemaVersion = 2;
model.profile = 'custom';
model.metadata = struct();
model.minHits = 8;
model.ridge = 4;
model.minSamples = 128;
model.minSpanFS = 0.7;
fields = {'profile','metadata','minHits','ridge','minSamples','minSpanFS'};
for j = 1:numel(fields)
    name = fields{j};
    if isfield(spec,name), model.(name) = spec.(name); end
end
assert((ischar(model.profile) && isrow(model.profile) && ~isempty(model.profile)) || ...
    (isstring(model.profile) && isscalar(model.profile) && strlength(model.profile)>0),'profile 须为名称。');
model.profile = char(model.profile);
validateattributes(model.metadata,{'struct'},{'scalar'});
validateattributes(model.minHits,{'numeric'},{'scalar','real','finite','integer','positive'});
validateattributes(model.ridge,{'numeric'},{'scalar','real','finite','positive'});
validateattributes(model.minSamples,{'numeric'},{'scalar','integer','finite','>=',2});
validateattributes(model.minSpanFS,{'numeric'},{'scalar','real','finite','>',0,'<',1});
end

function model = fitWeights(d,reference,bits,varargin)
% 低命中码的修正预先固定为零；只拟合可训练的列。截距不正则化。
model = nominal(bits,varargin{:});
validateattributes(reference,{'numeric'},{'nonempty','vector','real','finite','>=',-0.5,'<',0.5});
reference = double(reference(:));
n = numel(reference);
assert(size(d,1)==n && n>=model.minSamples,'有效样本数或对齐关系不符合训练配置。');
assert(max(reference)-min(reference)>=model.minSpanFS,'标定输入跨度小于训练配置。');
base = decode(d,model);
addr = double(d) + [0 cumsum(model.levels(1:end-1))] + 1;
row = repmat((1:n)',1,numel(model.bits));
A = sparse(row(:),addr(:),1,n,sum(model.levels));
counts = full(sum(A,1))';
active = counts>=model.minHits;
assert(any(active),'没有达到 minHits 的级码。');
X = [sparse(ones(n,1)), A(:,active)];
% 每个完整 one-hot 级与截距天然有一个公共偏置自由度。其余秩亏提示激励关联。
fullStage = cellfun(@all,mat2cell(active | counts==0,model.levels,1));
gram = full(X'*X);
tol = size(gram,1)*eps(max(1,norm(gram,'fro')));
rankObserved = rank(gram,tol);
rankExpected = size(X,2)-nnz(fullStage);
model.excitation = struct('observedRank',rankObserved,'expectedRank',rankExpected, ...
    'extraNullity',max(0,rankExpected-rankObserved),'gaugeModes',nnz(fullStage), ...
    'gramTolerance',tol);
reg = [sparse(nnz(active),1),sqrt(model.ridge)*speye(nnz(active))];
w = [X; reg] \ [reference-base.x; zeros(nnz(active),1)];
delta = zeros(size(counts));
delta(active) = w(2:end);
model.bias = w(1);
model.correction = mat2cell(delta,model.levels,1)';
model.observed = mat2cell(active,model.levels,1)';
model.counts = mat2cell(counts,model.levels,1)';
model.trainRows = n;
model.trainRange = [min(reference) max(reference)];
end

function out = decode(d,model)
% 输出 x 是归一化重构值；code 是限幅后偏移二进制整数；另报缺少训练的地址。
mypipe_check_digits(d,model.levels);
n = size(d,1);
x = repmat(double(model.bias),n,1);
out.stageFallback = false(size(d));
for j = 1:numel(model.bits)
    a = double(d(:,j))+1;
    x = x + model.centers{j}(a)/model.products(j) + model.correction{j}(a);
    out.stageFallback(:,j) = ~model.observed{j}(a);
end
count = 2^model.outputBits;
out.x = x;
out.saturated = x < -0.5 | x >= 0.5;
out.code = min(count-1,max(0,floor((x+0.5)*count)));
out.covered = ~any(out.stageFallback,2);
end

function rec = readCapture(source,model,vfs,varargin)
% source 为已对拍的表或 CSV。保留原始行及缺拍，令无效行的码或电压可以是 NaN。
% 必需列 sample_id、vin_diff_v、valid、overload、d1...dK；可选第 4 参数为有序列名。
validateattributes(vfs,{'numeric'},{'real','scalar','finite','positive'});
if istable(source), t = source; else, t = readtable(source); end
nStage = numel(model.bits);
if ismember('profile',t.Properties.VariableNames)
    assert(all(string(t.profile)==string(model.profile),'all'), ...
        'mypipe:Profile','采集表的 profile 与工程配置不一致。');
end
rec.profile = model.profile;
names = cellstr(compose('d%d',1:nStage));
if ~isempty(varargin), names = cellstr(string(varargin{1})); end
reserved = {'sample_id','vin_diff_v','valid','overload'};
assert(numel(names)==nStage && numel(unique(names))==nStage && ...
    ~any(ismember(names,reserved)) && all(ismember([reserved(:);names(:)],t.Properties.VariableNames)), ...
    '需提供标记及每级唯一的原始码列。');
columns = [reserved(:); names(:)];
for j = 1:numel(columns)
    v = t.(columns{j});
    assert((isnumeric(v) || islogical(v)) && isreal(v) && iscolumn(v) && ~isempty(v),...
        '数据列 %s 必须为每行一个实数。',columns{j});
end
rawId = t.sample_id;
assert(all(rawId>=0 & rawId<flintmax),'sample_id 超出精确整数范围。');
rec.id = double(rawId);
assert(all(isfinite(rec.id) & rec.id==fix(rec.id)) && all(diff(rec.id)>0),...
    'sample_id 必须严格递增且唯一。');
assert(all(ismember(t.valid,[0 1])) && all(ismember(t.overload,[0 1])),...
    'valid 和 overload 必须为 0 或 1。');
rec.valid = logical(t.valid);
rec.overload = logical(t.overload);
rec.keep = rec.valid & ~rec.overload;
rec.x = double(t.vin_diff_v)/double(vfs);
assert(all(isfinite(rec.x(rec.valid))),'有效行缺少已知参考输入。');
% 逐列转 double，避免整型与浮点混拼的隐式窄化。
rec.d = zeros(height(t),nStage);
for j = 1:nStage, rec.d(:,j) = double(t.(names{j})); end
if any(rec.valid), mypipe_check_digits(rec.d(rec.valid,:),model.levels); end
rec.missingIds = sum(diff(rec.id)-1);
end

function m = scoreRecord(rec,model,toneBin)
% 对整段偶数长相干记录评分；丢拍/无效行仍计入统计，禁用此段的 FFT。
% 过载但有码的帧保留在输出频谱中。误差同时报告所有有效行和去过载的行。
validateattributes(toneBin,{'numeric'},{'integer','scalar','positive','finite'});
if isfield(rec,'profile') && isfield(model,'profile')
    assert(strcmp(rec.profile,model.profile),'mypipe:Profile','数据与系数的 profile 不一致。');
end
n = numel(rec.id);
m.rows = n;
m.invalid = nnz(~rec.valid);
m.overload = nnz(rec.overload);
m.usable = nnz(rec.keep);
m.missingIds = rec.missingIds;
m.fallback = 0;
m.fallbackPerStage = zeros(1,numel(model.bits));
m.coverage = NaN;
m.saturated = 0;
m.rmseLsb = NaN;
m.cleanRmseLsb = NaN;
m.sndrDb = NaN;
m.sfdrDbc = NaN;
m.spectrumValid = false;
if ~any(rec.valid), return; end
v = rec.valid;
if isfield(model,'lut')
    dec = mypipe_lut('applyfixed',rec.d(v,:),model);
else
    dec = decode(rec.d(v,:),model);
end
m.fallback = nnz(~dec.covered);
m.fallbackPerStage = sum(dec.stageFallback,1);
m.coverage = mean(dec.covered);
m.saturated = nnz(dec.saturated);
count = 2^model.outputBits;
y = (double(dec.code)+0.5)/count-0.5;
err = (y-rec.x(v))*count;
m.rmseLsb = sqrt(mean(err.^2));
clean = ~rec.overload(v);
if any(clean), m.cleanRmseLsb = sqrt(mean(err(clean).^2)); end
if m.invalid>0 || m.missingIds>0 || mod(n,2)~=0 || toneBin>=n/2, return; end
power = abs(fft(y-mean(y))).^2;
bins = power(2:n/2+1);
bins(end) = bins(end)/2;
pTone = bins(toneBin);
if pTone==0, return; end
bins(toneBin) = 0;
m.sndrDb = 10*log10(pTone/sum(bins));
m.sfdrDbc = 10*log10(pTone/max(bins));
m.spectrumValid = true;
end
