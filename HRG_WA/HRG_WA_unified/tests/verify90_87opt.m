function T=verify90_87opt(project,dest)
% 第90号 Track T4：#87-Opt 零FIR后台共相预对齐复比值换向自校准闭环验证 (WA90_87Opt_Swap.slx)。
% 对比证明：
%   1. 彻底拆除 7 帧 FIR 后，对称换向零偏由 #87 的 +417.8 urad/s 归零至 <= 1 urad/s (零白噪惩罚)；
%   2. 初始 B 链未校准 (gB=0.96, pb=21.5 kHz) 下，静态关闭暴崩 vs 后台在线复比值自动收敛至 <= 2 urad/s；
%   3. 运行期实时老化漂移 (t > 0.5 s B 链在线漂移 +3% 增益 & -1500 Hz 极点)：
%      静态离线 #89 校准暴崩 vs #87-Opt (0132 Gray & 0312 排序) 免停机实时跟踪，稳态恢复 <= 2 urad/s & 标度 <= 2%！
%   4. 阴性物理电极非对称无先验对照，诚实确认物理边界。
if nargin<1,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2,dest=fileparts(mfilename('fullpath'));end
root=fullfile(project,'HRG_WA_unified');
fits=jsondecode(fileread(fullfile(root,'tests','fit90.json')));
calElec=calibrate90_two_temp("elec",fullfile(root,'tests','cal89.csv'));

tdir=fullfile(tempdir,'wa90_par_87opt');if ~isfolder(tdir),mkdir(tdir);end
Simulink.fileGenControl('set','CacheFolder',tdir,'CodeGenFolder',tdir);
mn='WA90_87Opt_Swap';
load_system(fullfile(root,'final',[mn '.slx']));cl=onCleanup(@()close_system(mn,0));
cKeys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86 rHatRe rHatIm');

% Step 0: 对称换向状态下以单条 3.0 s (完整 2phi 周期) 静止运行精准标定换向边沿引入的 3 个纯物理标量增量
% (delta_v 共相微偏 + delta_vcp/delta_vsp 换向边沿 2phi 参数进动率波增量)，其余 16 项零偏与标度完全沿用冻结 fit90(2)！
pCal=params87(0,2);pCal.frames=5100;pCal.tempC=25;pCal.betaDeg=22.5;pCal.omega=0;pCal.E0=1;pCal.seedOffset=9700;
pCal.cross=1;pCal.role=0;pCal.binary=0;pCal.equal=0;pCal.predict=0;pCal.order0312=0;pCal.onlineSwap=0;
pCal.driftG=0;pCal.driftFc=0;pCal.driftT0=0.5;pCal.phiTrim=fits(2).phiTrim;pCal.dynEq=0;
pCal.skewA=0;pCal.skewB=0;pCal.fixA=0;pCal.fixB=0;pCal.align=0;
pCal.alphaA=1;pCal.betaA=0;pCal.alphaB=1;pCal.betaB=0;pCal.repole=0;pCal.txA=1;pCal.txB=1;
yCal=sim(input90(mn,pCal,2));vCal=yCal.yout;
rCal=struct('t',(0:pCal.frames)'/1700);
for k=1:30,rCal.(cKeys{k})=double(vCal.getElement(k).Values.Data(:));end
[ang0,~,Fcal]=bias90(rCal.az,rCal.s3,rCal.phi2,rCal.temp86,rCal.uE86,rCal.thermalOK,fits(2).coeff,fits(2).gain,fits(2).r2phi);
Ical=rCal.t>=0.5;
% 仅拟合 3 个增量: [v, v*cos(phi2), v*sin(phi2)] -> 对应 coeff 的第 [1, 6, 7] 项
Dcal=cumsum(Fcal(:,[1 6 7]),1)*1e6/(1700*fits(2).gain);
Dcal=Dcal(Ical,:)-mean(Dcal(Ical,:),1);
yRes=ang0(Ical)*1e6-mean(ang0(Ical)*1e6);
dCoeff=Dcal\yRes;
fits87=fits;
fits87(2).coeff([1 6 7])=fits(2).coeff([1 6 7])+dCoeff(:);
fprintf('Cal87 %s (3.0s full 2phi): d_v=%+.2f, d_vcp=%+.2f, d_vsp=%+.2f (swap-edge 2phi increment)\n', ...
    mn, dCoeff(1), dCoeff(2), dCoeff(3));

% 8 组关键对照工况 (每组运行 -10, 0, +10 urad/s 三联，共 2.5 s = 4250 帧，评分稳态 t in (1.5, 2.5] s)
cases={ ...
    'sym_swap_zeroFIR_0132',   0, 1, 0, 0, 1, 0, 0.00,    0; ...  % 对称零FIR验证 (消 +417.8!)
    'init_uncalB_off',         7, 1, 0, 0, 0, 0, 0.00,    0; ...  % 仅A标定、B未校，关在线 (暴崩基线)
    'init_uncalB_on_0132',     7, 1, 0, 0, 1, 0, 0.00,    0; ...  % 仅A标定、B未校，开在线 0132
    'init_uncalB_on_0312',     7, 1, 0, 1, 1, 0, 0.00,    0; ...  % 仅A标定、B未校，开在线 0312
    'liveAging_static89_off',  7, 0, 0, 0, 0, 1, 0.03,-1500; ...  % 运行期B链实时老化，静态 #89 暴崩
    'liveAging_87opt_0132',    7, 1, 0, 0, 1, 1, 0.03,-1500; ...  % 运行期B链实时老化，#87-Opt 0132 实时追踪!
    'liveAging_87opt_0312',    7, 1, 0, 1, 1, 1, 0.03,-1500; ...  % 运行期B链实时老化，#87-Opt 0312 实时追踪!
    'neg_electrode_noPrior',   1, 1, 1, 0, 1, 1, 0.00,    0};     % 阴性对照: 物理电极非对称无先验边界

rows={};
for ic=1:size(cases,1)
    lbl=cases{ic,1};code=cases{ic,2};cross=cases{ic,3};role=cases{ic,4};
    ord0312=cases{ic,5};onSw=cases{ic,6};calB=cases{ic,7};dG=cases{ic,8};dFc=cases{ic,9};
    zVals=zeros(3,1);rReEnd=1;rImEnd=0;fls=0;goodSt=0;revSt=0;clips=0;stdAng=0;
    for j=1:3
        sgn=j-2;
        p=params87(code,2);
        p.frames=4250; % 2.5 s (t=0.5..1.0 s 施加老化斜坡，评分稳态 t in (1.5, 2.5] s)
        p.tempC=25;p.betaDeg=22.5;p.omega=sgn*1e-5;p.E0=1;p.seedOffset=9700+ic;
        p.cross=cross;p.role=role;p.binary=0;p.equal=0;p.predict=0;
        p.order0312=ord0312;p.onlineSwap=onSw;
        p.driftG=dG;p.driftFc=dFc;p.driftT0=0.5;
        p.phiTrim=fits(2).phiTrim;p.dynEq=0;
        p.skewA=0;p.skewB=0;p.fixA=0;p.fixB=0;p.align=0;
        p.alphaA=1;p.betaA=0;p.alphaB=1;p.betaB=0;p.repole=0;p.txA=1;p.txB=1;
        if code~=0
            % TX 标定 + A 链作为标定参考面；calB==1 时 B 链初始亦已标定 (测试运行期老化漂移)
            p.txA=calElec.txA;p.txB=calElec.txB;
            p.alphaA=calElec.alphaA;p.betaA=calElec.betaA;p.repole=calElec.repole;
            if calB==1
                p.alphaB=calElec.alphaB;p.betaB=calElec.betaB;
            else
                % B 链未标定，使用精确单位直通 E_B(z) = (1 - repole*z^-1)/(1 - repole*z^-1) = 1 (与 A 链形成 8% 增益 + 3 kHz 极点失配!)
                p.alphaB=1;p.betaB=-calElec.repole;
            end
        end
        in=input90(mn,p,2);y=sim(in);v=y.yout;
        r=struct('t',(0:p.frames)'/1700);
        for k=1:30,r.(cKeys{k})=double(v.getElement(k).Values.Data(:));end
        if cross==1,o=replay90(r,project,2,fits87,0);else,o=replay90(r,project,2,fits,0);end
        Is=r.t>1.5+1e-12 & r.t<=2.5+1e-12;
        ts=r.t(Is)-mean(r.t(Is));slp=@(a)1e6*(ts'*a(Is))/(ts'*ts);
        zVals(j)=slp(o.angle_corr);
        if sgn==0
            rReEnd=mean(r.rHatRe(Is));rImEnd=mean(r.rHatIm(Is));
            fls=nnz(o.direction(Is)~=0);
            stdAng=1e6*std(detrend(o.angle_corr(Is)));
        else
            goodSt=goodSt+nnz(o.direction(Is)==sgn);
            revSt=revSt+nnz(o.direction(Is)*sgn<0);
        end
        clips=clips+sum(r.clips);
    end
    zeroR=zVals(2);scR=(zVals(3)-zVals(1))/20;
    pass=(abs(zeroR)<=2.0) && (abs(scR-1)<=0.02) && (fls==0) && (revSt==0) && (goodSt==3400) && (clips==0);
    rows{end+1}=struct('case',string(lbl),'order0312',ord0312,'onlineSwap',onSw,'driftG',dG,'driftFc',dFc,...
        'zero',zeroR,'scale',scR,'stdAng_urad',stdAng,'rHatRe',rReEnd,'rHatIm',rImEnd,...
        'falseStatic',fls,'good_steady',goodSt,'reverse',revSt,'clips',clips,'pass',double(pass)); %#ok<AGROW>
    fprintf('[87-OPT] %-24s | zero=%+9.3f scale=%.4f | std=%.2f | rHat=%.5f%+.5fi | fls=%d good=%4d rev=%d | PASS=%d\n', ...
        lbl, zeroR, scR, stdAng, rReEnd, rImEnd, fls, goodSt, revSt, pass);
end
T=struct2table([rows{:}]);
writetable(T,fullfile(dest,'results90_87opt.csv'));
end
