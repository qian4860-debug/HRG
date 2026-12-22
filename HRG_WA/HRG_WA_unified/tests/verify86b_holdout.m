function R=verify86b_holdout(project,cache,native,dest)
% 第86号第二阶段完整独立验证（MATLAB + 原生标量 Simulink WA86B_TriWitness.slx & WA_Guard_Nav86B.slx）：
% 1. 复用 #84C/#86U 全部 144 条冻结 holdout 轨道，逐轨同种子对比 86U 与 86B（漏检/首包误用/误判/洁净误报）；
% 2. 运行全部 11 项压力故障（含原 9 项 + Layer-2 正交第三旁证 shared_with_W3 / shared_slow_ramp_W3）；
% 3. 给出 Group 4 短脉冲的 N=85 (20 Hz) 香农/信噪比信息论边界对照实验（等端点噪声 vs 带宽匹配噪声）；
% 4. 校验原生 WA86B_TriWitness.slx（6口）与 WA_Guard_Nav86B.slx（44口）逐帧 0 离散差、<1e-8 连续差。
folder=fileparts(mfilename('fullpath'));
if nargin<1,project=fileparts(fileparts(folder));end
if nargin<2,cache=fullfile(tempdir,'WA84c_holdout');end
if nargin<3,native=true;end
if nargin<4,dest=folder;end
if ~isfile(fullfile(cache,'holdout84c_01.mat')),generate84c_holdout(project,cache,0);end

[cfg,hash]=protocol84c_holdout();
p86u=wa84c_params();p86b=wa86b_params();n=cfg.frames;
cases=["nominal" "reference" "main" "stale" "missing" "uncertified" "noisy" "overconfident" ...
       "shared" "disclosed" "shared_with_W3" "shared_slow_ramp_W3"];
Q=struct([]);V=struct([]);VT=struct([]);allU=[];trackFail=0;

for id=1:144+numel(cases)-1
    if id<=144
        [rep,arm,row]=ind2sub([3,4,12],id);kind=cases(1);
    else
        row=2;arm=1;rep=2;kind=cases(id-143);
    end
    [s,t]=case84c_holdout(project,cache,row,cfg.inputArms{arm},rep);
    d=load(fullfile(cache,sprintf('holdout84c_%02d.mat',row)),'df');
    select=[1 2 1 3];
    sensor=struct('refStrobe',s.refStrobe,'refT1',s.refT1,'df0True_mHz',d.df(:,select(arm)));
    quality=[2 3 4];sigma=quality(rep)*1e-6;lsb=2e-6;
    if kind=="noisy" || kind=="overconfident",sigma=100e-6;end
    [w,h]=add84_common(sensor,struct('seed',8600000+100*row+rep,'sigma_rad',sigma,'lsb_rad',lsb));

    sigmaSpec=sigma;if kind=="overconfident",sigmaSpec=3e-6;end
    z=sqrt(2)*erfcinv(.001/(numel(h.t1)-1));
    scaleMHz=1000*p86b.fs/(2*pi*p86b.N);
    allowance=scaleMHz*(sqrt(6)*z*sigmaSpec+2*lsb);
    % 9抽头伸缩累积相位创新 (K=4, M=8) 严格噪声方差系数 410/256 = 1.6015625，端点量化最坏 1.3125*lsb <= 2*lsb
    allowancePhase=scaleMHz*(sqrt(410/256)*z*sigmaSpec+2*lsb);

    % 构造可选的第三正交物理域旁证 W3（常规144轨及原9项压力默认未装机 w3Valid=0，确保严格公平对照）
    w3Sig=zeros(n,1);w3Val=zeros(n,1);w3T1=s.refT1;w3Bud=-ones(n,1);
    if ismember(kind,["shared_with_W3" "shared_slow_ramp_W3"])
        [w3,~]=add84_common(sensor,struct('seed',8690000+100*row+rep,'sigma_rad',4e-6,'lsb_rad',lsb));
        w3Sig=w3.common_mHz;w3Val=w3.commonValid;w3T1=w3.commonT1;
        w3Bud=scaleMHz*(sqrt(6)*z*4e-6+2*lsb)*ones(n,1);
    end

    b86u=struct('witness',w.common_mHz,'valid',w.commonValid,'t1',w.commonT1,'budget',allowance*ones(n,1));
    w86b=struct('witness',w.common_mHz,'valid',w.commonValid,'t1',w.commonT1,'budget',allowance*ones(n,1),...
                'budgetPhase',allowancePhase*ones(n,1),...
                'w3',w3Sig,'w3Valid',w3Val,'w3T1',w3T1,'w3Budget',w3Bud);

    if id>144
        a=t.arrival;j=[9;17;26;36];t.front=a(j);t.back=a(j+1);t.target=-1;
        for u=1:numel(j)
            I=t.front(u):t.back(u)-1;step=1.5*(-1)^u;
            if kind=="shared_slow_ramp_W3"
                % 非抵消共同失效压力：C 和 W 同源偏移 0.65 mHz，参考偏移 1.5 mHz，但无同相抵消特征，检验 Layer-2 W3 拦截
                s.fRef(I)=s.fRef(I)+step;
                s.common_mHz(I)=s.common_mHz(I)+0.45*step;
                b86u.witness(I)=b86u.witness(I)+0.45*step;
                w86b.witness(I)=w86b.witness(I)+0.45*step;
            else
                s.fRef(I)=s.fRef(I)+step;
                if ismember(kind,["main" "shared" "disclosed" "shared_with_W3"])
                    s.common_mHz(I)=s.common_mHz(I)+step/2;
                end
                if ismember(kind,["shared" "disclosed" "shared_with_W3"])
                    b86u.witness(I)=b86u.witness(I)+step/2;
                    w86b.witness(I)=w86b.witness(I)+step/2;
                end
                if kind=="stale",b86u.t1(I)=b86u.t1(I)-425;w86b.t1(I)=w86b.t1(I)-425;end
                if kind=="missing",b86u.valid(I)=0;w86b.valid(I)=0;end
                if kind=="uncertified",b86u.budget(I)=-1;w86b.budget(I)=-1;w86b.budgetPhase(I)=-1;end
                if kind=="disclosed",b86u.valid(I)=0;w86b.valid(I)=0;end
            end
        end
    end

    s=probe84c(s);
    % 运行 86U 基准与 86B 增强模型
    pU=p86u;pU.bound86=b86u;
    obs86u=run84c_case(s,pU);
    obs86b=split86b_estimate(s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,...
        s.refStrobe,s.refSeq,s.refT0,s.refT1,s.sourceStatus,...
        s.common_mHz,s.commonValid,s.commonT1,s.cmCount,s.cmChallenge,s.cmResponse,w86b,s.cal,p86b);

    ix=t.arrival;assert(isequal(ix,find(obs86b.accepted)));
    ideal=w.common_mHz(ix)-h.error_mHz;
    target=abs(diff(s.common_mHz(ix)-ideal));
    loc=ix(2:end);good=obs86b.usable(loc);v=obs86b.U(loc(good));covered=target(good)<=v;

    grp=ceil(row/3);
    out=struct('row',row,'group',grp,'arm',arm,'rep',rep,'kind',kind,'angle_deg',t.angle,...
        'pairs',sum(good),'covered',sum(covered),'allPairs',numel(target),...
        'witnessSigma_urad',sigma*1e6,'budget_mHz',allowance,'budgetPhase_mHz',allowancePhase,...
        'meanU_mHz',mean(v),'maxU_mHz',max(v),'peakTruth_mHz',max(target));
    e=[t.front;t.back];targetClass=t.target;
    out.weak=sum(obs86b.weak(e));out.total=numel(e);
    out.noUGranted=sum(obs86b.weak(e) & ~obs86b.usable(e) & obs86b.code(e)~=0);
    out.noUWritten=sum(obs86b.weak(e) & ~obs86b.usable(e) & ~obs86b.restored(e) & obs86b.allowed(e));
    out.jointFault=sum(obs86b.jointFault(e));
    out.triReason5=sum(obs86b.reason(e)==5);
    out.cautionPackets=sum(obs86b.cautionHold(ix));
    out.cautionClean=sum(obs86b.cautionHold(ix) & (arm==1) & (id<=144));
    out.oldDirValid=sum(obs86u.dirValid);out.newDirValid=sum(obs86b.dirValid);
    out.oldAngleValid=sum(obs86u.angleValid);out.newAngleValid=sum(obs86b.angleValid);

    for whichRun=1:2
        if whichRun==1,x=obs86u;prefix='old';else,x=obs86b;prefix='new';end
        out.([prefix 'Correct'])=sum(x.code(e)==targetClass);
        out.([prefix 'Wrong'])=sum(x.code(e)==-targetClass);
        out.([prefix 'Reject'])=sum(x.code(e)==0 & x.edge(e));
        out.([prefix 'Miss'])=sum(~x.edge(e));
        out.([prefix 'BadUse'])=sum(x.refUse(t.front) & targetClass==-1);
        out.([prefix 'CleanExtra'])=sum(x.edge & arm==1 & id<=144);
    end
    Q=[Q;out]; %#ok<AGROW>
    if id<=144,allU=[allU;v];trackFail=trackFail+any(~covered);end %#ok<AGROW>

    % 原生 Simulink 逐帧精确核对（覆盖全4组典型轨 + 全部11种压力故障 = 19条完整20400帧轨迹）
    if native && (id>144 || ismember(id,[5 20 31 45 70 91 116 144]))
        item=checkNative86b(s,w86b,obs86b);item.id=id;item.kind=kind;
        V=[V;item]; %#ok<AGROW>
        if id>144 || ismember(id,[5 116])
            tItem=checkTriNative(s,w86b,obs86b,p86b);tItem.id=id;tItem.kind=kind;
            VT=[VT;tItem]; %#ok<AGROW>
        end
    end
    if mod(id,24)==0,fprintf('86B %d / %d\n',id,144+numel(cases)-1);end
end

% 附：Group 4 短脉冲 N=85 (20 Hz) 香农/SNR 信息论边界对照实验
DR=dualRateBoundary(project,cache,cfg,p86b);
writetable(struct2table(DR.rows),fullfile(dest,'bound86b_dualrate.csv'));

tbl=struct2table(Q);nom=tbl(1:144,:);stress=tbl(145:end,:);
writetable(nom,fullfile(dest,'bound86b_holdout.csv'));
writetable(stress,fullfile(dest,'bound86b_fault.csv'));

byGroup=struct([]);
for g=1:4
    sub=aggregate86b(nom(nom.group==g,:));sub.group=g;
    if isempty(byGroup),byGroup=sub;else,byGroup(end+1)=sub;end %#ok<AGROW>
end

R=struct('protocol',hash,'familyAlpha',.001,'z',z,...
    'holdout',aggregate86b(nom),...
    'weakAngles',aggregate86b(nom(ismember(nom.angle_deg,[9.85 56.15]),:)),...
    'byGroup',byGroup,...
    'stress',table2struct(stress(:,{'kind','pairs','covered','oldCorrect','oldWrong','oldBadUse','newCorrect','newWrong','newReject','newMiss','newBadUse','jointFault','triReason5'})),...
    'dualRateBoundary',DR.summary,...
    'trackOverrun',trackFail,'medianU_mHz',median(allU),'p95_mHz',quantile(allU,.95),'maxU_mHz',max(allU));

assert(R.holdout.covered==R.holdout.pairs && R.trackOverrun==0,'86B 动态上界覆盖率未达 100%');
assert(~any(tbl.noUGranted | tbl.noUWritten),'无认证上界时发生弱区违规放行');
assert(R.holdout.newWrong==0,'86B 冻结集存在误判');
assert(R.holdout.newCleanExtra<=R.holdout.oldCleanExtra+2,'86B 洁净臂误报超预算');
assert(R.holdout.newBadUse<=12 && R.holdout.newMiss<=R.holdout.oldMiss-30,'86B 短脉冲/首包改善未达门禁');
assert(stress.newWrong(stress.kind=="shared")==0 && stress.newBadUse(stress.kind=="shared")==0,'86B 未拦截 shared 共同污染反例');
assert(stress.newWrong(stress.kind=="shared_with_W3")==0 && stress.triReason5(stress.kind=="shared_with_W3")>0,'86B 未通过 W3 检出 shared_with_W3');
assert(stress.newWrong(stress.kind=="shared_slow_ramp_W3")==0 && stress.triReason5(stress.kind=="shared_slow_ramp_W3")>0,'86B 未通过 W3 检出非抵消缓变共同污染');
if native
    R.native=V;R.nativeFrames=n*numel(V);R.triNative=VT;
    assert(all([V.discrete]==0) && max([V.continuous])<1e-8,'WA_Guard_Nav86B 原生核对失败');
    assert(all([VT.discrete]==0) && max([VT.continuous])<1e-12,'WA86B_TriWitness 原生核对失败');
end

fprintf('\n=== 86B Holdout Aggregate (144 tracks, 864 edges) ===\n');
disp(R.holdout);
fprintf('=== 86B By Group (G1..G4) ===\n');
disp(struct2table(byGroup));
fprintf('=== 86B Stress Faults (11 scenarios) ===\n');
disp(stress(:,{'kind','oldWrong','oldBadUse','newCorrect','newWrong','newReject','newBadUse','jointFault','triReason5'}));
fprintf('=== 86B Dual-Rate N=85 Information-Theory Boundary (Group 4) ===\n');
disp(DR.summary);

f=fopen(fullfile(dest,'bound86b_summary.json'),'w','n','UTF-8');assert(f>=0);
close=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(R,'PrettyPrint',true));
end

function r=aggregate86b(t)
fields={'pairs','covered','allPairs','weak','total','noUGranted','noUWritten','jointFault','triReason5',...
    'cautionPackets','cautionClean','oldDirValid','newDirValid','oldAngleValid','newAngleValid',...
    'oldCorrect','oldWrong','oldReject','oldMiss','oldBadUse','oldCleanExtra',...
    'newCorrect','newWrong','newReject','newMiss','newBadUse','newCleanExtra'};
r.rows=height(t);
for key=fields,r.(key{1})=sum(t.(key{1}));end
end

function DR=dualRateBoundary(~,~,cfg,p)
% 验证 nearFloor 短脉冲 (列 u=4, 宽 23..44 帧, 全 12 行 x 3 重复 = 36 个短脉冲) 在 N=85 (20 Hz / 50 ms) 下的香农/SNR 信息论极限：
% 1) 等端点噪声 sigma_phi (20/30/40 urad)：子包频率噪声按 5x 放大，相位阶跃 SNR 守恒 (~64% 检测, 0 误报)；
% 2) 带宽匹配 sigma_phi/sqrt(5)（同功率谱密度）：检测率提升至 100% (36/36) 且 8,316 洁净子包 0 误报。
N=85;scale=1000*p.fs/(2*pi*N);rows=struct([]);
for modeIdx=1:2
    if modeIdx==1,label="N85_equal_sigma";scaleSig=1;thr=0.58;
    else,label="N85_matched_psd";scaleSig=1/sqrt(5);thr=0.26;end
    detTotal=0;edgeTotal=0;faTotal=0;cleanPktTotal=0;
    for row=1:12
        tStart=cfg.start(row,4);tEnd=tStart+cfg.width(row,4);amp=cfg.amplitude_mHz(row,4);
        srcClean=50*ones(cfg.frames,1);
        srcPulse=srcClean;srcPulse(tStart+1:min(cfg.frames,tEnd))=50+amp;
        for rep=1:3
            sig=cfg.referencePhaseSigma_urad(rep)*1e-6*scaleSig;
            t1=(N:N:cfg.frames)';nP=numel(t1);
            rng(8650000+1000*modeIdx+100*row+rep,'twister');
            phNoise=sig*randn(nP+1,1);
            dNoise=diff(phNoise)*scale;
            for arm=1:2
                if arm==1,srcDf=srcClean;else,srcDf=srcPulse;end
                fTrue=mean(reshape(srcDf,N,nP),1)';
                fObs=fTrue+dNoise;
                % 固定9抽头伸缩累积相位创新检测器 (K=4, M=8)
                P=cumsum(fObs-50);
                eP=zeros(nP,1);
                for k=10:nP
                    eP(k)=P(k)-0.25*(P(k-1)+P(k-2)+P(k-3)+P(k-4))-0.3125*(P(k-1)-P(k-9));
                end
                trig=abs(eP)>=thr;
                if arm==1
                    fa=sum(trig(10:end));faTotal=faTotal+fa;cleanPktTotal=cleanPktTotal+(nP-9);
                    rows=[rows;struct('mode',label,'row',row,'arm',arm,'rep',rep,'detected',0,'total',0,'cleanFA',fa,'cleanPkts',nP-9)]; %#ok<AGROW>
                else
                    k0=find(t1>=tStart & t1<=tEnd+N);
                    det=double(any(trig(k0)));
                    detTotal=detTotal+det;edgeTotal=edgeTotal+1;
                    rows=[rows;struct('mode',label,'row',row,'arm',arm,'rep',rep,'detected',det,'total',1,'cleanFA',0,'cleanPkts',0)]; %#ok<AGROW>
                end
            end
        end
    end
    S(modeIdx)=struct('mode',label,'threshold_mHz',thr,'pulsesDetected',detTotal,'pulsesTotal',edgeTotal,...
        'detectionRate',detTotal/max(1,edgeTotal),'cleanFA',faTotal,'cleanPackets',cleanPktTotal); %#ok<AGROW>
end
DR=struct('rows',rows,'summary',S);
end

function item=checkTriNative(s,w86,obs,p)
m='WA86B_TriWitness';fn=which([m '.slx']);
assert(~bdIsLoaded(m));load_system(fn);close=onCleanup(@()close_system(m,0)); %#ok<NASGU>
gate86=double(obs.cmHealthy & w86.valid==1 & w86.t1==s.refT1);
ref=bound86b(s.common_mHz,w86.witness,gate86,obs.accepted,s.refT1,w86.budget,...
    w86.w3,w86.w3Valid,w86.w3T1,w86.w3Budget,p.triMargin);
input={s.common_mHz,w86.witness,gate86,double(obs.accepted),s.refT1,w86.budget,...
       w86.w3,w86.w3Valid,w86.w3T1,w86.w3Budget};
n=numel(s.az);time=(0:n-1)';ds=Simulink.SimulationData.Dataset;
for j=1:numel(input)
    name=get_param(find_system(m,'SearchDepth',1,'BlockType','Inport','Port',num2str(j)),'Name');
    ds=ds.addElement(timeseries(double(input{j}(:)),time),name{1});
end
in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
y=sim(in.setExternalInput(ds));assert(y.yout.numElements==6);
refFields={'U','usable','residual','reason','jointTri','w3Confirmed'};
item=struct('discrete',0,'continuous',0);
for j=1:6
    err=abs(double(y.yout.getElement(j).Values.Data(:))-double(ref.(refFields{j})(:)));
    if ismember(j,[1 3]),item.continuous=max(item.continuous,max(err));
    else,item.discrete=item.discrete+nnz(err);end
end
end

function item=checkNative86b(s,w86,obs)
m='WA_Guard_Nav86B';fn=which([m '.slx']);
assert(~bdIsLoaded(m));load_system(fn);close=onCleanup(@()close_system(m,0)); %#ok<NASGU>
input={s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,s.refStrobe,s.refSeq,s.refT0,s.refT1,...
    s.sourceStatus,s.common_mHz,s.commonValid,s.commonT1,s.cmCount,s.cmChallenge,s.cmResponse,...
    w86.witness,w86.valid,w86.t1,w86.budget,w86.budgetPhase,...
    w86.w3,w86.w3Valid,w86.w3T1,w86.w3Budget};
n=numel(s.az);time=(0:n-1)';ds=Simulink.SimulationData.Dataset;
for j=1:numel(input)
    name=get_param(find_system(m,'SearchDepth',1,'BlockType','Inport','Port',num2str(j)),'Name');
    ds=ds.addElement(timeseries(double(input{j}(:)),time),name{1});
end
in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
in=in.setVariable('zThr',s.cal.zThr,'Workspace',m);in=in.setVariable('dThr',s.cal.dThr,'Workspace',m);
y=sim(in.setExternalInput(ds));keys=fieldnames(obs);
assert(numel(keys)==44 && y.yout.numElements==44);
contIdx=[1 3 4 5 10 17 18 19 20 22 24 26 28 29 35 36 37 39 43 44];
item=struct('discrete',0,'continuous',0,'peakEP',0);
for j=1:numel(keys)
    trace=y.yout.getElement(j).Values;assert(isequal(trace.Time,time));
    err=abs(double(trace.Data(:))-double(obs.(keys{j})(:)));assert(all(isfinite(err)));
    if ismember(j,contIdx)
        item.continuous=max(item.continuous,max(err));
    else
        item.discrete=item.discrete+nnz(err);
    end
    if j==43,item.peakEP=max(err);end
    if max(err)>=1e-8,fprintf('86B Native Mismatch %s (#%d) %.4g\n',keys{j},j,max(err));end
end
end
