function sweep91(cache,n,ids,signs)
if nargin<4,signs=-1:1;end
[~,m]=case91(n,2,0);assert(~bdIsLoaded(m));
load_system(fullfile(fileparts(fileparts(mfilename('fullpath'))),'final',[m '.slx']));
guard=onCleanup(@()close_system(m,0));if ~isfolder(cache),mkdir(cache);end
for id=ids
    for j=signs
        tic;[p,~,label]=case91(n,id,j);r=capture91(sim(input91(m,p,2)),p.frames);
        [x,on]=lead91_ref(r.temp86,r.thermalOK,p.lead);
        assert(max(abs(x-r.predC))<1e-10 && isequal(on,r.active));
        save(fullfile(cache,sprintf('n%d_%d_%d.mat',n,id,j)),'p','label','r');
        fprintf('N%d id%d sign%d E%g clips%d T%g %.1fs\n',n,id,j,r.E(end),sum(r.clips),r.temp86(end),toc);
    end
end
end
