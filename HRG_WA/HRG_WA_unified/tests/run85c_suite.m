function [dest,cache]=run85c_suite(dest,cache)
% 从已有原生模型复验85C、86两项试验。耗时较长。新缓存按来源隔离，不覆盖已发布结果。
root=fileparts(fileparts(mfilename('fullpath')));project=fileparts(root);
if nargin<1,dest=tempname;end
if nargin<2,cache=tempname;end
assert(~isfolder(cache) && ~isfolder(dest),'请使用两个新的输出路径');
mkdir(dest);mkdir(cache);
prior=path;cleanup=onCleanup(@()path(prior)); %#ok<NASGU>
addpath(root);
for d={'Heading','readout','tools','Parameter','tests','fixtures','final','drive','sense','AFE_ADC'}
    addpath(fullfile(root,d{1}));
end
for mode=1:3
    collect85c(cache,mode,[1:12 15:17 20:68]);
    sweep85c_nav(cache,mode,[4 8 10 12 18 19 31 33 57 58 63:68]);
    sweep86_thermal(fullfile(cache,'temperature'),mode);
end
f=fit85c(cache,fullfile(dest,'fit85c.json'));saved=jsondecode(fileread(fullfile(root,'tests','fit85c.json')));
for m=1:3
    assert(abs(f(m).gain-saved(m).gain)<1e-8 && max(abs(f(m).coeff-saved(m).coeff))<1e-5);
end
score85c(cache,project,dest);
check85c_nav(cache,project,dest);
q=fullfile(cache,'quant');
quant85c(q);quant85c(q,3,[57:62 10 12 15 17 4 8 32]);
diagnose85c(cache,dest,q);
collect85c(fullfile(cache,'long'),3,[31 33 61 62 57 58],10200);
transfer85c(cache,q,dest);
verify86_thermal(fullfile(cache,'temperature'),dest);
stress86_thermal(fullfile(cache,'temperature'),dest);
verify86_bound(project,fullfile(cache,'blind'),true,dest);
audit_wa_unified_strict(root,fullfile(dest,'strictAll86full.json'));
plot85c(dest);review85c(dest);
end
