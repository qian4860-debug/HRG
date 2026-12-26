function result=run93(cache,rebuild,cache92)
% Full reproduction in a clean working copy. Waveforms and build cache are external.
root=fileparts(mfilename('fullpath'));project=fileparts(root);dest=fullfile(root,'tests');
if nargin<1,cache=tempname;end
if nargin<2,rebuild=false;end
assert(~startsWith(string(java.io.File(cache).getCanonicalPath()),string(project),'IgnoreCase',true));
if ~isfolder(cache),mkdir(cache);end
oldPath=path;restore=onCleanup(@()path(oldPath));
for d={'Parameter','tests','tools','final','readout','drive','sense','Heading','fixtures','AFE_ADC'}
    addpath(fullfile(root,d{1}));
end
old=Simulink.fileGenControl('getConfig');
guard=onCleanup(@()Simulink.fileGenControl('setConfig','config',old));
Simulink.fileGenControl('set','CacheFolder',cache,'CodeGenFolder',cache,'createDir',true);
if rebuild
    build93_direction();build93_phase();build93_phasepair();
    for n=[200 256],build93_carrier(n);build93_nav(n);end
end
if nargin>=3,develop93_direction(cache92,project,dest);end
verify93_direction(dest);
verify93_phase(dest);audit93_phase(dest);verify93_phasepair(dest);
dc=fullfile(cache,'quantization');dac93_probe(dc);dac93_score(dc,dest);dac93_review(dest);
for n=[200 256]
    for ef=0:1,sweep93(cache,n,ef);end
    for unit=[50 100],capture93(cache,n,unit);end
    score93(cache,n,project,dest);
    link93(cache,n,project,dest);
end
strict93(root,dest);
result=review93(dest);plot93(dest);
end
