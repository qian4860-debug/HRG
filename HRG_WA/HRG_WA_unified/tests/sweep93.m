function sweep93(cache,n,ef)
if ~isfolder(cache),mkdir(cache);end
m=sprintf('WA91_M2_N%d',n);
if ef,m=sprintf('WA92_EF_N%d',n);end
load_system(which([m '.slx']));guard=onCleanup(@()close_system(m,0));
for unit=[50 100]
 for g=1:6
    for j=-1:1
        [p,b]=case93(n,unit,g,j);
        path=fullfile(cache,sprintf('blind%d_%d_%d_%d_%d.mat',n,unit,ef,g,j));
        r=capture91(sim(input91(m,p,2)),p.frames);
        save(path,'r','p','b');
    end
    fprintf('N%d U%d EF%d group%d\n',n,unit,ef,g);
 end
end
end
