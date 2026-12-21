function report=verify85_carrier(project,dest,frames)
% 第85号三模式载波真闭环交叉验证。两份独立执行，不把一份的 DAC 或观测回放给另一份。
% 固定 25°C，关闭温变和随机注入以隔离时序、量化和离散化误差。覆盖起振及稳态。
% 逐完整帧核对所有 18 路外部输出。量化前寄存器未作逐位签核。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,dest=fullfile(root,'tests','carrier85_match.json');end
if nargin<3,frames=850;end
prior=path;paths=onCleanup(@()path(prior)); %#ok<NASGU>
u=fullfile(project,'HRG_WA_unified');
for k={'Heading','Parameter','tests','sense','final','AFE_ADC'}
    addpath(fullfile(u,k{1}),fullfile(root,k{1}));
end
p=carrier85_params();p.frames=frames;p.thermalRMS=0;p.adcRms=0;p.tempRate=0;
report=struct('release',version('-release'),'fs_Hz',p.fs,'frames',frames,...
    'ticksPerMode',p.frame*p.frames,'duration_s',p.frames*p.frame*p.Ts,'config',p,...
    'note','Independent closed-loop runs at constant temperature with stochastic stimuli disabled. Differences at frame boundaries.');
for mode=1:3
    a=carrier85_matlab(p,mode);
    b=sim85_carrier(p,mode);
    assert(isequal(sort(fieldnames(a)),sort(fieldnames(b))));
    fields=fieldnames(a);e=struct();peak=0;
    for k=1:numel(fields)
        name=fields{k};
        x=a.(name);y=b.(name);
        assert(isequal(size(x),[frames 1]) && isequal(size(y),[frames 1]) && all(isfinite(x)) && all(isfinite(y)));
        err=max(abs(x-y));e.(name)=err;peak=max(peak,err);
    end
    assert(e.clips==0 && e.temp==0);
    report.checks(mode)=struct('mode',mode,'absoluteError',e,'maximum',peak,...
        'lastEnergy',b.E(end),'lastAngle4',b.az(end),'lastLead_rad',b.lead(end),'clipCount',sum(b.clips));
    fprintf('mode=%d frames=%d maxError=%.5g lastEnergy=%.7g clipCount=%d\n',mode,frames,peak,b.E(end),sum(b.clips));
end
report.passed=max([report.checks.maximum])<1e-7;
if ~isempty(dest)
    f=fopen(dest,'w','n','UTF-8');assert(f>=0);guard=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
assert(report.passed,'全闭环帧级数据超出 1e-7 绝对误差，请检查首个分岔的转换器码。');
end
