function s=case83_pair(project,cache,row,kind,delay)
% 加载第83号配对试验的单条轨迹，每个量保持独立列向量，接口和 #81 一致。
% kind='clean' 平滑标称，'phase' 参考相位异常，'pulse' 真脉冲，'step' 真持续阶跃。
% 前12行升坡开发、13:24 升坡留出，25:36 和 37:48 依次为降坡开发与留出。
% delay 为到达延迟，单位帧。仿真器仅传入物理观测量和报文，末尾真值限评分器使用。
if nargin<1||isempty(project),project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,row=1;end
if nargin<4,kind='pulse';end
if nargin<5,delay=0;end
validateattributes(row,{'numeric'},{'scalar','integer','>=',1,'<=',48});
validateattributes(delay,{'numeric'},{'scalar','integer','>=',0,'<',425});
arm=find(strcmp(char(kind),{'clean','pulse','step','phase'}),1);
assert(~isempty(arm),'场景必须是 clean、pulse、step 或 phase');
physical=[1 2 3 1]; pick=physical(arm);
file=fullfile(cache,sprintf('pair83_%02d.mat',row));
assert(isfile(file),'请先执行 generate83_pairs 构造本地缓存');
d=load(file);m=d.m;
assert(isequal(d.phases(:,2),d.phases(:,4)) && m.group==ceil(row/12));
n=m.frames; ix=d.endpoint; width=m.period;
assert(all(diff(ix)==width) && numel(ix)==48);
s.az=d.data(:,1,pick); s.s3=d.data(:,2,pick); s.phi2=d.data(:,3,pick);
s.rawAng=-(unwrap(s.az)-s.az(1))/(4*m.B);
s.fRef=50*ones(n,1);s.refValidIn=ones(n,1);s.refStrobe=zeros(n,1);
s.refSeq=zeros(n,1);s.refT0=zeros(n,1);s.refT1=zeros(n,1);s.sourceStatus=ones(n,1);
% 端点 k 记录 [0,k) 实际相位。区间均值在右端点加时延后才进入保持寄存器。
ref=diff(d.phases(:,arm))*m.fs*1e3/(2*pi*width);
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
s.dataset='pair83';s.kind=char(kind);s.row=row;s.caseId=arm;s.delay=delay;
s.angle=m.angle;s.pol=m.pol;s.hz=m.fs;s.edges=m.edges(:);
s.rateTrue=repelem(m.pol*m.rate(:),diff(s.edges));
s.angleTrue=[0;cumsum(s.rateTrue(1:end-1))]/(m.fs*1000);
s.splitTrue_mHz=d.split(:,pick);
s.firstTick=m.startTick;s.resetTick=m.resetTick;s.dev=m.dev;s.driftSign=m.dr;
s.amplitude_mHz=m.amp;s.phaseJump_mrad=m.amp*width*2*pi/m.fs;
s.event=m.startTick+width;s.amp=double(arm==4)*s.phaseJump_mrad;
end
