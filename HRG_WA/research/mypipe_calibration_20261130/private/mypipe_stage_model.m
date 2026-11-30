function out = mypipe_stage_model(action,varargin)
% 行为误差的物理位置独立于数字校准器。plant 产生可填入阈值扫描结果的零误差模板。
if strcmpi(action,'plant')
    m = varargin{1};
    out = struct('gainError',zeros(1,numel(m.bits)-1),'offset',zeros(1,numel(m.bits)-1), ...
        'frontOffset',0,'inputNoise',0,'refGain',zeros(size(m.bits)));
    out.thresholds = arrayfun(@(n) (1:n-1)'/n-0.5,m.levels,'UniformOutput',false);
    out.compOffset = cellfun(@(v) zeros(size(v)),out.thresholds,'UniformOutput',false);
    out.dacError = cellfun(@(v) zeros(size(v)),m.centers(1:end-1),'UniformOutput',false);
else
    out = simulate(varargin{:});
end
end

function o = simulate(t,signal,m,p,c)
% t 为均匀的标称孔径时刻（秒）。抖动用连续波形句柄 signal(t+dt) 精确求值。
% signal 也可为已取得的逐拍输入；此时 jitterS 须为零。各级输出已按输入孔径对齐。
validateattributes(t,{'numeric'},{'real','finite','nonempty','vector'});
t = double(t(:));
if numel(t)>1
    delta = diff(t);
    assert(all(delta>0) && max(abs(delta-delta(1)))<=max(1e-9*delta(1),8*eps(max(abs(t)))), ...
        '请使用等间隔的标称孔径时标，单位为秒。');
end
if nargin<5, c = struct(); end
keys = {'compNoiseLsb','jitterS','droopFs','refMemory','memory'};
assert(isscalar(c) && isstruct(c) && all(ismember(fieldnames(c),keys)),'未知动态参数。');
for j = 1:numel(keys)
    name = keys{j};
    if ~isfield(c,name), c.(name)=0; end
    validateattributes(c.(name),{'numeric'},{'real','finite','scalar','nonnegative'});
end
assert(c.refMemory<1 && c.memory<1,'一阶参考和残差的记忆系数须小于 1。');
if isa(signal,'function_handle')
    o.apertureErrorS = c.jitterS*randn(size(t));
    signal = signal(t+o.apertureErrorS);
else
    assert(c.jitterS==0,'非零孔径抖动需要可在真实采样时刻求值的波形函数。');
    o.apertureErrorS = zeros(size(t));
end
validateattributes(signal,{'numeric'},{'real','finite','vector','numel',numel(t)});
s = numel(m.levels);
assert(numel(p.compOffset)==s && numel(p.thresholds)==s && numel(p.dacError)==s-1);
validateattributes(p.frontOffset,{'numeric'},{'scalar','finite','real'});
validateattributes(p.inputNoise,{'numeric'},{'scalar','finite','real','nonnegative'});
validateattributes(p.refGain,{'numeric'},{'real','finite','numel',s,'>',-1});
validateattributes(p.gainError,{'numeric'},{'real','finite','numel',s-1,'>',-1});
validateattributes(p.offset,{'numeric'},{'real','finite','numel',s-1});
assert(all(1+p.refGain(1:end-1)>c.droopFs),'参考下陷超出供给范围。');
o.inputAtAperture = double(signal(:));
u = o.inputAtAperture + p.frontOffset + p.inputNoise*randn(size(t));
o.d = zeros(numel(t),s);
o.stageOverload = false(size(o.d));
o.stageInput = zeros(size(o.d));
for j = 1:s
    n = m.levels(j);
    o.stageInput(:,j) = u;
    o.stageOverload(:,j) = u < -0.5 | u >= 0.5;
    rail = 1+p.refGain(j);
    validateattributes(p.thresholds{j},{'numeric'},{'real','finite','vector','numel',n-1});
    validateattributes(p.compOffset{j},{'numeric'},{'real','finite','vector','numel',n-1});
    edges = rail*p.thresholds{j}(:)+p.compOffset{j}(:);
    assert(all(diff(edges)>0),'阈值交叉，需先核实编码/气泡，本模型要求单调判决。');
    z = u + c.compNoiseLsb/n*randn(size(t));
    digit = zeros(size(t));
    for k = 1:numel(edges), digit = digit + (z>=edges(k)); end
    o.d(:,j) = digit;
    if j==s, break; end
    validateattributes(p.dacError{j},{'numeric'},{'real','finite','vector','numel',n});
    step = [0;abs(diff(digit))]/(n-1);
    activity = filter(1-c.refMemory,[1 -c.refMemory],step);
    dacError = p.dacError{j}(:);
    center = m.centers{j}(digit+1)+dacError(digit+1);
    q = center.*(rail-c.droopFs*activity);
    target = m.gains(j)*(1+p.gainError(j))*(u-q)+p.offset(j);
    u = filter(1-c.memory,[1 -c.memory],target);
end
o.overload = any(o.stageOverload,2);
end
