function [report,tracks]=replay84b_legacy(project,dest,arm)
% 第84号第二阶段历史波形保留测试。旧归档没有独立共模观测，不从标签或真值补造。
% 使用第81号接口的原始时钟和 SHA-256 核验，#79 的每种异常与同一轨迹的干净参考配对。
% 默认只跑第二阶段，arm='both' 另复测第83号。arm='v83' 或 'v84b' 可单独调试，不覆盖完整试验的证据。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1||isempty(project),project=fileparts(root);end
if nargin<2,dest=here;end
if nargin<3,arm='v84b';end
arm=validatestring(arm,{'both','v83','v84b'});
keys={'v83','v84b'};if ~strcmp(arm,'both'),keys={arm};end
prev=path;restore=onCleanup(@()path(prev)); %#ok<NASGU>
ev=fullfile(project,'research','reference_event_20261212');
u=fullfile(project,'HRG_WA_unified');
addpath(ev,fullfile(u,'readout'),fullfile(u,'Parameter'),fullfile(u,'tests'));
if ismember('v84b',keys)
    if isfile(fullfile(here,'run84b_case.m'))
        addpath(fullfile(root,'readout'),fullfile(root,'Parameter'),here,fullfile(root,'fixtures'));
    end
    par.v84b=wa84b_params();
end
par.v83=waReadoutPara();
w=load81_waveforms(project);
meta=jsondecode(fileread(fullfile(ev,'smoke81_pulse.json')));
assert(strcmp(meta.bin_sha256,'fb8626060283b19f902c7be88c5ad2bc37b15eb701cedf27394fca07c812cd41'));
report=struct('matlab',version('-release'),'legacyCommonInput','unavailable',...
    'historySHA256',w.sha256,'smoke81_SHA256',meta.bin_sha256);
% 复核 #80 的固定 1296 条轨迹参考分母与新误发门槛。此处只作为历史对照，不混入候选计数。
hist=jsondecode(fileread(fullfile(ev,'timing81_score.json')));
b=hist.v80.h79_27;assert(isequal([b.total b.extra b.lost b.passed b.motion_ok],[1296 2905 498178 540 5570837]));
report.baseline80=struct('source','timing81_score.json v80.h79_27','tracks',b.total,...
    'extra',b.extra,'lost',b.lost,'passed',b.passed,'motionHit',b.motion_ok);
delays=[0 1 2 17 20];
recs=cell((1344+60)*numel(keys),1);n=0;
for k=1:4
    ids=w.sets(k).caseIds;
    for row=1:12
        clean=struct();
        for j=1:numel(ids)
            s=load81_replay(w,'79',ids(j),row,0);
            for a=1:numel(keys)
                name=keys{a};o=estimate(s,par.(name),name);
                if j==1
                    assert(strcmp(s.kind,'clean'));
                    clean.(name)=o.directionPublished;
                end
                n=n+1;recs{n}=score(s,o,name,clean.(name));
            end
        end
    end
    fprintf('h79 %d/4, %d tracks\n',k,n);
end
aux=cell(60,1);nAux=0;
for d=delays
    for row=1:12
        s=smoke81_case(project,ev,row,d);s.kind='real_pulse';
        for a=1:numel(keys)
            name=keys{a};o=estimate(s,par.(name),name);
            n=n+1;recs{n}=score(s,o,name,[]);
        end
        % 单列反事实对照，历史主分母从不借用共模真值。相同轨迹的延迟副本共用同一噪声。
        if ismember('v84b',keys)
            assert(meta.df0_mHz==200);
            sa=add84_common(s,struct('initial_mHz',meta.df0_mHz,'seed',841000+row));
            o=estimate(sa,par.v84b,'v84b');
            nAux=nAux+1;aux{nAux}=score(sa,o,'v84b',[]);
            aux{nAux}.arm="v84b_simulated_common";
        end
    end
end
assert(n==numel(recs));tracks=struct2table(vertcat(recs{:}));
for a=1:numel(keys)
    name=keys{a}; z=tracks(tracks.arm==name,:);
    h=z(startsWith(z.dataset,"timing79"),:);
    t=h(h.kind~="clean",:);sm=z(z.dataset=="smoke81_pulse",:);
    assert(height(t)==1296 && height(h)==1344 && height(sm)==60);
    assert(height(unique(h(:,{'case_id','row'})))==1344);
    r=struct();
    r.h79_clean=totals(h(h.kind=="clean",:));
    r.h79_27=totals(t);
    r.h79_24=totals(t(ismember(t.kind,["step","spike"]),:));
    for k=["absent","gap","gap_spike","step","spike"]
        r.("h79_"+k)=totals(t(t.kind==k,:));
    end
    r.smoke81=totals(sm);
    for k=1:numel(delays)
        v=totals(sm(sm.delay==delays(k),:));
        assert(isequal([v.post v.motion v.staticTotal],[204000 74800 68000]));
        v.delay=delays(k);r.smokeByDelay(k)=v;
    end
    r.meetsExtraLimit=(r.h79_27.extra<=b.extra);
    r.meetsSmokeCoverage=(r.smoke81.postCoverage>0.90);
    if strcmp(name,'v84b')
        r.smokeInBounds=(r.smoke81.outside==0 && r.smoke81.valid>0);
        r.historyInBounds=(r.h79_27.outside==0 && r.h79_27.valid>0);
        assert(nAux==60);
        tAux=struct2table(vertcat(aux{:}));
        r.smoke81SimulatedCommon=totals(tAux);
        r.auxConfiguration='add84_common default, fixed +200 mHz, seed=841000+row';
        for k=1:numel(delays)
            v=totals(tAux(tAux.delay==delays(k),:));v.delay=delays(k);
            r.smokeByDelaySimulatedCommon(k)=v;
        end
    end
    report.(name)=r;
    fprintf('%s extra %g lost %g smoke coverage %.6f outside %g\n',name,r.h79_27.extra,r.h79_27.lost,...
        r.smoke81.postCoverage,r.smoke81.outside);
end
if nAux>0,tracks=[tracks;tAux];end
if ~isempty(dest)
    if ~isfolder(dest),mkdir(dest);end
    tag='legacy84b';if ~strcmp(arm,'v84b'),tag=[tag '_' arm];end
    writetable(tracks,fullfile(dest,[tag '_tracks.csv']),'Encoding','UTF-8');
    f=fopen(fullfile(dest,[tag '.json']),'w','n','UTF-8');assert(f>=0);
    done=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function o=estimate(s,p,name)
% 历史归档没有 common_mHz、commonValid 或 commonT1；按观测缺失协议走默认路径。
if strcmp(name,'v84b')
    o=run84b_case(s,p,'matlab');
else
    o=run83_case(s,p,'matlab');
end
end

function r=score(s,o,name,clean)
% #81 的新增误发定义：全静止轨非零或运动反向，且同一时刻干净轨没有错。
% post 从零基 k=3400 起。停转后残留方向单计，未发布不能充当运动成功。
d=o.directionPublished(:);ok=logical(o.ready(:));n=numel(d);
assert(n==20400 && all(ismember(d,[-1 0 1])) && all(ok|d==0));
t=(0:n-1)';post=t>=2*s.hz; y=sign(s.rateTrue(:));mv=y~=0;st=s.pol==0;
wrong=@(v)((v~=0)&st)|(mv&v==-y);
r=struct('arm',string(name),'dataset',string(s.dataset),'case_id',s.caseId,'row',s.row,...
    'angle_deg',s.angle,'polarity',s.pol,'delay',s.delay,'kind',string(s.kind),...
    'amp_mrad',s.amp,'frames',n,'post',nnz(post),'blocked',nnz(post&~ok),...
    'staticBad',nnz(st&post&d~=0),'staticTotal',nnz(st&post),'motion',nnz(mv),...
    'motionHit',nnz(mv&d==y),'reverse',nnz(mv&d==-y),'motionBlocked',nnz(mv&~ok),...
    'pending',nnz(mv&ok&d==0),'returnBad',nnz(post&~st&~mv&d~=0),...
    'extra',NaN,'lost',NaN,'harmed',NaN);
assert(r.motionHit+r.reverse+r.motionBlocked+r.pending==r.motion);
if ~isempty(clean)
    r.extra=nnz(post & wrong(d) & ~wrong(clean(:)));
    r.lost=nnz(mv & clean(:)==y & d~=y);r.harmed=double(r.extra>0);
end
% 按第81号的严格五段末秒测试计数，不以拒发换取静止误发率。
pass=false(1,5);
for k=1:5
    q=s.edges(k+1)-s.hz+1:s.edges(k+1);v=d(q);target=y(q(end));
    if target==0
        pass(k)=all(ok(q)) && nnz(v)*1000<15*s.hz;
    else
        pass(k)=all(ok(q)) && nnz(v==target)*100>88*s.hz && ~any(v==-target);
    end
end
r.passed=double(all(pass));
av=logical(o.angleValid(:));ap=o.anglePublished(:);
assert(numel(av)==n && all(isfinite(ap(av))));
r.valid=nnz(av);r.postValid=nnz(av&post);r.validAtEnd=double(av(end));
r.epochs=0;r.peak_urad=NaN;r.outside=NaN;r.peakBound_urad=NaN;r.maxExcess_urad=NaN;
is84=strcmp(name,'v84b');
if is84
    epoch=o.epoch(:);bd=o.angleBound(:);
    assert(numel(epoch)==n && numel(bd)==n && all(isfinite(bd(av))) && all(bd(av)>=0));
    r.outside=0;
else
    epoch=ones(n,1);
end
if ~any(av),return;end
% 真值在每个新纪元首次发布时重锚；不跨越未观测区间连接累积角。
ix=find(av);ids=epoch(ix);assert(all(isfinite(ids)) && all(diff(ids)>=0) && all(ids==floor(ids)));
starts=[true;diff(ids)>0];r.epochs=nnz(starts);
assert(all(diff(ix)==1|starts(2:end)),'无效段后的首次发布沿用了旧纪元');
anchors=ix(starts);a=anchors(cumsum(starts));
err=abs(ap(ix)-(s.angleTrue(ix)-s.angleTrue(a)));
r.peak_urad=1e6*max(err);
if is84
    r.outside=nnz(err>bd(ix));r.peakBound_urad=1e6*max(bd(ix));
    r.maxExcess_urad=1e6*max(err-bd(ix));
end
end

function r=totals(t)
r.total=height(t);
for key=["frames","post","blocked","staticBad","staticTotal","motion","motionHit",...
        "reverse","motionBlocked","pending","returnBad","extra","lost","harmed","passed",...
        "valid","postValid","validAtEnd","epochs","outside"]
    r.(key)=sum(t.(key));
end
r.postCoverage=r.postValid/r.post;
r.motionHitFraction=r.motionHit/r.motion;
r.peak_urad=max(t.peak_urad);r.peakBound_urad=max(t.peakBound_urad);
r.maxExcess_urad=max(t.maxExcess_urad);
r.neverPublished=nnz(t.valid==0);r.multiEpoch=nnz(t.epochs>1);
end
