function report=verify84c_native(project,cache83,cache84,cachex,cachec,dest)
% 第84号第三阶段读出，逐帧核对磁盘 SLX 与 MATLAB 的全部输出。覆盖反例、两条多窗激励和域边界。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1,project=fileparts(root);end
if nargin<2,cache83=fullfile(tempdir,'WA83_pairs');end
if nargin<3,cache84=fullfile(tempdir,'WA84_blind');end
if nargin<4,cachex=fullfile(tempdir,'WA84_extra');end
if nargin<5,cachec=fullfile(tempdir,'WA84B_check');end
if nargin<6,dest=here;end
prior=path;cleanup=onCleanup(@()path(prior)); %#ok<NASGU>
for d={'readout','tests','Parameter','fixtures'},addpath(fullfile(root,d{1}));end
m='WA_Guard_Nav84C';assert(~bdIsLoaded(m),'请先关闭同名模型');
load_system(fullfile(root,'readout',[m '.slx']));closeIt=onCleanup(@()close_system(m,0)); %#ok<NASGU>
exact=strsplit(['ready refUse angleValid dirValid epoch directionPublished accepted pair edge code weak '...
    'allowed independent restored blank rxCode calibrated cmHealthy cmReason smallEdge']);
ticks=0; worst=0;
for i=1:50
    p=wa84c_params();lag=20*mod(i,2);row=0;
    if i<=8
        % 以非默认网格复核持续故障、恢复、校准范围关断和接收机掉线。
        p.origin=137;tag='analytic';lag=20;
        if i<=2
            [s,k]=analytic84(project,p);
            if i==2,tag='loss';s.refValidIn(k(3))=0;s.refSeq(k(5))=84;s.sourceStatus(k(8))=0;
                s.refStrobe(k(15))=0;s.fRef(k(17))=50.6;end
        else
            grid=[0 44 56 60 44-eps(44) 56+eps(56)];row=grid(i-2);s=analytic84(project,p,row);
        end
    elseif i<=16
        tags={'pulse','phase','step','pulse','pulse','step','clean','pulse'};
        rows=[13 16 18 22 23 39 41 48];row=rows(i-8);tag=tags{i-8};
        s=add84_common(case83_pair(project,cache83,row,tag,lag));
    elseif i<=20
        tag='phase_common';row=2*(i>18)-1;s=add84_common(case83_common(project,cache83,row,lag));
    elseif i<=30
        rows=[1 4 7 8 9 10 11 12 2 4];tags={'common','pulse','phase','pulse','pulse','pulse','fixedLeadPulse','pulse','stale','missing'};
        row=rows(i-20);tag=tags{i-20};kind=tag;
        if i==27,kind='pulse';p.useInertia=1;end
        if i>=29,kind='common';end
        s=case84_blind(project,cache84,row,kind,lag);
        s=add84_common(s,struct('staleFrames',425*(i==29),'missing',i==30));
    elseif i<=34
        rows=[2 6 8 11];tags={'common','pulse','pulse','phase'};row=rows(i-30);tag=tags{i-30};
        s=add84_common(case84_blind(project,cachex,row,tag,lag));
        if i==33,p.useSmall=0;end
        if i==34,p.useTrend=0;p.useAge=0;end
    elseif i<=42
        rows=[1 1 4 5 7 8 10 12];tags={'pulse','common','phase','common','pulse','pulse','pulse','clean'};
        row=rows(i-34);tag=tags{i-34};
        s=add84_common(case84_blind(project,cachec,row,tag,lag),struct('seed',897061+100*row));
    elseif i<=48
        tags={'freeze','noise','dither','stale','unlock','burst'};row=2;tag=tags{i-42};
        s=case84_blind(project,cache84,row,'common',lag);
        if i==48
            s=add84_common(s);q=find(s.refStrobe);
            s.common_mHz(q(7):q(18)-1)=s.common_mHz(q(7));
            s.refStrobe(q(24))=0;
        else
            s=perturb84b(s,tag);
        end
    else
        % 再核实未安装共模通道时的历史静止毛刺和洁净记录。
        addpath(fullfile(project,'research','reference_event_20261212'));
        w=load81_waveforms(project);row=1;lag=0;
        if i==49,id=50;else,id=w.sets(1).caseIds(1);end
        s=load81_replay(w,'79',id,row,lag);tag=char(s.kind);
    end
    % 完整主动自检、被动观测及无辅助观测三种输入协议均须匹配。
    if i>=9 && i<=42,s=probe84c(s,p.origin);end
    if i==39,p.earlyDir=0;end
    a=run84c_case(s,p);b=run84c_case(s,p,'native');
    for key=fieldnames(a)'
        f=key{1};x=double(a.(f));y=b.(f);
        assert(isequal(size(x),size(y)) && all(isfinite(y)) && all(isfinite(x)));
        err=max(abs(x-y));if i==1,errors.(f)=0;end
        errors.(f)=max(errors.(f),err);worst=max(worst,err);
        if ismember(f,exact),assert(err==0,'离散差，第%d轨 %s，%g',i,f,err);
        else,assert(err<=1e-7,'超差，第%d轨 %s，%g',i,f,err);end
    end
    if i==1
        assert(isequal(b.allowed(k([16 17 18])),[0;0;1]) && b.restored(k(18))==1);
        assert(b.epoch(end)>1 && b.angleValid(end));
    elseif i==2
        assert(~b.pair(k(16)) && isequal(b.allowed(k([16 17 18])),[0;0;1]) && b.restored(k(18))==1);
    elseif i>=17 && i<=20
        assert(all(b.code(b.edge==1)==-1) && nnz(b.edge)==4);
    elseif i>=29 && i<=30
        assert(nnz(b.edge)>0 && ~any(b.code));
    end
    if i>=35 && i<=41
        assert(nnz(b.smallEdge)==6 && all(b.code(b.edge==1)==2*strcmp(tag,'pulse')-1));
    elseif i>=43 && i<=47
        assert(nnz(b.cmReason)>0 && nnz(b.edge)==4 && ~any(b.code));
    elseif i==48
        assert(any(b.cmReason==5) && any(b.cmReason==4) && b.independent(q(end)));
    elseif i>=49
        assert(~any(b.smallEdge) && ~any(b.directionPublished(3401:end)));
    end
    if i<=8,source='analytic';elseif i<=20,source='pair83';elseif i<=30,source='blind84';
    elseif i<=34,source='extra84';elseif i<=42,source='check84b';elseif i<=48,source='health';else,source='legacy79';end
    ticks=ticks+numel(s.az);
    cases(i)=struct('source',source,'rowOrLevel',row,'tag',tag,'delay',lag,'frames',numel(s.az),...
        'ticks',find(b.edge)-1,'decision',b.code(b.edge==1),'epochs',b.epoch(end),...
        'endValid',b.angleValid(end),'inertia',p.useInertia,'smallEnabled',p.useSmall,'earlyDir',p.earlyDir,'alarms',nnz(b.cmReason)); %#ok<AGROW>
    fprintf('native %d/50 %.4g\n',i,worst);
end
report=struct('release',version('-release'),'runs',numel(cases),'frames',ticks,...
    'outputs',numel(fieldnames(a)),'maxError',worst,'exact',{exact},'errors',errors,'cases',cases);
if ~isempty(dest)
    f=fopen(fullfile(dest,'native84c.json'),'w');assert(f>=0);
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
end
end
