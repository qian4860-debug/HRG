function [dest,cache]=run85b_suite(dest,cache)
% 从已保存的原生图复验三模式载波和整机。大波形只写指定缓存，默认在临时目录。
root=fileparts(fileparts(mfilename('fullpath')));project=fileparts(root);
if nargin<1,dest=tempname;end
if nargin<2,cache=tempname;end
if ~isfolder(dest),mkdir(dest);end
prior=path;cleanup=onCleanup(@()path(prior)); %#ok<NASGU>
for d={'Heading','readout','tools','Parameter','tests','fixtures','final','drive','sense','AFE_ADC'}
    addpath(fullfile(root,d{1}));
end
for mode=1:3
    sweep85b(cache,mode,[1:17 20:40],false)
    sweep85b(cache,mode,[4:12 18:20 31:34],true)
end
analyze85b(cache,project,dest);
check85b_nav(cache,project,dest);
verify85b_activity(dest);
verify_cv86(dest);
verify86cm(dest);
aperture86cm(dest);
audit_wa_unified_strict(root,fullfile(dest,'strict85b.json'));
blind=fullfile(cache,'blind84c');if ~isfolder(blind),mkdir(blind);end
generate84c_holdout(project,blind,0);
stress86cm(project,blind,dest);
review85b(dest);
end
