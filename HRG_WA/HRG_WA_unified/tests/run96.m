function S=run96(dest)
% 默认只读验收。run96(tempname) 在工程外执行原生仿真并重建结果。
here=fileparts(mfilename('fullpath'));root=fileparts(here);project=fileparts(root);
if nargin==0,S=review96(here,false);return,end
dest=char(java.io.File(dest).getCanonicalPath());
assert(~isfolder(dest) && ~isfile(dest) && ~startsWith(dest,char(java.io.File(project).getCanonicalPath()),'IgnoreCase',true),...
 'Use a fresh directory outside the project');
mkdir(dest);cache=fullfile(dest,'cache');mkdir(cache);
old=path;restore=onCleanup(@()path(old));
for d={'Heading','readout','tools','Parameter','tests','fixtures','final','drive','sense','AFE_ADC'}
 addpath(fullfile(root,d{1}));
end
cfg=Simulink.fileGenControl('getConfig');
cleanup=onCleanup(@()Simulink.fileGenControl('setConfig','config',cfg));
Simulink.fileGenControl('set','CacheFolder',cache,'CodeGenFolder',cache,'createDir',true);
copyfile(fullfile(here,'protocol96.json'),dest);copyfile(fullfile(here,'supplement96.json'),dest);
probe96(cache);bypass96(cache,dest);sim96(cache);sim96(cache,7:8);
evidence96(cache,dest);holdout96(dest);score96(cache,dest);check96(cache,dest);strict96(root,dest);
S=review96(dest,true);
end
