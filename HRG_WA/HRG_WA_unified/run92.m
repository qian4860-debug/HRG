function result=run92(cache,rebuild,cache91)
% 在 HRG_WA_unified 的独立 MATLAB 会话中复现。结果覆盖本轮 evidence，临时波形放在仓库外。
% 第三个参数可选，用于复核 #91 开发集和历史相位混叠。主试验不依赖历史波形。
root=fileparts(mfilename('fullpath'));project=fileparts(root);dest=fullfile(root,'tests');
if nargin<1,cache=tempname;end
if nargin<2,rebuild=false;end
if ~isfolder(cache),mkdir(cache);end
assert(~startsWith(string(java.io.File(cache).getCanonicalPath()),string(project),'IgnoreCase',true));
oldPath=path;restore=onCleanup(@()path(oldPath));
for d={'Parameter','tests','tools','final','readout','drive','sense','Heading','fixtures','AFE_ADC'}
    addpath(fullfile(root,d{1}));
end
old=Simulink.fileGenControl('getConfig');
guard=onCleanup(@()Simulink.fileGenControl('setConfig','config',old));
Simulink.fileGenControl('set','CacheFolder',cache,'CodeGenFolder',cache,'createDir',true);
if nargin>=3,phase91_audit92(cache91,dest);develop92_direction(cache91,project,dest);end
calibrate92_profile(dest);verify92_profile(dest,rebuild);
if rebuild,build92_direction();end
verify92_direction(dest);
ef=fullfile(cache,'ef');efOut=fullfile(dest,'EF92');
if ~isfolder(efOut),mkdir(efOut);end
for n=[200 256]
    for unit=[50 100]
        sweep92(cache,n,unit,1:48);
        fit92(cache,n,unit,dest);
    end
    if rebuild,build92_nav(n,project);build92_ef(n);build92_nav(n,project,true);end
    for unit=[50 100]
        sweep92(cache,n,unit,49:96);
        sweep92(ef,n,unit,49:96,true);
    end
    score92(cache,n,project,dest);score92(ef,n,project,efOut);
    link92(cache,n,project,dest);link92(ef,n,project,efOut,false,true);repeat92(cache,n,project,dest);
end
report=audit_wa_unified_strict(root,fullfile(dest,'strictAll92.json'));
report.models=report.models(startsWith({report.models.name},'WA92_'));
report.count=numel(report.models);report.blocks=sum([report.models.blocks]);report.ports=sum([report.models.ports]);
fid=fopen(fullfile(dest,'strict92.json'),'w','n','UTF-8');assert(fid>=0);
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(fid);
result=review92(dest);plot92(dest);
end
