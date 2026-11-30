function result = mypipe_calibration_demo()
% 三个架构假设分别训练。慢斜坡冻结一次，独立快慢正弦改变孔径、负载和建立条件。
% 不改变调用者的随机数状态。每组理想模型先遍历全部输出码中心附近的测试点。
savedRng = rng;
restore = onCleanup(@() rng(savedRng)); %#ok<NASGU>
profiles = {[4 3 3 3 3 3],[4 4 4 4 4],[4 3]};
names = {'2255_target14','2217_target16','2255_two_stage_trial6'};
legacyLabels = {'2255','2217','2255-partial'};
fs = 10e6;
nTrain = 131072;
nTest = 16384;
warm = 256;
for p = 1:numel(profiles)
    bits = profiles{p};
    nominal = mypipe_calibration('nominal',bits);
    spec = struct('gains',nominal.gains,'centers',{nominal.centers}, ...
        'outputBits',nominal.outputBits,'profile',names{p});
    spec.metadata = struct('source','synthetic','sampleRateHz',fs,'vfsDiffVpp',1, ...
        'codeMap','zero-based natural order','training','slow upward ramp','seed',41+p);
    nOut = 2^nominal.outputBits;
    rng(41+p,'twister');
    stages = numel(bits);
    plant = mypipe_calibration('plant',nominal);
    plant.gainError = linspace(0.0035,-0.002,stages-1);
    plant.offset = linspace(4e-4,-3e-4,stages-1);
    plant.frontOffset = 7e-5;
    plant.inputNoise = 0.28/nOut;
    plant.refGain = linspace(2e-4,-1e-4,stages);
    plant.dacError = cell(1,stages-1);
    plant.compOffset = cell(1,stages);
    for j = 1:stages
        levels = 2^bits(j);
        plant.compOffset{j} = 0.025/levels * sin((1:levels-1)'*1.7+j);
        if j<stages, plant.dacError{j} = 0.0011*randn(levels,1); end
    end
    static = struct('compNoiseLsb',0,'jitterS',0,'droopFs',0,'refMemory',0,'memory',0);
    stress = static;
    stress.compNoiseLsb = 0.012;
    stress.jitterS = 5e-12;
    stress.droopFs = 0.0012;
    stress.refMemory = exp(-1/(fs*160e-9));
    stress.memory = exp(-40e-9/5.3e-9);
    ideal = plant;
    ideal.gainError(:) = 0; ideal.offset(:) = 0; ideal.frontOffset = 0;
    ideal.inputNoise = 0; ideal.refGain(:) = 0;
    ideal.compOffset = cellfun(@(a) zeros(size(a)),plant.compOffset,'UniformOutput',false);
    ideal.dacError = cellfun(@(a) zeros(size(a)),plant.dacError,'UniformOutput',false);
    xIdeal = ((0:nOut-1)'+0.37)/nOut-0.5;
    sim = mypipe_calibration('simulate',(0:nOut-1)'/fs,xIdeal,nominal,ideal,static);
    check = mypipe_calibration('apply',sim.d,nominal);
    assert(~any(sim.overload) && isequal(check.code,(0:nOut-1)'),'理想整码重构未通过。');

    ref = ((0:nTrain-1)'+0.5)/nTrain-0.5;
    sim = mypipe_calibration('simulate',(0:nTrain-1)'/fs,ref,nominal,plant,static);
    trainKeep = ~sim.overload;
    cal = mypipe_calibration('fit',sim.d(trainKeep,:),ref(trainKeep),bits,spec);
    fixed = mypipe_calibration('quantize',cal);
    % 正弦的理想标定值按无抖动孔径计算。模型转移在统计窗之前已运行 warm 拍。
    cfg = {static,static,stress,stress};
    cases = {'static_low','static_high','dynamic_low','dynamic_high'};
    bins = [173 6763 173 6763];
    for h = 1:numel(cases)
        bin = bins(h); c = cfg{h};
        t = (-warm:nTest-1)'/fs;
        omega = 2*pi*fs*bin/nTest;
        wave = @(time) 0.476*sin(omega*time+0.31);
        trueX = wave(t);
        rng(440+p+mod(h-1,2)*100,'twister');
        sim = mypipe_calibration('simulate',t,wave,nominal,plant,c);
        rows = warm+1:numel(t);
        rec = record(trueX(rows),sim.d(rows,:),sim.overload(rows));
        B = mypipe_calibration('score',rec,nominal,bin);
        A = mypipe_calibration('score',rec,cal,bin);
        F = mypipe_calibration('score',rec,fixed,bin);
        fl = mypipe_calibration('apply',rec.d,cal);
        fi = mypipe_calibration('applyfixed',rec.d,fixed);
        maxGap = max(abs(fl.code-double(fi.code)));
        assert(maxGap<=ceil(fixed.errorBoundLsb) && isequal(fl.covered,fi.covered));
        bench(h) = struct('caseName',cases{h},'finHz',omega/(2*pi), ...
            'before',B,'after',A,'fixed',F,'maxCodeGap',maxGap); %#ok<AGROW>
        fprintf('%s %-13s N=%d over=%d fallback=%d/%d RMS %.3f->%.3f SNDR %.2f->%.2f SFDR %.2f->%.2f fixDiff=%d\n', ...
            names{p},cases{h},nTest,A.overload,A.fallback,nTest,B.rmseLsb,A.rmseLsb, ...
            B.sndrDb,A.sndrDb,B.sfdrDbc,A.sfdrDbc,maxGap);
    end
    % TDM 同一目标电平、相反的上一窗电平；报告首拍和随后三拍的有符号码中心误差。
    blocks = repmat([0.42;0.12;0.12;0.12;0.12;-0.42;0.12;0.12;0.12;0.12],512,1);
    stepStress = stress;
    stepStress.jitterS = 0;  % 平台中部取样，没有为理想阶跃指定连续时间边沿
    sim = mypipe_calibration('simulate',(0:numel(blocks)-1)'/fs,blocks,nominal,plant,stepStress);
    afterStep = mypipe_calibration('apply',sim.d,cal);
    e = reshape(double(afterStep.code)+0.5-(blocks+0.5)*nOut,10,[]);
    tdm.highHistoryLsb = mean(e(2:5,2:end),2)';
    tdm.lowHistoryLsb = mean(e(7:10,2:end),2)';
    tdm.overload = nnz(sim.overload(11:end));
    tdm.rows = numel(blocks)-10;
    fprintf('  train %d/%d; active addresses %s of %s; TDM first %+.3f/%+.3f LSB\n', ...
        cal.trainRows,nTrain,mat2str(cellfun(@nnz,cal.observed)),mat2str(cal.levels), ...
        tdm.highHistoryLsb(1),tdm.lowHistoryLsb(1));
    result(p) = struct('profile',legacyLabels{p},'modelName',names{p},'before',bench(1).before, ...
        'after',bench(1).after,'fit',cal,'trainValid',cal.trainRows,'trainTotal',nTrain, ...
        'holdoutCovered',nTest-bench(1).after.fallback,'bench',bench,'tdm',tdm, ...
        'fixed',fixed,'stress',stress); %#ok<AGROW>
end
end

function r = record(x,d,over)
% 已知全长仿真序列；过载行的终端量化值保留，以便正确评价系统连续输出。
r = struct('x',x,'d',d,'id',(0:numel(x)-1)','valid',true(size(x)), ...
    'overload',over,'keep',~over,'missingIds',0);
end
