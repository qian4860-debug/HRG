function result=run91(cache,rebuild)
% MATLAB R2025a。请在独立会话运行，默认使用已归档的 11 份原生图。
% run91(tempname,true) 重建图。可复现实验会覆盖 tests 下本轮生成的 CSV/JSON。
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
audit90_tables91(dest,dest);centroid91(dest);order91(dest,root,fullfile(cache,'order'));
ring91(dest);settle91(dest);rerun90_91(cache);
if rebuild,build91();end
for n=[200 256]
    sweep91(cache,n,1:35);
    trim91(cache,n,project,dest);
    if rebuild,build91_nav(n,project);build91_nav(n,project,true);end
    link91(cache,n,project,dest);link91(cache,n,project,dest,true);
    isolate91(cache,n,project,dest);
end
sweep91(cache,800,[1:4 35]);compare91();
score91(cache,project,dest);score91(cache,project,dest,true,true);
verify91_mirror(project,dest,rebuild);
audit_wa_unified_strict(root,fullfile(dest,'strictAll91.json'));
report=jsondecode(fileread(fullfile(dest,'strictAll91.json')));
report.models=report.models(startsWith({report.models.name},'WA91_'));
report.count=numel(report.models);report.blocks=sum([report.models.blocks]);report.ports=sum([report.models.ports]);
f=fopen(fullfile(dest,'strict91.json'),'w','n','UTF-8');assert(f>=0);
fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
result=review91(dest);plot91(dest);
end
