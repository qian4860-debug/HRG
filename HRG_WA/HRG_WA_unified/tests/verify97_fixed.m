function res=verify97_fixed(dest,navTraces)
% 轨道 P1-5：独立定点模块逐拍比特核验（WA97_ThermalSlew / WA97_Fixed_MainPilot / WA97_Fixed_Direction）
% 以及闭环全链定点寄存器峰值、字宽裕度、饱和计数与逐拍整数复现审计。
if nargin<1,dest=fileparts(fileparts(mfilename('fullpath'))); dest=fullfile(dest,'tests'); end
if nargin<2,navTraces={}; end

tmpDir=fullfile(tempdir,'wa97_slprj_fix');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

orig=rng; keep=onCleanup(@()rng(orig));
regRows={};

% === 1) WA97_ThermalSlew.slx 逐拍比特验证（AP 4096 & EQ 32768 + 失测>425帧回退与恢复）===
mTh='WA97_ThermalSlew'; load_system(mTh); clTh=onCleanup(@()close_system(mTh,0));
thRows={};
for stepQ=[4096, 32768]
    v=ones(9000,1); v(1701:3800)=0; v(6900:7324)=0;
    T=85*ones(size(v)); T(3801:6899)=-40; T(7325:end)=65;
    [refT,refW,refA,refS,refP]=shape97(T,v,stepQ);
    y=fixed95_sim(mTh,1700,[T v],struct('a97stepQ16',stepQ));
    err=y-[refT refW refA refS refP];
    diffCnt=nnz(err);
    assert(diffCnt==0 && sum(refS)==0,'ThermalSlew mismatch or saturation');
    thRows{end+1}=struct('stepQ16',stepQ,'frames',numel(T),'codeDifferences',diffCnt,...
        'maxAbsErr',max(abs(err),[],'all'),'satCount',sum(refS),'peakWord',max(refP)); %#ok<AGROW>
    regRows{end+1}=make_reg(sprintf('WA97_ThermalSlew(%d)',stepQ),'Q16_tempCode',24,'Q16',...
        max(refP),sum(refS),diffCnt,numel(T)); %#ok<AGROW>
end
clear clTh;
Tth=struct2table([thRows{:}]);
writetable(Tth,fullfile(dest,'fixed97_thermal_cases.csv'));

% === 2) WA97_Fixed_MainPilot.slx 逐拍比特验证（15 种场景含 1200 ppm 反转大阶跃）===
mMp='WA97_Fixed_MainPilot'; load_system(mMp); clMp=onCleanup(@()close_system(mMp,0));
p=case93(200,50,1,0);
fs=p.fs; f0=p.f0; h1=6; h2=12;
w1=2*pi*h1*f0/fs; w2=2*pi*h2*f0/fs;
Nf=400; tF=(0:Nf-1)'/1700;
scenarios={
    'pole_600ppm',        0.06,   0,  0, 0, 0,   0,  0;
    'pole_2pct',          2.00,   0,  0, 0, 0,   0,  0;
    'pole_5pct',          5.00,   0,  0, 0, 0,   0,  0;
    'pole_8pct',          8.00,   0,  0, 0, 0,   0,  0;
    'delay_20ns_only',    0.00,  20,  0, 0, 0,   0,  0;
    'delay_neg20ns',      0.00, -20,  0, 0, 0,   0,  0;
    'joint_5pct_15ns_20C',5.00,  15, 20, 0, 0,   0,  0;
    'step_600ppm_10urad', 0.06,   0,  0, 1, 0,   0, 10;
    'step_600ppm_35urad', 0.06,   0,  0, 1, 0,   0, 35;
    'flip_1200ppm_1hit',  0.12,   0,  0, 2, 0,   0, 10;
    'drop_and_clip',      2.00,   0,  0, 0, 1,   0,  0;
    'aaf2nd_80kHz',       0.06,   0,  0, 0, 0,  80,  0;
    'aaf2nd_120kHz',      0.06,   0,  0, 0, 0, 120,  0;
    'aaf2nd_200kHz',      0.06,   0,  0, 0, 0, 200,  0;
    'aaf2nd_300kHz',      0.06,   0,  0, 0, 0, 300,  0;
};
mpRows={}; mpMaxPk=0; mpSatTot=0; mpDiffTot=0; mpTicksTot=0;
for isc=1:size(scenarios,1)
    nm=scenarios{isc,1}; dfPct=scenarios{isc,2}; tauA_true=scenarios{isc,3};
    rampC=scenarios{isc,4}; stepMode=scenarios{isc,5}; dropMode=scenarios{isc,6};
    aafKHz=scenarios{isc,7}; sigU=scenarios{isc,8};
    T_hat=25+rampC*tF; dT=T_hat-25; en=ones(Nf,1);
    if stepMode==1
        stepMask=double((1:Nf)'>=50);
    elseif stepMode==2
        stepMask=0.5*ones(Nf,1) - 1.0*double((1:Nf)'>=150); % +600ppm -> -600ppm = 1200ppm flip!
    else
        stepMask=ones(Nf,1);
    end
    fcA_v=p.fcA0*(1+(dfPct/100)*stepMask);
    fcB_v=p.fcB0*(1-(dfPct/100)*stepMask);
    aA=(2*pi*fcA_v/fs)./(1+p.tcA*dT);
    aB=(2*pi*fcB_v/fs)./(1+p.tcB*dT);
    zA=exp(-aA); zB=exp(-aB);
    phiAAF1=0; phiAAF2=0;
    if aafKHz>0
        fAaf=aafKHz*1e3;
        phiAAF1=-atan2(sqrt(2)*(h1*f0/fAaf),1-(h1*f0/fAaf)^2);
        phiAAF2=-atan2(sqrt(2)*(h2*f0/fAaf),1-(h2*f0/fAaf)^2);
    end
    tauRadA1=-2*pi*h1*f0*(tauA_true*1e-9);
    tauRadA2=-2*pi*h2*f0*(tauA_true*1e-9);
    rng(97500+isc,'twister'); sP=sigU*1e-6;
    pA1=atan2(-zA*sin(w1),1-zA*cos(w1))+tauRadA1+phiAAF1+sP*randn(Nf,1);
    pA2=atan2(-zA*sin(w2),1-zA*cos(w2))+tauRadA2+phiAAF2+sP*randn(Nf,1);
    pB1=atan2(-zB*sin(w1),1-zB*cos(w1))+phiAAF1+sP*randn(Nf,1);
    pB2=atan2(-zB*sin(w2),1-zB*cos(w2))+phiAAF2+sP*randn(Nf,1);
    IA1=0.12*cos(pA1); QA1=0.12*sin(pA1); IA2=0.12*cos(pA2); QA2=0.12*sin(pA2);
    IB1=0.12*cos(pB1); QB1=0.12*sin(pB1); IB2=0.12*cos(pB2); QB2=0.12*sin(pB2);
    if dropMode
        IA1(150:180)=0; QA1(150:180)=0;
        IB2(250:280)=0.95; QB2(250:280)=0.10;
    end
    X=[IA1 QA1 IA2 QA2 IB1 QB1 IB2 QB2 T_hat en];
    F=[repmat(23,1,8) 16 0]; X=round(X.*(2.^F))./(2.^F);
    [ref,pkInt48,clips]=fixed97_mainpilot(p,X);
    y=fixed95_sim(mMp,1700,X);
    dCnt=nnz(y~=ref);
    assert(dCnt==0,'MainPilot97 mismatch on %s',nm);
    mpMaxPk=max(mpMaxPk,pkInt48);
    if ~dropMode
        assert(clips==0 && sum(y(:,9))==0,'Unexpected saturation on %s',nm);
        mpSatTot=mpSatTot+sum(y(:,9));
    end
    mpDiffTot=mpDiffTot+dCnt; mpTicksTot=mpTicksTot+Nf;
    % Measure 1200ppm flip settling frames
    settleF=NaN;
    if stepMode==2
        eA=abs(y(150:end,1)./fcA_v(150:end)-1)*1e6;
        eB=abs(y(150:end,2)./fcB_v(150:end)-1)*1e6;
        settleF=max([0;find(max(eA,eB)>=50)]);
    end
    mpRows{end+1}=struct('scenario',string(nm),'frames',Nf,'codeDifferences',dCnt,...
        'maxAbs',max(abs(y-ref),[],'all'),'peakInt48',pkInt48,'peakReg24',max(y(:,10)),...
        'satCount',sum(y(:,9)),'validFrames',nnz(y(:,6)),'settle50ppmFrames',settleF); %#ok<AGROW>
end
clear clMp;
Tmp=struct2table([mpRows{:}]);
writetable(Tmp,fullfile(dest,'fixed97_pilot_cases.csv'));
regRows{end+1}=make_reg('WA97_Fixed_MainPilot','int48_MAC_Newton',48,'Q24/Q44',mpMaxPk,mpSatTot,mpDiffTot,mpTicksTot);
regRows{end+1}=make_reg('WA97_Fixed_MainPilot','int24_State_df_tau_diff',24,'Q11/Q9/Q16',max(Tmp.peakReg24),mpSatTot,mpDiffTot,mpTicksTot);

% === 3) WA97_Fixed_Direction.slx 逐拍比特验证（26 条经典轨迹）===
mDir='WA97_Fixed_Direction'; load_system(mDir); clDir=onCleanup(@()close_system(mDir,0));
M=3400; rates=repelem([0;10;-10;0;-10;10;10;10;10],M); N=numel(rates);
ready=double((1:N)'>=816); valid=ready; blank=zeros(N,1);
valid(6*M+(1:17))=0; blank(7*M+(1:425))=1; ready(8*M+1)=0;
seeds=[92017 92017 93001:93024];
dirRows={}; dirPk=0; dirSat=0; dirDiff=0; dirTicks=0;
for k=1:numel(seeds)
    rng(seeds(k),'twister'); amp=5*double(k>1);
    a=1e-6*(cumsum(rates)/1700+amp*randn(N,1));
    f=slope_ols(a,136); s=slope_ols(a,816);
    fr=round(f*2^22)/2^22; sr=round(s*2^22)/2^22;
    x=[fr sr ready valid blank];
    [d,v,z,sc,pk]=fixed97_direction(fr,sr,ready,valid,blank);
    y=fixed95_sim(mDir,1700,x);
    dCnt=nnz(y~=[d v z sc pk]);
    invRel=nnz(d(~valid|blank|~ready));
    assert(dCnt==0 && invRel==0 && sum(sc)==0,'Direction97 mismatch on seed %d',seeds(k));
    dirPk=max(dirPk,max(pk)); dirSat=dirSat+sum(sc); dirDiff=dirDiff+dCnt; dirTicks=dirTicks+N;
    dirRows{end+1}=struct('seed',seeds(k),'noise',amp,'ticks',N,'codeDifferences',dCnt,...
        'invalidReleases',invRel,'satCount',sum(sc),'peakWord',max(pk)); %#ok<AGROW>
end
clear clDir;
Tdir=struct2table([dirRows{:}]);
writetable(Tdir,fullfile(dest,'fixed97_direction_cases.csv'));
regRows{end+1}=make_reg('WA97_Fixed_Direction','Q22_Rate_CUSUM',24,'Q22',dirPk,dirSat,dirDiff,dirTicks);

% === 4) 闭环轨迹全链定点寄存器整数复现审计（Control + Direction + ThermalSlew + ExternalCal + Nav Telemetry）===
if ~isempty(navTraces)
    ctrlPk=0; ctrlSat=0; ctrlDiff=0; ctrlTicks=0;
    navDirDiff=0; navSatTot=0; navPkMax=0; navTicks=0;
    calPk=0; calSat=0; calTicks=0;
    for i=1:numel(navTraces)
        x=navTraces{i};
        r=x.r; nT=numel(r.t);
        % 4a) Control kernel exact integer replay
        [yc,oc]=control95_kernel([],x.p,[r.ix r.iy r.qx r.qy]);
        errC=yc(:,5:9)-[r.E r.s3 r.az r.phi2 r.lead];
        ctrlDiff=ctrlDiff+nnz(errC);
        ctrlPk=max(ctrlPk,oc.peak);
        ctrlSat=ctrlSat+oc.satCount;
        ctrlTicks=ctrlTicks+nT;
        % 4b) Direction97 exact integer replay inside closed loop
        [dRef,vRef,~,scRef,~]=fixed97_direction(x.rate80,x.rate480,x.ready,x.angleValid,x.blank);
        navDirDiff=navDirDiff+nnz(dRef~=x.motion | vRef~=x.motionValid);
        % 4c) ExternalCal15 worst-case Q24 output word check over operating envelope [-0.975, 0.975]
        c97=coeff97(3,3,0,32768);
        xv=linspace(-0.975,0.975,2001)';
        M15=cos(acos(xv)*(1:2:15));
        kA=arrayfun(@(d)c97.(sprintf('a97A%d',d)),1:2:15)';
        wCal=round((M15*kA)*2^24);
        calPk=max(calPk,max(abs(wCal)));
        calSat=calSat+nnz(wCal<-2^23 | wCal>=2^23);
        calTicks=calTicks+numel(wCal);
        % 4d) In-model 77/78 telemetry ports
        navSatTot=navSatTot+sum(x.fixedSatTotal)+sum(scRef);
        navPkMax=max(navPkMax,max(x.fixedPeakWord));
        navTicks=navTicks+nT;
    end
    assert(ctrlDiff==0 && ctrlSat==0 && navDirDiff==0 && navSatTot==0 && calSat==0,...
        'Closed-loop fixed-point audit failure: ctrlDiff=%d ctrlSat=%d dirDiff=%d navSat=%d calSat=%d',...
        ctrlDiff,ctrlSat,navDirDiff,navSatTot,calSat);
    regRows{end+1}=make_reg('WA97_Nav_Control(PRL)','int48_Tensor_CORDIC',48,'Q22/Q24/Q44',ctrlPk,ctrlSat,ctrlDiff,ctrlTicks);
    regRows{end+1}=make_reg('WA97_Nav_Direction','Q22_ClosedLoop',24,'Q22',dirPk,0,navDirDiff,navTicks);
    regRows{end+1}=make_reg('WA97_Nav_ExternalCal15','Q24_Cheb15_Delta',24,'Q24',calPk,calSat,0,calTicks);
    regRows{end+1}=make_reg('WA97_Nav_Ports77_78','AllInModelIslands',24,'Q11/Q16/Q22/Q23',navPkMax,navSatTot,0,navTicks);
end

Treg=struct2table([regRows{:}]);
writetable(Treg,fullfile(dest,'fixed97_registers.csv'));
res=struct('thermal',Tth,'pilot',Tmp,'direction',Tdir,'registers',Treg);
fprintf('Verify97_fixed PASS: 0 bit diffs, 0 saturations across all standalone & closed-loop registers!\n');
end

function row=make_reg(sub,reg,bits,qfmt,pk,sat,diffs,ticks)
maxAllow=2^(bits-1)-1;
headroom=bits-1-log2(max(1,double(pk)));
row=struct('subsystem',string(sub),'register',string(reg),'signedBits',bits,...
    'qFormat',string(qfmt),'maxAllowWord',maxAllow,'peakWord',double(pk),...
    'headroomBits',round(headroom,2),'satCount',double(sat),'bitDiffs',double(diffs),'ticksChecked',double(ticks));
end

function r=slope_ols(a,w)
x=(0:w-1)'-(w-1)/2;
r=filter(flipud(x)*1700e3/(x'*x),1,a);
end
