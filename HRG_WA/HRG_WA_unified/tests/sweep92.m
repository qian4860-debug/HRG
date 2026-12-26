function sweep92(cache,n,unit,ids,ef)
if nargin<5,ef=false;end
if nargin<4,ids=1:96;end
if ~isfolder(cache),mkdir(cache);end
[~,m]=case92(n,unit,1);
if ef,m=sprintf('WA92_EF_N%d',n);end
assert(~bdIsLoaded(m));load_system(which([m '.slx']));
guard=onCleanup(@()close_system(m,0));
for id=ids
    tic;[p,~,b]=case92(n,unit,id);r=capture91(sim(input91(m,p,2)),p.frames);
    [x,on]=lead91_ref(r.temp86,r.thermalOK,p.lead);
    assert(max(abs(x-r.predC))<1e-10 && isequal(on,r.active));
    save(fullfile(cache,sprintf('r%d_%d_%03d.mat',n,unit,id)),'p','r','b');
    fprintf('N%d F%d #%d E%.6g phi%.7g %.1fs\n',n,unit,id,r.E(end),b.phase,toc);
end
end
