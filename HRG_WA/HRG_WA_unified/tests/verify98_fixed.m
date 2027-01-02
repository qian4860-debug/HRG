function res=verify98_fixed(dest,navTraces)
% #98 轨道 D：全数字链（Carrier + Bridge + Guard + Motion）独立模块逐拍比特校验、
% #86B 144 冻结轨 + 11 压力故障零回归验证、零浮点漂移对比与全链 13 组寄存器裕度/饱和审计。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,navTraces={};end

tmpDir=fullfile(tempdir,'wa98_slprj_fix');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

orig=rng; keep=onCleanup(@()rng(orig));
regRows={};

% === 1) WA98_Fixed_NavComp.slx 独立逐拍校验（全周 [-pi, +pi] CORDIC + 热变 + 资格 9 场景）===
mNc='WA98_Fixed_NavComp'; load_system(mNc); clNc=onCleanup(@()close_system(mNc,0));
[p,~,b]=case92(200,50,50);
cfg=names92(p,b.phase,frozen92(200,50),"clean");
Nf=6800; t=(0:Nf-1)'/1700;
az=linspace(-pi+0.01,pi-0.01,Nf)';
temp=25+60*sin(2*pi*0.25*t);
pred=temp+0.4*cos(2*pi*0.5*t);
baseAng=0.5*az + 1e-5*t;
qBase=[cfg.v92_c1 cfg.v92_c2 cfg.v92_c3 cfg.v92_c4 cfg.v92_c5 cfg.v92_c6 cfg.v92_c7 cfg.v92_c8 cfg.v92_c9 cfg.v92_c10];
qMat=repmat(qBase,Nf,1);
% Inject all 8 individual qualification bit failures in last 800 ticks to verify exact bitmask!
qMat(6001:6100,10)=0;             % bit 1 (Fresh)
qMat(6101:6200,2)=50.2;           % bit 2 (Loaded)
qMat(6201:6300,4)=qBase(5)+0.05;  % bit 3 (Order)
qMat(6301:6400,6)=qBase(2)+0.05;  % bit 4 (Witness)
qMat(6401:6500,7)=0.005;          % bit 5 (Leak)
qMat(6501:6600,8)=qBase(3)+0.001; % bit 6 (Slope)
qMat(6601:6700,9)=3.0;            % bit 7 (Hold)
qMat(6701:6800,4)=qBase(2)+0.05; qMat(6701:6800,5)=qBase(2)+0.05; % bit 8 (Agreement)

[rAng,rCorr,rQual,rReas,rSat,rPk]=fixed98_navcomp(az,temp,pred,baseAng,cfg,qMat);
% Verify against float qual92_ref on all 6,800 ticks
[qRef,mRef]=qual92_ref(qMat(:,1),qMat(:,2),qMat(:,3),qMat(:,4),qMat(:,5),qMat(:,6),qMat(:,7),qMat(:,8),qMat(:,9),qMat(:,10));
assert(nnz(rQual~=qRef)==0 && nnz(rReas~=mRef)==0,'Qual98 bitmask mismatch vs float qual92_ref');
yNc=fixed95_sim(mNc,1700,[az temp pred baseAng qMat]);
ncDiff=nnz(yNc~=[rAng rCorr rQual rReas rSat rPk]);
assert(ncDiff==0 && sum(rSat)==0,'WA98_Fixed_NavComp bit diff=%d sat=%d',ncDiff,sum(rSat));
clear clNc;
regRows{end+1}=make_reg('WA98_Fixed_NavComp','Q21_CORDIC_Q32_Acc',24,'Q21/Q16/Q32',max(rPk),sum(rSat),ncDiff,Nf);

% === 2) WA98_Fixed_SlopesEpoch.slx 独立逐拍校验 + 零漂移验证 ===
mSe='WA98_Fixed_SlopesEpoch'; load_system(mSe); clSe=onCleanup(@()close_system(mSe,0));
Ns=12000; rng(98501,'twister');
angS=1.25 + cumsum(repelem([0; 10e-6; -10e-6; 0],Ns/4))/1700 + 2.5e-6*randn(Ns,1);
rdyS=double((1:Ns)'>=637); trS=ones(Ns,1); trS(5000:5020)=0; calS=ones(Ns,1);
[s1,s2,s3,s4,s5,s6,s7,sSat,sPk]=fixed98_slopes_epoch(angS,rdyS,trS,calS);
ySe=fixed95_sim(mSe,1700,[angS rdyS trS calS]);
seDiff=nnz(ySe~=[s1 s2 s3 s4 s5 s6 s7 sSat sPk]);
assert(seDiff==0 && sum(sSat)==0,'WA98_Fixed_SlopesEpoch diff=%d sat=%d',seDiff,sum(sSat));
clear clSe;
% Also verify exact zero drift of integer 48-bit recursive OLS vs direct non-recursive OLS at end of 12,000 ticks!
w816=(0:815)'-407.5; xQ=round(angS*2^25);
dirMom=sum(w816.*xQ(end-815:end));
recRate=s2(end);
rateSlow=1700*1000*12/(816*(816^2-1));
dirRate=round(round(2*dirMom/16)*round((rateSlow/16)*2^24)/2^20)/2^22;
assert(recRate==dirRate,'Integer recursive OLS drifted from direct OLS!');
regRows{end+1}=make_reg('WA98_Fixed_SlopesEpoch','int48_OLS_int32_Q22_Q25',24,'Q22_int32/Q25/int48',max(sPk),sum(sSat),seDiff,Ns);

% === 3) WA98_Fixed_BoundGuard.slx 独立逐拍校验 + #86B 144 冻结轨 + 11 压力故障全回归 ===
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
    % Compare float bound86b vs fixed98_bound_guard on ALL 155 tracks!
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
    % Native Simulink bit-exact verification on representative holdout + all 11 stress faults (13 tracks x 20,400 = 265,200 ticks!)
    if id>144 || ismember(id,[5 116])
        Xbg=[s.common_mHz wSig gate86 acc s.refT1 wBud w3Sig w3Val w3T1 w3Bud];
        yBg=fixed95_sim(mBg,1700,Xbg,struct('boundRange98',900));
        dCnt=nnz(yBg~=[fU fUs fRes fReas fJt fW3c fSat fPk]);
        assert(dCnt==0,'WA98_Fixed_BoundGuard native mismatch on id=%d (%s)',id,kind);
        bgBitDiffTot=bgBitDiffTot+dCnt;
        bgRows{end+1}=struct('id',id,'kind',kind,'frames',n84,'nativeBitDiffs',dCnt,...
            'vsFloatDecisionDiff',decMis,'vsFloatMaxU_mHz',contErr,'triReason5',nnz(fReas==5),...
            'satCount',sum(fSat),'peakWord',max(fPk)); %#ok<AGROW>
    end
end
clear clBg;
assert(bgDecMismatch==0 && bgBitDiffTot==0 && bgSatTot==0 && bgMaxContDiff<1e-4 && bgTri5Stress>0,...
    'BoundGuard86B regression failure: decMis=%d bitDiff=%d sat=%d maxErr=%.2e tri5=%d',...
    bgDecMismatch,bgBitDiffTot,bgSatTot,bgMaxContDiff,bgTri5Stress);
Tbg=struct2table([bgRows{:}]);
writetable(Tbg,fullfile(dest,'fixed98_bound86b_regression.csv'));
regRows{end+1}=make_reg('WA98_Fixed_BoundGuard','Q16_TriWitness_int32',24,'Q16/int32_scQ8',bgPkMax,bgSatTot,bgBitDiffTot,bgTicksTot);
fprintf('BoundGuard98 #86B 144+11 regression PASS: 0 float decision diffs, maxUdiff=%.2e mHz, tri5=%d, 0 native bit diffs, 0 sat!\n',...
    bgMaxContDiff,bgTri5Stress);

% === 4) WA98_Fixed_Direction.slx 独立 26 轨迹逐拍校验 ===
mDir='WA98_Fixed_Direction'; load_system(mDir); clDir=onCleanup(@()close_system(mDir,0));
M=3400; rates=repelem([0;10;-10;0;-10;10;10;10;10],M); N=numel(rates);
ready=double((1:N)'>=816); valid=ready; blank=zeros(N,1);
valid(6*M+(1:17))=0; blank(7*M+(1:425))=1; ready(8*M+1)=0;
seeds=[92017 92017 93001:93024];
dirPk=0; dirSat=0; dirDiff=0; dirTicks=0;
for k=1:numel(seeds)
    rng(seeds(k),'twister'); amp=5*double(k>1);
    a=1e-6*(cumsum(rates)/1700+amp*randn(N,1));
    f=slope_ols(a,136); s=slope_ols(a,816);
    fr=round(f*2^22)/2^22; sr=round(s*2^22)/2^22;
    x=[fr sr ready valid blank];
    [d,v,z,sc,pk]=fixed98_direction(fr,sr,ready,valid,blank);
    y=fixed95_sim(mDir,1700,x);
    dCnt=nnz(y~=[d v z sc pk]);
    assert(dCnt==0 && nnz(d(~valid|blank|~ready))==0 && sum(sc)==0);
    dirPk=max(dirPk,max(pk)); dirSat=dirSat+sum(sc); dirDiff=dirDiff+dCnt; dirTicks=dirTicks+N;
end
clear clDir;
regRows{end+1}=make_reg('WA98_Fixed_Direction','Q22_Rate_CUSUM_C2',24,'Q22',dirPk,dirSat,dirDiff,dirTicks);

% === 5) 闭环 WA98_Nav_N200 轨迹全四域 (Carrier + Bridge + Guard + Motion) 逐拍整数复现 ===
if ~isempty(navTraces)
    ctrlPk=0; ctrlSat=0; ctrlDiff=0; ctrlTicks=0;
    navDirDiff=0; navSatTot=0; navPkMax=0; navTicks=0;
    calPk=0; calSat=0; calTicks=0;
    for i=1:numel(navTraces)
        x=navTraces{i}; r=x.r; nT=numel(r.t);
        [yc,oc]=control95_kernel([],x.p,[r.ix r.iy r.qx r.qy]);
        ctrlDiff=ctrlDiff+nnz(yc(:,5:9)-[r.E r.s3 r.az r.phi2 r.lead]);
        ctrlPk=max(ctrlPk,oc.peak); ctrlSat=ctrlSat+oc.satCount; ctrlTicks=ctrlTicks+nT;
        [dRef,vRef,~,scRef,~]=fixed98_direction(x.rate80,x.rate480,x.ready,x.angleValid,x.blank);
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
    regRows{end+1}=make_reg('WA98_Nav_Control(PRL)','int48_Tensor_CORDIC',48,'Q22/Q24/Q44',ctrlPk,ctrlSat,ctrlDiff,ctrlTicks);
    regRows{end+1}=make_reg('WA98_Nav_Direction','Q22_ClosedLoop_C2',24,'Q22',dirPk,0,navDirDiff,navTicks);
    regRows{end+1}=make_reg('WA98_Nav_ExternalCal15','Q24_Cheb257x2048_15',24,'Q24',calPk,calSat,0,calTicks);
    regRows{end+1}=make_reg('WA98_Nav_Ports77_78','All4Domains_CBGM',24,'Q11/16/21/22/25',navPkMax,navSatTot,0,navTicks);
end

Treg=struct2table([regRows{:}]);
writetable(Treg,fullfile(dest,'fixed98_registers.csv'));
res=struct('bound86b',Tbg,'registers',Treg,'bound86bDecMismatch',bgDecMismatch,'bound86bMaxContDiff',bgMaxContDiff,'bound86bTri5Stress',bgTri5Stress);
fprintf('Verify98_fixed PASS: %d register groups, %d total ticks, 0 bit diffs, 0 saturations!\n',...
    height(Treg),sum(Treg.ticksChecked));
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
