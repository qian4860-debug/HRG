function [report,T,E]=score84c_holdout(project,cache,out,variant)
% 第84号第三阶段独立轨评分。两版的物理、主参考、独立共模相同，84C 另接模拟自检。
% 真值仅在 case84c_holdout 的单独返回值中，未传入 run84b_case 或 run84c_case。
% 为便于复核，逐事件与逐轨计数均落盘。noiseRep 是同一机械轨迹的重复测量。
if nargin<3,out=fileparts(mfilename('fullpath'));end
if nargin<4,variant='both';end
[p,sha]=protocol84c_holdout();
if strcmp(variant,'both'),arms={'v84b','v84c'};else,arms={validatestring(variant,{'v84b','v84c'})};end
report=struct('release',version('-release'),'protocolSHA256',sha,'physicalRuns',36,...
    'scoring','47 packets/track, pairs at first occupied and first clean windows. Cross-window interior scored separately.',...
    'angleUnit','rad, relative to each new epoch','skip',p.quietFrames);
report.groupNames=p.pulseGroups;
report.noiseSigma_urad=p.referencePhaseSigma_urad;
report.auxiliarySigma_urad=p.commonPhaseSigma_urad;
% 在评分前固化实际运行的读出源文件摘要，忽略平台换行与尾部空白。
sources={'waReadoutPara','wa84_params','wa84b_params','run84b_case','split84b_estimate',...
    'health84b','identify84b','direction84b','receive84','case84c_holdout','add84_common','score84c_holdout'};
if any(strcmp(arms,'v84c'))
    sources=[sources {'wa84c_params','run84c_case','split84c_estimate','probe84c'}];
    for key={'identify84c','health84c','direction84c'}
        if ~isempty(which(key{1})),sources{end+1}=key{1};end %#ok<AGROW>
    end
end
for i=1:numel(sources),report.sourceSHA256.(sources{i})=digest(sources{i});end
tracks=cell(144*numel(arms),1);events=cell(864*numel(arms),1);nt=0;ne=0;
for row=1:12
    for rep=1:3
        for kind=1:4
            [s,t]=case84c_holdout(project,cache,row,p.inputArms{kind},rep);
            for id=1:numel(arms)
                method=arms{id};
                if strcmp(method,'v84b')
                    o=run84b_case(s);
                else
                    x=probe84c(s);
                    for f=fieldnames(s)',assert(isequaln(x.(f{1}),s.(f{1})));end
                    o=run84c_case(x);
                end
                assert(isequal(find(o.accepted),t.arrival) && ~any(o.code(~o.edge)));
                meta=struct('method',string(method),'row',row,'noiseRep',rep,'kind',string(p.inputArms{kind}),...
                    'beta_deg',t.angle,'polarity',t.pol);
                nt=nt+1;tracks{nt}=track(meta,t,o,p);
                for j=1:numel(t.front)
                    for side=1:2
                        if side==1,k=t.front(j);else,k=t.back(j);end
                        v=meta;v.group=j;v.side=side;v.startTick=p.start(row,j);v.width=p.width(row,j);
                        v.amp_mHz=p.amplitude_mHz(row,j);v.t1=s.refT1(k);v.arrival=k-1;v.lag=k-1-v.t1;
                        v.target=t.target;v.delta_mHz=o.deltaRef(k);
                        v.trigger=double(o.edge(k));v.code=double(o.code(k));
                        v.correct=double(v.code==v.target);v.wrong=double(v.code==-v.target);
                        v.reject=double(v.trigger && v.code==0);v.miss=1-v.trigger;
                        v.allow=double(o.allowed(k));v.fused=double(o.refUse(k));
                        v.faultFront=double(side==1 && v.target==-1);
                        v.badFirstFused=v.faultFront*v.fused;
                        ne=ne+1;events{ne}=v;
                    end
                end
            end
        end
    end
    fprintf('Holdout %d/12, tracks %d, targets %d\n',row,nt,ne);
end
assert(nt==numel(tracks) && ne==numel(events));
T=struct2table(vertcat(tracks{:}));E=struct2table(vertcat(events{:}));
assert(all(E.correct+E.wrong+E.reject+E.miss==1));
for j=1:numel(arms)
    method=arms{j};t=T(T.method==method,:);e=E(E.method==method,:);
    a=aggregate(t,e);
    assert(a.edges.expected==864 && a.edges.faultFront==288 && a.tracks==144);
    assert(a.moving==96*(7561-3697+15322-10439) && a.post==144*17000);
    assert(a.staticTotal+a.moving+a.idle==a.post && a.packets==144*47);
    for i=1:4
        a.byWidth.(p.pulseGroups{i})=tally(e(e.group==i,:));
        a.byKind.(p.inputArms{i})=aggregate(t(t.kind==p.inputArms{i},:),e(e.kind==p.inputArms{i},:));
    end
    for i=1:3,a.byNoise(i)=aggregate(t(t.noiseRep==i,:),e(e.noiseRep==i,:));end
    a.byAngle.firstTwo=aggregate(t(t.row<=6,:),e(e.row<=6,:));
    a.byAngle.lastTwo=aggregate(t(t.row>6,:),e(e.row>6,:));
    a.entry=tally(e(e.side==1,:));a.returnToClean=tally(e(e.side==2,:));
    report.(method)=a;
    fprintf('%s right %d, wrong %d, reject %d, miss %d; fault fused %d; dir %.5f, reverse %d; angle %.5f\n',...
        method,a.edges.correct,a.edges.wrong,a.edges.reject,a.edges.miss,a.edges.badFirstFused,a.sameRate,a.reverse,a.angleCoverage);
end
if ~isempty(out)
    if ~isfolder(out),mkdir(out);end
    writetable(T,fullfile(out,'holdout84c_tracks.csv'),'Encoding','UTF-8');
    writetable(E,fullfile(out,'holdout84c_edges.csv'),'Encoding','UTF-8');
    fd=fopen(fullfile(out,'holdout84c_score.json'),'w','n','UTF-8');assert(fd>=0);
    guard=onCleanup(@()fclose(fd));
    fprintf(fd,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function v=track(v,t,o,p)
% 全部运动帧作分母，无效与消隐计未发。静止轨与混合运动中的零速段分列。
post=(1:p.frames)'>p.quietFrames;speed=sign(t.rate);x=o.directionPublished;
mv=post & speed~=0;still=post & t.pol==0;idle=post & t.pol~=0 & speed==0;
v.post=nnz(post);v.moving=nnz(mv);v.same=nnz(mv & x==speed);v.reverse=nnz(mv & x.*speed<0);
v.staticTotal=nnz(still);v.staticBad=nnz(still & x~=0);v.idle=nnz(idle);v.mixedZero=nnz(idle & x~=0);
v.movingBlank=nnz(mv & o.blank~=0);
v.packets=numel(t.arrival);v.alarms=nnz(o.cmReason(t.arrival));
v.middleTriggers=nnz(o.edge(t.middle));
v.extra=nnz(o.edge)-nnz(o.edge(t.front))-nnz(o.edge(t.back))-v.middleTriggers;
v.faultMiddleFused=nnz(o.refUse(t.middle) & t.target==-1);
v.faultMiddle=double(t.target==-1);
ok=logical(o.angleValid);starts=find(ok & ~[false;ok(1:end-1)]);
assert(isequal(double(o.epoch(ok)),double(cumsumIndexed(ok,starts))));
v.angle=nnz(post & ok);v.epochs=numel(starts);v.interrupted=double(v.epochs>1);
v.endOff=double(~ok(end));v.never=double(~any(ok));
err=abs(o.anglePublished(ok)-t.relative(ok)+t.relative(starts(o.epoch(ok))));
v.outside=nnz(err>o.angleBound(ok));v.peak_urad=max([0;err])*1e6;
assert(all(isfinite(err)) && all(isfinite(x)) && all(abs(x)<=1));
end

function epoch=cumsumIndexed(ok,starts)
x=false(size(ok));x(starts)=true;ids=cumsum(x);epoch=ids(ok);
end

function a=aggregate(t,e)
a=struct('tracks',height(t),'edges',tally(e));
for name=t.Properties.VariableNames(7:end-1),a.(name{1})=sum(t.(name{1}));end
a.peak_urad=max(t.peak_urad);a.sameRate=a.same/a.moving;a.angleCoverage=a.angle/a.post;
end

function a=tally(e)
a.expected=height(e);
for name={'correct','miss','reject','wrong','faultFront','badFirstFused'},a.(name{1})=sum(e.(name{1}));end
end

function sha=digest(name)
src=strrep(fileread(which(name)),sprintf('\r\n'),newline);
src=regexprep(src,'[ \t]+(?=\n)','');
md=java.security.MessageDigest.getInstance('SHA-256');md.update(unicode2native(strtrim(src),'UTF-8'));
sha=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
end
