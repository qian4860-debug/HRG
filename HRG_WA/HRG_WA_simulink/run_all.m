function report=run_all(rebuild)
% 常规验证复用项目中已保存的标量模型。传 true 时先重建主闭环、载波和八个模块。
% 为避免误关未保存的设计，重建前由生成器检查模型是否已加载。
if nargin==0,rebuild=false;end
root=fileparts(mfilename('fullpath'));addpath(root);
work=fullfile(root,'_work');if ~isfolder(work),mkdir(work);end
before=Simulink.fileGenControl('getConfig');
restore=onCleanup(@()Simulink.fileGenControl('setConfig','config',before));
Simulink.fileGenControl('set','CacheFolder',fullfile(work,'cache'), ...
 'CodeGenFolder',fullfile(work,'codegen'),'createDir',true);
if rebuild,build_wa_models();end
report=run_wa_validation();
end
