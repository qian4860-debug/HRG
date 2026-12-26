function x=trace91(cache,n,id,j)
if n==0
    file=fullfile(cache,sprintf('old%d_%d.mat',id,j));p=old91(id,j);
else
    file=fullfile(cache,sprintf('n%d_%d_%d.mat',n,id,j));p=case91(n,id,j);
end
x=load(file);assert(isequaln(x.p,p),'参数已改变，请复跑 %s',file);
assert(isequal(x.r.t,(0:p.frames)'/1700));
for k=fieldnames(x.r)',z=x.r.(k{1});assert(isequal(size(z),size(x.r.t)) && all(isfinite(z)));end
end
