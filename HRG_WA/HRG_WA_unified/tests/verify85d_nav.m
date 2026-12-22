function R=verify85d_nav(project,dest,modes,ids)
% 第85D号完整盲留出与原生整机验证（WA85D_Nav_{Continuous,TDM_NonMux,TDM_Mux}.slx）：
% 1. 全部 20 条未见盲留出/老化/故障工况 (id 21..40) x 3 模式 = 60 条完整原生整机闭环仿真；
% 2. 逐帧核对原生 Simulink 全部 30 路导航/防护/桥接输出 vs MATLAB replay85d.m (0离散差, <1e-7连续差)；
% 3. 验收全温(-40..+85 C)全Q(24k..30k)闭环全通残相(<0.05 deg)、老化连续角发布恢复(1700/1700)、
%    零静态误报、零运动反转、全温共模健康/动态上界覆盖及探针前后冻结拦截。
folder=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(project),project=fileparts(fileparts(folder));end
if nargin<2 || isempty(dest),dest=folder;end
if nargin<3,modes=1:3;end
if nargin<4,ids=21:40;end

root=fullfile(project,'HRG_WA_unified');
fit=jsondecode(fileread(fullfile(root,'tests','fit85d.json')));
names={'Continuous','TDM_NonMux','TDM_Mux'};
src={'ThermalX','ThermalY','NoiseX','NoiseY'};
cKeys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');
nKeys=strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold bias probeCode cmValid common domain witnessCV witnessW3');
allKeys=[cKeys nKeys];
contN={'df','angle_corr','rate80','rate480','angle_rad','bound_rad','U86','residual86','bias','common','witnessCV','witnessW3'};
discMask=~ismember(nKeys,contN);

aConv=afeConvPara();
rows=struct([]);linkRows=struct([]);
maxNavErr=0;totalDiscDiff=0;totalFrames=0;

for mode=modes
    m=['WA85D_Nav_' names{mode}];
    assert(~bdIsLoaded(m),'请先关闭 %s',m);
    load_system(fullfile(root,'final',[m '.slx']));c=onCleanup(@()close_system(m,0));
    for id=ids
        tic;[p,seed,freeze,grp]=case85d(id);
        if mode==1,p.prl=0.50;else,p.prl=0.25;end
        in=input85(m,p,mode);in=in.setModelParameter('SimulationMode','accelerator');
        in=in.setVariable('freeze86',freeze,'Workspace',m);
        for j=1:4,in=in.setBlockParameter([m '/Carrier/Condition/Source' src{j}],'Seed',num2str(seed+j));end
        y=sim(in);v=y.yout;assert(v.numElements==numel(allKeys));
        r=struct();
        for j=1:numel(allKeys)
            data=double(v.getElement(j).Values.Data(:));
            assert(numel(data)==p.frames+1 && all(isfinite(data)));
            r.(allKeys{j})=data;
        end
        r.t=(0:p.frames)'/1700;

        % 与独立 MATLAB replay85d 逐帧精确核对
        [o,q]=replay85d(r,project,mode,fit,freeze);
        e=zeros(1,numel(nKeys));neq=e;
        for j=1:numel(nKeys)
            z=abs(double(o.(nKeys{j}))-r.(nKeys{j}));
            e(j)=max(z);neq(j)=nnz(z);
        end
        discErr=sum(neq(discMask));contErr=max(e(~discMask));
        maxNavErr=max(maxNavErr,contErr);totalDiscDiff=totalDiscDiff+discErr;
        totalFrames=totalFrames+numel(r.t);
        if discErr>0 || contErr>1e-7
            fprintf('MISMATCH m%d id=%d disc=%d cont=%.3e\n',mode,id,discErr,contErr);
            disp(table(nKeys',e',neq','VariableNames',{'name','maxAbs','diff'}));
        end
        assert(discErr==0 && contErr<1e-7,'WA85D_Nav 原生与 MATLAB replay85d 偏差超限');

        % 计算闭环一阶全通稳态相位残差 (deg): angle(H_cv(T,f_true)*H_ap(ap86,f_true)) - (-24 deg)
        I=r.t>1;tt=r.t(I);vv=tt-mean(tt);rate=@(x)1e6*(vv'*x(I))/(vv'*vv);
        rawPhys=bias85d(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK);
        fTrue=p.f0+p.dfHz+p.f0*p.tempSlope*(r.temp(I)-25);
        wTrue=2*pi*fTrue/aConv.fs;
        rTrue=1+aConv.tempco*(r.temp(I)-25);
        poleTrue=exp(-2*pi*aConv.fcv/aConv.fs./rTrue);
        zInv=exp(-1i*wTrue);
        Hcv=(1-poleTrue)./(1-poleTrue.*zInv);
        Hap=(r.ap86(I)+zInv)./(1+r.ap86(I).*zInv);
        totPhaseDeg=angle(Hcv.*Hap)*180/pi;
        clAPResDeg=max(abs(totPhaseDeg+24));

        % 静态/运动导航指标 & 共模上界覆盖
        wPub=r.direction(I);truth=sign(p.omega);
        yTrue=200-170*(r.temp-25-p.tempRate*212.5/1700);
        ix=find(r.boundOK>0.5);
        if ~isempty(ix)
            ixOK=ix(ix>425);
            dFn=@(x)x(ixOK)-x(ixOK-425);
            under=nnz(abs(dFn(r.common)-dFn(yTrue))-r.U86(ixOK)>1e-9);
            maxU=max(r.U86(ixOK));
            w3Err=max(abs(dFn(r.witnessW3)-dFn(yTrue)));
        else
            under=0;maxU=-1;w3Err=0;
        end
        jt=I & r.thermalOK>0.5;
        kAcc=find(r.accepted>0.5);holdIdx=kAcc(r.t(kAcc)>=0.8 & r.t(kAcc)<1.6);

        rec=struct('mode',mode,'id',id,'group',string(grp),'freeze',freeze,...
            'beta_deg',p.betaDeg,'temp_C',p.tempC,'tempRate_C_s',p.tempRate,'Q',p.Q,'omega_urad_s',p.omega*1e6,...
            'rawRate_urad_s',rate(rawPhys),'corrRate_urad_s',rate(r.angle_corr),...
            'clAP_maxErr_deg',clAPResDeg,'clips',sum(r.clips),...
            'published',nnz(r.angleValid(I)),'domainOK',nnz(r.domain(I)),...
            'correct',nnz(wPub==truth & truth~=0),'wrong',nnz(wPub*truth<0),'false',nnz(wPub~=0 & truth==0),...
            'eligible',nnz(jt),'thermalWorst_C',max([0;abs(r.temp86(jt)-r.temp(jt))]),...
            'qWorst_pct',100*max([0;abs(r.q86(jt)/p.Q-1)]),...
            'usable',numel(ix),'maxU_mHz',maxU,'under',under,'w3DeltaMax_mHz',w3Err,...
            'probeAlarm',nnz(r.probeCode>0),'badDuring',nnz(r.probeCode(holdIdx)>0),...
            'duringFaultUsable',nnz(r.boundOK(holdIdx)>0.5),'jointFault',nnz(r.jointFault>0.5));
        if isempty(rows),rows=rec;else,rows(end+1)=rec;end %#ok<AGROW>

        lr=struct('mode',mode,'id',id,'frames',numel(r.t),'navMaxErr',contErr,'discreteDiffs',discErr,...
            'freeze',freeze,'badDuring',rec.badDuring,'duringFaultUsable',rec.duringFaultUsable,...
            'lastValid',rec.published,'falseAlarm',rec.false);
        if isempty(linkRows),linkRows=lr;else,linkRows(end+1)=lr;end %#ok<AGROW>

        fprintf('Nav85D m%d id=%02d (T=%5.1f Q=%5d w=%+4.0f fz=%d): raw=%+7.2f corr=%+6.2f clAP=%.4fdeg pub=%d/1700 false=%d wrg=%d use=%d (%.1fs)\n',...
            mode,id,p.tempC,p.Q,p.omega*1e6,freeze,rec.rawRate_urad_s,rec.corrRate_urad_s,...
            clAPResDeg,rec.published,rec.false,rec.wrong,rec.usable,toc);
    end
    clear c
end

T=struct2table(rows);
L=struct2table(linkRows);

% 整理盲留出双向速度对 (ids 29..38)
pairRows=struct([]);
for mode=modes
    for id=29:2:37
        a=T(T.mode==mode & T.id==id,:);b=T(T.mode==mode & T.id==id+1,:);
        spd=b.omega_urad_s;assert(a.omega_urad_s==-spd && spd>0);
        rawPct=100*((b.rawRate_urad_s-a.rawRate_urad_s)/(2*spd)-1);
        corrPct=100*((b.corrRate_urad_s-a.corrRate_urad_s)/(2*spd)-1);
        evenCorr=0.5*(a.corrRate_urad_s+b.corrRate_urad_s);
        pr=struct('mode',mode,'minus',id,'plus',id+1,'temp_C',a.temp_C,'Q',a.Q,'beta_deg',a.beta_deg,'speed_urad_s',spd,...
            'rawScaleErr_pct',rawPct,'corrScaleErr_pct',corrPct,'evenCorr_urad_s',evenCorr,...
            'publishedMin',min(a.published,b.published),'correct',a.correct+b.correct,'wrong',a.wrong+b.wrong);
        if isempty(pairRows),pairRows=pr;else,pairRows(end+1)=pr;end %#ok<AGROW>
    end
end
P=struct2table(pairRows);

writetable(T,fullfile(dest,'cases85d_tq.csv'));
writetable(P,fullfile(dest,'pairs85d.csv'));
writetable(L,fullfile(dest,'linked85d.csv'));

statT=T(T.group=="holdout_static",:);
pairT=T(T.group=="holdout_pair",:);
faultT=T(T.group=="holdout_fault",:);

% 核心门禁断言
assert(totalDiscDiff==0 && maxNavErr<1e-7,'原生整机核对失败');
assert(max(T.clAP_maxErr_deg)<0.05,'闭环全通残相超过 0.05 deg');
assert(all(statT.published==1700),'全温全Q老化工况未能恢复100%连续角发布');
assert(all(statT.false==0),'盲留出静态全温全Q出现方向误报');
assert(all(pairT.wrong==0),'盲留出双向速度出现方向反转');
assert(all(statT.under==0) && all(pairT.under==0),'动态共模上界出现欠覆盖');
assert(all(faultT.badDuring>0) && all(faultT.duringFaultUsable==0) && all(faultT.false==0),'上游探针冻结故障未安全拦截');

linkRep=struct('release',version('-release'),'modes',modes,'ids',ids,'runs',height(L),...
    'totalFrames',totalFrames,'navMaxErr',maxNavErr,'discreteDifferences',totalDiscDiff);
f1=fopen(fullfile(dest,'linked85d.json'),'w','n','UTF-8');assert(f1>=0);
fprintf(f1,'%s\n',jsonencode(linkRep,'PrettyPrint',true));fclose(f1);

byMode=struct([]);
for mode=modes
    sm=statT(statT.mode==mode,:);pm=P(P.mode==mode,:);tm=T(T.mode==mode,:);
    bm=struct('mode',mode,'maxClAP_deg',max(tm.clAP_maxErr_deg),...
        'staticRawMax_urad_s',max(abs(sm.rawRate_urad_s)),...
        'staticCorrMax_urad_s',max(abs(sm.corrRate_urad_s)),...
        'staticCorrRMS_urad_s',sqrt(mean(sm.corrRate_urad_s.^2)),...
        'staticPublishedMin',min(sm.published),'staticFalse',sum(sm.false),...
        'pairScaleMaxAbs_pct',max(abs(pm.corrScaleErr_pct)),...
        'pairScaleRMS_pct',sqrt(mean(pm.corrScaleErr_pct.^2)),...
        'pairWrong',sum(pm.wrong),'thermalWorst_C',max(tm.thermalWorst_C),...
        'qWorst_pct',max(tm.qWorst_pct),'minUsablePackets',min(sm.usable),'underCoverage',sum(tm.under));
    if isempty(byMode),byMode=bm;else,byMode(end+1)=bm;end %#ok<AGROW>
end

R=struct('linked',linkRep,'byMode',byMode,'faults',table2struct(faultT(:,{'mode','id','freeze','badDuring','duringFaultUsable','false','published'})),...
    'holdoutPairs',table2struct(P));
f2=fopen(fullfile(dest,'summary85d.json'),'w','n','UTF-8');assert(f2>=0);
fprintf(f2,'%s\n',jsonencode(R,'PrettyPrint',true));fclose(f2);

fprintf('\n=== 85D Blind Holdout Summary by Mode ===\n');
disp(struct2table(byMode));
fprintf('=== 85D Blind Holdout Speed Pairs ===\n');
disp(P(:,{'mode','temp_C','Q','speed_urad_s','rawScaleErr_pct','corrScaleErr_pct','evenCorr_urad_s','publishedMin','wrong'}));
end
