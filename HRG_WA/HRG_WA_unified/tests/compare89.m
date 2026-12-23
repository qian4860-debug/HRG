function R=compare89(cache,dest)
% 首组与原生 #87 M2 并行回归。
if nargin<2,dest=fileparts(mfilename('fullpath'));end
rows={};mirror=0;ids=[1 3 13 16 17 20 23 36];
for id=ids
    x=trace89(cache,-id,0);
    z=carrier89_matlab(x.p);keys=fieldnames(x.r);
    if id==1
        [p,mode,m]=trial8788(2,-1);load_system(m);guard=onCleanup(@()close_system(m,0));
        v=sim(input8788(m,p,mode));clear guard
    end
    for k=1:28
        key=keys{k};data=x.r.(key);e=abs(data-z.(key));old=NaN;
        if id==1
            old=max(abs(data-double(v.yout.getElement(k).Values.Data(:))));mirror=max(mirror,old);
        end
        rows{end+1}=struct('id',id,'port',string(key),'n',numel(data),'maxAbs',max(e),...
           'discrete',double(ismember(key,{'thermalOK','clips','cvValid'})),'neq',nnz(e),'legacy',old); %#ok<AGROW>
    end
end
R=struct2table([rows{:}]);writetable(R,fullfile(dest,'compare89.csv'));
assert(mirror<1e-12 && max(R.maxAbs)<1e-10 && ~any(R.neq(R.discrete==1)));
end
