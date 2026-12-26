function x=trace92(cache,n,unit,id)
x=load(fullfile(cache,sprintf('r%d_%d_%03d.mat',n,unit,id)));
[p,~,b]=case92(n,unit,id);
assert(isequaln(x.p,p) && isequaln(x.b,b));
assert(isequal(x.r.t,(0:p.frames)'/1700));
for key=fieldnames(x.r)'
    assert(all(isfinite(x.r.(key{1}))) && isequal(size(x.r.(key{1})),size(x.r.t)));
end
end
