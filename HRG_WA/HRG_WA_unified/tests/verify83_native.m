function report=verify83_native(project,cache,dest)
% 全帧、全端口交叉验证。专门检查共模混淆、时间戳错误、丢包及连续角中断。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,dest=fullfile(root,'tests');end
orig=path;restore=onCleanup(@()path(orig)); %#ok<NASGU>
addpath(fullfile(root,'readout'),fullfile(root,'fixtures'),fullfile(root,'Parameter'));
m='WA_Guard_Nav'; assert(~bdIsLoaded(m));load_system(fullfile(root,'readout',[m '.slx']));
closeIt=onCleanup(@()close_system(m,0)); %#ok<NASGU>
% 选定开发、留出，升、降，静止、运动，两种延迟；最后六次为共模挑战。
rows=[4 4 4 4 7 9 13 17 16 18 21 27 29 32 38 40 42 48 4 4 4 4 4 4 4 4];
kinds={'pulse','phase','pulse','phase','pulse','phase','clean','pulse','phase','step',...
    'pulse','step','phase','pulse','phase','pulse','step','clean','badPacket','noPredict',...
    'common','common','common','common','common','common'};
limits=[-1 -1 .05 .05 -1 -1 -1 .05 .05 .75 -1 .05 -1 .05 .05 -1 .05 .75 .05 -1 -1 .05 .75 -1 .05 .75];
lags=[0 20 20 0 20 0 0 20 0 20 0 0 20 20 0 20 0 20 1 20 0 0 0 20 20 20];
exact=strsplit('ready refUse angleValid dirValid gapLatched directionPublished accepted pair edge code weak allowed');
maxErr=0; ticks=0;
for i=1:numel(rows)
    p=waReadoutPara();p.commonBound=limits(i);kind=kinds{i};lag=lags(i);sgn=0;
    if strcmp(kind,'common')
        sgn=2*(i>23)-1; s=case83_common(project,cache,sgn,lag);
    elseif strcmp(kind,'badPacket')
        s=case83_pair(project,cache,4,'pulse',lag);
        idx=find(s.refStrobe);
        s.refStrobe(idx(5))=0;s.refSeq(idx(9))=65535;
        s.refValidIn(idx(13))=0;s.sourceStatus(idx(17)-3:idx(17))=0;
        s.refT1(idx(22))=s.refT1(idx(22))+2;
    elseif strcmp(kind,'noPredict')
        p.trendCap=0; p.dynamicSigma=0; s=case83_pair(project,cache,4,'clean',lag);
    else
        s=case83_pair(project,cache,rows(i),kind,lag);
    end
    a=run83_case(s,p,'matlab'); b=run83_case(s,p,'native');
    if strcmp(kind,'badPacket')
        assert(nnz(b.accepted)==42 && all(~b.pair(idx([6 10 14 18 23]))));
    end
    if strcmp(kind,'common') && p.commonBound<0,assert(~any(b.code));end
    for f=fieldnames(a)'
        name=f{1}; x=double(a.(name));y=b.(name);assert(isequal(size(x),size(y)) && all(isfinite(y)));
        err=max(abs(x-y)); if i==1, errors.(name)=0;end
        errors.(name)=max(errors.(name),err); maxErr=max(maxErr,err);
        if ismember(name,exact),assert(err==0,'第%d条离散输出不一致 %s',i,name);
        else,assert(err<=1e-7,'第%d条连续误差超限 %s = %g',i,name,err);end
    end
    ticks=ticks+numel(s.az); k=[s.firstTick s.resetTick]+p.N+lag+1;
    cases(i)=struct('row',rows(i),'kind',kind,'commonSign',sgn,'bound',limits(i),'delay',lag,...
        'edge',b.edge(k),'code',b.code(k),'weak',b.weak(k),'jump',b.deltaRef(k),...
        'evidence',b.evidence(k),'margin',b.margin(k),'accepted',nnz(b.accepted)); %#ok<AGROW>
    fprintf('native %d/%d, max err %.3g\n',i,numel(rows),maxErr);
end
report=struct('cases',cases,'runs',numel(rows),'frames',ticks,'maxError',maxErr,...
    'outputs',numel(fieldnames(a)),'errors',errors,'exact',{exact});
if ~isempty(dest)
    f=fopen(fullfile(dest,'native83.json'),'w');assert(f>=0);
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
end
end
