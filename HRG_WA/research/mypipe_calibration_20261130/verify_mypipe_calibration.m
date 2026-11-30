function summary = verify_mypipe_calibration()
% 独立回归。验证非二次幂码表、稀有码、整段时标、冻结系数往返、定点上下边界。
% 返回简洁可序列化的行为实验记录；脚本在临时目录做 CSV/MAT 回读。
c = @mypipe_calibration;
tmp = tempname;
mkdir(tmp);
cleaner = onCleanup(@() rmdir(tmp,'s')); %#ok<NASGU>
bits = [3 3];
spec = struct('gains',4,'centers',{{(-2:2)'*0.2,(-2:3)'*0.045}}, ...
    'outputBits',5,'profile','unit-two','metadata',struct('fixture','known codebook'));
nom = c('nominal',bits,spec);
plant = c('plant',nom);
plant.thresholds{1} = [-0.31;-0.10;0.09;0.29];
tProbe = (0:2)'/10e6;
sim = c('simulate',tProbe,[-0.30;0;0.30],nom,plant);
assert(isequal(sim.d(:,1),[1;2;4]) && max(abs(sim.stageInput(:,2)-[-0.4;0;-0.4]))<1e-12);
fail(@() c('simulate',tProbe,[0;0;0],nom,plant,struct('jitterS',5e-12)));
plant.thresholds{1}(1)=0.3;
fail(@() c('simulate',tProbe,[0;0;0],nom,plant));
[u,v] = ndgrid(0:4,0:4);
train = [repmat([u(:) v(:)],12,1); 2 5; 1 5; 3 5];
b = c('apply',train,nom);
x = b.x+0.003+0.001*train(:,1);
m = c('fit',train,x,bits,spec);
assert(m.excitation.extraNullity==0);
linked = repmat([(0:4)' (0:4)'],40,1);
degenerate = c('fit',linked,c('apply',linked,nom).x,bits,spec);
assert(degenerate.excitation.extraNullity==4,'未检出两列级码同动导致的不可辨识。');
assert(isequal(m.levels,[5 6]) && m.counts{2}(6)==3 && ~m.observed{2}(6));
assert(m.correction{2}(6)==0);
held = [0 0; 1 1; 2 5; 4 4; 0 3; 2 2; 1 0; 3 4];
a = c('apply',held,m);
assert(nnz(~a.covered)==1 && isequal(sum(a.stageFallback,1),[0 1]));
expected = m.bias+m.centers{1}(3)+m.correction{1}(3)+m.centers{2}(6)/4;
assert(abs(a.x(3)-expected)<1e-14);
old = rmfield(m,{'profile','metadata','schemaVersion','counts','minHits','trainRows','gains'});
assert(isequal(c('apply',held,old),a),'旧版解码结构兼容性失败。');
fail(@() c('apply',[0 6],m));   % 此级只有地址 0…5
fail(@() c('apply',[0 1.5],m)); % 禁止浮点逐码插值

sample_id = (100:107)';
vin_diff_v = 2*a.x;
valid = ones(8,1);
overload = [1;zeros(7,1)];
d1 = held(:,1); d2 = held(:,2);
t = table(sample_id,vin_diff_v,valid,overload,d1,d2);
assert(isequal(t{logical(t.valid),{'d1','d2'}},held),'table 花括号的返回值错误。');
t.profile = repmat("unit-two",8,1);
csv = fullfile(tmp,'capture.csv');
writetable(t,csv);
rec = c('capture',csv,nom,2);
score = c('score',rec,m,1);
assert(score.rows==8 && score.spectrumValid && score.overload==1 && ...
    score.usable==7 && score.fallback==1 && score.coverage==7/8);
mixed = t; mixed.d1 = uint8(d1); mixed.d2 = single(d2);
assert(isequal(c('capture',mixed,nom,2).d,held));
bad = t; bad.valid(3)=0; bad.d1(3)=NaN; bad.vin_diff_v(3)=NaN;
bad.sample_id(6:end) = bad.sample_id(6:end)+2;
score = c('score',c('capture',bad,nom,2),m,1);
assert(score.invalid==1 && score.missingIds==2 && ~score.spectrumValid && isnan(score.sndrDb));
gapOnly = t; gapOnly.sample_id(8) = 115;
assert(~c('score',c('capture',gapOnly,nom,2),m,1).spectrumValid);
bad = t; bad.overload(2)=NaN; fail(@() c('capture',bad,nom,2));
bad = t; bad.sample_id(2)=bad.sample_id(1); fail(@() c('capture',bad,nom,2));
wrong = t; wrong.profile(:)="other"; fail(@() c('capture',wrong,nom,2));
bad = t; bad.d1 = [d1 d1]; fail(@() c('capture',bad,nom,2));
fail(@() c('capture',t,nom,2,{'d1','d1'}));

edgeSpec = struct('gains',[],'centers',{{[-0.51;-0.5;-1/64;0;0.5-1/64;0.5;0.51]}},'outputBits',4);
edge = c('nominal',3,edgeSpec);
assert(size(c('simulate',0,0,edge,c('plant',edge)).d,2)==1);
fx = c('quantize',edge);
o = c('applyfixed',(0:6)',fx);
assert(isequal(o.code,int64([0;0;7;8;15;15;15])));
assert(isequal(o.saturated,logical([1;0;0;0;0;1;1])));
bundle = fullfile(tmp,'run1');
info = c('export',bundle,m);
pkg = load(info.mat,'model','fixed');
lut = readtable(info.csv);
assert(isequal(pkg.model,m) && isequal(pkg.fixed,c('quantize',m)) && ...
    isequal(int64(lut.raw_integer),[pkg.fixed.bias;vertcat(pkg.fixed.lut{:})]));
assert(isequal(string(lut.profile),repmat("unit-two",height(lut),1)) && lut.stage(1)==0);
for j = 1:numel(bits)
    idx = lut.stage==j;
    assert(isequal(lut.address(idx),(0:m.levels(j)-1)') && ...
        isequal(lut.hits(idx),m.counts{j}) && isequal(logical(lut.trained(idx)),m.observed{j}));
end
fail(@() c('export',bundle,m));
assert(isequal(load(info.mat,'model').model,m),'重复导出破坏了已冻结系数。');

d = c('demo');
for j = 1:numel(d)
    z = d(j);
    for h = 1:numel(z.bench)
        v = z.bench(h);
        assert(v.after.spectrumValid && v.after.rows==16384 && v.maxCodeGap<=1);
    end
    summary.models(j) = struct('name',z.modelName,'outputBits',z.fit.outputBits, ...
        'stageBits',z.fit.bits,'levels',z.fit.levels,'observed',cellfun(@nnz,z.fit.observed), ...
        'trainTotal',z.trainTotal,'trainValid',z.trainValid,'bench',z.bench,'tdm',z.tdm, ...
        'fractionBits',z.fixed.fractionBits,'romDataBits',z.fixed.romDataBits, ...
        'coverageBits',z.fixed.coverageBits,'accumulatorBits',z.fixed.accumulatorBits, ...
        'treeDepth',z.fixed.treeDepth,'adders',z.fixed.adders,'errorBoundLsb',z.fixed.errorBoundLsb, ...
        'excitation',z.fit.excitation);
end
assert(d(1).after.rmseLsb<d(1).before.rmseLsb && d(2).after.rmseLsb<d(2).before.rmseLsb);
summary.matlab = version;
summary.source = 'synthetic, normalized differential FS, 10 MS/s';
summary.stress = d(1).stress;
summary.tests = 'PASS: native table/CSV, measured thresholds, rank loss, nonbinary book, rare fallback, invalid/gap, profile, rails, legacy decode, MAT/CSV, fixed vs float, ideal exhaustive';
fprintf('%s\n',summary.tests);
end

function fail(f)
% 对格式错误、非法地址和重复导出的负测试。
caught = false;
try
    f();
catch
    caught = true;
end
assert(caught,'预期失败的输入被接受。');
end
