function report=verify84c_health(project,dest)
% 第84号第三阶段，自检边界和反例。保持主参考不变，在辅助测量分叉前后分别注入故障。
% 每条序列完整通过磁盘原生读出图，检查原因码、健康位和相邻可用位，含未接收帧。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,dest=fullfile(root,'tests');end
prev=path;restore=onCleanup(@()path(prev)); %#ok<NASGU>
for d={'readout','tests','Parameter','fixtures'},addpath(fullfile(root,d{1}));end
m='WA_Guard_Nav84C';assert(~bdIsLoaded(m),'请先关闭同名模型');
load_system(fullfile(root,'readout',[m '.slx']));closeIt=onCleanup(@()close_system(m,0)); %#ok<NASGU>
p=wa84c_params();N=20400;lag=20;fs=p.fs;L=p.N;
% 采用和第二阶段完全相同的低噪声中心偏频及相位量化格。所有注入只在报文判定拍生效。
s=analytic84(project,p,50);
for key={'az','rawAng','refValidIn','sourceStatus','s3','fRef'}
    s.(key{1})=repmat(s.(key{1})(1),N,1);
end
s.phi2=atan2(sin((0:N-1)'*(2*pi*(-350)/(1000*fs))),cos((0:N-1)'*(2*pi*(-350)/(1000*fs))));
for key={'refSeq','refT0','refT1','refStrobe'},s.(key{1})=zeros(N,1);end
e=(p.origin+L:L:N-lag-1)';k=e+lag+1;count=numel(k);assert(count==47);
s.refT0(k)=e-L;s.refT1(k)=e;s.refStrobe(k)=1;s.refSeq(k)=(1:count)';
lsb=2e-6*fs*1000/(2*pi*L);freq=lsb*round(200/lsb);
s.df0True_mHz=freq*ones(N,1);
s=add84_common(s,struct('seed',840731,'sigma_rad',.05e-6));
report=struct('release',version('-release'),'lsb_mHz',lsb,'center_mHz',freq,'sigma_rad',.05e-6,...
    'period',L,'delay',lag,'packetsPerRun',count,'faultPackets',24);
runs=0;active=probe84c(s);idx=(9:32)';bad=k(idx);q=idx*0;
% 共模恒值与低噪声重复量化，不能仅靠读数变化识别。
run('lowPassive',s,[],[]);
run('lowActive',active,zeros(count,1),[]);
fixed=s;fixed.common_mHz(k)=200;
run('constantPassive',fixed,[zeros(4,1);5*ones(count-4,1)],[]);
run('constantActive',probe84c(fixed),zeros(count,1),[]);
% 三值循环。分叉前注入时，回读同样响应失效值，构成不可辨识反例。
cycle=s;cycle.common_mHz(k)=200+mod((1:count)',3)*lsb;
run('cycle3Passive',cycle,zeros(count,1),[]);
run('cycle3BeforeFork',probe84c(cycle),zeros(count,1),k);
% 分叉后重放采样值和响应。以第三包为间距循环时，当前激励与旧激励不再匹配。
src=k(4+mod(idx-idx(1),3));
z=active;z.common_mHz(bad)=z.common_mHz(src);z.cmResponse(bad)=z.cmResponse(src);
z.cmCount(bad)=z.cmCount(src);run('cycle3Count',z,mark(7),bad);
z.cmCount=active.cmCount;run('cycle3Reply',z,mark(9),bad);
z=active;z.cmCount(bad)=active.cmCount(k(8));run('countFrozen',z,mark(7),bad);
z=active;z.cmCount(bad)=-1;z.cmChallenge(bad)=0;z.cmResponse(bad)=0;
run('withdrawn',z,mark(7),bad);
z=active;z.cmChallenge(bad)=0;run('invalidPilot',z,mark(8),bad);
z=active;z.cmResponse(bad)=z.common_mHz(bad)+z.cmChallenge(bad)+.0031;
run('aboveTolerance',z,mark(9),bad);
z=active;z.cmResponse(bad)=z.common_mHz(bad)+z.cmChallenge(bad)+.0029;
run('withinTolerance',z,zeros(count,1),bad);
% 固定16包轮转命令。回放延迟16包、刷新计数可完全对齐命令，是非认证自检的已知边界。
z=active;replay=k(17:40);prior=k(1:24);
z.common_mHz(replay)=z.common_mHz(prior);z.cmResponse(replay)=z.cmResponse(prior);
run('cycle16FreshCount',z,zeros(count,1),replay);
% 失锁、过期和漏包。空报文非健康，第一个恢复包仍隔离，随后完整两包才能使用。
z=active;z.commonValid(k(2))=0;z.commonT1(k(4))=z.commonT1(k(4))-425;
z.common_mHz(k(6))=901;z.refStrobe(k(8))=0;reasons=zeros(count,1);reasons([2 4 6 9])=1:4;
run('dropAndRestore',z,reasons,[]);
assert(report.lowPassive.alarms==33 && report.lowActive.alarms==0);
report.native=struct('runs',runs,'frames',N*runs,'statusMismatches',0);
if ~isempty(dest)
    f=fopen(fullfile(dest,'health84c.json'),'w','n','UTF-8');assert(f>=0);
    closer=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
    function a=mark(code)
        a=zeros(count,1);a(idx)=q+code;
    end
    function run(tag,v,expected,window)
        % 只统计有接收的报文。某包健康失效时，相邻差必须等到两个连续健康包才可用。
        r=run84c_case(v,p);o=run84c_case(v,p,'native');
        for field={'accepted','cmHealthy','cmReason','pair','independent','edge','code','refUse'}
            x=field{1};assert(isequal(double(r.(x)),double(o.(x))),[tag ' ' x]);
        end
        assert(~any(o.cmHealthy(~o.accepted) | o.cmReason(~o.accepted)));
        reason=o.cmReason(k);
        if ~isempty(expected),assert(isequal(reason,expected),tag);end
        live=logical(o.cmHealthy(k));
        assert(isequal(logical(o.independent(k)),live & [false;live(1:end-1)] & o.pair(k)));
        report.(tag)=struct('accepted',nnz(o.accepted),'alarms',nnz(reason),...
            'trusted',nnz(live),'window',numel(window),'passedInWindow',nnz(o.cmHealthy(window)),...
            'reasons',reason(:)');
        fprintf('%s packets %d, alarms %d\n',tag,nnz(o.accepted),nnz(reason));
        runs=runs+1;
    end
end
