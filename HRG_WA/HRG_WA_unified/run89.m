function result=run89(cache,rebuild)
% 独立 MATLAB 会话在 HRG_WA_unified 下运行。缓存不进仓，复验结果写入 tests。
root=fileparts(mfilename('fullpath'));project=fileparts(root);dest=fullfile(root,'tests');
if nargin<1,cache=tempname;end
if nargin<2,rebuild=false;end
if ~isfolder(cache),mkdir(cache);end
assert(~startsWith(string(java.io.File(cache).getCanonicalPath()),string(project),'IgnoreCase',true));
oldPath=path;restore=onCleanup(@()path(oldPath));
for f={'Parameter','tests','tools','final','readout','drive','sense','Heading','fixtures','AFE_ADC'}
    addpath(fullfile(root,f{1}));
end
old=Simulink.fileGenControl('getConfig');
guard=onCleanup(@()Simulink.fileGenControl('setConfig','config',old));
Simulink.fileGenControl('set','CacheFolder',cache,'CodeGenFolder',cache,'createDir',true);
d=fullfile(cache,'probe');probe89(d);repeat89(d,dest);
if rebuild
    load_system('simulink');build89_probe();build89_frame();build89();build89_nav(project);
end
verify89_probe();verify89_frame();
sweep89(cache,[-1 -3 -13 -16 -17 -20 -23 -36 1:46]);
compare89(cache,dest);score89(cache,project,dest);mechanism89(dest);spectrum89(dest);plot89(dest);
verify89_nav(cache,project,dest);audit89(dest);result=review89(dest);
f=fopen(fullfile(dest,'summary89.json'),'w');assert(f>=0);finish=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(result,'PrettyPrint',true));
end
