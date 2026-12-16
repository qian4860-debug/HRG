function report=summarize83(folder)
% 从独立轨迹表复核覆盖、拒判与误判。配对回放的延迟副本不当作独立物理重复。
if nargin<1,folder=fileparts(mfilename('fullpath'));end
t=readtable(fullfile(folder,'scores83.csv'),'TextType','string');
assert(height(t)==2688 && all(ismember(t.lag,[0 20])));
arms=unique(t.arm,'stable'); assert(numel(arms)==7);
for dev=0:1
    group='holdout';if dev,group='development';end
    for j=1:numel(arms)
        r=t(t.dev==dev & t.arm==arms(j),:);
        assert(height(r)==192 && height(unique(r(:,{'row','lag','kind'})))==192);
        c=r(r.kind=="clean",:); assert(height(c)==48);
        d=struct('tracks',height(r),'cleanRms_mHz',sqrt(sum(c.nDf.*c.dfRms.^2)/sum(c.nDf)),...
            'cleanMaxAngle_urad',max(c.angleMax_urad),'gapTracks',sum(r.gap),...
            'postAngleFraction',sum(r.postAngle)/(17000*height(r)),...
            'staticBad',sum(r.staticBad),'staticFrames',sum(r.staticFrames),...
            'motionReverse',sum(r.motionReverse),'motionFrames',sum(r.slowFrames),...
            'afterStop',sum(r.afterStop),'correctDir',sum(r.correctDir));
        assert(all(r.wrongDir>=r.staticBad+r.motionReverse+r.afterStop));
        if all(isfinite(r.events))
            d.cleanFalseAlarms=sum(c.events);
            d.allExpected=sum(r.allExpected); d.allMiss=sum(r.allMiss); d.extra=sum(r.extra);
            d.allRight=sum(r.allRight); d.allWrong=sum(r.allWrong); d.allReject=sum(r.allReject);
            assert(d.allRight+d.allWrong+d.allMiss+d.allReject==d.allExpected);
            for kind=["pulse","step","phase"]
                a=r(r.kind==kind,:); target=1-2*(kind=="phase");
                edge=[a.edge1;a.edge2]; weak=[a.weak1;a.weak2]; code=[a.code1;a.code2];
                q=struct('miss',sum(~edge));
                for w=0:1
                    use=(edge==1 & weak==w);label='strong';if w,label='weak';end
                    q.(label)=struct('n',sum(use),'correct',nnz(use & code==target),...
                        'wrong',nnz(use & code==-target),'reject',nnz(use & code==0));
                end
                assert(q.miss+q.strong.n+q.weak.n==96);
                d.(kind)=q;
            end
        end
        report.(group).(arms(j))=d;
    end
end
f=fopen(fullfile(folder,'summary83.json'),'w');assert(f>=0);done=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
