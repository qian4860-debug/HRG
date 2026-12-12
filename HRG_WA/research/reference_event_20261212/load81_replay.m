function s=load81_replay(waves,source,caseId,row,delay)
% source='79' 时 caseId 是 timing79_cases.json 的 1 基原编号 43..154。
% source='b1' 的编号 1 干净，2..7 毛刺 / 8..13 阶跃，依次 ±0.6/±1.2/±5 mrad。
% source='b2' 或 'b3' 的编号为 1。delay 只推迟到达帧，采样区间不变。
if nargin<5, delay=0; end
validateattributes(row,{'numeric'},{'scalar','integer','>=',1,'<=',12});
validateattributes(delay,{'numeric'},{'scalar','integer','>=',0,'<',425});
switch char(source)
    case '79'
        k=find(arrayfun(@(z) any(z.caseIds==caseId),waves.sets(1:4)),1);
    case 'b1', k=5;
    case 'b2', k=6;
    case 'b3', k=7;
    otherwise, error('未知回放来源 %s',source)
end
assert(~isempty(k),'未知 #79 场景号 %d',caseId);
ds=waves.sets(k);
j=find(ds.caseIds==caseId,1);
assert(~isempty(j),'未知场景 %s/%d',source,caseId);
ev=ds.events(j); ix=ds.ix; v=ds.phase;
if startsWith(ev.kind,'gap')
    v(ix>=5100 & ix<8500)=NaN;   % 缺端点会使左右相邻两次差分同时无效
end
if ev.amp~=0
    idx=find(ix==ev.event,1); assert(~isempty(idx));
    v=perturb(v,idx,ev.amp,ev.kind);
    if k==5
        idx2=find(ix>=7.25*waves.hz,1);
        v=perturb(v,idx2,-ev.amp,ev.kind);
    end
end
n=ds.meta.frames;
s.az=ds.data(:,1,row); s.s3=ds.data(:,2,row); s.phi2=ds.data(:,3,row);
s.rawAng=-(unwrap(s.az)-s.az(1))/(4*ds.meta.B);
% 前 637 帧的 50 mHz 是兼容旧接口的占位。新接口在此期间没有有效区间。
% strobe 表示收到报文，可携带无效标志。absent 表示没有报文。
s.fRef=50*ones(n,1); s.refValidIn=ones(n,1);
s.refStrobe=zeros(n,1); s.refSeq=zeros(n,1);
s.refT0=zeros(n,1); s.refT1=zeros(n,1); s.sourceStatus=ones(n,1);
if strcmp(ev.kind,'absent')
    s.refValidIn(:)=0;
else
    ref=diff(v)*waves.hz*1e3/(2*pi*425);
    for q=1:numel(ref)
        t=ix(q+1)+delay;
        if t>=n, break; end
        slot=t+1:min(n,t+425);
        s.refStrobe(t+1)=1;
        s.refSeq(slot)=mod(q,65536);
        s.refT0(slot)=ix(q);
        s.refT1(slot)=ix(q+1);
        if isfinite(ref(q))
            s.fRef(slot)=ref(q);
        else
            s.refValidIn(slot)=0;
        end
    end
end
% 阈值变量名完全沿用 split80_estimate 的调用顺序。
s.cal=waves.cal;
s.zThr=ds.meta.D(2); s.dThr=ds.meta.Z(2,1);
s.cal.zThr=s.zThr; s.cal.dThr=s.dThr;
% 以下信息仅供评分与图注，不能输入算法。
s.dataset=ds.name; s.caseId=caseId; s.row=row; s.delay=delay;
s.kind=ev.kind; s.amp=ev.amp; s.event=ev.event;
s.angle=ds.meta.rows(row).angle; s.pol=ds.meta.rows(row).polarity;
s.hz=waves.hz; s.edges=waves.edges;
s.rateTrue=repelem(s.pol*waves.profile,diff(s.edges)); % mrad/s
s.angleTrue=[0;cumsum(s.rateTrue(1:end-1))]/(s.hz*1000); % rad，左端速率积分
end

function v=perturb(v,idx,amp,kind)
if strcmp(kind,'step')
    v(idx:end)=v(idx:end)+amp/1000;
else
    v(idx)=v(idx)+amp/1000;
end
end
