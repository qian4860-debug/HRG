function sweep8788(cache,j,ids)
% 临时载波缓存置于工程外。仅落库逐案评分与逐口差异。
if ~isfolder(cache),mkdir(cache);end
root=fileparts(fileparts(mfilename('fullpath')));
[~,~,m]=case8788(j,0);
assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));
cleanup=onCleanup(@()close_system(m,0));
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');
for id=ids
    tic;[p,mode,~,shared,code]=trial8788(j,id);
    in=input8788(m,p,mode);
    y=sim(in);v=y.yout;assert(v.numElements==numel(keys));
    r=struct();
    for k=1:numel(keys)
        data=double(v.getElement(k).Values.Data(:));
        assert(numel(data)==p.frames+1 && all(isfinite(data)));
        r.(keys{k})=data;
    end
    r.t=(0:p.frames)'/1700;
    file=fullfile(cache,sprintf('j%d_%d.mat',j,id));
    save(file,'r','p','mode','shared','code');
    fprintf('j%d id%d E%.4g s3%.4g clips%d %.2f s\n',j,id,r.E(end),r.s3(end),sum(r.clips),toc);
end
end
