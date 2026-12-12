function out=score81_matlab(project,folder,mode)
% 离线逐轨评分。用相同物理波形、同一参考噪声、同算法和同延迟的干净参考作对照。
% score81_matlab() 全量。score81_matlab([],[],'smoke') 快测，不覆盖全量结果。
% score81_matlab([],[],'baseline') 仅核验 #80 历史计数。
if nargin<1, project=[]; end
if nargin<2 || isempty(folder), folder=fileparts(mfilename('fullpath')); end
if nargin<3 || isempty(mode), mode='full'; end
mode=validatestring(mode,{'full','smoke','baseline'});
smoke=strcmp(mode,'smoke'); baseline=strcmp(mode,'baseline');
waves=load81_waveforms(project);
oldpath=path;
restore=onCleanup(@()path(oldpath)); %#ok<NASGU>
addpath(waves.p80);
assert(strcmpi(which('split80_estimate'),fullfile(waves.p80,'split80_estimate.m')));
methods={'v80','v81','v81_pub','v81_iq'};
if baseline, methods=methods(1); end
sources={'79','79','79','79','b1','b2','b3'};
records=cell(1924*numel(methods),1);
count=0;
for delay=0:1
    for k=1:7
        if delay && k>4, continue; end
        ds=waves.sets(k);
        rows=1:12;
        if delay, rows=find([ds.meta.rows.polarity]==0); end
        if smoke
            if k<=4 && ~any(ismember(ds.caseIds,[53 143])), continue; end
            rows=intersect(rows,[1 3 4 6 7 9 12]);
        end
        for row=rows
            clean=cell(1,numel(methods));
            for j=1:numel(ds.events)
                cid=ds.caseIds(j); kind=ds.events(j).kind;
                if delay && ~ismember(kind,{'clean','spike','step'}), continue; end
                if smoke && k<=4 && j>1 && ~ismember(cid,[53 143]), continue; end
                if smoke && k==5 && ~ismember(cid,[1 5 10]), continue; end
                s=load81_replay(waves,sources{k},cid,row,delay);
                runs=run_estimators(s,baseline);
                for m=1:numel(methods)
                    x=runs{m};
                    if j==1, clean{m}=x.direction; end
                    rec=score_track(s,x,clean{m},methods{m},runs{1});
                    count=count+1;
                    records{count}=rec;
                end
            end
        end
        fprintf('81 %-22s delay=%d, scored=%d\n',ds.name,delay,count);
    end
end
if ~smoke, assert(count==numel(records),'回放分母与预期不符'); end
t=struct2table(vertcat(records{1:count}));
if ~baseline
    % 防止旧版估计器忽略可选参数，使消融组与默认组实际上成为同一组。
    assert(any(t.corr_end_urad(t.method=="v81_pub")~=t.corr_end_urad(t.method=="v81_iq")), ...
        'preferIQ 没有改变任一末端校正角，请核查 split81_estimate 的版本。');
end
out=struct('experiment',81,'mode',mode,'release',version('-release'),'hz',waves.hz, ...
    'rows',height(t),'runs_per_method',height(t)/numel(methods),'input_sha256',waves.sha256);
out.notes={ ...
    '统计单位为回放轨迹与帧。同一波形的重复故障不等于独立机电样本。单帧延迟组仅含全程静止行。', ...
    'v80 为 #80 v2 rec680，v81 为内部方向，v81_pub 取 directionPublished。可用性统一按 ready，静止 0 方向仍可就绪。window_post 另计 816 帧满窗，dir_post 是有向发布帧数。', ...
    'v81_iq 仅在 iqStandOk 成立时关闭参考融合，取同一发布端口。此项为开发消融，默认算法未变。', ...
    'extra、lost 是相对同算法同延迟干净轨的新增错发和损失同向帧，b2/b3 无干净配对。', ...
    'vs80_* 是同一波形同一故障同延迟与 #80 的逐帧差异。new_bad 与 saved_bad 用全静止有向误报及运动反向的 post 定义。', ...
    'post 从零基 3400 帧开始。全静止误报只算全程静止行，运动后的第 3、5 段另计。', ...
    'rec80 为事件起 2 s 内最后未就绪后连续 200 帧确认，未中断记 0。correct200 是起点后首个连续 200 帧就绪且方向正确的确认用时。-1 表示右删失。', ...
    'corr_* 为未屏蔽的校正角相对首帧，corr_post_end 在 k=3400 统一重新归零，仅供诊断。pub_* 为首次发布归零且当前有效的角，仅统计有效样本。单位 µrad。空值不补 0。'};
for m=1:numel(methods)
    key=methods{m};
    out.(key)=summarize(t(t.method==string(key),:));
end
if ~smoke, check_reference(out.v80); end
tag='timing81';
if ~strcmp(mode,'full'), tag=[tag '_' mode]; end
if ~isfolder(folder), mkdir(folder); end
writetable(t,fullfile(folder,[tag '_tracks.csv']),'Encoding','UTF-8');
fid=fopen(fullfile(folder,[tag '_score.json']),'w','n','UTF-8'); assert(fid>=0);
cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(out,'PrettyPrint',true));
fprintf('SCORE81_OK mode=%s rows=%d runs_per_method=%d\n',mode,height(t),out.runs_per_method);
end

function runs=run_estimators(s,baseline)
% 分别调用两版算法。P1 的内部决策与外部发布从同一次估计中取出。
[~,ok,~,~,a,~,iso,~,~,~,~,~,d]=split80_estimate( ...
    s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,s.cal,true,680,s.zThr,s.dThr);
ref=struct('direction',d,'ready',logical(ok),'iso',logical(iso),'corrAng',a, ...
    'angleValid',[],'anglePublished',[],'gapLatched',[],'window',[],'dirValid',[]);
runs={ref};
if baseline, return; end
[runs{2},runs{3}]=checked81(s);
% 仅覆盖局部标定结构体，不改动默认估计器或归档标定文件。
s.cal.preferIQ=1;
[~,runs{4}]=checked81(s);
end

function [cur,published]=checked81(s)
[~,ok,~,~,a,~,iso,~,~,~,~,~,d,refUse,age,accepted,~,av,dv,gl,ap,dp,last,rx,trusted]=split81_estimate( ...
    s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,s.refStrobe,s.refSeq, ...
    s.refT0,s.refT1,s.sourceStatus,s.cal);
window=rx+1-cummax((rx+1).*(~trusted))>=816;
assert(isequal(dp,d.*double(dv)) && all(dv==(window & d~=0)));
assert(~any(accepted & (~s.refStrobe | age~=s.delay | ~s.refValidIn)));
assert(~any(refUse & (age<0 | age>=445 | iso)));
assert(~any(av & (~ok | gl | last~=rx)) && ~any(diff(double(gl))<0));
cur=struct('direction',d,'ready',logical(ok),'iso',logical(iso),'corrAng',a, ...
    'angleValid',logical(av),'anglePublished',ap,'gapLatched',logical(gl), ...
    'window',window,'dirValid',logical(dv));
published=cur;
published.direction=dp;
end

function r=score_track(s,x,clean,method,b)
d=x.direction; ok=x.ready;
n=numel(d); hz=s.hz; t=(0:n-1)';
assert(isequal(size(d),[numel(s.az) 1]) && ...
    all(d==0 | d==1 | d==-1) && all(ok | d==0) && all(isfinite(x.corrAng)));
y=sign(s.rateTrue); mv=y~=0; post=t>=2*hz;
st=s.pol==0;
wrong=@(v) ((v~=0)&st) | (mv & v==-y);
extra=wrong(d) & ~wrong(clean) & post;
lost=mv & clean==y & d~=y;
r=struct('method',string(method),'dataset',string(s.dataset),'case_id',s.caseId, ...
    'row',s.row,'angle_deg',s.angle,'polarity',s.pol,'delay',s.delay,'kind',string(s.kind), ...
    'amp_mrad',s.amp,'event',s.event,'frames',n,'post',nnz(post), ...
    'blocked',nnz(post&~ok),'longest_blocked',longest(post&~ok), ...
    'iso',nnz(post&x.iso),'longest_iso',longest(post&x.iso), ...
    'static_bad',nnz(st&post&d~=0),'static_total',nnz(st&post), ...
    'motion',nnz(mv),'motion_ok',nnz(mv&d==y),'motion_bad',nnz(mv&d==-y), ...
    'motion_blocked',nnz(mv&~ok),'motion_pending',nnz(mv&ok&d==0), ...
    'extra',nnz(extra),'lost',nnz(lost),'harmed',double(any(extra)), ...
    'first_ready',first0(ok),'first_extra',first0(extra),'last_extra',last0(extra));
assert(r.motion_ok+r.motion_bad+r.motion_pending+r.motion_blocked==r.motion);
% 区分干净参考对照和跨方法配对。两组计数可相同而错发时刻不同。
r.vs80_ready_changed=nnz(ok~=b.ready);
r.vs80_ready_changed_post=nnz(post & ok~=b.ready);
r.vs80_dir_changed=nnz(d~=b.direction);
r.vs80_dir_changed_post=nnz(post & d~=b.direction);
r.vs80_new_bad=nnz(post & wrong(d) & ~wrong(b.direction));
r.vs80_saved_bad=nnz(post & ~wrong(d) & wrong(b.direction));
r.vs80_lost=nnz(mv & d~=y & b.direction==y);
r.vs80_gained=nnz(mv & d==y & b.direction~=y);
if startsWith(s.kind,'real_')
    % 物理扰动无同噪声的“移除扰动”配对，不用另一次噪声试验冒充对照。
    r.extra=NaN; r.lost=NaN; r.harmed=NaN; r.first_extra=NaN; r.last_extra=NaN;
end
% 五段末秒要求静止最多 25 帧误发，运动至少 1497 帧同向且无反向。
passes=false(1,5);
for k=1:5
    q=s.edges(k+1)-hz+1:s.edges(k+1);
    target=y(q(end)); v=d(q);
    if target==0
        passes(k)=all(ok(q)) && nnz(v)*1000<15*hz;
    else
        passes(k)=all(ok(q)) && nnz(v==target)*100>88*hz && ~any(v==-target);
    end
    r.(['pass' num2str(k)])=double(passes(k));
end
r.passed=double(all(passes));
r.return_total=0; r.return_bad=0; r.return_blocked=0; r.return_tail_bad=0; r.return_passed=0;
if ~st
    for k=[3 5]
        q=s.edges(k)+1:s.edges(k+1);
        r.return_total=r.return_total+numel(q);
        r.return_bad=r.return_bad+nnz(d(q));
        r.return_blocked=r.return_blocked+nnz(~ok(q));
        r.return_tail_bad=r.return_tail_bad+nnz(d(q(end-hz+1:end)));
        r.return_passed=r.return_passed+passes(k);
    end
end
r.first_iso=first0(x.iso & t>=s.event);
r.rec80=NaN; r.correct200=NaN; r.extra2=NaN; r.blocked2=NaN;
event=s.event;
if strcmp(s.kind,'gap'), event=5312; end
if event>=0
    q=event+1:min(n,event+2*hz);
    r.extra2=nnz(extra(q)); r.blocked2=nnz(~ok(q));
    if isnan(r.extra), r.extra2=NaN; end
    r.rec80=0;
    if r.blocked2
        r.rec80=find(~ok(q),1,'last')+200;
        if r.rec80>numel(q), r.rec80=-1; end
    end
    c=[0;cumsum(ok(q) & d(q)==y(q))];
    r.correct200=first0(c(201:end)-c(1:end-200)==200);
    if r.correct200>=0, r.correct200=r.correct200+200; end
end
% 诊断角可在未就绪时漂移，故独立于对外发布的有效角。
err=(x.corrAng-x.corrAng(1)-s.angleTrue)*1e6;
r.corr_end_urad=err(end);
r.corr_post_end_urad=err(end)-err(2*hz+1);
r.corr_max_urad=max(abs(err));
r.corr_blocked_urad=peak(err(post&~ok));
r.corr_return1_urad=err(s.edges(4)); r.corr_return2_urad=err(end);
r.pub_total=NaN; r.pub_post=NaN; r.pub_end_urad=NaN;
r.pub_max_urad=NaN; r.pub_return1_urad=NaN; r.first_gap=NaN;
r.window_post=NaN; r.dir_post=NaN; r.motion_window=NaN;
if ~isempty(x.angleValid)
    av=x.angleValid;
    r.window_post=nnz(x.window&post); r.dir_post=nnz(x.dirValid&post);
    r.motion_window=nnz(x.window&mv);
    r.pub_total=nnz(av); r.pub_post=nnz(av&post); r.first_gap=first0(x.gapLatched);
    a=find(av,1);
    if ~isempty(a)
        e=(x.anglePublished-(s.angleTrue-s.angleTrue(a)))*1e6;
        assert(all(isfinite(e(av))));
        r.pub_max_urad=peak(e(av));
        if av(end), r.pub_end_urad=e(end); end
        if av(s.edges(4)), r.pub_return1_urad=e(s.edges(4)); end
    end
end
end

function z=first0(v)
z=find(v,1)-1; if isempty(z), z=-1; end
end
function z=last0(v)
z=find(v,1,'last')-1; if isempty(z), z=-1; end
end
function z=peak(v)
z=max(abs(v)); if isempty(z), z=NaN; end
end
function z=longest(v)
e=diff([false;v;false]); z=max([0;find(e<0)-find(e>0)]);
end

function out=summarize(t)
h=startsWith(t.dataset,"timing79") & t.delay==0;
cl=t.kind=="clean";
phase=t.kind=="spike" | t.kind=="step";
b1=t.dataset=="timing80_b1_base";
b2=t.dataset=="timing80_b2_real_pulse";
b3=t.dataset=="timing80_b3_real_step";
strong=ismember(t.angle_deg,[19.125 30.375]); % 仅复用 #80 历史分组标签
out.h79_clean=aggregate(t(h&cl,:));
out.h79_24=aggregate(t(h&phase,:));
out.h79_27=aggregate(t(h&~cl,:));
for name=["absent","gap","gap_spike","spike","step"]
    out.("h79_"+name)=aggregate(t(h & t.kind==name,:));
end
out.h79_24_strong=aggregate(t(h&phase&strong,:));
out.h79_24_weak=aggregate(t(h&phase&~strong,:));
out.h79_24_a19=aggregate(t(h&phase&t.angle_deg==19.125,:));
out.h79_24_static=aggregate(t(h&phase&t.polarity==0,:));
out.h79_delay1_clean=aggregate(t(t.delay==1&cl,:));
out.h79_delay1_static=aggregate(t(t.delay==1&phase,:));
out.h79_delay1_a19=aggregate(t(t.delay==1&phase&t.angle_deg==19.125,:));
out.b1_clean=aggregate(t(b1&cl,:));
out.b1_mirror=aggregate(t(b1&~cl,:));
out.b2_pulse=aggregate(t(b2,:));
out.b2_pulse_strong=aggregate(t(b2&strong,:));
out.b2_pulse_weak=aggregate(t(b2&~strong,:));
out.b3_step=aggregate(t(b3,:));
out.b3_step_strong=aggregate(t(b3&strong,:));
out.b3_step_weak=aggregate(t(b3&~strong,:));
out.case53=table2struct(t(t.case_id==53&ismember(t.row,[1 7]), ...
    {'row','angle_deg','delay','extra','first_extra','first_iso','blocked','passed','pub_post'}));
end

function r=aggregate(t)
r.total=height(t);
names=["frames","post","blocked","iso","static_bad","static_total","motion", ...
    "motion_ok","motion_bad","motion_pending","motion_blocked","extra","lost","harmed", ...
    "pass1","pass2","pass3","pass4","pass5","passed","return_total","return_bad", ...
    "return_blocked","return_tail_bad","return_passed","pub_total","pub_post", ...
    "window_post","dir_post","motion_window","vs80_ready_changed","vs80_ready_changed_post", ...
    "vs80_dir_changed","vs80_dir_changed_post","vs80_new_bad","vs80_saved_bad","vs80_lost","vs80_gained"];
for name=names
    r.(name)=sum(t.(name));
end
r.return_segments=2*nnz(t.polarity);
r.coverage=1-r.blocked/r.post;
r.motion_hit_rate=r.motion_ok/r.motion;
r.pub_coverage=r.pub_post/r.post;
r.pub_valid_end=nnz(isfinite(t.pub_end_urad));
r.gap_latched=nnz(t.first_gap>=0);
if all(isnan(t.pub_total)), r.pub_valid_end=NaN; r.gap_latched=NaN; end
r.longest_blocked=peak(t.longest_blocked);
r.longest_iso=peak(t.longest_iso);
r.max_rec80=peak(t.rec80(t.rec80>=0));
r.censored_rec80=nnz(t.rec80<0);
r.max_correct200=peak(t.correct200(t.correct200>=0));
r.censored_correct200=nnz(t.correct200<0);
r.corr_end_abs_p95_urad=p95(t.corr_end_urad);
r.corr_post_end_abs_p95_urad=p95(t.corr_post_end_urad);
r.vs80_ready_changed_tracks=nnz(t.vs80_ready_changed);
r.vs80_dir_changed_tracks=nnz(t.vs80_dir_changed);
r.never_ready=nnz(t.first_ready<0);
r.corr_max_urad=peak(t.corr_max_urad);
r.pub_end_abs_p95_urad=p95(t.pub_end_urad);
r.pub_max_urad=peak(t.pub_max_urad(isfinite(t.pub_max_urad)));
end

function v=p95(x)
% 取绝对值的经验 95 分位，用最近秩，无需额外工具箱。
x=sort(abs(x(isfinite(x))));
if isempty(x), v=NaN; else, v=x(ceil(0.95*numel(x))); end
end

function check_reference(b)
% 历史分母回归。旧算法无法复现时不发布“候选改进”计数。
q=b.h79_clean;
assert(isequal([q.total q.passed q.static_bad q.motion_ok],[48 23 1318 222338]));
q=b.h79_24;
assert(isequal([q.total q.extra q.passed q.static_bad q.motion_ok q.motion_bad q.blocked], ...
    [1152 2905 483 34537 5050514 0 602346]));
q=b.h79_27;
assert(isequal([q.total q.extra q.lost q.passed q.blocked q.motion_ok q.motion_bad], ...
    [1296 2905 498178 540 1257138 5570837 0]));
assert(b.h79_spike.max_rec80==2154 && b.h79_step.max_rec80==1729);
assert(b.h79_delay1_static.total==384 && b.h79_delay1_static.extra==22168);
assert(b.b1_mirror.total==144 && b.b1_mirror.extra==0 && b.b1_mirror.passed==60);
assert(b.b2_pulse.total==12 && b.b3_step.total==12);
end
