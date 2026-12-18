function [s,truth]=case84c_holdout(project,cache,row,arm,rep)
% 84C 独立留出回放。s 仅含 14 路独立观测和固定标定，truth 独立返回，仅限离线评分。
% 参考测量网格保持 425 帧，量测右端点和实际投递时刻分开。每个报文独立抽取 0..20 帧时延。
% 同一行四臂共用相位噪声与投递时延。相位异常只改变参考，不改物理路径。
[p,digest]=protocol84c_holdout();
validateattributes(row,{'numeric'},{'scalar','integer','>=',1,'<=',12});
validateattributes(rep,{'numeric'},{'scalar','integer','>=',1,'<=',3});
a=find(strcmp(arm,p.inputArms));assert(isscalar(a));
physical=[1 2 1 3];pick=physical(a);ref=min(a,3);
d=load(fullfile(cache,sprintf('holdout84c_%02d.mat',row)));
m=d.m; n=p.frames; ep=d.endpoint;
assert(strcmp(m.protocol,digest) && m.row==row && all(m.valid==n) && ~any(m.clips,'all'));
assert(isequal(ep,(p.origin:p.period:n-1)') && isequal(d.phases(:,2),d.phases(:,3)));
s.az=d.data(:,1,pick);s.s3=d.data(:,2,pick);s.phi2=d.data(:,3,pick);
s.rawAng=-(unwrap(s.az)-s.az(1))/(4*m.B);
s.fRef=p.split_mHz*ones(n,1);s.refValidIn=ones(n,1);s.refStrobe=zeros(n,1);
s.refSeq=zeros(n,1);s.refT0=zeros(n,1);s.refT1=zeros(n,1);s.sourceStatus=ones(n,1);
% 主参考、独立共模和到达的随机流独立。同一机械轨的三次噪声回放始终作为重复测量。
offset=row*p.skip+rep;
phaseStream=RandStream('mt19937ar','Seed',p.noiseSeed+offset);
delayStream=RandStream('mt19937ar','Seed',p.arrivalSeed+offset);
phase=d.phases(:,ref)+p.referencePhaseSigma_urad(rep)*1e-6*randn(phaseStream,size(ep));
value=diff(phase)*p.fs_Hz*1000/(2*pi*p.period);
lag=randi(delayStream,[p.lagMin p.lagMax],size(value));
arrival=ep(2:end)+lag+1;last=[arrival(2:end)-1;n];
assert(all(last>=arrival));
for j=1:numel(value)
    slot=arrival(j):last(j);s.refStrobe(arrival(j))=1;
    s.refSeq(slot)=mod(j,65536);s.fRef(slot)=value(j);
    s.refT0(slot)=ep(j);s.refT1(slot)=ep(j+1);
end
s.cal=jsondecode(fileread(fullfile(project,'research','prl_serial_soc_20261208','timing76_fit.json')));
s.cal.zThr=m.D(2);s.cal.dThr=m.Z(2,1);
% 物理中心频率只进入独立鉴频器，离开传感器即移除，读出不得访问。
s.df0True_mHz=d.df(:,pick);
s=add84_common(s,struct('seed',p.commonSeed+offset,'sigma_rad',p.commonPhaseSigma_urad(rep)*1e-6));
s=rmfield(s,'df0True_mHz');
if nargout<2,return;end
truth.row=row;truth.rep=rep;truth.arm=a;truth.angle=m.angle;truth.pol=m.pol;
truth.rate=repelem(m.pol*p.rate_mrad_s(:),diff(p.motionEdges(:)));
truth.relative=[0;cumsum(truth.rate(1:end-1))]/(p.fs_Hz*1000);
truth.lag=lag;truth.arrival=arrival;
% 每个非干净脉冲固定记首次受影响窗与其后首个干净窗两次。
% 跨窗脉冲的中间报文有部分重叠量，单列，不与外部触发或命中口径混合。
truth.front=[];truth.back=[];truth.middle=[];truth.target=0;
if a>1
    truth.target=2*(a==2)-1;
    for j=1:4
        t=p.start(row,j);e=t+p.width(row,j);
        ix=find(ep(1:end-1)<e & ep(2:end)>t);
        assert(numel(ix)==1+(j==2));
        truth.front(j,1)=arrival(ix(1));truth.back(j,1)=arrival(ix(end)+1);
        if j==2,truth.middle=arrival(ix(2));end
    end
end
end
