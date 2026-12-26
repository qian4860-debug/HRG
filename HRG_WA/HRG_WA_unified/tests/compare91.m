function T=compare91()
% 将 HRG_WA_unified 的源码目录加入路径后运行 compare91。
% 无噪声独立校核，零速与正反运动各自配对。只覆盖 M2 固定双链。
% 每行指定 case91 的 id、速率符号和帧数。包括 t=0 在内逐帧比较。
cases=[2 0 40;19 0 600;23 0 600;19 1 600;23 -1 600];
rows={};
for n=[200 256]
    [~,m]=case91(n,2,0);
    assert(~bdIsLoaded(m),'请先保存并关闭已打开的 %s',m);
    load_system(which([m '.slx']));cl=onCleanup(@()close_system(m,0));
    for j=1:size(cases,1)
        id=cases(j,1);sgn=cases(j,2);
        p=case91(n,id,sgn);p.thermalRMS=0;p.adcRms=0;p.frames=cases(j,3);
        r=capture91(sim(input91(m,p,2)),p.frames);
        z=carrier91_matlab(p);
        if ismember(id,[19 23]),assert(any(r.thermalOK) && any(r.active));end
        keys=setdiff(fieldnames(r),{'t'},'stable');assert(numel(keys)==30);
        for i=1:numel(keys)
            name=keys{i};
            e=abs(r.(name)-z.(name));[peak,at]=max(e);
            assert(numel(e)==p.frames+1 && all(isfinite(e)));
            disc=ismember(name,{'clips','cvValid','thermalOK','active'});
            limit=1e-10;
            if disc,limit=0;elseif strcmp(name,'feed_A'),limit=1e-16;elseif strcmp(name,'q86'),limit=1e-7;end
            rows{end+1}=struct('n',n,'id',id,'omega',p.omega,'tempC',p.tempC,'tempRate',p.tempRate,'frames',p.frames,'port',string(name),...
                'samples',numel(e),'discrete',double(disc),'maxAbs',peak,'atFrame',at-1,'nativeVal',r.(name)(at),'referenceVal',z.(name)(at),...
                'neq',nnz(e),'active',nnz(r.active),'thermalReady',nnz(r.thermalOK),'limit',limit,'pass',double(peak<=limit)); %#ok<AGROW>
        end
        fprintf('n=%d id=%d sign=%d done\n',n,id,sgn);
    end
    clear cl
end
T=struct2table([rows{:}]);
writetable(T,fullfile(fileparts(mfilename('fullpath')),'compare91.csv'));
assert(height(T)==2*size(cases,1)*30 && all(T.pass==1));
end
