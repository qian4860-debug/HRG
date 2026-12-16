function report=stress84(project,cache83,cache84,dest,inertia)
% 第84号。非整窗配对和第83号共模反例的独立判别复测。所有时刻与标签仅供离线计分。
% 在统一工程执行 stress84(project,cache83,cache84)。两份缓存须分别由第83、84号生成器创建。
here=fileparts(mfilename('fullpath')); root=fileparts(here);
if nargin<1||isempty(project),project=fileparts(root);end
if nargin<2||isempty(cache83),cache83=fullfile(tempdir,'WA83_pairs');end
if nargin<3||isempty(cache84),cache84=fullfile(tempdir,'WA84_blind');end
if nargin<4,dest=here;end
prior=path;done=onCleanup(@()path(prior)); %#ok<NASGU>
u=fullfile(project,'HRG_WA_unified');
for folder={'Parameter','fixtures','readout','tests'}
    path83=fullfile(u,folder{1}); path84=fullfile(root,folder{1});
    if isfolder(path83), addpath(path83); end
    if isfolder(path84), addpath(path84); end
end
% 第五项传 1 复跑最初固定超前消融。默认 2 是观察 8 处回落拒判后提出的探索分支。
if nargin<5,inertia=2;end
assert(ismember(inertia,[1,2]));
params=wa84_params();params.useInertia=inertia;
prefix='stress84';if inertia==1,prefix='stress84_fixed';end
modes={'nominal','missing','stale','constantBias','noisy','stuckValid','flaggedNoise'};
sources={'blind84','counter83'};
allRuns=cell(100*numel(modes),1); n=0;
for delay=[0 20]
    for row=1:12
        for kind={'clean','pulse','phase','common'}
            s=case84_blind(project,cache84,row,kind{1},delay);
            if strcmp(kind{1},'pulse'),ref=s.fRef;end
            if strcmp(kind{1},'phase') || strcmp(kind{1},'common'),assert(isequal(ref,s.fRef));end
            % 首个受影响区间含362帧，第二次含282帧。大回落位于第二和第三个报文。
            for k=1:numel(modes)
                n=n+1;allRuns{n}=measure(s,params,modes{k},sources{1},0,[5737 6162 12962 13812]);
            end
        end
    end
    for sign0=[-1 1]
        s=case83_common(project,cache83,sign0,delay);
        for k=1:numel(modes)
            n=n+1;allRuns{n}=measure(s,params,modes{k},sources{2},sign0,[5737 6162 12962 13387]);
        end
    end
    fprintf('stress84 lag %d completed %d runs\n',delay,n);
end
assert(n==numel(allRuns));T=struct2table(vertcat(allRuns{:}));
report=struct('release',version('-release'),'cases',n,'samplesPerRun',20400,...
    'grouping','12 rows x 4 classes + 2 historical signs, each repeated at delay 0/20 frames',...
    'protocol','Frames in zero-based order: lead1 fall1 lead2 fall2. Clean rows count triggers only.',...
    'blindTicks',[5737 6162 12962 13812],'counterTicks',[5737 6162 12962 13387],...
    'targetCodes','pulse +1; phase, common and historical phase_common -1. Reject = edge and zero code.',...
    'defaultParams',params,'sensorDefaultSeed',840731,'noisySigma_rad',.5e-3,'constantBias_mHz',.75,...
    'staleFrames',425,'stuckValid','Hold first available measured common value with an apparently current stamp',...
    'flaggedNoise','Independently supplied invalid bit throughout the noisy run. No online noise estimator.',...
    'repeats','Delay clones share physical and measurement innovations. No independent sample claim.');
for k=1:numel(modes)
    mode=modes{k}; M=T(strcmp(T.sensor,mode),:);
    R=M(strcmp(M.source,sources{1}),:); C=M(strcmp(M.source,sources{2}),:);
    assert(height(R)==96 && height(C)==4);
    blind=counts(R); historical=counts(C);
    measures=struct('blind',blind,'counter',historical);
    for kind={'pulse','phase','common'}
        sub=R(strcmp(R.kind,kind{1}),:); assert(height(sub)==24);
        measures.(kind{1})=counts(sub);
    end
    measures.weakAngles=counts(R(R.row<=6,:));
    measures.strongAngles=counts(R(R.row>6,:));
    report.(mode)=measures;
end
% 对比失效与高噪声失效标志。缺测/过期时无独立判据，不得交付任何弱区分类。
for k={'missing','stale','flaggedNoise'}
    m=report.(k{1});assert(m.weakAngles.decisions==0 && m.counter.decisions==0);
end
% 单独统计相邻窗共模差误差。不同噪声实现不构成新的物理轨迹。
for k=1:64
    cfg=struct('seed',840800+k);
    [~,d]=add84_common(s,cfg); good(:,k)=diff(d.error_mHz); %#ok<AGROW>
    cfg.sigma_rad=.5e-3;
    [~,d]=add84_common(s,cfg); bad(:,k)=diff(d.error_mHz); %#ok<AGROW>
end
report.diffSensorErrorCounterPositiveSign=struct('seeds',[840801 840864],...
    'n',numel(good),'designLimit_mHz',params.commonError,...
    'nominalExceedances',nnz(abs(good)>params.commonError),'maxNominal_mHz',max(abs(good),[],'all'),...
    'noisyExceedances',nnz(abs(bad)>params.commonError),'maxNoisy_mHz',max(abs(bad),[],'all'));
if ~isempty(dest)
    if ~isfolder(dest),mkdir(dest);end
    writetable(T,fullfile(dest,[prefix '_tracks.csv']),'Encoding','UTF-8');
    fd=fopen(fullfile(dest,[prefix '.json']),'w','n','UTF-8');assert(fd>=0);
    closeFile=onCleanup(@()fclose(fd)); %#ok<NASGU>
    fprintf(fd,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function r=measure(s,p,sensor,source,sign0,edgeTicks)
% 仅在独立鉴频器的测量阶段接触物理中心偏移。各类误差均不得使用事件时间。
config=struct;
switch sensor
    case 'missing',config.missing=true;
    case 'stale',config.staleFrames=425;
    case 'constantBias',config.bias_mHz=.75;
    case {'noisy','flaggedNoise'},config.sigma_rad=.5e-3;
    case {'nominal','stuckValid'}
    otherwise,error('未知测量模式');
end
v=add84_common(s,config);
if strcmp(sensor,'stuckValid')
    ix=find(v.commonValid,1); v.common_mHz(ix:end)=v.common_mHz(ix);
elseif strcmp(sensor,'flaggedNoise')
    v.commonValid(:)=0;
end
% 从输入结构剔除全部真值与离线分组，即使修改测试桥也不应泄漏真值。
allow={'az','s3','phi2','rawAng','fRef','refValidIn','refStrobe','refSeq','refT0',...
    'refT1','sourceStatus','common_mHz','commonValid','commonT1','cal'};
inputs=rmfield(v,setdiff(fieldnames(v),allow));
o=run84_case(inputs,p,'matlab');
isClean=strcmp(s.kind,'clean'); target=2*strcmp(s.kind,'pulse')-1;
if isClean,target=0;end
r=struct('source',source,'row',s.row,'angle_deg',s.angle,'polarity',s.pol,...
    'kind',s.kind,'commonSign',sign0,'delay',s.delay,'sensor',sensor,'target',target);
ix=edgeTicks+s.delay+1; assert(all(o.accepted(ix)) && numel(o.edge)==20400);
r.unexpected=nnz(o.edge)-double(~isClean)*nnz(o.edge(ix));
for j=1:4
    tick=ix(j); suf=num2str(j);
    for field={'edge','weak','independent','code','deltaRef','evidence','margin','allowed','restored'}
        name=field{1}; r.([name suf])=double(o.(name)(tick));
    end
end
end

function r=counts(x)
% 拒判、漏触发及错误判决分列，分母为所有预期判别点，含拒判和漏检。
z=x(x.target~=0,:);r=struct('runs',height(x),'expected',4*height(z),...
    'unexpected',sum(x.unexpected),'cleanTriggers',sum(x.unexpected(x.target==0)));
for j=1:2
    if j==1,group='lead';elseif j==2,group='fall';end
    edge=[z.(['edge' num2str(j)]);z.(['edge' num2str(j+2)])];
    code=[z.(['code' num2str(j)]);z.(['code' num2str(j+2)])];
    y=[z.target;z.target]; assert(all(edge | code==0));
    r.(group)=struct('n',numel(y),'right',nnz(code==y),'wrong',nnz(code==-y),...
        'reject',nnz(edge & code==0),'miss',nnz(~edge));
end
r.right=r.lead.right+r.fall.right; r.wrong=r.lead.wrong+r.fall.wrong;
r.reject=r.lead.reject+r.fall.reject; r.miss=r.lead.miss+r.fall.miss;
r.decisions=r.right+r.wrong;assert(r.decisions+r.reject+r.miss==r.expected);
end
