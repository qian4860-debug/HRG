function x=trace89(cache,id,j)
f=fullfile(cache,sprintf('j%d_%d.mat',j,id));
x=load(f,'r','p','mode','name');[p,name]=case89(abs(id),j);
if id<0,p.thermalRMS=0;p.adcRms=0;p.frames=40;end
assert(isequaln(p,x.p) && x.mode==2 && strcmp(x.name,name),'载波缓存与当前标定不一致 %s',f);
keys=fieldnames(x.r);assert(numel(keys)==29 && isequal(x.r.t,(0:p.frames)'/1700));
for k=1:numel(keys)
    v=x.r.(keys{k});assert(isequal(size(v),size(x.r.t)) && all(isfinite(v)));
end
end
