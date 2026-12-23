function sweep89(cache,ids,signs)
% 临时载波缓存置于工程外。仅落库逐案评分与逐口差异。
if ~isfolder(cache),mkdir(cache);end
root=fileparts(fileparts(mfilename('fullpath')));
[~,~,m]=case89(1,0);mode=2;if nargin<3,signs=-1:1;end
assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));
cleanup=onCleanup(@()close_system(m,0));
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');
for id=ids
    grid=signs;if id<0,grid=0;end
    for j=grid
    tic;[p,name,~]=case89(abs(id),j);
    if id<0,p.thermalRMS=0;p.adcRms=0;p.frames=40;end
    in=input89(m,p,mode);
    y=sim(in);v=y.yout;assert(v.numElements==numel(keys));
    r=struct();
    for k=1:numel(keys)
        data=double(v.getElement(k).Values.Data(:));
        assert(numel(data)==p.frames+1 && all(isfinite(data)));
        r.(keys{k})=data;
    end
    r.t=(0:p.frames)'/1700;
    file=fullfile(cache,sprintf('j%d_%d.mat',j,id));
    save(file,'r','p','mode','name');
    fprintf('j%d id%d E%.4g s3%.4g clips%d %.2f s\n',j,id,r.E(end),r.s3(end),sum(r.clips),toc);
    end
end
end
