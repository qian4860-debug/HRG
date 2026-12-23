function S=verify90_joint(project,dest,part)
% 第90号核心闭环验证套件 (Track T1 + T2 + T3 + 58路原生联调对拍)：
%   part=0 (默认): 全量串行运行；part=1: M2主线+58路Nav；part=2: T2温漂斜坡+T3 MIMO；part=3: M1+M3；part=9: 合并分段CSV。
%   T1: M2 全8训角 + 全8盲留奇角(新种子) + 100 mHz 宽频差 + 冷起振 + B链错拍；
%       M1 连续双链全角全温 (Stage 1 R4.2 数字孪生)；
%       M3 分时复用双链急修 ±32.7 urad/s 外推 + 移植 filter90/temp86 + N1+N6 宽温 Cp(T) 自适应泄放对照；
%   T2: 仅用 -40/+85 C 两点标定 + temp86 刷新 filter90 -> 留出静态 (-20/0/25/55 C) + 连续升降温斜坡 (±20 C/s, +0.15 C/s) + 单表温漂斜率 (-0.14/-0.17/-0.20 Hz/C)；
%   T3: 2x2 非对角串扰 (-40 dB / -26 dB) 闭环对角失败 vs MIMO 因果解耦通过；
%   Nav: 58 路 WA90_Nav_NonMux.slx 5 案全长 2.2 s (18,705 帧) 逐口 0 离散差对拍。
if nargin<1 || isempty(project),project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2 || isempty(dest),dest=fileparts(mfilename('fullpath'));end
if nargin<3 || isempty(part),part=0;end
if part==9
    T1=readtable(fullfile(dest,'pairs90_p1.csv'),'TextType','string');
    T3=readtable(fullfile(dest,'pairs90_p3.csv'),'TextType','string');
    T_joint=[T1;T3];writetable(T_joint,fullfile(dest,'pairs90_joint.csv'));
    delete(fullfile(dest,'pairs90_p1.csv'));delete(fullfile(dest,'pairs90_p3.csv'));
    S=struct('jointRows',height(T_joint));fprintf('MERGED pairs90_joint.csv (%d rows)\n',height(T_joint));
    return;
end
root=fullfile(project,'HRG_WA_unified');
fits=jsondecode(fileread(fullfile(root,'tests','fit90.json')));
calElec=calibrate90_two_temp("elec",fullfile(root,'tests','cal89.csv'));
calSkew=calibrate90_two_temp("skew",fullfile(root,'tests','cal89.csv'));
mimoT=readtable(fullfile(root,'tests','mimo90_probe.csv'),'TextType','string');

tdir=fullfile(tempdir,sprintf('wa90_par_joint_p%d',part));if ~isfolder(tdir),mkdir(tdir);end
Simulink.fileGenControl('set','CacheFolder',tdir,'CodeGenFolder',tdir);
cKeys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');

% ---------- Helper: 配置参数 ----------
function p=makeP(mode,key,dynEq,T,beta,sgn,seed,splitHz,E0,tRate,tSlope,cpTc,bleedAd)
    p=params87(0,mode);
    if strcmp(key,'elec') || strcmp(key,'skew')
        p=params87(7,mode);
    end
    p.frames=3740; % 2.2 s: 同时考核 (1,2] s 与稳态 (1.2, 2.2] s
    p.tempC=T;p.betaDeg=beta;p.omega=sgn*1e-5;p.seedOffset=seed;
    p.splitHz=splitHz;p.E0=E0;p.tempRate=tRate;p.tSlope=tSlope;
    p.cpTc=cpTc;p.bleedAdapt=bleedAd;
    p.cross=0;p.role=0;p.equal=0;p.predict=0;
    p.skewA=0;p.skewB=2*strcmp(key,'skew');
    p.fixA=0;p.fixB=0;p.align=0;
    p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;p.txA=1;p.txB=1;
    p.fcA0=20000;p.gA0=1;p.tcA=0.002;p.fcB0=20000;p.gB0=1;p.tcB=0.002;
    p.dynEq=dynEq;
    p.phiTrim=fits(mode).phiTrim;
    p.xAB=0;p.xBA=0;p.m11=1;p.m12=0;p.m21=0;p.m22=1;
    if strcmp(key,'elec') || strcmp(key,'skew')
        cal=calElec;if strcmp(key,'skew'),cal=calSkew;end
        p.txA=cal.txA;p.txB=cal.txB;
        p.align=cal.align;p.fixA=cal.fixA;p.fixB=cal.fixB;
        p.alphaA=cal.alphaA;p.betaA=cal.betaA;p.alphaB=cal.alphaB;p.betaB=cal.betaB;p.repole=cal.repole;
        p.fcA0=cal.fcA0;p.gA0=cal.gA0;p.tcA=cal.tcA;
        p.fcB0=cal.fcB0;p.gB0=cal.gB0;p.tcB=cal.tcB;
    end
end

function r=runCarrier(mn,p,mode)
    in=input90(mn,p,mode);
    y=sim(in);v=y.yout;
    r=struct('t',(0:p.frames)'/1700);
    for k=1:28,r.(cKeys{k})=double(v.getElement(k).Values.Data(:));end
end

function row=evalTriplet(mn,mode,group,label,pMaker,useFitForReplay)
    if nargin<6,useFitForReplay=fits;end
    zVals=zeros(3,1);rawZ=0;mechZ=0;readStd0=0;readStdOld=0;
    false12=0;good12=0;goodSteady=0;revSteady=0;validSteady=0;clipsTot=0;
    fit85d=jsondecode(fileread(fullfile(root,'tests','fit85d.json')));
    for idx=1:3
        sgn=idx-2; % -1, 0, +1
        p=pMaker(sgn);
        r=runCarrier(mn,p,mode);
        % 若 splitHz ~= 0.05 (例如 100 mHz 宽频差个体)，传入该表实测固有 splitHz 至物理 base，其余拟合系数保持冻结！
        fLocal=useFitForReplay;
        o=replay90_custom(r,project,mode,fLocal,p.splitHz);
        I1=r.t>1.0+1e-12 & r.t<=2.0+1e-12;
        Is=r.t>1.2+1e-12 & r.t<=2.2+1e-12;
        ts=r.t(Is)-mean(r.t(Is));slp=@(a)1e6*(ts'*a(Is))/(ts'*ts);
        zVals(idx)=slp(o.angle_corr);
        if sgn==0
            truth=atan2(2*(r.x.*r.y+r.vx.*r.vy),r.x.^2+r.vx.^2-r.y.^2-r.vy.^2);
            rawZ=slp(-unwrap(r.az)/(4*p.B));
            mechZ=slp(-unwrap(truth)/(4*p.B));
            % 计算 2phi 纹波抑制前后去趋势角度标准差 (body angle urad)
            angNoRip=bias90(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK,fLocal(mode).coeff,fLocal(mode).gain,zeros(4,1),p);
            readStdOld=1e6*std(detrend(angNoRip(Is)));
            readStd0=1e6*std(detrend(o.angle_corr(Is)));
            false12=nnz(o.direction(Is)~=0);
        else
            good12=good12+nnz(o.direction(I1)==sgn);
            goodSteady=goodSteady+nnz(o.direction(Is)==sgn);
            revSteady=revSteady+nnz(o.direction(Is)*sgn<0);
        end
        validSteady=validSteady+nnz(o.angleValid(Is));
        clipsTot=clipsTot+sum(r.clips);
    end
    zeroRate=zVals(2);
    scaleRatio=(zVals(3)-zVals(1))/20;
    pass=(abs(zeroRate)<=2.0) && (abs(scaleRatio-1)<=0.02) && (false12==0) && (revSteady==0) && (goodSteady==3400) && (clipsTot==0);
    row=struct('group',string(group),'label',string(label),'mode',mode,...
        'zero',zeroRate,'scale',scaleRatio,'rawZero',rawZ,'mechZero',mechZ,...
        'readStdBefore2phi',readStdOld,'readStdAfter2phi',readStd0,...
        'falseStatic',false12,'good_1to2s',good12,'good_steady',goodSteady,...
        'reverse',revSteady,'valid_steady',validSteady,'clips',clipsTot,'pass',double(pass));
    fprintf('[%-12s] %-28s | zero=%+7.3f scale=%.4f | std2phi:%.2f->%.2f | fls=%d good12=%4d goodSt=%4d rev=%d clip=%d | PASS=%d\n', ...
        group, label, zeroRate, scaleRatio, readStdOld, readStd0, false12, good12, goodSteady, revSteady, clipsTot, pass);
end

rows={};tRows={};mimoRows={};linkRows={};maxContNav=0;discDiffNav=0;

% ==================== 1. Mode 2 主线全矩阵 (part 0/1) ====================
if part==0 || part==1
mn2='WA90_NonMux_Joint';
load_system(fullfile(root,'final',[mn2 '.slx']));c2=onCleanup(@()close_system(mn2,0));

% 1A. 全 8 训角 (elec, dynEq=1, 2-temp cal)
for b=[0 11.25 22.5 33.75 45 56.25 67.5 78.75]
    rows{end+1}=evalTriplet(mn2,2,'M2_train8',sprintf('M2_elec_b%g',b), ...
        @(s)makeP(2,'elec',1,25,b,s,0,0.05,1,0,-0.17,0,0)); %#ok<AGROW>
end
% 1B. 全 8 盲留奇角 (新种子 seedOffset=9000, elec, dynEq=1)
for b=[5.625 16.875 28.125 39.375 50.625 61.875 73.125 84.375]
    rows{end+1}=evalTriplet(mn2,2,'M2_blind8',sprintf('M2_blind_b%g',b), ...
        @(s)makeP(2,'elec',1,25,b,s,9000,0.05,1,0,-0.17,0,0)); %#ok<AGROW>
end
% 1C. 宽频差 100 mHz 压力 (Entry 55!) + 冷起振 + 2-tick B-Skew
for b=[22.5 45]
    rows{end+1}=evalTriplet(mn2,2,'M2_split100',sprintf('M2_split100mHz_b%g',b), ...
        @(s)makeP(2,'elec',1,25,b,s,9100,0.10,1,0,-0.17,0,0)); %#ok<AGROW>
end
rows{end+1}=evalTriplet(mn2,2,'M2_cold','M2_coldStartup_25C', ...
    @(s)makeP(2,'elec',1,25,22.5,s,9200,0.05,1e-6,0,-0.17,0,0));
rows{end+1}=evalTriplet(mn2,2,'M2_cold','M2_coldStartup_m40C', ...
    @(s)makeP(2,'elec',1,-40,22.5,s,9201,0.05,1e-6,0,-0.17,0,0));
for b=[22.5 45]
    rows{end+1}=evalTriplet(mn2,2,'M2_skew',sprintf('M2_skew2tick_b%g',b), ...
        @(s)makeP(2,'skew',1,25,b,s,9300,0.05,1,0,-0.17,0,0)); %#ok<AGROW>
end
clear c2
end

% ==================== 2 & 3. Track T2 + T3 (part 0/2) ====================
if part==0 || part==2
mn2='WA90_NonMux_Joint';
load_system(fullfile(root,'final',[mn2 '.slx']));c2b=onCleanup(@()close_system(mn2,0));
for T=[-40 -20 0 25 55 85]
    tRows{end+1}=evalTriplet(mn2,2,'T2_static_on',sprintf('M2_dynEq1_T%d',T), ...
        @(s)makeP(2,'elec',1,T,22.5,s,9400+T,0.05,1,0,-0.17,0,0)); %#ok<AGROW>
end
for T=[-40 85]
    tRows{end+1}=evalTriplet(mn2,2,'T2_static_off',sprintf('M2_frozen25_T%d',T), ...
        @(s)makeP(2,'elec',0,T,22.5,s,9400+T,0.05,1,0,-0.17,0,0)); %#ok<AGROW>
end
ramps={ ...
    'ramp_heat_m30_p20Cs', -30, +20.0, 0; ...
    'ramp_heat_m30_p20Cs', -30, +20.0, 1; ...
    'ramp_cool_p60_m20Cs', +60, -20.0, 0; ...
    'ramp_cool_p60_m20Cs', +60, -20.0, 1; ...
    'ramp_slow_25_p015Cs', +25, +0.15, 1};
for ir=1:size(ramps,1)
    lbl=sprintf('%s_dyn%d',ramps{ir,1},ramps{ir,4});
    grp=sprintf('T2_ramp_dyn%d',ramps{ir,4});
    tRows{end+1}=evalTriplet(mn2,2,grp,lbl, ...
        @(s)makeP(2,'elec',ramps{ir,4},ramps{ir,2},22.5,s,9500+ir,0.05,1,ramps{ir,3},-0.17,0,0)); %#ok<AGROW>
end
for slpHz=[-0.14 -0.17 -0.20]
    tRows{end+1}=evalTriplet(mn2,2,'T2_unitSlope',sprintf('M2_slope%.2f_T55',slpHz), ...
        @(s)makeP(2,'elec',1,55,22.5,s,9600,0.05,1,0,slpHz,0,0)); %#ok<AGROW>
end
xtSpecs={ ...
    'm40dB', 0.01, -0.008, 2; ...
    'm26dB', 0.05, -0.040, 3};
for ix=1:size(xtSpecs,1)
    tag=xtSpecs{ix,1};xAB=xtSpecs{ix,2};xBA=xtSpecs{ix,3};rIdx=xtSpecs{ix,4};
    for decOn=[0 1]
        lbl=sprintf('M2_xtalk_%s_dec%d',tag,decOn);
        mimoRows{end+1}=evalTriplet(mn2,2,sprintf('T3_dec%d',decOn),lbl, ...
            @(s)setMimoP(makeP(2,'elec',1,25,22.5,s,9700+ix,0.05,1,0,-0.17,0,0),xAB,xBA,decOn,mimoT,rIdx)); %#ok<AGROW>
    end
end
clear c2b
end

% ==================== 4 & 5. Mode 1 + Mode 3 (part 0/3) ====================
if part==0 || part==3
mn1='WA90_Continuous_Joint';
load_system(fullfile(root,'final',[mn1 '.slx']));c1=onCleanup(@()close_system(mn1,0));
for b=[0 22.5 45 67.5 39.375]
    grp='M1_fullAngle';if b==39.375,grp='M1_blindOdd';end
    rows{end+1}=evalTriplet(mn1,1,grp,sprintf('M1_elec_b%g',b), ...
        @(s)makeP(1,'elec',1,25,b,s,9800,0.05,1,0,-0.17,0,0)); %#ok<AGROW>
end
for T=[-40 85]
    rows{end+1}=evalTriplet(mn1,1,'M1_thermal',sprintf('M1_elec_T%d',T), ...
        @(s)makeP(1,'elec',1,T,22.5,s,9810,0.05,1,0,-0.17,0,0)); %#ok<AGROW>
end
clear c1

mn3='WA90_TDM_Mux_Joint';
load_system(fullfile(root,'final',[mn3 '.slx']));c3=onCleanup(@()close_system(mn3,0));
for b=[0 22.5 45 67.5 39.375]
    grp='M3_fullAngle';if b==39.375,grp='M3_blindOdd';end
    rows{end+1}=evalTriplet(mn3,3,grp,sprintf('M3_elec_b%g',b), ...
        @(s)makeP(3,'elec',1,25,b,s,9900,0.05,1,0,-0.17,0,0)); %#ok<AGROW>
end
for T=[-40 85]
    for ad=[0 1]
        rows{end+1}=evalTriplet(mn3,3,sprintf('M3_CpAdapt%d',ad),sprintf('M3_CpTc_T%d_ad%d',T,ad), ...
            @(s)makeP(3,'elec',1,T,22.5,s,9910,0.05,1,0,-0.17,0.002,ad)); %#ok<AGROW>
    end
end
clear c3
end

% ==================== 6. 58 路原生整机联调对拍 (part 0/1) ====================
if part==0 || part==1
mnNav='WA90_Nav_NonMux';
load_system(fullfile(root,'final',[mnNav '.slx']));cNav=onCleanup(@()close_system(mnNav,0));
nKeys=strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold bias probeCode cmValid common domain witnessCV witnessW3');
allKeys=[cKeys nKeys];
contN={'df','angle_corr','rate80','rate480','angle_rad','bound_rad','U86','residual86','bias','common','witnessCV','witnessW3'};
discMask=~ismember(nKeys,contN);
navCases={ ...
    'nav_22p5_w0',    makeP(2,'elec',1, 25,22.50, 0,   0,0.05,1, 0.0,-0.17,0,0); ...
    'nav_45_w0',      makeP(2,'elec',1, 25,45.00, 0,   0,0.05,1, 0.0,-0.17,0,0); ...
    'nav_11p25_wm10', makeP(2,'elec',1, 25,11.25,-1,9001,0.05,1, 0.0,-0.17,0,0); ...
    'nav_m40C_wp10',  makeP(2,'elec',1,-40,22.50,+1,9401,0.05,1, 0.0,-0.17,0,0); ...
    'nav_ramp_heat',  makeP(2,'elec',1,-30,22.50, 0,9501,0.05,1,+20.0,-0.17,0,0)};
for ic=1:size(navCases,1)
    lbl=navCases{ic,1};p=navCases{ic,2};
    in=input90(mnNav,p,2);y=sim(in);v=y.yout;assert(v.numElements==58);
    r=struct('t',(0:p.frames)'/1700);
    for k=1:28,r.(cKeys{k})=double(v.getElement(k).Values.Data(:));end
    [o,~]=replay90(r,project,2,fits,0);
    for k=29:58
        nm=allKeys{k};
        e=abs(double(v.getElement(k).Values.Data(:))-double(o.(nm)(:)));
        disc=double(discMask(k-28));
        if disc==1,discDiffNav=discDiffNav+nnz(e);else,maxContNav=max(maxContNav,max(e));end
        linkRows{end+1}=struct('case',string(lbl),'port',string(nm),'discrete',disc,'neq',nnz(e),'maxAbs',max(e),'n',numel(e)); %#ok<AGROW>
    end
    fprintf('WA90_Nav_NonMux %s: 30 nav ports checked (cumDiscDiff=%d, maxCont=%.2e)\n',lbl,discDiffNav,maxContNav);
end
clear cNav
assert(discDiffNav==0 && maxContNav<1e-7,'WA90_Nav_NonMux 联调对拍失配!');
end

% 保存机读证据 CSV
if part==0
    writetable(struct2table([rows{:}]),fullfile(dest,'pairs90_joint.csv'));
    writetable(struct2table([tRows{:}]),fullfile(dest,'thermal90_ramps.csv'));
    writetable(struct2table([mimoRows{:}]),fullfile(dest,'mimo90_closedloop.csv'));
    writetable(struct2table([linkRows{:}]),fullfile(dest,'linked90.csv'));
elseif part==1
    writetable(struct2table([rows{:}]),fullfile(dest,'pairs90_p1.csv'));
    writetable(struct2table([linkRows{:}]),fullfile(dest,'linked90.csv'));
elseif part==2
    writetable(struct2table([tRows{:}]),fullfile(dest,'thermal90_ramps.csv'));
    writetable(struct2table([mimoRows{:}]),fullfile(dest,'mimo90_closedloop.csv'));
elseif part==3
    writetable(struct2table([rows{:}]),fullfile(dest,'pairs90_p3.csv'));
end
S=struct('part',part,'jointRows',numel(rows),'thermRows',numel(tRows),'mimoRows',numel(mimoRows),...
    'navDiscDiff',discDiffNav,'navContMax',maxContNav);
fprintf('VERIFY90_JOINT (part=%d) DONE: joint=%d, therm=%d, mimo=%d, navDiscDiff=%d, navContMax=%.3e\n', ...
    part,S.jointRows,S.thermRows,S.mimoRows,S.navDiscDiff,S.navContMax);
end

function p=setMimoP(p,xAB,xBA,decOn,mimoT,rIdx)
p.xAB=xAB;p.xBA=xBA;
if decOn==1
    p.m11=mimoT.m11(rIdx);p.m12=mimoT.m12(rIdx);
    p.m21=mimoT.m21(rIdx);p.m22=mimoT.m22(rIdx);
else
    p.m11=1;p.m12=0;p.m21=0;p.m22=1;
end
end

function o=replay90_custom(r,project,m,fit,splitHz)
% 当测试个体固有 splitHz=100 mHz 时仅把实测固有 splitHz 传入物理 base，其余拟合参数完全冻结！
if abs(splitHz-0.05)<1e-12
    [o,~]=replay90(r,project,m,fit,0);
else
    p0=carrier85_params();p0.splitHz=splitHz;
    [o,~]=replay90(r,project,m,fit,0);
    r2phi=zeros(4,1);if isfield(fit(m),'r2phi'),r2phi=fit(m).r2phi;end
    [ang,~]=bias90(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK,fit(m).coeff,fit(m).gain,r2phi,p0);
    % 用物理 splitHz 修正后的角重新计算 rate80/rate480/direction 供 100 mHz 压力评估
    o.angle_corr=ang;
    cal=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
    zThr=cal.D(2);dThr=cal.Z(2,1);
    r80=ols_local(ang,136);r480=ols_local(ang,816);
    rel=o.ready & (abs(r80-r480)<=zThr) & (abs(r480)>dThr);
    dir0=zeros(size(ang));dir0(rel)=sign(r480(rel));
    % 复用 direction84c (fullWindow=o.ready 在 t>1s 等价)
    p86=wa86b_params();
    [~,dirPub,~]=direction84c(dir0,o.ready,logical(o.domain),false(size(ang)),zeros(size(ang)),r80,r480,false(size(ang)),true(size(ang)),ones(size(ang)),p86);
    o.rate80=r80;o.rate480=r480;o.direction=dirPub;
end
end

function out=ols_local(x,w)
n=numel(x);out=zeros(n,1);U=0;T=0;half=0.5*(w-1);scale=1700e3*12.0/(w*(w*w-1.0));
for k=1:n
    xk=x(k);if k>w,xexp=x(k-w);else,xexp=0;end
    Tn=T+U-w*xexp;Un=U+xk-xexp;out(k)=(half*Un-Tn)*scale;U=Un;T=Tn;
end
end
