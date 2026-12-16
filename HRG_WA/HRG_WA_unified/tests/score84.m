function [report,t]=score84(project,cache,dest)
% 第84号同波形单因素消融。复用第83号配对缓存与分组，参考输入始终不随算法臂变化。
% cache 指向已由 verify83_pairs 核验的目录。真值、事件标签和初角仅用于离线评分。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1||isempty(project),project=fileparts(root);end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,dest=here;end
original=path;restore=onCleanup(@()path(original)); %#ok<NASGU>
u=fullfile(project,'HRG_WA_unified');
addpath(fullfile(u,'fixtures'),fullfile(u,'Parameter'));
if isfolder(fullfile(root,'readout'))
    addpath(fullfile(root,'readout'),fullfile(root,'fixtures'),fullfile(root,'Parameter'),here);
end
protocol=jsondecode(fileread(fullfile(u,'tests','protocol83.json')));
p=wa84_params();assert(p.N==protocol.window_frames && p.fs==protocol.rate_hz);
names=["v84","noTrend","noAge","noInertia","noCommon","oneWindow","noBlank"];
par=repmat(p,size(names));
par(2).useTrend=0;par(3).useAge=0;par(4).useInertia=0;par(5).useCommon=0;
par(6).dirPolicy=1;par(7).dirPolicy=0;
assert(p.dirPolicy==2 && p.useInertia==2 && all([p.useAge p.useTrend p.useCommon]==1));
rows=cell(48*2*4*numel(names),1);n=0;np=0;
for row=1:48
    for lag=protocol.delays(:)'
        for ik=1:numel(protocol.classes)
            kind=protocol.classes{ik};
            % 同一独立鉴频器噪声流重放至各臂，各场景共用，不能当作独立重复。
            s=add84_common(case83_pair(project,cache,row,kind,lag),struct('seed',840731));
            assert(isequal([s.firstTick;s.resetTick],protocol.events(:)));
            assert(numel(s.az)==20400 && all(abs(s.rateTrue)<=p.rateLimit*1e3+1e-14));
            if strcmp(kind,'pulse'),peer=s;end
            if strcmp(kind,'phase')
                for key={'fRef','refStrobe','refValidIn','refSeq','refT0','refT1','sourceStatus',...
                        'common_mHz','commonValid','commonT1'}
                    assert(isequal(s.(key{1}),peer.(key{1})));
                end
                np=np+1;
            end
            for ia=1:numel(names)
                o=run84_case(s,par(ia),'matlab');n=n+1;
                rows{n}=track(s,o,names(ia),lag,par(ia));
            end
        end
    end
    if mod(row,6)==0,fprintf('84 row %d, runs %d\n',row,n);end
end
assert(n==numel(rows) && np==96);
t=struct2table(vertcat(rows{:}));assert(height(t)==2688);
if ~isempty(dest)
    if ~isfolder(dest),mkdir(dest);end
    writetable(t,fullfile(dest,'scores84.csv'));
end
report=summarize84(project,dest,t);
end

function r=track(s,o,arm,lag,cfg)
% 零基 3400 帧后统计方向，静止轨、运动段、运动后的停段分开。角误差每个纪元单独置零。
r=struct('row',s.row,'dev',double(s.dev),'lag',lag,'kind',string(s.kind),'arm',arm,...
    'angle',s.angle,'pol',s.pol,'useInertia',cfg.useInertia,'useTrend',cfg.useTrend,...
    'useAge',cfg.useAge,'useCommon',cfg.useCommon,'dirPolicy',cfg.dirPolicy);
N=cfg.N;
a=logical(o.angleValid);post=(1:numel(a))'>3400;d=o.directionPublished;moving=s.rateTrue~=0;
start=a & ~[false;a(1:end-1)];origin=find(start);assert(~isempty(origin));
assert(isequal(cumsum(start),o.epoch) && all(o.anglePublished(start)==0));
err=abs(o.anglePublished(a)-(s.angleTrue(a)-s.angleTrue(origin(o.epoch(a)))));
bound=o.angleBound(a);assert(all(isfinite(err)) && all(isfinite(bound) & bound>=0));
r.angleMax_urad=max(err)*1e6;r.angleFrames=nnz(a);r.postAngle=nnz(post&a);
r.boundMax_urad=max(bound)*1e6;r.outside=nnz(err>bound);r.boundExcess_rad=max([0;err-bound]);
r.epochs=numel(origin);r.gap=double(any(~a(origin(1):end)));
r.unrecovered=double(~a(end));r.postBoundOutside=nnz(err>bound & post(a));
r.ready=nnz(o.ready);r.blank=nnz(post&o.blank);
r.dirFrames=nnz(d);r.slowFrames=nnz(post&moving);
r.correctDir=nnz(post & moving & d==sign(s.rateTrue));r.motionReverse=nnz(post & d.*s.rateTrue<0);
r.staticFrames=nnz(post & s.pol==0);r.staticBad=nnz(post & s.pol==0 & d~=0);
r.afterStop=nnz(post & s.pol~=0 & ~moving & d~=0);
r.wrongDir=nnz(d~=0 & d~=sign(s.rateTrue));
ix=post & logical(o.ready);df=o.held(ix)-s.splitTrue_mHz(ix);
r.nDf=nnz(ix);r.dfBias=mean(df);r.dfRms=sqrt(mean(df.^2));
% 两个预定首包对应给定频差激励的前沿或持续阶跃的起止。额外两个回落沿仅对 pulse/phase 评分。
front=[s.firstTick;s.resetTick]+N+lag+1;tail=zeros(0,1);
if r.kind=="clean",front=zeros(0,1);
elseif r.kind~="step",tail=front+N;end
target=1-2*(r.kind=="phase");
ix=[front;tail];assert(all(s.refStrobe(ix)==1) && ~any(o.code(~o.edge)));
r.events=nnz(o.edge);r.extra=r.events-nnz(o.edge(ix));r.allExpected=numel(ix);
r.allMiss=nnz(~o.edge(ix));r.allReject=nnz(o.edge(ix)&o.code(ix)==0);
r.allRight=nnz(o.code(ix)==target);r.allWrong=nnz(o.code(ix)==-target);
r.frontRight=nnz(o.code(front)==target);r.frontWrong=nnz(o.code(front)==-target);
r.frontReject=nnz(o.edge(front)&o.code(front)==0);r.frontMiss=nnz(~o.edge(front));
r.tailRight=nnz(o.code(tail)==target);r.tailWrong=nnz(o.code(tail)==-target);
r.tailReject=nnz(o.edge(tail)&o.code(tail)==0);r.tailMiss=nnz(~o.edge(tail));
r.weakRight=nnz(o.weak(ix)&o.code(ix)==target);r.weakWrong=nnz(o.weak(ix)&o.code(ix)==-target);
r.weakReject=nnz(o.weak(ix)&o.code(ix)==0);
r.strongTailRight=nnz(~o.weak(tail)&o.code(tail)==target);
r.strongTailWrong=nnz(~o.weak(tail)&o.code(tail)==-target);
r.strongTailReject=nnz(~o.weak(tail)&o.edge(tail)&o.code(tail)==0);
r.restored=nnz(o.restored);r.independent=nnz(o.independent(ix));
assert(r.allRight+r.allWrong+r.allReject+r.allMiss==r.allExpected && r.extra>=0);
end
