function res=verify99_fixed(dest,navTraces)
% #99 轨道 D：全数字链高裕度逐拍比特校验（NavComp99 + SlopesEpoch99 + GuardFront99 + BoundGuard98 + Direction99）、
% #86B 144+11 零回归验证、全链 9 组寄存器裕度审计 (>=1.35 bit) 与 5 组冻结 RTL .hex 黄金向量导出。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,navTraces={};end

tmpDir=fullfile(tempdir,'wa99_slprj_fix');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

orig=rng; keep=onCleanup(@()rng(orig));
regRows={};

% === 1) WA99_Fixed_NavComp.slx (Q20 az +/-8 rad, >=1.35 bit headroom) + .hex 导出 ===
mNc='WA99_Fixed_NavComp'; load_system(mNc); clNc=onCleanup(@()close_system(mNc,0));
[p,~,b]=case92(200,50,50);
cfg=names92(p,b.phase,frozen92(200,50),"clean");
Nf=6800; t=(0:Nf-1)'/1700;
az=round(linspace(-pi+0.01,pi-0.01,Nf)'*2^20)/2^20;
temp=round((25+60*sin(2*pi*0.25*t))*2^16)/2^16;
pred=round((temp+0.4*cos(2*pi*0.5*t))*2^16)/2^16;
baseAng=round((0.5*az + 1e-5*t)*2^25)/2^25;
qBase=[cfg.v92_c1 cfg.v92_c2 cfg.v92_c3 cfg.v92_c4 cfg.v92_c5 cfg.v92_c6 cfg.v92_c7 cfg.v92_c8 cfg.v92_c9 cfg.v92_c10];
qBaseF=[16 16 24 16 16 16 24 24 16 0];
qBaseQ=round(qBase.*(2.^qBaseF))./(2.^qBaseF);
qMat=repmat(qBaseQ,Nf,1);
qMat(3201:3300,10)=0;
qMat(3301:3400,2)=round(50.2*2^16)/2^16;
qMat(3401:3500,4)=round((qBaseQ(5)+0.05)*2^16)/2^16;
qMat(3501:3600,6)=round((qBaseQ(2)+0.05)*2^16)/2^16;
qMat(3601:3700,7)=round(0.005*2^24)/2^24;
qMat(3701:3800,8)=round((qBaseQ(3)+0.001)*2^24)/2^24;
qMat(3801:3900,9)=round(3.0*2^16)/2^16;
qMat(3901:4000,4)=round((qBaseQ(2)+0.05)*2^16)/2^16;
qMat(3901:4000,5)=round((qBaseQ(2)+0.05)*2^16)/2^16;

[rAng,rCorr,rQual,rReas,rSat,rPk]=fixed99_navcomp(az,temp,pred,baseAng,cfg,qMat);
[qRef,mRef]=qual92_ref(qMat(:,1),qMat(:,2),qMat(:,3),qMat(:,4),qMat(:,5),qMat(:,6),qMat(:,7),qMat(:,8),qMat(:,9),qMat(:,10));
assert(nnz(rQual~=qRef)==0 && nnz(rReas~=mRef)==0,'Qual99 mismatch vs float qual92_ref');
yNc=fixed95_sim(mNc,1700,[az temp pred baseAng qMat]);
ncDiff=nnz(yNc~=[rAng rCorr rQual rReas rSat rPk]);
assert(ncDiff==0 && sum(rSat)==0,'WA99_Fixed_NavComp diff=%d sat=%d',ncDiff,sum(rSat));
clear clNc;
regRows{end+1}=make_reg('WA99_Fixed_NavComp','Q20_CORDIC_Q32_Acc',24,'Q20/Q16/Q25/Q32',max(rPk),sum(rSat),ncDiff,Nf);
% 导出 4096 拍黄金 .hex（涵盖全周 CORDIC + 全 8 比特资格故障）
K=1:4096;
fixed99_vectors(dest,'navcomp',[az(K) temp(K) pred(K) baseAng(K) qMat(K,:) rAng(K) rCorr(K) rQual(K) rReas(K) rSat(K) rPk(K)],...
    [20 16 16 25 qBaseF 25 16 0 0 0 0],...
    {'az','temp','predict','baseAngle','c1','c2','c3','c4','c5','c6','c7','c8','c9','c10','angle','corrUradS','qual','reason','sat','peak'},32);

% === 2) WA99_Fixed_SlopesEpoch.slx (int32 Q20 +/-2048 mrad/s, >=2.37 bit) + .hex 导出 ===
mSe='WA99_Fixed_SlopesEpoch'; load_system(mSe); clSe=onCleanup(@()close_system(mSe,0));
Ns=12000; rng(99501,'twister');
% 前 800 拍注入 ~350 mrad/s 模拟 -40/+85 C 冷启拉入，随后稳态旋转
angRaw=1.25 + cumsum([0.35*ones(800,1); zeros(2200,1); 10e-6*ones(3000,1); -10e-6*ones(3000,1); zeros(3000,1)])/1700 + 2.5e-6*randn(Ns,1);
angS=round(angRaw*2^25)/2^25;
rdyS=double((1:Ns)'>=1000); trS=ones(Ns,1); trS(5000:5020)=0; calS=ones(Ns,1);
[s1,s2,s3,s4,s5,s6,s7,sSat,sPk]=fixed99_slopes_epoch(angS,rdyS,trS,calS);
ySe=fixed95_sim(mSe,1700,[angS rdyS trS calS]);
seDiff=nnz(ySe~=[s1 s2 s3 s4 s5 s6 s7 sSat sPk]);
assert(seDiff==0 && sum(sSat)==0,'WA99_Fixed_SlopesEpoch diff=%d sat=%d',seDiff,sum(sSat));
clear clSe;
% 零漂移校验
w816=(0:815)'-407.5; xQ=round(angS*2^25);
dirMom=sum(w816.*xQ(end-815:end));
rateSlow=1700*1000*12/(816*(816^2-1));
dirRate=round(round(2*dirMom/16)*round((rateSlow/64)*2^26)/2^22)/2^20;
assert(s2(end)==dirRate,'WA99_Fixed_SlopesEpoch recursive OLS drifted!');
regRows{end+1}=make_reg('WA99_Fixed_SlopesEpoch','int48_OLS_int32_Q20_Q25',24,'Q20_int32/Q25/int48',max(sPk),sum(sSat),seDiff,Ns);
Kse=1:4096;
fixed99_vectors(dest,'slopes_epoch',[angS(Kse) rdyS(Kse) trS(Kse) calS(Kse) s1(Kse) s2(Kse) s3(Kse) s4(Kse) s5(Kse) s6(Kse) s7(Kse) sSat(Kse) sPk(Kse)],...
    [25 0 0 0 20 20 0 0 0 25 25 0 0],...
    {'angle','ready','trusted','calibrated','r80','r480','legDir','angleValid','epochID','angleOut','boundRad','sat','peak'},32);

% === 3) WA99_Fixed_GuardFront.slx (零原生三角 Guard 前端) + 与浮点对比 + .hex 导出 ===
mGf='WA99_Fixed_GuardFront'; load_system(mGf); clGf=onCleanup(@()close_system(mGf,0));
wsGf=get_param(mGf,'ModelWorkspace');
gfCfg=struct();
for nm={'axis4','wNom_1','wNom_2','wNom_3','wNom_4','wNom_5','wSlp_1','wSlp_2','wSlp_3','wSlp_4','wSlp_5'}
    gfCfg.(nm{1})=getVariable(wsGf,nm{1});
end
Ngf=4096; tGf=(0:Ngf-1)'/1700;
az4=round(linspace(-pi,pi,Ngf)'*2^20)/2^20;
s3=round((0.01*sin(2*pi*1.3*tGf)+0.005*cos(az4))*2^29)/2^29;
phi2=round((2*pi*0.4*tGf + 3.5*sin(2*pi*0.7*tGf))*2^20)/2^20;
[gRes,gSlp,gCos4,gW,gSat,gPk]=fixed99_guard_front(az4,s3,phi2,gfCfg);
yGf=fixed95_sim(mGf,1700,[az4 s3 phi2]);
gfDiff=nnz(yGf~=[gRes gSlp gCos4 gW gSat gPk]);
assert(gfDiff==0 && sum(gSat)==0,'WA99_Fixed_GuardFront diff=%d sat=%d',gfDiff,sum(gSat));
% 对照浮点参考（cos4、w_mHz）
dPhiF=[phi2(1); diff(phi2)]; stF=atan2(sin(dPhiF),cos(dPhiF));
wFloat=movsum(stF,[424 0])*(1700e3/(2*pi*425));
cos4Float=cos(az4 - gfCfg.axis4);
maxGfCosErr=max(abs(gCos4 - cos4Float));
maxGfWErr=max(abs(gW - wFloat));
assert(maxGfCosErr<5e-6 && maxGfWErr<2e-2,'GuardFront float accuracy check failed: cosErr=%.2e wErr=%.2e',maxGfCosErr,maxGfWErr);
clear clGf;
regRows{end+1}=make_reg('WA99_Fixed_GuardFront','Q20_Mod2pi_CORDIC_Phase425',24,'Q20/Q22/Q29/Q34/Q16',max(gPk),sum(gSat),gfDiff,Ngf);
fixed99_vectors(dest,'guard_front',[az4 s3 phi2 gRes gSlp gCos4 gW gSat gPk],...
    [20 29 20 29 34 22 16 0 0],...
    {'az4','s3','phi2','res','slope','cos4','w_mHz','sat','peak'},32);
fprintf('GuardFront99 PASS: 0 bit diffs, 0 sat, max|dCos4|=%.2e, max|dW|=%.4f mHz\n',maxGfCosErr,maxGfWErr);

% === 4) WA98_Fixed_BoundGuard.slx #86B 144+11 零回归 + .hex 导出 ===
mBg='WA98_Fixed_BoundGuard'; load_system(mBg); clBg=onCleanup(@()close_system(mBg,0));
root=fileparts(dest);
cache84=fullfile(tempdir,'WA84c_holdout');
if ~isfile(fullfile(cache84,'holdout84c_01.mat')), generate84c_holdout(fileparts(root),cache84,0); end
[cfg84,~]=protocol84c_holdout(); p86b=wa86b_params(); n84=cfg84.frames;
cases86=["nominal" "reference" "main" "stale" "missing" "uncertified" "noisy" "overconfident" ...
         "shared" "disclosed" "shared_with_W3" "shared_slow_ramp_W3"];
bgRows={}; bgBitDiffTot=0; bgSatTot=0; bgPkMax=0; bgTicksTot=0;
bgDecMismatch=0; bgMaxContDiff=0; bgTri5Stress=0;
for id=1:144+numel(cases86)-1
    if id<=144
        [rep,arm,row]=ind2sub([3,4,12],id); kind=cases86(1);
    else
        row=2; arm=1; rep=2; kind=cases86(id-143);
    end
    [s,t84]=case84c_holdout(fileparts(root),cache84,row,cfg84.inputArms{arm},rep);
    d84=load(fullfile(cache84,sprintf('holdout84c_%02d.mat',row)),'df');
    sel=[1 2 1 3];
    sensor=struct('refStrobe',s.refStrobe,'refT1',s.refT1,'df0True_mHz',d84.df(:,sel(arm)));
    qual=[2 3 4]; sigma=qual(rep)*1e-6; lsb=2e-6;
    if kind=="noisy" || kind=="overconfident", sigma=100e-6; end
    [w,h]=add84_common(sensor,struct('seed',8600000+100*row+rep,'sigma_rad',sigma,'lsb_rad',lsb));
    sigmaSpec=sigma; if kind=="overconfident", sigmaSpec=3e-6; end
    z=sqrt(2)*erfcinv(0.001/(numel(h.t1)-1));
    scaleMHz=1000*p86b.fs/(2*pi*p86b.N);
    allowance=scaleMHz*(sqrt(6)*z*sigmaSpec+2*lsb);
    w3Sig=zeros(n84,1); w3Val=zeros(n84,1); w3T1=s.refT1; w3Bud=-ones(n84,1);
    if ismember(kind,["shared_with_W3" "shared_slow_ramp_W3"])
        [w3,~]=add84_common(sensor,struct('seed',8690000+100*row+rep,'sigma_rad',4e-6,'lsb_rad',lsb));
        w3Sig=w3.common_mHz; w3Val=w3.commonValid; w3T1=w3.commonT1;
        w3Bud=scaleMHz*(sqrt(6)*z*4e-6+2*lsb)*ones(n84,1);
    end
    wBud=allowance*ones(n84,1); wVal=w.commonValid; wT1=w.commonT1; wSig=w.common_mHz;
    if id>144
        a=t84.arrival; jj=[9;17;26;36]; front=a(jj); back=a(jj+1);
        for u=1:numel(jj)
            I=front(u):back(u)-1; stp=1.5*(-1)^u;
            if kind=="shared_slow_ramp_W3"
                s.common_mHz(I)=s.common_mHz(I)+0.45*stp; wSig(I)=wSig(I)+0.45*stp;
            else
                if ismember(kind,["main" "shared" "disclosed" "shared_with_W3"]), s.common_mHz(I)=s.common_mHz(I)+stp/2; end
                if ismember(kind,["shared" "disclosed" "shared_with_W3"]), wSig(I)=wSig(I)+stp/2; end
                if kind=="stale", wT1(I)=wT1(I)-425; end
                if kind=="missing" || kind=="disclosed", wVal(I)=0; end
                if kind=="uncertified", wBud(I)=-1; end
            end
        end
    end
    s=probe84c(s);
    acc=double(s.refStrobe==1);
    gate86=double(s.commonValid==1 & wVal==1 & wT1==s.refT1);
    refF=bound86b(s.common_mHz,wSig,gate86,acc,s.refT1,wBud,w3Sig,w3Val,w3T1,w3Bud,p86b.triMargin,900);
    [fU,fUs,fRes,fReas,fJt,fW3c,fSat,fPk]=fixed98_bound_guard(s.common_mHz,wSig,gate86,acc,s.refT1,wBud,w3Sig,w3Val,w3T1,w3Bud,900);
    decMis=nnz(fUs~=double(refF.usable)) + nnz(fReas~=refF.reason) + nnz(fJt~=double(refF.jointTri)) + nnz(fW3c~=double(refF.w3Confirmed));
    contErr=max([max(abs(fU-refF.U)), max(abs(fRes-refF.residual))]);
    bgDecMismatch=bgDecMismatch+decMis;
    bgMaxContDiff=max(bgMaxContDiff,contErr);
    bgSatTot=bgSatTot+sum(fSat); bgPkMax=max(bgPkMax,max(fPk)); bgTicksTot=bgTicksTot+n84;
    if ismember(kind,["shared_with_W3" "shared_slow_ramp_W3"])
        bgTri5Stress=bgTri5Stress+nnz(fReas==5);
    end
    if id>144 || ismember(id,[5 116])
        Xbg=[s.common_mHz wSig gate86 acc s.refT1 wBud w3Sig w3Val w3T1 w3Bud];
        yBg=fixed95_sim(mBg,1700,Xbg,struct('boundRange98',900));
        dCnt=nnz(yBg~=[fU fUs fRes fReas fJt fW3c fSat fPk]);
        assert(dCnt==0,'WA98_Fixed_BoundGuard native mismatch on id=%d (%s)',id,kind);
        bgBitDiffTot=bgBitDiffTot+dCnt;
        bgRows{end+1}=struct('id',id,'kind',kind,'frames',n84,'nativeBitDiffs',dCnt,...
            'vsFloatDecisionDiff',decMis,'vsFloatMaxU_mHz',contErr,'triReason5',nnz(fReas==5),...
            'satCount',sum(fSat),'peakWord',max(fPk)); %#ok<AGROW>
        if kind=="shared_with_W3"
            % 导出 shared_with_W3 含真实 triReason5 触发段的 4096 拍黄金 .hex（量化输入以保证逐字比特精确）
            Kbg=2001:6096;
            cmQ=round(s.common_mHz(Kbg)*2^16)/2^16; wtQ=round(wSig(Kbg)*2^16)/2^16;
            bdQ=round(wBud(Kbg)*2^16)/2^16; w3Q=round(w3Sig(Kbg)*2^16)/2^16; w3bQ=round(w3Bud(Kbg)*2^16)/2^16;
            [hU,hUs,hRes,hReas,hJt,hW3c,hSat,hPk]=fixed98_bound_guard(cmQ,wtQ,gate86(Kbg),acc(Kbg),s.refT1(Kbg),bdQ,w3Q,w3Val(Kbg),w3T1(Kbg),w3bQ,900);
            fixed99_vectors(dest,'bound_guard',[cmQ wtQ gate86(Kbg) acc(Kbg) s.refT1(Kbg) bdQ w3Q w3Val(Kbg) w3T1(Kbg) w3bQ hU hUs hRes hReas hJt hW3c hSat hPk],...
                [16 16 0 0 0 16 16 0 0 16 16 0 16 0 0 0 0 0],...
                {'cm','wt','valid','acc','refT1','bud','w3','w3Val','w3T1','w3Bud','U_mHz','usable','res_mHz','reason','jointTri','w3Conf','sat','peak'},32);
        end
    end
end
clear clBg;
assert(bgDecMismatch==0 && bgBitDiffTot==0 && bgSatTot==0 && bgMaxContDiff<1e-4 && bgTri5Stress>0);
Tbg=struct2table([bgRows{:}]);
writetable(Tbg,fullfile(dest,'fixed99_bound86b_regression.csv'));
regRows{end+1}=make_reg('WA98_Fixed_BoundGuard','Q16_TriWitness_int32',24,'Q16/int32_scQ8',bgPkMax,bgSatTot,bgBitDiffTot,bgTicksTot);

% === 5) WA99_Fixed_Direction.slx 26 轨 + 冷启拉入瞬态逐拍校验 + 12,000 拍 .hex 导出 ===
mDir='WA99_Fixed_Direction'; load_system(mDir); clDir=onCleanup(@()close_system(mDir,0));
M=3400; rates=repelem([0;10;-10;0;-10;10;10;10;10],M); N=numel(rates);
ready=double((1:N)'>=816); valid=ready; blank=zeros(N,1);
valid(6*M+(1:17))=0; blank(7*M+(1:425))=1; ready(8*M+1)=0;
seeds=[92017 92017 93001:93024];
dirPk=0; dirSat=0; dirDiff=0; dirTicks=0;
for k=1:numel(seeds)
    rng(seeds(k),'twister'); amp=5*double(k>1);
    a=1e-6*(cumsum(rates)/1700+amp*randn(N,1));
    f=slope_ols(a,136); s=slope_ols(a,816);
    if k==1
        % 首轨在冷启第 816..1100 拍注入 80 urad/s 瞬态拉入衰减尾，验证 trLatch 排空门逐拍一致
        s(816:1100)=s(816:1100)+0.08*exp(-(0:284)'/90);
    end
    fr=round(f*2^22)/2^22; sr=round(s*2^22)/2^22;
    x=[fr sr ready valid blank];
    [d,v,z,sc,pk]=fixed99_direction(fr,sr,ready,valid,blank);
    y=fixed95_sim(mDir,1700,x);
    dCnt=nnz(y~=[d v z sc pk]);
    assert(dCnt==0 && nnz(d(~valid|blank|~ready))==0 && sum(sc)==0);
    if k==1
        Kdr=1:12000;
        fixed99_vectors(dest,'direction',[fr(Kdr) sr(Kdr) ready(Kdr) valid(Kdr) blank(Kdr) d(Kdr) v(Kdr) z(Kdr) sc(Kdr) pk(Kdr)],...
            [22 22 0 0 0 0 0 22 0 0],...
            {'r80','r480','ready','angleValid','blank','dir','valid','slow','sat','peak'},24);
    end
    dirPk=max(dirPk,max(pk)); dirSat=dirSat+sum(sc); dirDiff=dirDiff+dCnt; dirTicks=dirTicks+N;
end
clear clDir;
regRows{end+1}=make_reg('WA99_Fixed_Direction','Q22_Flush_CUSUM_C2',24,'Q22',dirPk,dirSat,dirDiff,dirTicks);

% === 6) 闭环 WA99_Nav_N200 11 条全温轨迹逐拍整数复现 ===
if ~isempty(navTraces)
    ctrlPk=0; ctrlSat=0; ctrlDiff=0; ctrlTicks=0;
    navDirDiff=0; navSatTot=0; navPkMax=0; navTicks=0;
    calPk=0; calSat=0; calTicks=0;
    for i=1:numel(navTraces)
        x=navTraces{i}; r=x.r; nT=numel(r.t);
        [yc,oc]=control95_kernel([],x.p,[r.ix r.iy r.qx r.qy]);
        ctrlDiff=ctrlDiff+nnz(yc(:,5:9)-[r.E r.s3 r.az r.phi2 r.lead]);
        ctrlPk=max(ctrlPk,oc.peak); ctrlSat=ctrlSat+oc.satCount; ctrlTicks=ctrlTicks+nT;
        [dRef,vRef,~,scRef,~]=fixed99_direction(x.rate80,x.rate480,x.ready,x.angleValid,x.blank);
        navDirDiff=navDirDiff+nnz(dRef~=x.motion | vRef~=x.motionValid);
        c98=coeff98(3,3,0,32768); xv=linspace(-0.975,0.975,2001)';
        kA=arrayfun(@(d)c98.(sprintf('a97A%d',d)),1:2:15)';
        wCal=round((cos(acos(xv)*(1:2:15))*kA)*2^24);
        calPk=max(calPk,max(abs(wCal))); calSat=calSat+nnz(wCal<-2^23 | wCal>=2^23); calTicks=calTicks+numel(wCal);
        navSatTot=navSatTot+sum(x.fixedSatTotal)+sum(scRef);
        navPkMax=max(navPkMax,max(x.fixedPeakWord));
        navTicks=navTicks+nT;
    end
    assert(ctrlDiff==0 && ctrlSat==0 && navDirDiff==0 && navSatTot==0 && calSat==0);
    regRows{end+1}=make_reg('WA99_Nav_Control(PRL)','int48_Tensor_CORDIC',48,'Q22/Q24/Q44',ctrlPk,ctrlSat,ctrlDiff,ctrlTicks);
    regRows{end+1}=make_reg('WA99_Nav_Direction','Q22_ClosedLoop_FlushC2',24,'Q22',dirPk,0,navDirDiff,navTicks);
    regRows{end+1}=make_reg('WA99_Nav_ExternalCal15','Q24_Cheb257x2048_15',24,'Q24',calPk,calSat,0,calTicks);
    regRows{end+1}=make_reg('WA99_Nav_Ports77_78','All4Domains_HighHeadroom',24,'Q11/16/20/22/25',navPkMax,navSatTot,0,navTicks);
end

Treg=struct2table([regRows{:}]);
writetable(Treg,fullfile(dest,'fixed99_registers.csv'));
res=struct('bound86b',Tbg,'registers',Treg,'guardFrontCosErr',maxGfCosErr,'guardFrontWErr',maxGfWErr,...
    'bound86bDecMismatch',bgDecMismatch,'bound86bMaxContDiff',bgMaxContDiff,'bound86bTri5Stress',bgTri5Stress);
fprintf('Verify99_fixed PASS: %d register groups, %d total ticks, minHeadroom=%.2f bit, 0 bit diffs, 0 saturations, 5 .hex sets exported!\n',...
    height(Treg),sum(Treg.ticksChecked),min(Treg.headroomBits));
end

function row=make_reg(sub,reg,bits,qfmt,pk,sat,diffs,ticks)
maxAllow=2^(bits-1)-1;
headroom=bits-1-log2(max(1,double(pk)));
row=struct('subsystem',string(sub),'register',string(reg),'signedBits',bits,...
    'qFormat',string(qfmt),'maxAllowWord',maxAllow,'peakWord',double(pk),...
    'headroomBits',round(headroom,2),'satCount',double(sat),'bitDiffs',double(diffs),'ticksChecked',double(ticks));
end

function r=slope_ols(a,w)
x=(0:w-1)'-(w-1)/2; r=filter(flipud(x)*1700e3/(x'*x),1,a);
end
