function S=run95_aaf(cache,rebuild)
% 独立运行 C 轨，重建选项会覆盖该轨模型及输出表。
% Track 95-C. Run from HRG_WA_unified after adding its project folders to path.
if nargin<1, cache=tempname; end
if nargin<2, rebuild=false; end
dest=fileparts(mfilename('fullpath')); root=fileparts(dest);
if ~isfolder(cache),mkdir(cache);end
cache=char(java.io.File(cache).getCanonicalPath());
assert(~startsWith(string(cache),string(java.io.File(root).getCanonicalPath()),'IgnoreCase',true));
config=Simulink.fileGenControl('getConfig');
restore=onCleanup(@()Simulink.fileGenControl('setConfig','config',config));
Simulink.fileGenControl('set','CacheFolder',cache,'CodeGenFolder',cache,'createDir',true);
if rebuild,build95_aaf(); build95_af1g();end
verify95_aaf(dest); verify95_af1g_chain(dest);
verify95_af1g(dest,tempname(cache));
scope=tempname(cache); mkdir(scope);
for n={'WA95_AAF_Pilot.slx','WA95_Mode1_AF1G_N200.slx'}
    copyfile(fullfile(root,'final',n{1}),scope);
end
audit_wa_unified_strict(scope,fullfile(dest,'af1g95_pair_strict.json'));
S=review95_aaf(dest); plot95_aaf(dest);
end
