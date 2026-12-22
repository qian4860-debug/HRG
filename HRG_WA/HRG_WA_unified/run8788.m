function result=run8788(cache,rebuild)
% 在独立的 MATLAB 会话从主工程 HRG_WA_unified 目录运行。默认不重建已归档的SLX。
root=fileparts(mfilename('fullpath'));project=fileparts(root);dest=fullfile(root,'tests');
if nargin<1,cache=tempname;end
if nargin<2,rebuild=false;end
if ~isfolder(cache),mkdir(cache);end
assert(~startsWith(string(java.io.File(cache).getCanonicalPath()),string(root),'IgnoreCase',true),...
    '请在工程之外提供载波缓存目录');
for f={'Parameter','tests','tools','final','readout','drive','sense','Heading','fixtures','AFE_ADC'}
    addpath(fullfile(root,f{1}));
end
old=Simulink.fileGenControl('getConfig');
guard=onCleanup(@()Simulink.fileGenControl('setConfig','config',old));
Simulink.fileGenControl('set','CacheFolder',cache,'CodeGenFolder',cache,'createDir',true);
if rebuild,build8788();build88_settling();end
rank87(dest);verify8788_ports(dest);verify88_settling();
for j=1:8,sweep8788(cache,j,ids8788(j));end
compare8788(cache,dest);score8788(cache,project,dest);plot8788(dest);
% 在全工程严审基础上保留本批模型子集，增加物理前端数量和图内接线断言。
audit8788(dest);
result=review8788(dest);
f=fopen(fullfile(dest,'summary8788.json'),'w');assert(f>=0);
finish=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(result,'PrettyPrint',true));
end
