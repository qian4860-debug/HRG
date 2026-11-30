function out = mypipe_lut(action,varargin)
% 前景校准的部署路径。预先合并名义值和修正值，运行时仅做有符号查表、加法和限幅。
switch lower(action)
    case 'quantize'
        out = quantizeModel(varargin{:});
    case 'applyfixed'
        out = decodeFixed(varargin{:});
    case 'export'
        out = exportModel(varargin{:});
end
end

function f = quantizeModel(m,frac)
% 每个整数单位代表 2^-frac 差分满量程。round 的半整数向远离零方向舍入。
if nargin<2, frac = m.outputBits+6; end
validateattributes(frac,{'numeric'},{'scalar','real','integer','>=',m.outputBits,'<=',48});
frac = double(frac);
scale = 2^frac;
f.schemaVersion = 2;
f.bits = m.bits;
f.outputBits = m.outputBits;
f.levels = m.levels;
f.observed = m.observed;
f.fractionBits = frac;
f.profile = 'legacy';
if isfield(m,'profile'), f.profile = m.profile; end
s = numel(m.bits);
f.lut = cell(1,s);
f.wordBits = zeros(1,s);
bias = round(m.bias*scale);
% 这个保守上界同时覆盖任意加法树的中间节点及输出的半量程偏置。
bound = abs(bias) + scale/2;
for j = 1:s
    a = round((m.centers{j}/m.products(j)+m.correction{j})*scale);
    assert(all(isfinite(a)) && max(abs(a))<2^51,'系数超出精确量化范围。');
    f.lut{j} = int64(a(:));
    f.wordBits(j) = max(1,1+ceil(log2(max([0; a(:)+1; -a(:)]))));
    bound = bound + max(abs(a));
end
assert(isfinite(bound) && bound<2^51,'缩放过大，需减小系数小数位数或核对增益。');
f.bias = int64(bias);
f.accumulatorBits = 1+ceil(log2(bound+1));
f.romDataBits = sum(f.levels.*f.wordBits);
f.coverageBits = sum(f.levels);
f.adders = s;  % s 个表值加一个截距；偏移二进制偏置也可在末级吸收
f.treeDepth = ceil(log2(s+1));
f.errorBoundLsb = (s+1)*0.5*2^(m.outputBits-frac);
end

function o = decodeFixed(d,f)
% 逐个 int64 相加。利用算术移位实现 floor，输出为偏移二进制 [0,2^N-1]。
mypipe_check_digits(d,f.levels);
acc = repmat(f.bias,size(d,1),1);
o.stageFallback = false(size(d));
for j = 1:numel(f.levels)
    a = double(d(:,j))+1;
    acc = acc + f.lut{j}(a);
    o.stageFallback(:,j) = ~f.observed{j}(a);
end
half = bitshift(int64(1),f.fractionBits-1);
o.saturated = acc < -half | acc >= half;
raw = bitshift(acc+half,f.outputBits-f.fractionBits);
o.code = min(bitshift(int64(1),f.outputBits)-int64(1),max(int64(0),raw));
o.acc = acc;
o.covered = ~any(o.stageFallback,2);
end

function info = exportModel(folder,model,varargin)
% 新目录为一组冻结系数。最后发布 model.mat 作为完整标志，防止重复覆盖已有标定。
assert(isfield(model,'counts'),'请用 v2 的 fit 保留逐地址训练计数后导出。');
fixed = quantizeModel(model,varargin{:});
folder = char(folder);
parent = fileparts(folder);
assert(isempty(parent) || isfolder(parent),'导出父目录须已存在。');
[ok,msg,id] = mkdir(folder);
assert(ok && isempty(id),'mypipe:ExportDirectory','请指定尚未使用的标定目录。%s',msg);
csvPath = fullfile(folder,'lut.csv');
tmpPath = fullfile(folder,'incomplete.mat');
matPath = fullfile(folder,'model.mat');
try
    depth = sum(model.levels);
    stage = zeros(1+depth,1); address = zeros(size(stage));
    hits = nan(size(stage)); trained = true(size(stage));
    nominal_fs = zeros(size(stage)); delta_fs = zeros(size(stage));
    delta_fs(1) = model.bias;
    raw_integer = zeros(size(stage),'int64'); raw_integer(1) = fixed.bias;
    pos = 2;
    for j = 1:numel(model.bits)
        n = model.levels(j); rows = pos:(pos+n-1);
        stage(rows) = j; address(rows) = (0:n-1)';
        hits(rows) = model.counts{j}; trained(rows) = model.observed{j};
        nominal_fs(rows) = model.centers{j}/model.products(j);
        delta_fs(rows) = model.correction{j}; raw_integer(rows) = fixed.lut{j};
        pos = pos+n;
    end
    profile = repmat(string(model.profile),size(stage));
    fraction_bits = repmat(fixed.fractionBits,size(stage));
    output_bits = repmat(fixed.outputBits,size(stage));
    writetable(table(profile,stage,address,hits,trained,nominal_fs,delta_fs, ...
        raw_integer,fraction_bits,output_bits),csvPath);
    save(tmpPath,'model','fixed','-v7');
    [ok,msg] = movefile(tmpPath,matPath);
    assert(ok,'%s',msg);
catch problem
    if isfile(csvPath), delete(csvPath); end
    if isfile(tmpPath), delete(tmpPath); end
    if isfolder(folder), rmdir(folder); end
    rethrow(problem);
end
info = struct('mat',matPath,'csv',csvPath,'profile',model.profile);
end
