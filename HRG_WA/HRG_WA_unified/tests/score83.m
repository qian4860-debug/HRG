function [summary,rows]=score83(project,cache,dest,ids)
% 第83号预注册配对评分。只在离线阶段访问实际频差、角速度、事件时刻和类别。
% ids 可只给开发行作快速自查。保存独立触发次数、拒判、错判、断角、错向与覆盖率。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,dest=fullfile(root,'tests');end
if nargin<4,ids=1:48;end
old=path; restore=onCleanup(@()path(old)); %#ok<NASGU>
addpath(fullfile(root,'readout'),fullfile(root,'fixtures'),fullfile(root,'Parameter'),...
    fullfile(project,'research','reference_event_20261212'),fullfile(project,'HRG_WA_simulink','readout'));
protocol=jsondecode(fileread(fullfile(root,'tests','protocol83.json')));
p=waReadoutPara(); f=protocol.freeze;
assert(p.jump==f.jump_mHz && p.kHi==f.k_hi && p.boxBound==f.s3_error_mHz && ...
    p.phaseFloor==f.phase_error_mHz && p.minCos==f.cos_min && p.commonBound==f.common_mHz(1));
arms={'v81_pub','v81_iq','v82','unknown','tight','wide','noPredict'};
rows=struct([]); q=0; count=0;
for row=ids
    for lag=protocol.delays(:)'
        for ik=1:numel(protocol.classes)
            kind=protocol.classes{ik}; s=case83_pair(project,cache,row,kind,lag);
            assert(isequal([s.firstTick;s.resetTick],protocol.events(:)));
            if strcmp(kind,'pulse'),peer=s;end
            if strcmp(kind,'phase')
                assert(isequal(peer.fRef,s.fRef) && isequal(peer.refStrobe,s.refStrobe)); count=count+1;
            end
            for ia=1:numel(arms)
                method=arms{ia}; cfg=p;
                if ia<=3
                    o=run83_case(s,cfg,method);
                else
                    if ia<=6,cfg.commonBound=f.common_mHz(ia-3);end
                    if ia==7,cfg.dynamicSigma=0;cfg.trendCap=0;end
                    o=run83_case(s,cfg,'matlab');
                end
                q=q+1; rows(q).row=row;rows(q).dev=s.dev; rows(q).lag=lag;
                rows(q).kind=kind; rows(q).arm=method; rows(q).angle=s.angle; rows(q).pol=s.pol;
                a=logical(o.angleValid); ix=find(a,1); assert(~isempty(ix));
                err=o.anglePublished(a)-(s.angleTrue(a)-s.angleTrue(ix));
                rows(q).angleMax_urad=1e6*max(abs(err)); rows(q).angleFrames=sum(a);
                rows(q).gap=double(o.gapLatched(end)); rows(q).ready=sum(o.ready);
                slow=abs(s.rateTrue)>0; d=o.directionPublished;
                rows(q).dirFrames=nnz(d); rows(q).wrongDir=nnz(d~=0 & d~=sign(s.rateTrue));
                rows(q).slowFrames=nnz(slow); rows(q).correctDir=nnz(slow & d==sign(s.rateTrue));
                % 与第81号对齐。静止误发限全静止轨，运动后停段与正在运动时的反向另计。
                post=(1:numel(a))'>3400; moving=post & slow;
                rows(q).staticBad=nnz(post & d~=0 & s.pol==0);
                rows(q).motionReverse=nnz(moving & d.*s.rateTrue<0);
                rows(q).afterStop=nnz(post & ~slow & d~=0 & s.pol~=0);
                rows(q).staticFrames=nnz(post & s.pol==0);
                rows(q).postAngle=nnz(post & a);
                firstGap=find(o.gapLatched,1);
                if isempty(firstGap),firstGap=0;end
                rows(q).firstGapTick=firstGap-1;
                ix=find(post & logical(o.ready));
                err=o.held(ix)-s.splitTrue_mHz(ix); rows(q).nDf=numel(ix);
                rows(q).dfBias=mean(err); rows(q).dfRms=sqrt(mean(err.^2));
                k=protocol.events(:)+p.N+lag+1;
                rows(q).use1=double(o.refUse(k(1))); rows(q).use2=double(o.refUse(k(2)));
                if ia>3
                    rows(q).events=nnz(o.edge);
                    % 领先沿为主终点。补报回沿，所有额外触发都计为预期外事件。
                    expected=k;
                    if strcmp(kind,'clean'),expected=[];
                    elseif ~strcmp(kind,'step'),expected=[k;k+p.N];end
                    truth=1-2*strcmp(kind,'phase');
                    rows(q).allExpected=numel(expected);
                    rows(q).allMiss=nnz(~o.edge(expected));
                    rows(q).extra=nnz(o.edge)-nnz(o.edge(expected));
                    rows(q).allRight=nnz(o.code(expected)==truth);
                    rows(q).allWrong=nnz(o.code(expected)==-truth);
                    rows(q).allReject=nnz(o.edge(expected) & o.code(expected)==0);
                    for e=1:2
                        suffix=num2str(e);
                        for key={'weak','edge','deltaRef','evidence','margin','code'}
                            rows(q).([key{1} suffix])=double(o.(key{1})(k(e)));
                        end
                    end
                end
            end
        end
    end
    if mod(row,6)==0, fprintf('row %d, runs %d\n',row,q);end
end
% 旧算法没有来源判决，事件列必须保留为空。禁用把未发布帧计为零角误差。
summary=struct('pairedChecks',count,'runs',q,'rows',ids,'arms',{arms});
if ~isempty(dest)
    if ~isfolder(dest),mkdir(dest);end
    for i=1:numel(rows)
        if isempty(rows(i).events)
            for key=fieldnames(rows)'
                if isempty(rows(i).(key{1})),rows(i).(key{1})=NaN;end
            end
        end
    end
    writetable(struct2table(rows,'AsArray',true),fullfile(dest,'scores83.csv'));
    f=fopen(fullfile(dest,'score83.json'),'w');assert(f>=0);
    fprintf(f,'%s\n',jsonencode(summary,'PrettyPrint',true));fclose(f);
end
end
