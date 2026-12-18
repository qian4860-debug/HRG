function [report,T]=score84c(project,a,b,c,d,out)
% 第84号第三阶段。完整时序回放，真值仅用于统计。矩阵内四组为旧斜坡、旧跨窗、旧短脉冲、新短脉冲。
% 不按是否触发筛选分母。端点及延迟以帧计，判断依据为到达时刻。两种时延共用物理和测量噪声。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<6,out=fullfile(root,'tests');end
old=path;done=onCleanup(@()path(old)); %#ok<NASGU>
for f={'Parameter','tests','readout','fixtures'},addpath(fullfile(root,f{1}));end
p=wa84c_params();r=cell(672*2,1);n=0;
for set=1:4
    kinds={'clean','pulse','phase','common'};rows=12;
    if set==1,kinds{4}='step';rows=48;end
    for row=1:rows
        for lag=[0 20]
            for id=1:4
                tag=kinds{id};
                if set==1
                    s=case83_pair(project,a,row,tag,lag);seed=840731;
                    ticks=[5737 6162 12962 13387];if id==4,ticks=ticks([1 3]);end
                elseif set==2
                    s=case84_blind(project,b,row,tag,lag);seed=840731;
                    ticks=[5737 6162 12962 13812];
                elseif set==3
                    s=case84_blind(project,c,row,tag,lag);seed=884061+100*row;
                    ticks=[6587 7012 12112 12962 17637 18062];
                else
                    s=case84_blind(project,d,row,tag,lag);seed=897061+100*row;
                    ticks=[4887 5312 12962 13812 18062 18487];
                end
                s=add84_common(s,struct('seed',seed));
                if id==1,ticks=[];end
                if id==2,ref=s.fRef;elseif id>2 && ~strcmp(tag,'step'),assert(isequal(ref,s.fRef));end
                for arm=1:2
                    if arm==1,o=run84b_case(s,wa84b_params());else,o=run84c_case(probe84c(s),p);end
                    idx=ticks(:)+lag+1;want=2*ismember(tag,{'pulse','step'})-1;
                    tr=struct('set',set,'row',row,'dev',double(s.dev),'lag',lag,'kind',string(tag),'arm',arm,...
                        'beta',s.angle,'pol',s.pol,'seed',seed,'expected',numel(idx));
                    assert(all(s.refStrobe(idx)==1) && ~any(o.code(~o.edge)));
                    tr.triggered=nnz(o.edge(idx));tr.miss=numel(idx)-tr.triggered;
                    tr.reject=nnz(o.edge(idx)&o.code(idx)==0);
                    tr.right=nnz(o.code(idx)==want);tr.wrong=nnz(o.code(idx)==-want);
                    tr.extra=nnz(o.edge)-tr.triggered;
                    tr.badEntry=nnz(o.allowed(idx(1:2:end)) & want<0);
                    tr.badFused=nnz(o.refUse(idx(1:2:end)) & want<0);
                    tr.middle=0;
                    if set==4 && want<0 && id>1,tr.middle=double(o.allowed(13387+lag+1));end
                    tr.healthAlarm=0;tr.small=0;
                    if arm==2,tr.healthAlarm=nnz(o.cmReason);tr.small=nnz(o.smallEdge);end
                    k=(1:numel(o.edge))';post=k>3400;
                    dir=o.directionPublished;mv=s.rateTrue~=0;sig=sign(s.rateTrue);
                    tr.staticBad=nnz(post & s.pol==0 & dir~=0);
                    tr.mixedZero=nnz(post & s.pol~=0 & ~mv & dir~=0);
                    tr.reverse=nnz(post & dir.*sig<0);
                    tr.same=nnz(post & mv & dir==sig);tr.moving=nnz(post & mv);
                    tr.post=nnz(post);tr.postAngle=nnz(post & o.angleValid);
                    tr.endOff=double(~o.angleValid(end));
                    ok=logical(o.angleValid);starts=find(ok & ~[false;ok(1:end-1)]);
                    err=abs(o.anglePublished(ok)-(s.angleTrue(ok)-s.angleTrue(starts(o.epoch(ok)))));
                    tr.maxAngle_urad=max([0;err])*1e6;tr.outside=nnz(err>o.angleBound(ok));
                    for j=1:6
                        % −1/1 为来源码，0 为拒判，2 为漏检，3 为无该事件。
                        z=3;delta=0;gate=0;
                        if j<=numel(idx)
                            ix=idx(j);z=o.code(ix);if ~o.edge(ix),z=2;end
                            delta=o.deltaRef(ix);gate=double(o.allowed(ix));
                        end
                        tr.(['result' num2str(j)])=z;tr.(['delta' num2str(j)])=delta;tr.(['gate' num2str(j)])=gate;
                    end
                    n=n+1;r{n}=tr;
                end
            end
        end
    end
    fprintf('group %d, n=%d\n',set,n);
end
assert(n==numel(r));T=struct2table(vertcat(r{:}));
assert(all(T.right+T.wrong+T.reject+T.miss==T.expected) && ~any(T.outside));
report=struct('release',version('-release'),'replays',height(T),'params',p);
masks={T.set==1&T.dev==1,T.set==1&T.dev==0,T.set==2,T.set==3,T.set==4};
names={'dev','holdout','blind','extra','fresh'};
for g=1:numel(names)
    for arm=1:2
        t=T(masks{g} & T.arm==arm,:);
        tag='v84b';if arm==2,tag='v84c';end
        v=struct('tracks',height(t));
        for f={'expected','triggered','miss','reject','right','wrong','extra','badEntry','badFused','middle',...
                'healthAlarm','small','staticBad','mixedZero','reverse','same','moving','post','postAngle','endOff','outside'}
            v.(f{1})=sum(t.(f{1}));
        end
        v.cleanExtra=sum(t.extra(t.kind=="clean"));v.sameRate=v.same/v.moving;
        v.zeroRate=(v.mixedZero+v.staticBad)/(v.post-v.moving);
        v.angleRate=v.postAngle/v.post;v.maxAngle_urad=max(t.maxAngle_urad);
        report.(names{g}).(tag)=v;
        fprintf('%s %s ok %d miss %d reject %d wrong %d extra %d alarms %d static %d mixed %d rev %d same %.5f angle %.5f\n',...
            names{g},tag,v.right,v.miss,v.reject,v.wrong,v.extra,v.healthAlarm,v.staticBad,v.mixedZero,v.reverse,v.sameRate,v.angleRate);
    end
end
if ~isempty(out)
    if ~isfolder(out),mkdir(out);end
    writetable(T,fullfile(out,'scores84c.csv'),'Encoding','UTF-8');
    f=fopen(fullfile(out,'summary84c.json'),'w');assert(f>=0);
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
end
end
