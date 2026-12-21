function report=stress86cm(project,cache,dest)
% 复跑第84C的六条弱角、四种物理激励、四个起点。只有独立传感器仿真读取共模真值。
% 监督器读取两次采样和另一只鉴频器的观测，事后才按原协议考查故障与误判。
if nargin<3,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
[p,digest]=protocol84c_holdout();pick=[1 2 1 3];offsets=[-5 -2 0 1];
sites={'latch','beforePilot','bothInputs'};rows=cell(288,1);k=0;cleanFalse=0;cleanN=0;
for row=1:6
    d=load(fullfile(cache,sprintf('holdout84c_%02d.mat',row)),'df');
    for kind=1:4
        [s,t]=case84c_holdout(project,cache,row,p.inputArms{kind},2);
        first=find(s.refT1(t.arrival)>p.start(row,1),1);
        edges=t.arrival(first:first+1);if kind==1,edges=[];end
        aux=s;aux.df0True_mHz=d.df(:,pick(kind));
        aux=add84_common(aux,struct('seed',86071+row,'sigma_rad',11e-6));
        w=aux.common_mHz;clear aux
        v=probe84c(s);cmd=pilot86cm_code(s.refStrobe);
        % 独立采集计数沿用原自检时标，按报文序号对齐到端点，保留原来的投递延迟。
        noise=RandStream('mt19937ar','Seed',86100+row);
        np=.0003*randn(noise,p.frames,1);nm=.0003*randn(noise,p.frames,1);
        baseP=.001*round(1000*(s.common_mHz+cmd+np));baseN=.001*round(1000*(s.common_mHz-cmd+nm));
        clean=monitor86cm_matlab(baseP,baseN,w,cmd,s.refStrobe,true);
        cleanFalse=cleanFalse+nnz(clean.reason(t.arrival));cleanN=cleanN+numel(t.arrival);
        for offset=offsets
            affected=t.arrival(first+offset:first+3);a=affected(1);resume=t.arrival(first+4);
            region=a:resume-1;
            for site=1:3
                pos=baseP;neg=baseN;bm=w;
                if site==1
                    pos(region)=pos(a-1);neg(region)=neg(a-1);
                else
                    v0=s.common_mHz(a-1);
                    pos(region)=.001*round(1000*(v0+cmd(region)+np(region)));
                    neg(region)=.001*round(1000*(v0-cmd(region)+nm(region)));
                    if site==3,bm(region)=bm(a-1);end
                end
                q=monitor86cm_matlab(pos,neg,bm,cmd,s.refStrobe,true);
                v.cmChallenge=cmd;v.cmResponse=pos;v.common_mHz=q.cm;
                v.commonValid=s.commonValid.*q.valid;
                o=run84c_case(v);
                flags=q.reason(affected)>0;
                k=k+1;
                rows{k}=struct('site',string(sites{site}),'row',row,'kind',string(p.inputArms{kind}),...
                    'offset',offset,'faultPackets',numel(affected),'immediate',double(flags(1)),...
                    'unflagged',nnz(~flags),'usablePairs',nnz(o.independent(affected)),...
                    'recovery1',double(q.reason(resume)==3),'recovery2',double(q.reason(t.arrival(first+5))==0),...
                    'expected',numel(edges),'right',nnz(o.code(edges)==t.target),'wrong',nnz(o.code(edges)==-t.target),...
                    'reject',nnz(o.edge(edges) & o.code(edges)==0),'miss',nnz(~o.edge(edges)),...
                    'badFirstFused',double(t.target==-1 && o.refUse(t.arrival(first))));
            end
        end
    end
end
T=struct2table(vertcat(rows{:}));
report=struct('release',version('-release'),'protocolSHA256',digest,'cleanAlarms',cleanFalse,'cleanPackets',cleanN,...
    'mainSigma_rad',11e-6,'sideSigma_rad',11e-6,'railSigma_mHz',.0003,'baseSeedSide',86071,'baseSeedRail',86100);
for j=1:numel(sites)
    block=T(T.site==sites{j},:);summary=struct('runs',height(block));
    for name=block.Properties.VariableNames(5:end),summary.(name{1})=sum(block.(name{1}));end
    assert(summary.faultPackets==528 && summary.runs==96 && summary.expected==144);
    assert(summary.expected==summary.right+summary.wrong+summary.reject+summary.miss);
    report.(sites{j})=summary;disp(sites{j});disp(summary)
end
assert(report.latch.immediate==96 && report.latch.usablePairs==0);
writetable(T,fullfile(dest,'onset86.csv'));
f=fopen(fullfile(dest,'onset86.json'),'w','n','UTF-8');assert(f>=0);guard=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
