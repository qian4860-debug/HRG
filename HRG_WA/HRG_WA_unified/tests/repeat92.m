function D=repeat92(cache,n,project,dest)
% 补充试验：保持同一标度，不重拟合。室温初角5.625°，三个新噪声种子。
if nargin<3,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<4,dest=fileparts(mfilename('fullpath'));end
[~,m]=case92(n,50,50);assert(~bdIsLoaded(m));load_system(m);
done=onCleanup(@()close_system(m,0));rows={};
for unit=[50 100]
    f=frozen92(n,unit);
    for seed=52001:52003
        for id=49:51
            [p,~,b]=case92(n,unit,id);p.seedOffset=seed;p.frames=7140;
            r=capture91(sim(input91(m,p,2)),p.frames);o=replay92(r,project,f,p,b.phase,"clean");
            save(fullfile(cache,sprintf('long%d_%d_%d_%d.mat',n,unit,seed,id)),'r','p');
            for duration=[1 3]
                I=r.t>1.2 & r.t<=1.2+duration;assert(nnz(I)==duration*1700);
                w=r.t(I)-mean(r.t(I));speed=1e6*(w'*o.angle_corr(I))/(w'*w);d=o.motion(I);
                rows{end+1}=struct('n',n,'unit',unit,'seed',seed,'omega',p.omega*1e6,...
                    'seconds',duration,'rate',speed,'valid',nnz(o.angleValid(I)),...
                    'correct',nnz(d==sign(p.omega)),'rev',nnz(d*p.omega<0),...
                    'fls',nnz(d~=0 & p.omega==0),'clips',sum(r.clips)); %#ok<AGROW>
            end
        end
        fprintf('Repeat %d %d %d done\n',n,unit,seed);
    end
end
D=struct2table([rows{:}]);writetable(D,fullfile(dest,sprintf('repeat92_%d.csv',n)));
end
