function out=jitter81(project,folder)
% #79 全静止轨迹时延试验。对同一帧序列分别作旧接口、到达即审和定时审核。
% jitter81() 默认保存到本文件所在目录。此处无运动输入，不计低速同向及反向。
if nargin<1, project=[]; end
if nargin<2 || isempty(folder), folder=fileparts(mfilename('fullpath')); end
w=load81_waveforms(project);
old=path;
restore=onCleanup(@()path(old)); %#ok<NASGU>
addpath(w.p80);
assert(strcmpi(which('split80_estimate'),fullfile(w.p80,'split80_estimate.m')));
names={'fixed0','fixed1','fixed2','fixed17','fixed20','alternating01','bounded017'};
methods={'v80','p1','buffered'};
% 界限事先给定。每 18 份报文独立打乱 0:17，第三轮只取前 11 个。
% 同一种时序用于全部 16 条物理波形和对应的全部干净、故障报文。
bound=[0 1 2 17 20 1 17]; reuse=[1 2 3 4 5 2 4];
r=RandStream('mt19937ar','Seed',810019);
jitter=[randperm(r,18) randperm(r,18) randperm(r,18)]'-1;
lags=[repmat(bound(1:5),47,1) mod((0:46)',2) jitter(1:47)];
assert(all(lags>=0 & lags<=bound,'all') && isequal(max(lags),bound));
rec=cell(16*25*7*3,1); count=0;
for ds=1:4
    data=w.sets(ds);
    for row=find([data.meta.rows.polarity]==0)
        clean=cell(7,3); % 必须逐方法、逐时序重建完整参考判决
        for j=1:numel(data.events)
            if ~ismember(data.events(j).kind,{'clean','spike','step'}), continue; end
            s=load81_replay(w,'79',data.caseIds(j),row,0);
            assert(s.pol==0 && nnz(s.refStrobe)==47);
            fixed=cell(5,1);
            for g=1:7
                q=retime81(s,lags(:,g));
                if ds==1 && row==1 && j==1 && g<=5
                    compare_fixed(q,load81_replay(w,'79',data.caseIds(j),row,bound(g)));
                end
                [~,ok,~,~,~,~,~,~,~,~,~,~,d]=split80_estimate(q.az,q.s3,q.phi2, ...
                    q.fRef,q.refValidIn,q.rawAng,q.cal,true,680,q.zThr,q.dThr);
                legacy=struct('d',d,'ready',logical(ok),'valid',[],'gap',[]);
                y=run81(q);
                ix=q.refStrobe==1;
                assert(isequal(y(ix,15),lags(:,g)) && nnz(y(:,16))==47 && ~any(y(~ix,16)));
                p1=struct('d',y(:,22),'ready',logical(y(:,2)), ...
                    'valid',logical(y(:,18)),'gap',logical(y(:,20)));
                % 在无丢包、到达有界且有序时，等到已知上限才送审，相当于固定时延。
                % 同一包只释放一次，释放前保持上一包。复用前五组完整输出，不另计样本。
                if g<=5, fixed{g}=p1; end
                buffered=fixed{reuse(g)};
                results={legacy,p1,buffered};
                for m=1:3
                    if j==1, clean{g,m}=results{m}.d; end
                    count=count+1;
                    rec{count}=measure(results{m},clean{g,m},buffered,s,g,m,j==1);
                end
            end
        end
        fprintf('JITTER81 %s row=%d scored=%d\n',data.name,row,count);
    end
end
assert(count==numel(rec));
t=struct2table(vertcat(rec{:}));
out=struct('experiment',81,'release',version('-release'),'sample_rate_hz',w.hz, ...
    'physical_static_rows',16,'n_frames',20400,'post_start_zero_based',3400, ...
    'actual_runs_per_estimator',2800,'n_timing_patterns',7,'input_sha256',w.sha256);
out.notes={ ...
    '每组 16 条全静止历史闭环波形，同波形同噪声先运行完整参考，再逐一注入 24 个相位故障。不含运动行。', ...
    'v80 使用旧接口方向。p1 使用到达审核的第 22 列发布方向。buffered 先按该组预知的最大延迟缓存再送同一 P1。', ...
    '时延只改报文到达帧，采样区间和物理输入保持原样。交替从 0 开始。0 到 17 帧采用 mt19937ar 种子 810019 分轮随机排列。', ...
    '固定上限的实现复用对应固定时延组，不增加独立样本。只在无丢包、无乱序且上限保证成立时等价。', ...
    '计数自零基 3400 帧起。extra 为同算法、同波形、同延迟下完整参考未误发的新增误发帧。static_bad 是全部误发帧。', ...
    'blocked 为未就绪帧。interrupted 为首次就绪后出现过中断的轨迹数。gap_latched 和 pub_post 分别为连续角断点轨数、有效角帧数，旧接口不提供。', ...
    'vs_buffer_new_bad、vs_buffer_saved_bad 是相同帧与缓存基准的错发差异。passed 为五段末秒全部通过的轨数。'};
for g=1:7
    item=struct('bound_frames',bound(g),'lags',lags(:,g)', ...
        'mean_lag_frames',mean(lags(:,g)),'mean_buffer_wait_frames',mean(bound(g)-lags(:,g)), ...
        'buffer_reuses',names{reuse(g)});
    for m=1:3
        use=t.group==g & t.method==m;
        item.(methods{m}).clean=total(t(use&t.clean,:));
        item.(methods{m}).fault=total(t(use&~t.clean,:));
        assert(item.(methods{m}).clean.total==16 && item.(methods{m}).fault.total==384);
    end
    out.(names{g})=item;
    fprintf('%s extra v80=%d p1=%d buffered=%d\n',names{g}, ...
        item.v80.fault.extra,item.p1.fault.extra,item.buffered.fault.extra);
end
assert(out.fixed0.v80.fault.extra==2905 && out.fixed0.p1.fault.extra==2905);
assert(out.fixed1.v80.fault.extra==22168 && out.fixed1.p1.fault.extra==2934);
if ~isfolder(folder), mkdir(folder); end
fid=fopen(fullfile(folder,'jitter81.json'),'w','n','UTF-8'); assert(fid>=0);
cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(out,'PrettyPrint',true));
fprintf('JITTER81_OK static=16 faults=24 patterns=7 runs=5600\n');
end

function compare_fixed(a,b)
for name=["az","s3","phi2","rawAng","fRef","refValidIn","refStrobe","refT0","refT1","refSeq","sourceStatus"]
    assert(isequal(a.(name),b.(name)),'固定时延重排与原始夹具不符 %s',name);
end
end

function z=measure(x,clean,b,s,g,m,isClean)
q=3401:numel(x.d);
d=x.d(q); ok=x.ready(q); extra=d~=0 & clean(q)==0;
assert(all(x.ready | x.d==0) && all(abs(x.d)<=1));
z=struct('group',g,'method',m,'clean',isClean,'angle',s.angle, ...
    'post',numel(q),'static_bad',nnz(d),'pos',nnz(d>0),'neg',nnz(d<0), ...
    'extra',nnz(extra),'harmed',double(any(extra)),'blocked',nnz(~ok), ...
    'vs_buffer_new_bad',nnz(d~=0 & b.d(q)==0),'vs_buffer_saved_bad',nnz(d==0 & b.d(q)~=0), ...
    'interrupted',double(any(cummax(x.ready) & ~x.ready)),'gap_latched',NaN,'pub_post',NaN);
if ~isempty(x.gap)
    z.gap_latched=double(x.gap(end)); z.pub_post=nnz(x.valid(q));
    assert(z.gap_latched==z.interrupted);
end
ends=s.edges(2:end);
tail=ends(:)'-(s.hz-1:-1:0)';
z.passed=double(all(x.ready(tail),'all') && all(sum(x.d(tail)~=0,1)*1000<15*s.hz));
end

function a=total(t)
a.total=height(t);
for name=["post","static_bad","pos","neg","extra","harmed","blocked","passed", ...
        "interrupted","gap_latched","pub_post","vs_buffer_new_bad","vs_buffer_saved_bad"]
    a.(name)=sum(t.(name));
end
a.extra_a19=sum(t.extra(t.angle==19.125));
a.max_extra=max(t.extra);
a.ready_coverage=1-a.blocked/a.post;
a.pub_coverage=a.pub_post/a.post;
assert(a.pos+a.neg==a.static_bad);
end
