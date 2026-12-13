function report = verify_legacy82(baselineRoot, candidateRoot, outputFile)
% 使用同一随机数种子对照旧快照与标量版的 20 个 MATLAB 入口。
% baselineRoot 和 candidateRoot 为可信的 HRG_WA 绝对目录，候选可以只含变更文件。
% 在两棵目录外启动干净会话。逐字段检查整段日志、已公开的终态及随机数状态。
arguments
    baselineRoot (1,:) char
    candidateRoot (1,:) char
    outputFile (1,:) char = ''
end
[ok,b] = fileattrib(baselineRoot); assert(ok && b.directory); baselineRoot = b.Name;
[ok,b] = fileattrib(candidateRoot); assert(ok && b.directory); candidateRoot = b.Name;
assert(~strcmpi(baselineRoot,candidateRoot),'基线必须是独立的旧快照');
oldPath = path; oldRng = rng;
cleanup = onCleanup(@() restoreSession(oldPath, oldRng));
rows = struct('entry',{},'test',{},'samples',{},'fields',{},'sameLog',{},'sameState',{},'sameRng',{},'error',{});
files = [dir(fullfile(candidateRoot,'**','HRG_WA_v*_simulate.m')); ...
         dir(fullfile(candidateRoot,'**','run_HRG_WA_ASIC_FPGA_demo.m')); ...
         dir(fullfile(candidateRoot,'**','HRG_WA_run_coverage_tests.m'))];
for i = 1:numel(files)
    f = files(i);
    relative = strrep(f.folder(numel(candidateRoot)+2:end),'\','/');
    if ~startsWith(relative,'HRG_WA') || isempty(regexp(f.name, ...
            '^(HRG_WA_v[0-9]+_simulate|run_HRG_WA_ASIC_FPGA_demo|HRG_WA_run_coverage_tests)\.m$', 'once'))
        continue
    end
    old = fullfile(baselineRoot,relative);
    assert(isfile(fullfile(old,f.name)), 'Missing reference %s', fullfile(old,f.name));
    cases = {'nominal','adc_stuck','dac_limit'};
    if contains(f.name,'simulate') && contains(fileread(fullfile(old,f.name)),'local_cic_update')
        cases{end+1} = 'bittrue_cdc_spi';
    end
    if strcmp(f.name,'HRG_WA_v46_simulate.m')
        cases{end+1} = 'phase_nonlinearity';
    end
    for j = 1:numel(cases)
        r = struct('entry',[relative '/' f.name],'test',cases{j},'samples',0,'fields',0,...
            'sameLog',false,'sameState',false,'sameRng',false,'error','');
        try
            a = exercise(old,old,f.name,cases{j});
            b = exercise(old,f.folder,f.name,cases{j});
            r.samples = numel(a.log.t);
            r.fields = numel(fieldnames(a.log));
            r.sameLog = isequaln(a.log,b.log);
            r.sameState = isequaln(a.state,b.state);
            r.sameRng = isequaln(a.rng,b.rng);
            assert(r.sameLog && r.sameState && r.sameRng && r.samples > 1, 'Mismatch %s', r.entry);
            % 开关置位还须确认确有分支活动。例如短窗默认不足一次 SPI 事务。
            if strcmp(r.test,'bittrue_cdc_spi')
                assert(all([b.log.bittrueCdcErrorCount(end), b.log.bittrueSpiErrorCount(end), ...
                    b.log.bittrueCicValidCount(end), b.log.bittrueFirValidCount(end)] > 0));
            elseif strcmp(r.test,'phase_nonlinearity')
                z = b.state.advancedState;
                assert(all([z.phase.updateCount,z.nonlinear.updateCount,z.physical.updateCount] > 0));
            elseif ismember(r.test,{'adc_stuck','dac_limit'})
                if isfield(b.log,'diag'), counters = b.log.diag; else, counters = b.log; end
                if strcmp(r.test,'adc_stuck')
                    assert(counters.adcSatCount(end)>0,'ADC 故障未触发');
                else
                    % FPGA fixed_v2 示例只统计 RUN 态。启动段直接查末拍驱动饱和位。
                    if isfield(b.state,'lastDacSat')
                        assert(b.state.lastDacSat,'驱动末拍未限幅');
                    else
                        assert(counters.dacSatCount(end)>0,'DAC 限幅未触发');
                    end
                end
            end
        catch ex
            r.error = getReport(ex,'basic','hyperlinks','off');
            fprintf(2,'%s\n',getReport(ex,'extended','hyperlinks','off'));
        end
        rows(end+1) = r; %#ok<AGROW>
        fprintf('legacy %02d  %s  %s  n=%d  equal=%d\n',numel(rows),f.name,r.test,r.samples,isempty(r.error));
    end
end
report = struct('release',version('-release'),'entries',numel(unique({rows.entry})),...
    'cases',numel(rows),'passed',sum(cellfun(@isempty,{rows.error})),'details',rows);
if ~isempty(outputFile)
    fid = fopen(outputFile,'w','n','UTF-8');
    assert(fid>0,'Cannot open output');
    finish = onCleanup(@() fclose(fid));
    fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end
assert(report.entries == 20 && report.cases == 69 && report.cases == report.passed,'Incomplete or failed legacy regression');
end

function out = exercise(original, active, name, test)
% 先加载旧参数与公用函数，再令候选同名入口优先，逐项核对真正在用的路径。
prev = path;
restore = onCleanup(@() path(prev));
addpath(original,'-begin');
if ~strcmp(original,active), addpath(active,'-begin'); end
[~,entry] = fileparts(name);
assert(strcmpi(which(entry),fullfile(active,name)), 'Shadowed entry %s', entry);
rng(2,'twister');
if contains(entry,'simulate')
    if contains(entry,'v46_')
        assert(strcmpi(which('HRG_WA_v46_advanced'),fullfile(active,'HRG_WA_v46_advanced.m')));
    end
    p = feval(strrep(entry,'_simulate','_params'));
    p.sim.duration = 0.128;
    p.analysis.autoRun = false;
    if strcmp(test,'adc_stuck')
        p.adc.enableDither = true;
        p.fault.enable = true; p.fault.time = 0.031;
        p.fault.type = 'adc_stuck'; p.fault.magnitude = 0.125;
    elseif strcmp(test,'dac_limit')
        p.fault.enable = true; p.fault.time = 0;
        p.fault.type = 'dac_clip'; p.fault.magnitude = 1e-5;
    elseif strcmp(test,'bittrue_cdc_spi')
        p.asic.bitTrueEnable = true;
        p.asic.cdcEnable = true; p.asic.cdcInjectError = true;
        p.asic.spiEnable = true; p.asic.spiInjectCrcError = true;
        p.asic.spiTransactionPeriodCtrl = 4;
        p.adc.enableDither = true;
        p.sim.duration = 0.048;
    elseif strcmp(test,'phase_nonlinearity')
        p.advanced.phaseSelfCal.enable = true; p.advanced.phaseSelfCal.startTime = 0;
        p.advanced.nonlinearityCorrection.enable = true; p.advanced.nonlinearityCorrection.startTime = 0;
        p.advanced.physicalFrp.enable = true; p.advanced.physicalFrp.startTime = 0;
        p.advanced.physicalFrp.minimumUpdatesForCorrection = 1;
        p.sim.duration = 2.5;
    end
    result = feval(entry,p);
    out.log = result.log;
    out.state = struct();
    for key = {'frpFinal','advancedState'}
        if isfield(result,key{1}), out.state.(key{1}) = result.(key{1}); end
    end
else
    for key = {'HRG_WA_adc_model','HRG_WA_digital_controller_step','HRG_WA_dac_model','HRG_WA_rhs_digital'}
        assert(strcmpi(which(key{1}),fullfile(active,[key{1} '.m'])), 'Shadowed %s', key{1});
    end
    p = HRG_WA_params();
    p.sim.T = 128*p.iface.Ts;
    if strcmp(test,'adc_stuck')
        p.adc.enableDither = true;
        p.fault.type = 'adc_stuck'; p.fault.injectTime = 31*p.iface.Ts; p.fault.magnitude = 0.125;
    elseif strcmp(test,'dac_limit')
        p.fault.type = 'dac_saturate'; p.fault.injectTime = 31*p.iface.Ts;
    end
    % 只运行原始示例及覆盖测试的采样循环，跳过清屏、绘图和写文件。
    code = fileread(fullfile(active,name));
    if contains(entry,'coverage')
        start = regexp(code,'function log = local_run_case\(p\)\s*','end','once') + 1;
    else
        start = regexp(code,'p\.reg\.mode = uint32\(1\);','start','once');
    end
    stop = regexp(code,'log\.inputAngle\s*=\s*cumtrapz\(log\.t,\s*log\.inputRate\);','end','once');
    assert(isscalar(start) && isscalar(stop) && start<stop, 'Expected sample loop missing');
    [out.log,out.state] = executeSampleLoop(code(start:stop),p);
end
out.rng = rng;
end

function [log, st] = executeSampleLoop(loop,p) %#ok<INUSD>
% 隔离脚本工作区，基线和候选各执行一次。
eval(loop);
if exist('dacDiag','var')
    st.lastDacSat = dacDiag.sat;
else
    st.lastDacSat = dacSat;
end
end

function restoreSession(oldPath,oldRng)
% 正常或异常退出时恢复搜索路径与随机数发生器。
path(oldPath);
rng(oldRng);
end
