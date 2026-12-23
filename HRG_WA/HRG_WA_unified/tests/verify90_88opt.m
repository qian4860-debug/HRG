function T=verify90_88opt(project,dest)
% 第90号 Track T5：#88-Opt 真单链 (1 C/V + 1 ADC + 1 AllPass) 零错时自适应闭环综合验证。
% 覆盖三套原生单链模型：
%   1. WA90_88Opt_NonMux  (异端单链: 复时标对齐 Align88 + 合流在线 Nom(temp86) + 双 DAC TX 校准)
%   2. WA90_88Opt_Mux     (同端单链: 同电极驱检复用 + 4 极共用 1 路输出 + Align88 + 在线 Nom + TX 校准)
%   3. WA90_88Opt_SymSlot (硬件中心对称拆槽 X(400)-Y(800)-X(400) + 联合直流 9 列合流投影)
% 量化对比：
%   - 消融 1: align88=0 vs 1 vs SymSlot 在 25 C / -40 C / +85 C / Q=24k 下的 readBias 与零偏压降 (>20x -> <=2 urad/s!)
%   - 消融 2: nomTrack88=0 (冻结 D2) vs 1 (合流在线 Nom(temp86)) 跨 -40..+85 C 的闭环噪声 RMS 与 SNR 抢回 (~2.5 dB!)
%   - 消融 3: 双 DAC 发射失配 (dA=1.04, dB=0.96) 未校 (+5550 urad/s) vs TX 校准 (<= 2 urad/s!)
%   - 消融 4: 电荷注入 Q_inj = 0.3 / 1.0 pC 下 800+800+Align88 (2次切/帧) vs SymSlot (3次切/帧) 代价对照。
if nargin<1,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2,dest=fileparts(mfilename('fullpath'));end
root=fullfile(project,'HRG_WA_unified');
fits=jsondecode(fileread(fullfile(root,'tests','fit90.json')));
calElec=calibrate90_two_temp("elec",fullfile(root,'tests','cal89.csv'));

tdir=fullfile(tempdir,'wa90_par_88opt');if ~isfolder(tdir),mkdir(tdir);end
Simulink.fileGenControl('set','CacheFolder',tdir,'CodeGenFolder',tdir);
cKeys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');

% Step 1: 针对三套单链架构先由对称静止实测自动归零载波共相偏置 phiTrim88，
% 并以 (25 C 3.0s + -40 C 1.5s) 2 条无转速运行标定相对 Mode 2 冻结基的 4 个纯物理单链增量 [d_v, d_vcp, d_vsp, d_vT]
% (绝不套用双链 Mode 3 的 -188 urad/s 偏置，其余 15 项零偏与标度完全沿用冻结 fit90(2)!)
archList={ ...
    'WA90_88Opt_NonMux',  2, 0; ...
    'WA90_88Opt_Mux',     3, 0; ...
    'WA90_88Opt_SymSlot', 2, 1};
phi88=zeros(3,1);
fits88=cell(3,1);
for ia=1:3
    mn=archList{ia,1};mode=archList{ia,2};sym=archList{ia,3};
    load_system(fullfile(root,'final',[mn '.slx']));cl=onCleanup(@()close_system(mn,0));
    phiTest=[fits(mode).phiTrim, fits(mode).phiTrim+1.0e-3];
    errM=zeros(2,1);
    for it=1:2
        p=params87(0,mode);p.frames=1700;p.tempC=25;p.betaDeg=22.5;p.omega=0;p.E0=1;
        p.phiTrim=phiTest(it);p.align88=1;p.nomTrack88=1;p.symSlot=sym;
        p.txA=1;p.txB=1;p.skewA=0;p.skewB=0;p.fixA=0;p.fixB=0;p.align=0;p.predict=0;
        p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;
        in=input90(mn,p,mode);y=sim(in);v=y.yout;
        r=struct('t',(0:p.frames)'/1700);
        for k=1:28,r.(cKeys{k})=double(v.getElement(k).Values.Data(:));end
        truth=atan2(2*(r.x.*r.y+r.vx.*r.vy),r.x.^2+r.vx.^2-r.y.^2-r.vy.^2);
        I=r.t>0.5;tt=r.t(I)-mean(r.t(I));
        mech=1e6*(tt'*(-unwrap(truth(I))/(4*p.B)))/(tt'*tt);
        cA=cos(r.az(I)-2*p.modalAxis);dA=sin(r.az(I)-2*p.dampingAxis);hS=r.s3(I);
        baseR=mean(1e6*(pi*p.splitHz*hS.*cA-p.dampingHalfDiff*dA)./(2*p.B*sqrt(1-hS.^2)));
        errM(it)=mech-baseR;
    end
    slope=(errM(2)-errM(1))/(phiTest(2)-phiTest(1));
    phi88(ia)=phiTest(1)-errM(1)/slope;

    % 单链 2 条对称零速标定 (25 C 3.0 s 覆盖完整 2phi 周期 + -40 C 1.5 s) 求解 4 项单链增量 [v, vcp, vsp, vT]
    fArch=fits;
    if mode==3,fArch(3)=fits(2);end % 同端单链从干净 Mode 2 基出发，避免双链 Mode 3 的 -188 urad/s 偏置污染
    Hcal=[];ycal=[];
    calRuns=[25 5100 9801; -40 2550 9802];
    for ir=1:2
        p=params87(0,mode);p.frames=calRuns(ir,2);p.tempC=calRuns(ir,1);p.betaDeg=22.5;p.omega=0;p.E0=1;p.seedOffset=calRuns(ir,3);
        p.phiTrim=phi88(ia);p.align88=1;p.nomTrack88=1;p.symSlot=sym;
        p.txA=1;p.txB=1;p.skewA=0;p.skewB=0;p.fixA=0;p.fixB=0;p.align=0;p.predict=0;
        p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;
        y=sim(input90(mn,p,mode));v=y.yout;
        r=struct('t',(0:p.frames)'/1700);
        for k=1:28,r.(cKeys{k})=double(v.getElement(k).Values.Data(:));end
        [ang0,~,F0]=bias90(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK,fArch(mode).coeff,fArch(mode).gain,fArch(mode).r2phi);
        I=r.t>=0.5;
        D=cumsum(F0(:,[1 6 7 8]),1)*1e6/(1700*fArch(mode).gain);
        Hcal=[Hcal; (D(I,:)-mean(D(I,:),1))/sqrt(nnz(I))]; %#ok<AGROW>
        ycal=[ycal; (ang0(I)*1e6-mean(ang0(I)*1e6))/sqrt(nnz(I))]; %#ok<AGROW>
    end
    d4=(Hcal'*Hcal+1e-6*eye(4))\(Hcal'*ycal);
    fArch(mode).coeff([1 6 7 8])=fArch(mode).coeff([1 6 7 8])+d4(:);
    fits88{ia}=fArch;
    fprintf('Cal88 %s: null phiTrim=%.4f mrad | d4=[v=%+.2f vcp=%+.2f vsp=%+.2f vT=%+.2f]\n', ...
        mn, phi88(ia)*1e3, d4(1), d4(2), d4(3), d4(4));
    clear cl
end

% Step 2: 跑完整单链消融与多工况闭环验证矩阵
rows={};
specs={ ...
    % modelIdx, label, T, Q, beta, align88, nomTrack, txMismatch, txCal, qinj_pC
    1, 'NonMux_legacy_D2_noAlign_25C',   25, 30000, 22.5, 0, 0, 0, 0, 0.0; ...
    1, 'NonMux_Opt_Nom_Align_25C',       25, 30000, 22.5, 1, 1, 0, 0, 0.0; ...
    1, 'NonMux_Opt_D2_Align_25C',        25, 30000, 22.5, 1, 0, 0, 0, 0.0; ...
    1, 'NonMux_Opt_Nom_Align_45deg',     25, 30000, 45.0, 1, 1, 0, 0, 0.0; ...
    1, 'NonMux_Opt_Nom_Align_m40C',     -40, 30000, 22.5, 1, 1, 0, 0, 0.0; ...
    1, 'NonMux_Opt_Nom_Align_p85C',      85, 30000, 22.5, 1, 1, 0, 0, 0.0; ...
    1, 'NonMux_Opt_D2_Align_m40C',      -40, 30000, 22.5, 1, 0, 0, 0, 0.0; ...
    1, 'NonMux_Opt_Nom_Align_Q24k',      25, 24000, 22.5, 1, 1, 0, 0, 0.0; ...
    1, 'NonMux_TXmis_uncal',             25, 30000, 22.5, 1, 1, 1, 0, 0.0; ...
    1, 'NonMux_TXmis_cal',               25, 30000, 22.5, 1, 1, 1, 1, 0.0; ...
    1, 'NonMux_Opt_Qinj_1pC',            25, 30000, 22.5, 1, 1, 0, 0, 1.0; ...
    2, 'Mux_legacy_D2_noAlign_25C',      25, 30000, 22.5, 0, 0, 0, 0, 0.0; ...
    2, 'Mux_Opt_Nom_Align_25C',          25, 30000, 22.5, 1, 1, 0, 0, 0.0; ...
    2, 'Mux_Opt_Nom_Align_45deg',        25, 30000, 45.0, 1, 1, 0, 0, 0.0; ...
    2, 'Mux_Opt_Nom_Align_m40C',        -40, 30000, 22.5, 1, 1, 0, 0, 0.0; ...
    2, 'Mux_Opt_Nom_Align_p85C',         85, 30000, 22.5, 1, 1, 0, 0, 0.0; ...
    2, 'Mux_TXmis_cal',                  25, 30000, 22.5, 1, 1, 1, 1, 0.0; ...
    3, 'SymSlot_400_800_400_25C',        25, 30000, 22.5, 1, 1, 0, 0, 0.0; ...
    3, 'SymSlot_400_800_400_m40C',      -40, 30000, 22.5, 1, 1, 0, 0, 0.0; ...
    3, 'SymSlot_400_800_400_p85C',       85, 30000, 22.5, 1, 1, 0, 0, 0.0; ...
    3, 'SymSlot_400_800_400_Q24k',       25, 24000, 22.5, 1, 1, 0, 0, 0.0; ...
    3, 'SymSlot_400_800_400_Qinj1pC',    25, 30000, 22.5, 1, 1, 0, 0, 1.0};

for ia=1:3
    mn=archList{ia,1};mode=archList{ia,2};sym=archList{ia,3};
    load_system(fullfile(root,'final',[mn '.slx']));cl=onCleanup(@()close_system(mn,0));
    idxList=find([specs{:,1}]==ia);
    for is=idxList
        lbl=specs{is,2};T=specs{is,3};Qv=specs{is,4};bdeg=specs{is,5};
        alOn=specs{is,6};nomOn=specs{is,7};txM=specs{is,8};txC=specs{is,9};qi=specs{is,10};
        zVals=zeros(3,1);readBias0=0;readStd0=0;fls=0;goodSt=0;revSt=0;clips=0;
        for j=1:3
            sgn=j-2;
            p=params87(0,mode);
            p.frames=3740;p.tempC=T;p.Q=Qv;p.betaDeg=bdeg;p.omega=sgn*1e-5;p.E0=1;
            p.seedOffset=9850+is;
            p.align88=alOn;p.nomTrack88=nomOn;p.symSlot=sym;
            p.qinj=qi*1e-12;
            if alOn==0 && nomOn==0
                p.phiTrim=0; % 精确还原旧 #88 基线对照
            else
                p.phiTrim=phi88(ia);
            end
            p.txA=1;p.txB=1;
            if txM==1
                p.dA=1.04;p.dB=0.96; % 单链消除 RX 失配后仅剩双 DAC 发射失配!
                if txC==1,p.txA=calElec.txA;p.txB=calElec.txB;end
            end
            p.skewA=0;p.skewB=0;p.fixA=0;p.fixB=0;p.align=0;p.predict=0;
            p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;
            in=input90(mn,p,mode);y=sim(in);v=y.yout;
            r=struct('t',(0:p.frames)'/1700);
            for k=1:28,r.(cKeys{k})=double(v.getElement(k).Values.Data(:));end
            if alOn==0 && nomOn==0
                o=replay90(r,project,mode,fits,0); % 旧 #88 基线沿用旧冻结基对照
            else
                o=replay90(r,project,mode,fits88{ia},0);
            end
            Is=r.t>1.2+1e-12 & r.t<=2.2+1e-12;
            ts=r.t(Is)-mean(r.t(Is));slp=@(a)1e6*(ts'*a(Is))/(ts'*ts);
            zVals(j)=slp(o.angle_corr);
            if sgn==0
                truth=atan2(2*(r.x.*r.y+r.vx.*r.vy),r.x.^2+r.vx.^2-r.y.^2-r.vy.^2);
                readBias0=mean(angle(exp(1i*(r.az(Is)-truth(Is)))))*(-1e6/(4*p.B));
                readStd0=1e6*std(detrend(o.angle_corr(Is)));
                fls=nnz(o.direction(Is)~=0);
            else
                goodSt=goodSt+nnz(o.direction(Is)==sgn);
                revSt=revSt+nnz(o.direction(Is)*sgn<0);
            end
            clips=clips+sum(r.clips);
        end
        zeroR=zVals(2);scR=(zVals(3)-zVals(1))/20;
        pass=(abs(zeroR)<=2.0) && (abs(scR-1)<=0.02) && (fls==0) && (revSt==0) && (goodSt==3400) && (clips==0);
        rows{end+1}=struct('model',string(mn),'case',string(lbl),'mode',mode,'T',T,'Q',Qv,'beta',bdeg,...
            'align88',alOn,'nomTrack',nomOn,'txMis',txM,'txCal',txC,'qinj_pC',qi,...
            'zero',zeroR,'scale',scR,'readBias_urad',readBias0,'readStd_urad',readStd0,...
            'falseStatic',fls,'good_steady',goodSt,'reverse',revSt,'clips',clips,'pass',double(pass)); %#ok<AGROW>
        fprintf('[88-OPT] %-30s | zero=%+8.3f scale=%.4f | rBias=%+7.2f rStd=%.2f | fls=%d good=%4d rev=%d clip=%d | PASS=%d\n', ...
            lbl, zeroR, scR, readBias0, readStd0, fls, goodSt, revSt, clips, pass);
    end
    clear cl
end
T=struct2table([rows{:}]);
writetable(T,fullfile(dest,'results90_88opt.csv'));
end
