function s=case84_blind(project,cache,row,kind,delay)
% 加载第84号非整窗盲测的单条轨迹，每个量保持独立列向量，接口和 #81 一致。
% kind='clean' 恒定频差，'phase' 参考异常，'pulse' 真脉冲，'common' 参考异常叠加共模。
% 初角 10.6、55.6、19.125、60 度，每组三行的运动极性依次为 0、+1、-1。
% delay 为到达延迟，单位帧。仿真器仅传入物理观测量和报文，末尾真值限评分器使用。
if nargin<1||isempty(project),project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA84_blind');end
if nargin<3,row=1;end
if nargin<4,kind='pulse';end
if nargin<5,delay=0;end
validateattributes(row,{'numeric'},{'scalar','integer','>=',1,'<=',12});
validateattributes(delay,{'numeric'},{'scalar','integer','>=',0,'<',425});
arm=find(strcmp(char(kind),{'clean','pulse','phase','common'}),1);
assert(~isempty(arm),'场景必须是 clean、pulse、phase 或 common');
physical=[1 2 1 3]; pick=physical(arm); refArm=min(arm,3);
file=fullfile(cache,sprintf('blind84_%02d.mat',row));
assert(isfile(file),'请先执行 generate84_blind 构造本地缓存');
d=load(file);m=d.m;
assert(isequal(d.phases(:,2),d.phases(:,3)) && all(m.valid==20400) && ~any(m.clips,'all'));
n=m.frames; ix=d.endpoint; width=m.period;
assert(all(diff(ix)==width) && numel(ix)==48);
s.az=d.data(:,1,pick); s.s3=d.data(:,2,pick); s.phi2=d.data(:,3,pick);
s.rawAng=-(unwrap(s.az)-s.az(1))/(4*m.B);
s.fRef=50*ones(n,1);s.refValidIn=ones(n,1);s.refStrobe=zeros(n,1);
s.refSeq=zeros(n,1);s.refT0=zeros(n,1);s.refT1=zeros(n,1);s.sourceStatus=ones(n,1);
% 端点 k 记录 [0,k) 实际相位。区间均值在右端点加时延后才进入保持寄存器。
ref=diff(d.phases(:,refArm))*m.fs*1e3/(2*pi*width);
for j=1:numel(ref)
    left=ix(j+1)+delay+1;
    if left>n, break;end
    slot=left:min(n,left+width-1);
    s.refStrobe(left)=1; s.refSeq(slot)=mod(j,65536);
    s.refT0(slot)=ix(j);s.refT1(slot)=ix(j+1);s.fRef(slot)=ref(j);
end
s.cal=jsondecode(fileread(fullfile(project,'research','prl_serial_soc_20261208','timing76_fit.json')));
s.zThr=m.D(2);s.dThr=m.Z(2,1);s.cal.zThr=s.zThr;s.cal.dThr=s.dThr;
% 下列为评分记录，禁止回灌。splitTrue_mHz 为瞬时物理频差，不能作为融合输入。
s.dataset='blind84';s.kind=char(kind);s.row=row;s.caseId=arm;s.delay=delay;
s.angle=m.angle;s.pol=m.pol;s.hz=m.fs;s.edges=m.edges(:);
s.rateTrue=repelem(m.pol*m.rate(:),diff(s.edges));
s.angleTrue=[0;cumsum(s.rateTrue(1:end-1))]/(m.fs*1000);
s.splitTrue_mHz=d.split(:,pick);
s.df0True_mHz=d.df(:,pick); % 仅注入独立辅助鉴频器
s.firstTick=m.startTick;s.resetTick=m.resetTick;s.dev=false;s.driftSign=0;
s.firstWidth=m.firstWidth;s.resetWidth=m.resetWidth;
s.amplitude_mHz=m.amp;s.resetAmplitude_mHz=m.resetAmp;
s.phaseJump_mrad=m.amp*m.firstWidth*2*pi/m.fs;
s.resetPhaseJump_mrad=m.resetAmp*m.resetWidth*2*pi/m.fs;
s.event=ix(find(ix>m.startTick,1));s.amp=double(arm>=3)*s.phaseJump_mrad;
end
