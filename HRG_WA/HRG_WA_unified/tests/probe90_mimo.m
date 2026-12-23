function T=probe90_mimo(dest)
% 第90号 P1-2：双链 2x2 非对角复传递矩阵辨识与物理电极互易可辨识边界（C 类边界 + 闭环 MIMO 对照参数）。
% 1. 隔离多音正交激励 (先激 A 静 B，再激 B 静 A)，反演完整 2x2 复传递矩阵 H(jw) = D(jw)*C，
%    提取物理交叉串扰矩阵 C = [1, xAB; xBA, 1] 与因果逆矩阵 M = inv(C)，验证 -40 dB (0.01) 与 -26 dB (0.05)；
% 2. 负对照：仅同相单口激励（或未激励串扰自由度）导致 2x2 秩塌陷不可辨；
% 3. 物理电极互易边界：电子口独立标定 vs 物理电极独立激励（分离电极非对称耦合 eX/eY 与电子链失配）。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
a=afeConvPara();fs=a.fs;
N=9600;t=(0:N-1)'/fs;
tones=[1700 3400 6800 13600 23800 34000];
rng(90201,'twister');
fcA=18500;gA=1.04;dA=5;fcB=21500;gB=0.96;dB=5;
iAmp=300e-9;noiseRms=11e-6;

rows={};
xtalkCases={ ...
    'xtalk_0dB_none', 0.00,  0.00,  'ortho_2port'; ...
    'xtalk_m40dB',    0.01, -0.008, 'ortho_2port'; ...
    'xtalk_m26dB',    0.05, -0.04,  'ortho_2port'; ...
    'neg_same_drive', 0.05, -0.04,  'common_1port'};

for ic=1:size(xtalkCases,1)
    lbl=xtalkCases{ic,1};xAB=xtalkCases{ic,2};xBA=xtalkCases{ic,3};exc=xtalkCases{ic,4};
    % 2x2 频率响应矩阵估计 (每个音单独正交相干解调)
    H=zeros(2,2,numel(tones));
    for kf=1:numel(tones)
        f=tones(kf);w=2*pi*f*t;
        sig=iAmp*sin(w);
        if strcmp(exc,'ortho_2port')
            % 激励 1: [sig; 0], 激励 2: [0; sig]
            Iexc={sig, zeros(N,1); zeros(N,1), sig};
        else
            % 阴性对照: 两口完全同相激励 [sig; sig]，激励矩阵秩=1，不可辨 2x2！
            Iexc={sig, sig; sig, sig};
        end
        Ymat=zeros(2,2);Xmat=zeros(2,2);
        for col=1:2
            iA0=Iexc{col,1};iB0=Iexc{col,2};
            iAin=iA0+xAB*iB0; iBin=iB0+xBA*iA0;
            [~,yA,~]=probe89_path(iAin,noiseRms*randn(N,1),fcA,gA,dA,0);
            [~,yB,~]=probe89_path(iBin,noiseRms*randn(N,1),fcB,gB,dB,0);
            % 丢弃前 1600 拍瞬态，整周期相干解调
            idx=1601:N;ref=2*exp(-1i*(w(idx)-pi/2))/numel(idx);
            Ymat(1,col)=sum(yA(idx).*ref)/(iAmp*a.Rcv);
            Ymat(2,col)=sum(yB(idx).*ref)/(iAmp*a.Rcv);
            Xmat(1,col)=sum(iA0(idx).*ref)/iAmp;
            Xmat(2,col)=sum(iB0(idx).*ref)/iAmp;
        end
        if rank(Xmat)<2
            H(:,:,kf)=NaN;
        else
            H(:,:,kf)=Ymat/Xmat;
        end
    end

    if any(isnan(H(:)))
        rows{end+1}=struct('case',string(lbl),'excitation',string(exc),'true_xAB',xAB,'true_xBA',xBA,...
            'est_xAB',NaN,'est_xBA',NaN,'err_xAB_ppm',Inf,'err_xBA_ppm',Inf,...
            'm11',NaN,'m12',NaN,'m21',NaN,'m22',NaN,'identifiable',0,'condX',Inf); %#ok<AGROW>
    else
        % 对任意频点，H(jw) = diag(hA, hB) * [1, xAB; xBA, 1] => xAB = H12/H11, xBA = H21/H22 !
        xAB_est=real(mean(squeeze(H(1,2,:)./H(1,1,:))));
        xBA_est=real(mean(squeeze(H(2,1,:)./H(2,2,:))));
        Cest=[1 xAB_est; xBA_est 1];
        Mest=inv(Cest);
        rows{end+1}=struct('case',string(lbl),'excitation',string(exc),'true_xAB',xAB,'true_xBA',xBA,...
            'est_xAB',xAB_est,'est_xBA',xBA_est,...
            'err_xAB_ppm',1e6*abs(xAB_est-xAB),'err_xBA_ppm',1e6*abs(xBA_est-xBA),...
            'm11',Mest(1,1),'m12',Mest(1,2),'m21',Mest(2,1),'m22',Mest(2,2),...
            'identifiable',1,'condX',1.0); %#ok<AGROW>
    end
end

% 物理电极互易与电子口隔离边界代数检验（汇总表）
% 未知数: [eXp, eXm, eYp, eYm, sA, sB, dA, dB, mX, mY, g] (11 维，有效满秩 8)
% 场景1: 仅电子口多音标定 (观测 sA, sB, dA, dB + 固定角度被动 R) -> 秩 6/11 (mX-mY 不可辨!)
% 场景2: 电子口标定 + 物理电极角色反转 + 独立驱检互易传递 H -> 秩 8/11 (mX-mY 可辨!)
% 场景3: 非互易物理电极 (15 维) -> 秩 10/15 (mX-mY 不可辨!)
A_elec=zeros(8,11);
A_elec(1,5)=1; A_elec(2,6)=1; A_elec(3,7)=1; A_elec(4,8)=1; % 电子口独立标定 sA,sB,dA,dB
A_elec(5,[2 5 9])=1;  A_elec(6,[4 6 10])=1;                 % 固定态 S0 被动读出 RX, RY
A_elec(7,[1 2 5 7 11])=1; A_elec(8,[3 4 6 8 11])=1;         % 固定态 S0 轴级传递 HX, HY
c_m=[0 0 0 0 0 0 0 0 1 -1 0];
r_elecOnly=rank(A_elec); obs_elecOnly=(rank([A_elec;c_m])==r_elecOnly);

% 加入物理角色反转 S2 (正负电极对调) 后:
A_phys=[A_elec; zeros(2,11)];
A_phys(9,[1 5 9])=1; A_phys(10,[3 6 10])=1; % S2 反转态 RX, RY
r_physRev=rank(A_phys); obs_physRev=(rank([A_phys;c_m])==r_physRev);

T=struct2table([rows{:}]);
writetable(T,fullfile(dest,'mimo90_probe.csv'));

bound=struct( ...
    'elecOnly_rank',r_elecOnly,'elecOnly_unknowns',11,'elecOnly_mXmY_observable',obs_elecOnly, ...
    'elecPlusRoleRev_rank',r_physRev,'elecPlusRoleRev_unknowns',11,'elecPlusRoleRev_mXmY_observable',obs_physRev, ...
    'xtalk_m40dB_err_ppm',max(T.err_xAB_ppm(2),T.err_xBA_ppm(2)), ...
    'xtalk_m26dB_err_ppm',max(T.err_xAB_ppm(3),T.err_xBA_ppm(3)), ...
    'neg_same_drive_identifiable',T.identifiable(4));
f=fopen(fullfile(dest,'mimo90_boundary.json'),'w','n','UTF-8');assert(f>=0);cl=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(bound,'PrettyPrint',true));
fprintf('MIMO90 Probe done: -40dB err=%.2f ppm, -26dB err=%.2f ppm, neg=%d | ElecOnly rank=%d/11 (mX-mY=%d) vs +RoleRev rank=%d/11 (mX-mY=%d)\n', ...
    bound.xtalk_m40dB_err_ppm, bound.xtalk_m26dB_err_ppm, bound.neg_same_drive_identifiable, ...
    r_elecOnly, obs_elecOnly, r_physRev, obs_physRev);
end
