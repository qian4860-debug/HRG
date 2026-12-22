function R=verify86_bound(project,cache,native,dest)
% 86U 独立传感器实验。复用 #84C 冻结机械轨，另建量化相位旁证，噪声流不参与训练。
% cache 指向 generate84c_holdout 的原始临时产物。评分文件写入指定目录。
folder=fileparts(mfilename('fullpath'));
if nargin<1,project=fileparts(fileparts(folder));end
if nargin<2,cache=fullfile(tempdir,'WA84c_holdout');end
if nargin<3,native=true;end
if nargin<4,dest=folder;end
if ~isfile(fullfile(cache,'holdout84c_01.mat')),generate84c_holdout(project,cache,0);end
[cfg,hash]=protocol84c_holdout();
p=wa84c_params();n=cfg.frames;
cases=["nominal" "reference" "main" "stale" "missing" "uncertified" "noisy" "overconfident" "shared" "disclosed"];
Q=struct([]);V=struct([]);allU=[];trackFail=0;
for id=1:144+numel(cases)-1
    if id<=144
        [rep,arm,row]=ind2sub([3,4,12],id);kind=cases(1);
    else
        row=2;arm=1;rep=2;kind=cases(id-143);
    end
    [s,t]=case84c_holdout(project,cache,row,cfg.inputArms{arm},rep);
    d=load(fullfile(cache,sprintf('holdout84c_%02d.mat',row)),'df');
    % 与 #84C 同一物理源、第二条理想拾取链。每一行的四臂严格共用旁证噪声。
    select=[1 2 1 3];sensor=struct('refStrobe',s.refStrobe,'refT1',s.refT1,'df0True_mHz',d.df(:,select(arm)));
    quality=[2 3 4];sigma=quality(rep)*1e-6;lsb=2e-6;
    if kind=="noisy" || kind=="overconfident",sigma=100e-6;end
    [w,h]=add84_common(sensor,struct('seed',8600000+100*row+rep,'sigma_rad',sigma,'lsb_rad',lsb));
    % 逐轨族错误率 0.1%，端点重叠不要求窗间独立。相位量化最坏贡献为两个 LSB。
    sigmaSpec=sigma;if kind=="overconfident",sigmaSpec=3e-6;end
    z=sqrt(2)*erfcinv(.001/(numel(h.t1)-1));
    allowance=1000*p.fs/(2*pi*p.N)*(sqrt(6)*z*sigmaSpec+2*lsb);
    b=struct('witness',w.common_mHz,'valid',w.commonValid,'t1',w.commonT1,'budget',allowance*ones(n,1));
    if id>144
        % 无真频差变化。交替注入一整包的参考阶跃，叠加 0.75 mHz 主路或同源故障。
        a=t.arrival;j=[9;17;26;36];t.front=a(j);t.back=a(j+1);t.target=-1;
        for u=1:numel(j)
            I=t.front(u):t.back(u)-1;step=1.5*(-1)^u;s.fRef(I)=s.fRef(I)+step;
            if ismember(kind,["main" "shared" "disclosed"]),s.common_mHz(I)=s.common_mHz(I)+step/2;end
            if ismember(kind,["shared" "disclosed"]),b.witness(I)=b.witness(I)+step/2;end
            if kind=="stale",b.t1(I)=b.t1(I)-425;end
            if kind=="missing",b.valid(I)=0;end
            if kind=="uncertified",b.budget(I)=-1;end
            if kind=="disclosed",b.valid(I)=0;end
        end
    end
    s=probe84c(s);
    % 控制器入口只含实际量测、时标与先验旁证质量，不喂真值或事件位置。
    orig=run84c_case(s,p);params=p;params.bound86=b;obs=run84c_case(s,params);
    q=bound86(s.common_mHz,b.witness,obs.cmHealthy & b.valid==1 & b.t1==s.refT1,obs.accepted,s.refT1,b.budget);
    % 离线由独立传感器残差还原真值。故障注入后的 b.witness 不参与还原。
    ix=t.arrival;assert(isequal(ix,find(obs.accepted)));
    ideal=w.common_mHz(ix)-h.error_mHz;
    target=abs(diff(s.common_mHz(ix)-ideal));
    loc=ix(2:end);good=q.usable(loc);v=q.U(loc(good));covered=target(good)<=v;
    out=struct('row',row,'arm',arm,'rep',rep,'kind',kind,'angle_deg',t.angle,'pairs',sum(good),...
        'covered',sum(covered),'staticSame',sum(target(good)<=.05),'staticCovered',sum(target<=.05),'allPairs',numel(target),...
        'witnessSigma_urad',sigma*1e6,'budget_mHz',allowance,'meanU_mHz',mean(v),'maxU_mHz',max(v),...
        'below50',sum(v<.05),'peakTruth_mHz',max(target));
    e=[t.front;t.back];targetClass=t.target;
    out.weak=sum(obs.weak(e));out.major=sum(obs.edge(e) & ~obs.smallEdge(e));out.total=numel(e);
    out.weakNoU=sum(obs.weak(e) & ~q.usable(e));
    out.noUGranted=sum(obs.weak(e) & ~q.usable(e) & obs.code(e)~=0);
    out.noUWritten=sum(obs.weak(e) & ~q.usable(e) & ~obs.restored(e) & obs.allowed(e));
    out.Uedges=sum(q.usable(e));out.dirValid=sum(obs.dirValid);out.angleValid=sum(obs.angleValid);
    for whichRun=1:2
        if whichRun==1,x=orig;prefix='old';else,x=obs;prefix='new';end
        out.([prefix 'Correct'])=sum(x.code(e)==targetClass);
        out.([prefix 'Wrong'])=sum(x.code(e)==-targetClass);
        out.([prefix 'Reject'])=sum(x.code(e)==0 & x.edge(e));
        out.([prefix 'Miss'])=sum(~x.edge(e));
        out.([prefix 'BadUse'])=sum(x.refUse(t.front) & targetClass==-1);
        out.([prefix 'CleanExtra'])=sum(x.edge & arm==1 & id<=144);
    end
    Q=[Q;out]; %#ok<AGROW>
    if id<=144,allU=[allU;v];trackFail=trackFail+any(~covered);end %#ok<AGROW>
    if native && (id>144 || ismember(id,[5 20 31 45 70 91 116 144]))
        obs.U=q.U;obs.usable=q.usable;obs.residual=q.residual;obs.reason=q.reason;
        item=checkNative(s,b,obs);item.id=id;item.kind=kind;V=[V;item]; %#ok<AGROW>
    end
    if mod(id,24)==0,fprintf('86U %d / %d\n',id,144+numel(cases)-1);end
end
tbl=struct2table(Q);nom=tbl(1:144,:);stress=tbl(145:end,:);
writetable(nom,fullfile(dest,'bound86_holdout.csv'));writetable(stress,fullfile(dest,'bound86_fault.csv'));
R=struct('protocol',hash,'familyAlpha',.001,'z',z,'holdout',aggregate(nom),...
    'weakAngles',aggregate(nom(ismember(nom.angle_deg,[9.85 56.15]),:)),...
    'trackOverrun',trackFail,'medianU_mHz',median(allU),'p95_mHz',quantile(allU,.95),'maxU_mHz',max(allU));
assert(R.holdout.covered==R.holdout.pairs && R.trackOverrun==0);
assert(~any(tbl.noUGranted | tbl.noUWritten));
assert(stress.newWrong(stress.kind=="shared")>0,'共同失效反例未产生');
assert(stress.newWrong(stress.kind=="disclosed")==0);
if native
    R.native=V;R.nativeFrames=n*numel(V);
    assert(all([V.discrete]==0) && max([V.continuous])<1e-8);
end
disp(R.holdout);disp(R.weakAngles);disp(stress(:,{'kind','covered','pairs','oldCorrect','newCorrect','newWrong','newReject'}));
f=fopen(fullfile(dest,'bound86_summary.json'),'w','n','UTF-8');assert(f>=0);
close=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(R,'PrettyPrint',true));
end
function r=aggregate(t)
fields={'pairs','covered','staticSame','staticCovered','allPairs','below50','weak','major','total','weakNoU','noUGranted','noUWritten',...
    'Uedges','dirValid','angleValid','oldCorrect','oldWrong','oldReject','oldMiss','oldBadUse','oldCleanExtra',...
    'newCorrect','newWrong','newReject','newMiss','newBadUse','newCleanExtra'};
r.rows=height(t);
for key=fields,r.(key{1})=sum(t.(key{1}));end
end
function item=checkNative(s,b,obs)
m='WA_Guard_Nav86U';fn=which([m '.slx']);
assert(~bdIsLoaded(m));load_system(fn);close=onCleanup(@()close_system(m,0)); %#ok<NASGU>
input={s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,s.refStrobe,s.refSeq,s.refT0,s.refT1,...
    s.sourceStatus,s.common_mHz,s.commonValid,s.commonT1,s.cmCount,s.cmChallenge,s.cmResponse,b.witness,b.valid,b.t1,b.budget};
n=numel(s.az);time=(0:n-1)';ds=Simulink.SimulationData.Dataset;
for j=1:numel(input)
    name=get_param(find_system(m,'SearchDepth',1,'BlockType','Inport','Port',num2str(j)),'Name');
    ds=ds.addElement(timeseries(double(input{j}(:)),time),name{1});
end
in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
in=in.setVariable('zThr',s.cal.zThr,'Workspace',m);in=in.setVariable('dThr',s.cal.dThr,'Workspace',m);
y=sim(in.setExternalInput(ds));keys=fieldnames(obs);assert(numel(keys)==40 && y.yout.numElements==40);
item=struct('discrete',0,'continuous',0,'peakU',0);
for j=1:numel(keys)
    trace=y.yout.getElement(j).Values;assert(isequal(trace.Time,time));
    err=abs(double(trace.Data(:))-double(obs.(keys{j})(:)));assert(all(isfinite(err)));
    if ismember(j,[1 3 4 5 10 17 18 19 20 22 24 26 28 29 35 36 37 39])
        item.continuous=max(item.continuous,max(err));
    else
        item.discrete=item.discrete+nnz(err);
    end
    if j==37,item.peakU=max(err);end
    if max(err)>=1e-8,fprintf('Mismatch %s %.4g\n',keys{j},max(err));end
end
end
