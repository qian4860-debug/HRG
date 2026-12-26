function rerun90_91(cache)
for i=[1 4]
    [~,m]=old91(i,0);assert(~bdIsLoaded(m));load_system(which([m '.slx']));
    guard=onCleanup(@()close_system(m,0));ids=1:3;if i==4,ids=4;end
    for id=ids
        for j=-1:1
            p=old91(id,j);
            if id==4,in=input89(m,p,2);else,in=input90(m,p,2);end
            r=capture91(sim(in),p.frames);
            save(fullfile(cache,sprintf('old%d_%d.mat',id,j)),'p','r');
            fprintf('Old %d, %d done\n',id,j);
        end
    end
    clear guard
end
end
