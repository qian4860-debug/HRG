function report=verify86cm(dest)
% 第86号上游探针。独立量化、上下游故障、定长重放和不可鉴别条件。
% 只给监测器送两个实测量、旁路观测及采集脉冲。注入时刻仅在外部用来评分。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
rng0=rng;finish=onCleanup(@()rng(rng0));rng(86031,'twister');
N=425;fs=1700;n=120*N;t=(0:n-1)'/fs;header=double(mod((0:n-1)'-212,N)==0 & (0:n-1)'>=637);
edges=find(header);assert(numel(edges)==119);
cmd=pilot86cm_code(header);
% 模拟独立测量误差。共模温漂观察加两路互相独立噪声，正负相位另加独立回读扰动。
ramp=200-8.5*t;profile=ramp+1.35*sin(2*pi*.89*t);
mainNoise=.009*randn(n,1);sideNoise=.009*randn(n,1);
noiseP=.0003*randn(n,1);noiseM=.0003*randn(n,1);
tags={'flat','thermal','composite','latch','preRamp','preFlat','bothFrozen','delay16','delay58','delay58Ramp','singleRail','noisyRail','offsetWitness','gainError'};
rows=cell(numel(tags),1);d=0;maxErr=0;frames=0;
load_system('WA86_Upstream');load_system('WA86_ProbeBench');
close=onCleanup(@closeModels);
for i=1:numel(tags)
    tag=tags{i};a=profile;
    if ismember(i,[1 6 7 8 9]),a=ones(n,1)*200;elseif i==2,a=ramp;end
    x=a+mainNoise;w=a+sideNoise;
    if i==1,x=a;w=a;end
    idx=edges(65:100);bad=idx(1):edges(101)-1;
    if ismember(i,5:7),x(bad)=x(bad(1)-1);end
    if i==7,w(bad)=w(bad(1)-1);end
    if i==13,w(bad)=w(bad)+.095;end
    ep=noiseP;em=noiseM;injection=cmd;
    if i==12,ep(bad)=.004*randn(numel(bad),1);em(bad)=.004*randn(numel(bad),1);end
    if i==14,injection(bad)=.98*cmd(bad);end
    pos=.001*round(1000*(x+injection+ep));neg=.001*round(1000*(x-injection+em));
    if i==4 || i==11,pos(bad)=pos(bad(1)-1);end
    if i==4,neg(bad)=neg(bad(1)-1);end
    if ismember(i,[8 9 10])
        z=58;if i==8,z=16;end
        pos(bad)=pos(bad-z*N);neg(bad)=neg(bad-z*N);
    end
    ref=monitor86cm_matlab(pos,neg,w,cmd,header,true);ref.expected=cmd;
    out=simulate('WA86_Upstream',t,{pos,neg,w,header},0,ref,{'cm','valid','reason','pilotError','witnessError','expected'});
    if i<4,idx=[];end
    clean=setdiff(edges,[idx;edges(101:102)]);if i<4,clean=edges;end
    first=find(out.reason(idx)>0,1);if isempty(first),first=numel(idx)+1;end
    rows{i}=struct('condition',string(tag),'alarmsNormal',nnz(out.reason(clean)),...
        'normal',numel(clean),'probe',nnz(out.reason(idx)==1),'witness',nnz(out.reason(idx)==2),...
        'recoveryHold',nnz(out.reason(idx)==3),'passed',nnz(out.valid(idx)),'affected',numel(idx),...
        'blindLead',first-1,'resume1',out.reason(edges(101)),'resume2',out.reason(edges(102)));
end
for mode=0:2
    m=3401;k=1:m;x=ramp(k);w=x+sideNoise(k);h=header(k);
    ref=bridge86cm_matlab(x,w,h,true,mode);
    out=simulate('WA86_ProbeBench',t(k),{x,w,h},mode,ref,{'cm','valid','count','cmd','response','reason'});
    report.bench(mode+1)=struct('mode',mode,'codes',out.reason(h==1)');
end
rows=vertcat(rows{:});T=struct2table(rows);disp(T);disp({report.bench.codes});
assert(all(T.alarmsNormal(1:3)==0) && T.passed(4)==0 && T.passed(8)==0 && T.passed(9)==36);
assert(d==0 && maxErr<1e-9);
report.release=version('-release');report.fs=fs;report.frames=frames;report.discreteMismatches=d;report.maxAbs=maxErr;
report.seed=86031;report.pilotTolerance_mHz=.0018;report.witnessTolerance_mHz=.08;report.patternPeriod=58;
report.measurementSigma_mHz=.009;report.railSigma_mHz=.0003;report.lsb_mHz=.001;
report.results=rows;
writetable(T,fullfile(dest,'probe86.csv'));
f=fopen(fullfile(dest,'probe86.json'),'w','n','UTF-8');assert(f>=0);guard=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
    function y=simulate(model,time,inputs,modeID,expected,fields)
        ds=Simulink.SimulationData.Dataset;
        % 关闭线性插值。每个离线样本提前四分之一拍建立，避免浮点端点误差使根端口读到上一拍。
        tx=time(:);tx(2:end)=tx(2:end)-.25/fs;
        for j=1:numel(inputs),ds=ds.addElement(timeseries(double([inputs{j}(:);inputs{j}(end)]),[tx;time(end)+.25/fs]));end
        in=Simulink.SimulationInput(model);in=in.setModelParameter('StopTime',num2str(time(end),17));
        if strcmp(model,'WA86_ProbeBench'),in=in.setVariable('freeze86',modeID,'Workspace',model);end
        v=sim(in.setExternalInput(ds));frames=frames+numel(time);
        for j=1:numel(fields)
            key=fields{j};val=v.yout.getElement(j).Values;
            assert(numel(val.Time)==numel(time) && max(abs(val.Time-time(:)))<1e-11);
            z=double(val.Data(:));assert(all(isfinite(z)));e=expected.(key);
            y.(key)=z;maxErr=max(maxErr,max(abs(z-e)));
            if ismember(key,{'reason','valid','count'}),d=d+nnz(z~=e);end
            if max(abs(z-e))>=1e-9, ix=find(abs(z-e)>1e-9,1);error('Mismatch %s %s k=%d got=%.12g expect=%.12g',model,key,ix,z(ix),e(ix));end
        end
    end
end

function closeModels()
close_system('WA86_Upstream',0);close_system('WA86_ProbeBench',0);
end
