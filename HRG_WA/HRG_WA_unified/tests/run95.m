function S=run95(dest,pythonExe)
% 默认只复核现存证据，传入新目录及 Python 路径后才执行完整仿真。
% No args: review existing evidence only. For a fresh isolated full run:
% S=run95(tempname,'<python.exe full path>'); % NumPy required
here=fileparts(mfilename('fullpath'));root=fileparts(here);project=fileparts(root);
if nargin==0,S=review95(here,false);return,end
assert(nargin==2 && isfile(pythonExe) && ~isfolder(dest),'Use a new output directory and a Python executable');
dest=char(java.io.File(dest).getCanonicalPath());
assert(~startsWith(dest,char(java.io.File(project).getCanonicalPath()),'IgnoreCase',true));
mkdir(dest);cache=fullfile(dest,'cache');mkdir(cache);
old=path;restore=onCleanup(@()path(old));
for d={'Heading','readout','tools','Parameter','tests','fixtures','final','drive','sense','AFE_ADC'}
    addpath(fullfile(root,d{1}));
end
cfg=Simulink.fileGenControl('getConfig');
cleanup=onCleanup(@()Simulink.fileGenControl('setConfig','config',cfg));
Simulink.fileGenControl('set','CacheFolder',cache,'CodeGenFolder',cache,'createDir',true);
copyfile(fullfile(here,'protocol95.json'),dest);
audit94_evidence95(here,dest);
run95_pipe(cache);score95_pipe(cache,dest,project);run95_trim(cache,dest,1:6,project);
verify95_aaf(dest);verify95_af1g_chain(dest);verify95_af1g(dest,tempname(cache));
scope=tempname(cache);mkdir(scope);
for n={'WA95_AAF_Pilot.slx','WA95_Mode1_AF1G_N200.slx'}
    copyfile(fullfile(root,'final',n{1}),scope);
end
audit_wa_unified_strict(scope,fullfile(dest,'af1g95_pair_strict.json'));
review95_aaf(dest);plot95_aaf(dest);
fixed95_verify_core(dest);fixed95_verify_pilot(dest);fixed95_verify_readout(dest);verify95_control(dest);
fixed95_verify_nav(dest,[50 100],cache);
run95_thermal(cache,dest);verify95_hot(dest);strict95(root,dest);
exe=fullfile(matlabroot,'bin','matlab');if ispc,exe=[exe '.exe'];end
for cmd={sprintf('"%s" -B "%s" --dest "%s"',pythonExe,fullfile(here,'check95_vectors.py'),dest),...
        sprintf('"%s" -B "%s" --dest "%s" --matlab "%s"',pythonExe,fullfile(here,'check95_cic.py'),dest,exe)}
    [status,msg]=system(cmd{1});assert(status==0,msg);disp(msg);
end
S=review95(dest,true);
end
