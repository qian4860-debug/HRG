function x=trace8788(cache,j,id)
% 所有评分和对标先按工况重算标量参数，拒绝其他路由、激励或旧版设定的缓存。
file=fullfile(cache,sprintf('j%d_%d.mat',j,id));
assert(isfile(file),'缺少载波记录 %s',file);
x=load(file,'r','p','mode','shared','code');
[p,mode,~,shared,code]=trial8788(j,id);
assert(isequaln(p,x.p) && x.mode==mode && x.shared==shared && x.code==code,...
    '缓存参数已变化，请重新仿真 arch=%d id=%d',j,id);
keys=fieldnames(x.r);assert(numel(keys)==29 && isequal(x.r.t,(0:p.frames)'/1700));
for k=1:numel(keys)
    v=x.r.(keys{k});assert(isequal(size(v),[p.frames+1 1]) && all(isfinite(v)));
end
end
