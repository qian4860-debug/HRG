function report=sweep84_budget(project,cache83,cache84,dest)
% 弱区可辨识性随共模相邻窗差测量误差预算的变化。逐次重跑，允许不同判决改变后续干净锚点。
% 20 条固定物理轨迹，各重放 64 个端点噪声序列。不同预算共用噪声，不作独立样本推断。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1,project=fileparts(root);end
if nargin<2,cache83=fullfile(tempdir,'WA83_pairs');end
if nargin<3,cache84=fullfile(tempdir,'WA84_blind');end
if nargin<4,dest=here;end
old=path;back=onCleanup(@()path(old)); %#ok<NASGU>
for sub={'Parameter','fixtures','readout','tests'},addpath(fullfile(root,sub{1}));end
p=wa84_params();budget=[.05 .06 .10 .15 .25];seeds=840801:840864;lag=20;
tags={'pulse','phase','common'}; rows=cell(20*numel(budget),1);n=0;
for id=1:20
    if id<=18
        tag=tags{mod(id-1,3)+1};row=ceil(id/3);
        s=case84_blind(project,cache84,row,tag,lag);e=[5737;6162;12962;13812];
    else
        tag='counter83';row=2*(id-19)-1;
        s=case83_common(project,cache83,row,lag);e=[5737;6162;12962;13387];
    end
    want=2*strcmp(tag,'pulse')-1;ix=e+lag+1;
    right=zeros(size(budget));wrong=right;overlap=right;residual=right;above=right;
    lowest=Inf;
    for seed=seeds
        [v,d]=add84_common(s,struct('seed',seed));
        [found,ii]=ismember(e,d.t1);assert(all(found & ii>=2));
        de=abs(d.error_mHz(ii)-d.error_mHz(ii-1)); % 仅供评分
        for k=1:numel(budget)
            p.commonError=budget(k);o=run84_case(v,p);
            assert(nnz(o.edge)==4 && all(o.weak(ix) & o.independent(ix)));
            right(k)=right(k)+nnz(o.code(ix)==want);
            wrong(k)=wrong(k)+nnz(o.code(ix)==-want);
            overlap(k)=overlap(k)+nnz(o.margin(ix)<=0);
            residual(k)=residual(k)+nnz(o.margin(ix)>0 & o.code(ix)==0);
            above(k)=above(k)+nnz(de>budget(k));
            % 由 |j|>2B 得出的开区间上端点。各时刻 c 取参考右端点处的观测。
            limit=(abs(o.deltaRef(ix).*cos(v.az(e+1)-p.axis4))-2*p.phaseFloor)/4;
            assert(all((o.margin(ix)>0)==(budget(k)<limit)));
            lowest=min(lowest,min(limit));
        end
    end
    for k=1:numel(budget)
        n=n+1;rows{n}=struct('kind',string(tag),'row',row,'budget_mHz',budget(k),...
            'minCutoff_mHz',lowest,'total',4*numel(seeds),'right',right(k),'wrong',wrong(k),...
            'overlap',overlap(k),'residual',residual(k),'aboveBudget',above(k));
    end
    if mod(id,5)==0,fprintf('budget %d/20\n',id);end
end
T=struct2table(vertcat(rows{:}));
assert(all(T.total==T.right+T.wrong+T.overlap+T.residual));
report=struct('release',version('-release'),'seedRange',seeds([1 end]),'physicalTracks',20,...
    'replays',20*numel(seeds)*numel(budget),'delay',lag,'minCutoff_mHz',min(T.minCutoff_mHz));
for k=1:numel(budget)
    a=T(T.budget_mHz==budget(k),:);
    report.sweep(k)=struct('budget_mHz',budget(k),'total',sum(a.total),'right',sum(a.right),...
        'wrong',sum(a.wrong),'overlap',sum(a.overlap),'residual',sum(a.residual),...
        'aboveBudget',sum(a.aboveBudget));
end
if ~isempty(dest)
    writetable(T,fullfile(dest,'budget84_tracks.csv'),'Encoding','UTF-8');
    f=fopen(fullfile(dest,'budget84.json'),'w');assert(f>=0);
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
end
end
