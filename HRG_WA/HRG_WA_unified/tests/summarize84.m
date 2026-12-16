function report=summarize84(project,dest,t)
% 从 CSV 重建第84号分组结果，同时载入第83号冻结表作同轨基准对照。
here=fileparts(mfilename('fullpath'));if nargin<1||isempty(project),project=fileparts(fileparts(here));end
if nargin<2,dest=here;end
if nargin<3,t=readtable(fullfile(dest,'scores84.csv'),'TextType','string');end
b=readtable(fullfile(project,'HRG_WA_unified','tests','scores83.csv'),'TextType','string');
assert(height(t)==2688 && height(b)==2688);
report=struct('experiment',84,'replays',height(t),'pairedChecks',96,'framesPerTrack',20400,...
    'postFromTick',3400,'delays',[0 20],'commonSeed',840731);
for dev=0:1
    group='holdout';if dev,group='development';end
    for tag=["tight","unknown"]
        v=b(b.arm==tag & b.dev==dev,:);report.(group).("v83_"+tag)=metrics(v,false);
    end
    keys={'row','lag','kind','angle','pol'};
    for tag=unique(t.arm,'stable')'
        r=t(t.arm==tag & t.dev==dev,:);
        assert(height(unique(r(:,keys)))==192 && isequal(sortrows(v(:,keys)),sortrows(r(:,keys))));
        d=metrics(r,true);
        if ~dev
            b0=report.holdout.v83_tight.static9375;assert(b0==9767);
            d.static9375Reduction=1-d.static9375/b0;
        end
        report.(group).(tag)=d;
        fprintf('%s %s: hits %d reject %d wrong %d miss %d static9375 %d rev19125 %d post %.4f correct %d bounds %d\n',...
            group,tag,d.allRight,d.allReject,d.allWrong,d.allMiss,d.static9375,d.rev19125,...
            d.postAngleFraction,d.correctDir,d.outside);
    end
end
if ~isempty(dest)
    f=fopen(fullfile(dest,'summary84.json'),'w');assert(f>=0);g=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function d=metrics(r,v84)
c=r(r.kind=="clean",:);assert(height(c)==48 && height(r)==192);
d=struct('tracks',height(r),'cleanRms_mHz',sqrt(sum(c.nDf.*c.dfRms.^2)/sum(c.nDf)),...
    'cleanMaxAngle_urad',max(c.angleMax_urad),'cleanFalseAlarms',sum(c.events),'gapTracks',sum(r.gap),...
    'postAngleFraction',sum(r.postAngle)/(17000*height(r)),'publishedAngleFraction',sum(r.angleFrames)/(20400*height(r)),...
    'correctMotionFraction',sum(r.correctDir)/sum(r.slowFrames));
for field={'staticBad','staticFrames','correctDir','slowFrames','motionReverse','afterStop','angleFrames',...
        'allExpected','allRight','allWrong','allReject','allMiss','extra'}
    f=field{1};d.(f)=sum(r.(f));
end
assert(d.allExpected==480 && d.allExpected==d.allRight+d.allWrong+d.allMiss+d.allReject);
pulse=r.kind=="pulse";step=r.kind=="step";
d.static9375pulse=sum(r.staticBad(pulse&r.angle==9.375));
d.static9375step=sum(r.staticBad(step&r.angle==9.375));d.static9375=d.static9375pulse+d.static9375step;
d.rev19125=sum(r.motionReverse(pulse&r.angle==19.125));
if ~v84,return;end
for field={'useInertia','useTrend','useAge','useCommon','dirPolicy'}
    f=field{1};x=unique(r.(f));assert(isscalar(x));d.(f)=x;
end
d.boundMax_urad=max(r.boundMax_urad);d.boundExcess_rad=max(r.boundExcess_rad);
d.outside=sum(r.outside);d.multiEpochTracks=nnz(r.epochs>1);d.postBlank=sum(r.blank);
d.postBoundOutside=sum(r.postBoundOutside);d.unrecoveredTracks=sum(r.unrecovered);
for f={'frontRight','frontWrong','frontReject','frontMiss','tailRight','tailWrong','tailReject','tailMiss',...
        'weakRight','weakWrong','weakReject','independent'}
    d.(f{1})=sum(r.(f{1}));
end
for k=["pulse","phase","step"]
    x=r(r.kind==k,:);q=struct;
    for f={'allExpected','allRight','allWrong','allReject','allMiss','weakRight','weakWrong','weakReject',...
            'strongTailRight','strongTailWrong','strongTailReject','staticBad','motionReverse','correctDir'}
        q.(f{1})=sum(x.(f{1}));
    end
    d.(k)=q;
end
end
