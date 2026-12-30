function T=fixed95_verify_pilot(dest)
% 校验双音阶跃、幅相扰动、掉帧及限幅下的八路输出。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
orig=rng;keep=onCleanup(@()rng(orig));
[p, ~, ~] = case92(200, 50, 50);
fs = p.fs; f0 = p.f0; h1 = 5; h2 = 9;
w1 = 2*pi*h1*f0 / fs; w2 = 2*pi*h2*f0 / fs; w0 = 2*pi*f0 / fs;

% === Part B1: Standalone WA95_Fixed_MainPilot.slx vs MATLAB ===
mMp = 'WA95_Fixed_MainPilot';
assert(~bdIsLoaded(mMp));
load_system(which([mMp '.slx']));
clMp = onCleanup(@()close_system(mMp, 0));

Nf = 400; tF = (0:Nf-1)' / 1700;
scenarios = {
%  name                 dfPct   tauA_ns  rampC_s  stepMode  dropMode  aaf_kHz  sigPhi_urad
   'pole_600ppm',        0.06,    0,       0,       0,        0,        0,       0;
   'pole_2pct',          2.00,    0,       0,       0,        0,        0,       0;
   'pole_5pct',          5.00,    0,       0,       0,        0,        0,       0;
   'pole_8pct',          8.00,    0,       0,       0,        0,        0,       0;
   'delay_20ns_only',    0.00,   20,       0,       0,        0,        0,       0;
   'delay_neg20ns',      0.00,  -20,       0,       0,        0,        0,       0;
   'joint_5pct_15ns_20C',5.00,   15,      20,       0,        0,        0,       0;
   'step_600ppm_10urad', 0.06,    0,       0,       1,        0,        0,      10;
   'step_600ppm_35urad', 0.06,    0,       0,       1,        0,        0,      35;
   'drop_and_clip',      2.00,    0,       0,       0,        1,        0,       0;
   'aaf2nd_80kHz',       0.06,    0,       0,       0,        0,       80,       0;
   'aaf2nd_120kHz',      0.06,    0,       0,       0,        0,      120,       0;
   'aaf2nd_200kHz',      0.06,    0,       0,       0,        0,      200,       0;
   'aaf2nd_300kHz',      0.06,    0,       0,       0,        0,      300,       0;
};

rows = {};
for isc = 1:size(scenarios, 1)
    nm = scenarios{isc, 1}; dfPct = scenarios{isc, 2}; tauA_true = scenarios{isc, 3};
    rampC = scenarios{isc, 4}; stepMode = scenarios{isc, 5}; dropMode = scenarios{isc, 6};
    aafKHz = scenarios{isc, 7}; sigU = scenarios{isc, 8};

    T_hat = 25 + rampC * tF;
    dT = T_hat - 25;
    en = ones(Nf, 1);
    if stepMode
        stepMask = double((1:Nf)' >= 50);
    else
        stepMask = ones(Nf, 1);
    end
    fcA_v = p.fcA0 * (1 + (dfPct/100) * stepMask);
    fcB_v = p.fcB0 * (1 - (dfPct/100) * stepMask);

    aA = (2*pi*fcA_v / fs) ./ (1 + p.tcA * dT);
    aB = (2*pi*fcB_v / fs) ./ (1 + p.tcB * dT);
    zA = exp(-aA); zB = exp(-aB);

    % 可选二阶 Butterworth AAF 附加相移（考察 1 阶 C/V 模型边界）
    phiAAF1 = 0; phiAAF2 = 0;
    if aafKHz > 0
        fAaf = aafKHz * 1e3;
        phiAAF1 = -atan2(sqrt(2)*(h1*f0/fAaf), 1 - (h1*f0/fAaf)^2);
        phiAAF2 = -atan2(sqrt(2)*(h2*f0/fAaf), 1 - (h2*f0/fAaf)^2);
    end
    tauRadA1 = -2*pi*h1*f0 * (tauA_true * 1e-9);
    tauRadA2 = -2*pi*h2*f0 * (tauA_true * 1e-9);

    rng(94500 + isc, 'twister'); sP = sigU * 1e-6;
    pA1 = atan2(-zA*sin(w1), 1 - zA*cos(w1)) + tauRadA1 + phiAAF1 + sP*randn(Nf, 1);
    pA2 = atan2(-zA*sin(w2), 1 - zA*cos(w2)) + tauRadA2 + phiAAF2 + sP*randn(Nf, 1);
    pB1 = atan2(-zB*sin(w1), 1 - zB*cos(w1)) + phiAAF1 + sP*randn(Nf, 1);
    pB2 = atan2(-zB*sin(w2), 1 - zB*cos(w2)) + phiAAF2 + sP*randn(Nf, 1);

    IA1 = 0.12*cos(pA1); QA1 = 0.12*sin(pA1); IA2 = 0.12*cos(pA2); QA2 = 0.12*sin(pA2);
    IB1 = 0.12*cos(pB1); QB1 = 0.12*sin(pB1); IB2 = 0.12*cos(pB2); QB2 = 0.12*sin(pB2);
    if dropMode
        IA1(150:180) = 0; QA1(150:180) = 0;       % 掉帧幅值过低
        IB2(250:280) = 0.95; QB2(250:280) = 0.10; % 削波幅值过高
    end

    [fcA, fcB, d_mrad, tA, tB, val, alm, fm] = track94_mainpilot(p, IA1, QA1, IA2, QA2, IB1, QB1, IB2, QB2, T_hat, en);

        X=[IA1 QA1 IA2 QA2 IB1 QB1 IB2 QB2 T_hat en];
    F=[repmat(23,1,8) 16 0]; X=round(X.*(2.^F))./(2.^F);
    [ref,peak,clips]=fixed95_mainpilot(p,X);
    y=fixed95_sim(mMp,1700,X);
    diff=nnz(y~=ref); md=max(abs(y-ref),[],'all');
    rows{end+1}=struct('scenario',string(nm),'frames',Nf,'codeDifferences',diff,'maxAbs',md,...
        'peakInt48',peak,'saturation24',clips,'validFrames',nnz(y(:,6)),...
        'vsFloatChangedValidity',nnz(y(:,6)~=val),'vsFloatChangedAlarm',nnz(y(:,7)~=alm),...
        'vsFloatChangedFast',nnz(y(:,8)~=fm),'vsFloatMaxHz',max(abs(y(:,1:2)-[fcA fcB]),[],'all'),...
        'vsFloatMaxNs',max(abs(y(:,4:5)-[tA tB]),[],'all'));
    if isc==9
        fixed95_vectors(dest,'pilot',[X ref],[F 8 8 16 9 9 0 0 0],...
            {'IA1Q23','QA1Q23','IA2Q23','QA2Q23','IB1Q23','QB1Q23','IB2Q23','QB2Q23','tempQ16','ready',...
            'fcAQ8','fcBQ8','diffMradQ16','tauAQ9','tauBQ9','valid','delayAlarm','fast'});
    end
end
T=struct2table(vertcat(rows{:}));
writetable(T,fullfile(dest,'fixed95_pilot_cases.csv'));disp(T);
assert(all(T.codeDifferences==0));
end
