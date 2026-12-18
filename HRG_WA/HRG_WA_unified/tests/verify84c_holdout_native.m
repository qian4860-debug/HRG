function report=verify84c_holdout_native(project,cache,dest,variant)
% 第三阶段独立机电轨上的原生逐帧闭环读出复核。选择整条轨迹，无真值输入。
% 各版原生模型直接加载 SLX。另把 MATLAB 输入截到三个前缀，逐输出检查未来样本不影响过去。
if nargin<3,dest=fileparts(mfilename('fullpath'));end
if nargin<4,variant='both';end
if strcmp(variant,'both'),versions={'v84b','v84c'};else,versions={validatestring(variant,{'v84b','v84c'})};end
[p,sha]=protocol84c_holdout();
% 固定行号、参考类型和噪声组，在启动 84C 评分前选定，覆盖静止与两种运动极性。
rows=[1 5 9 7 2 12];arms={'pulse','phase','common','clean','common','pulse'};reps=[1 2 3 3 1 2];
cuts=[5253 9754 17213];
report=struct('version',version('-release'),'protocolSHA256',sha,'cuts_frames',cuts);
for m=1:numel(versions)
    key=versions{m};
    exact=strsplit(['ready refUse angleValid dirValid epoch directionPublished accepted pair edge code '...
        'weak allowed independent restored blank rxCode calibrated cmHealthy cmReason smallEdge']);
    if strcmp(key,'v84c')
        solver=@run84c_case;params=wa84c_params();model='WA_Guard_Nav84C';
    else
        solver=@run84b_case;params=wa84b_params();model='WA_Guard_Nav84B';
    end
    path=which([model '.slx']);assert(isfile(path) && ~bdIsLoaded(model),'请先关闭同名读出模型');
    load_system(path);closeModel=onCleanup(@()close_system(model,0));
    r=struct('model',model,'traces',numel(rows),'frames',p.frames*numel(rows),'prefixes',numel(rows)*numel(cuts),...
        'discreteMismatches',0,'prefixMismatches',0,'maxError',0);
    for j=1:numel(rows)
        s=case84c_holdout(project,cache,rows(j),arms{j},reps(j));
        if strcmp(key,'v84c'),s=probe84c(s);end
        a=solver(s,params,'matlab');b=solver(s,params,'native');
        names=fieldnames(a);
        if j==1
            assert(all(ismember(exact,names)));
            r.outputs=numel(names);r.exact=exact;
        end
        assert(isequal(names,fieldnames(b)));
        for f=names'
            label=f{1};x=double(a.(label));y=double(b.(label));
            assert(isequal(size(x),size(y)) && all(isfinite(x)) && all(isfinite(y)));
            err=max(abs(x-y));
            if j==1,r.error.(label)=0;end
            r.error.(label)=max(r.error.(label),err);r.maxError=max(r.maxError,err);
            if ismember(label,exact)
                r.discreteMismatches=r.discreteMismatches+nnz(x~=y);
            end
            assert(err<=1e-7,'原生输出 %s 超差 %g',label,err);
        end
        for n=cuts
            x=s;
            for f=fieldnames(x)'
                v=x.(f{1});
                if numel(v)==p.frames,x.(f{1})=v(1:n);end
            end
            prefix=solver(x,params,'matlab');
            for f=names'
                r.prefixMismatches=r.prefixMismatches+nnz(prefix.(f{1})~=a.(f{1})(1:n));
            end
        end
        assert(r.discreteMismatches==0 && r.prefixMismatches==0,'离散量或因果前缀存在差异');
        r.case(j)=struct('row',rows(j),'arm',arms{j},'noiseRep',reps(j),...
            'events',nnz(a.edge),'epochs',a.epoch(end),'angleFrames',nnz(a.angleValid));
        fprintf('%s %d/%d, max %.3g\n',key,j,numel(rows),r.maxError);
    end
    % 盲测后定位的唯一错判。保留上述预选样本与分母，另作事后核验，不再修改算法。
    [s,t]=case84c_holdout(project,cache,1,'pulse',2);
    if strcmp(key,'v84c'),s=probe84c(s);end
    a=solver(s,params,'matlab');b=solver(s,params,'native');
    ix=[t.front(4);t.back(4)];
    w=struct('row',1,'arm','pulse','noiseRep',2,'group',4,'target',t.target,...
        't1',s.refT1(ix),'arrival',ix-1,'maxError',0,'discreteMismatches',0);
    for f=names'
        label=f{1};x=double(a.(label));y=double(b.(label));
        assert(isequal(size(x),size(y)) && all(isfinite(x)) && all(isfinite(y)));
        w.maxError=max(w.maxError,max(abs(x-y)));
        if ismember(label,exact),w.discreteMismatches=w.discreteMismatches+nnz(x~=y);end
        w.signal.(label)=x(ix);
    end
    assert(w.maxError<=1e-7 && w.discreteMismatches==0);
    r.postHoc=w;
    clear closeModel
    report.(key)=r;
end
if ~isempty(dest)
    if ~isfolder(dest),mkdir(dest);end
    fd=fopen(fullfile(dest,'holdout84c_native.json'),'w','n','UTF-8');assert(fd>=0);
    guard=onCleanup(@()fclose(fd));
    fprintf(fd,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end
