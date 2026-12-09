function [heldDf_mHz, obsReady, biasRate_rad_s, angRipple_rad, angCorr_rad, phiLead_rad, varRef, sigmaSplit] = ...
    split78_estimate(az4_rad, s3_norm, phi2_rad, refDf_mHz, refValid, rawAng_rad, cal, linMode, gateMHz, ageEnable)
% 第78号免总线显式信号闭环估计与双项 2φ 补偿参考函数（参考 G:\HRG_WA\Gyro 滤波器约定）。
% 关键规范：
%   1. 全程取消向量/总线式信号打包，输入输出均为独立显式 1-D 标量时序信号；
%   2. 滤波器严格采用 Gyro/SDM/CIC.slx（Delay+Sum+UnitDelay 梳状积分滑动求和）与
%      Gyro/SDM/IIR.slx（UnitDelay+Sum+Gain 一阶位移 IIR alpha=1/64）原语；
%   3. 与 hrg_wa78_native.slx（零总线原生 Simulink）及 check_timing78.py 共用同一套判定。
arguments
    az4_rad (:,1) double
    s3_norm (:,1) double
    phi2_rad (:,1) double
    refDf_mHz (:,1) double
    refValid (:,1) double
    rawAng_rad (:,1) double
    cal (1,1) struct
    linMode (1,1) logical = true
    gateMHz (1,1) double = 1.2
    ageEnable (1,1) logical = false
end

N  = numel(az4_rad);
W  = 408;
H  = 204;
G  = 816;
HZ = 1700;

% === 1. 显式 1-D 标量三角基信号（取消 Basis5 / Basis9 向量总线） ===
cosA  = cos(az4_rad);
sinA  = sin(az4_rad);
cos2A = cos(2 * az4_rad);
sin2A = sin(2 * az4_rad);
cosP  = cos(phi2_rad);
sinP  = sin(phi2_rad);
cAcP  = cosA .* cosP;
cAsP  = cosA .* sinP;
sAcP  = sinA .* cosP;
sAsP  = sinA .* sinP;

% === 2. Gyro/SDM/IIR.slx 风格一阶位移 IIR (alpha=1/64) 与首因 PRL 相位超前 ===
dph2_filt   = gyro_iir_prl(phi2_rad, 1/64);
phiLead_rad = cal.k_lead * dph2_filt;

% === 3. 显式标量加权求值：5 项 S3 标称与斜率 ===
wS3 = cal.s3;
if size(wS3, 1) ~= 5, wS3 = wS3'; end
wNom = wS3(:, 2);
wSlp = (wS3(:, 3) - wS3(:, 1)) / 12;

nomS3   = wNom(1) + wNom(2)*cosA + wNom(3)*sinA + wNom(4)*cos2A + wNom(5)*sin2A;
slopeS3 = wSlp(1) + wSlp(2)*cosA + wSlp(3)*sinA + wSlp(4)*cos2A + wSlp(5)*sin2A;
resS3   = s3_norm - nomS3;

% === 4. Gyro/SDM/CIC.slx 风格双 204 帧梳状积分半窗 (3*H2 - H1 零斜坡滞后) ===
numH2 = gyro_cic_sum(resS3, H);
denH2 = gyro_cic_sum(slopeS3, H);
numH1 = [zeros(H, 1); numH2(1:end-H)];
denH1 = [zeros(H, 1); denH2(1:end-H)];

if linMode
    effNum   = 3 * numH2 - numH1;
    effDen   = 3 * denH2 - denH1;
    varScale = 5;
else
    effNum   = numH2 + numH1;
    effDen   = denH2 + denH1;
    varScale = 1;
end

cnt408 = gyro_cic_sum(ones(N, 1), W);
warmIQ = cnt408 >= W;
sBar   = abs(effDen) / W;
kMin   = cal.min_sensitivity;
kHi    = cal.taper_high_sensitivity;
obsIQ  = sBar >= kMin;

safeDen = effDen;
safeDen(~obsIQ) = 1;
dfIQ    = effNum ./ safeDen;
fIQRaw  = 50 + dfIQ;
iqValid = warmIQ & obsIQ & (abs(dfIQ) <= 6);
fIQSafe = fIQRaw;
fIQSafe(~iqValid) = 50;

% === 5. 局部 Fisher 信息融合 + 双源新息故障门控 + 816 帧 CIC 保护窗 ===
alpha = min(1, max(0, (sBar - kMin) / (kHi - kMin)));
jIQ   = zeros(N, 1);
jIQ(iqValid) = alpha(iqValid) .* (W * (sBar(iqValid).^2) / (varScale * cal.sigma_s3_frame^2));

refRawOk = (refValid > 0.5) & isfinite(refDf_mHz) & (abs(refDf_mHz - 50) <= 6);
fRefSafe = refDf_mHz;
fRefSafe(~refRawOk) = 50;

innovOk = (~iqValid) | (abs(fRefSafe - fIQSafe) <= gateMHz);
refUse  = refRawOk & innovOk;
jRef    = zeros(N, 1);
% 两个后向频率差分共用相位端点，差分之差的纯噪声方差为单份的3倍。
% 协议每425帧刷新一次。首个有效差分到达前的名义50不参与趋势。
s2=cal.sigma_ref_mHz^2;varRef=repmat(s2,N,1);
if ageEnable
    for k=1063:N
        if refRawOk(k) && refRawOk(k-425)
            age=.5+mod(k-1-212,425)/425;
            varRef(k)=s2+max(0,(fRefSafe(k)-fRefSafe(k-425))^2-3*s2)*age^2;
        end
    end
end
jRef(refUse)=1./varRef(refUse);

jTot    = jIQ + jRef;
hasJ    = jTot > 0;
% 局部标准不确定度仅供分析，未参与方向幅度门。
sigmaSplit=nan(N,1);sigmaSplit(hasJ)=1./sqrt(jTot(hasJ));
safeJ   = jTot;
safeJ(~hasJ) = 1;
fFused  = (jIQ .* fIQSafe + jRef .* fRefSafe) ./ safeJ;
trusted = hasJ & (abs(fFused - 50) <= 6);

heldDf_mHz = zeros(N, 1);
cur = 50;
for k = 1:N
    if trusted(k)
        cur = fFused(k);
    end
    heldDf_mHz(k) = cur;
end

good816  = gyro_cic_sum(double(trusted), G);
obsReady = double(good816 >= G);

% === 6. 显式标量加权：9 项 2D (4θ, 2φ) 偏置率 + 双项 2φ 角度读出纹波 ===
wB2 = cal.bias_2d_compact;
if size(wB2, 1) ~= 9, wB2 = wB2'; end
wB0 = wB2(:, 2);
wB1 = (wB2(:, 3) - wB2(:, 1)) / 12;
wB2q = (wB2(:, 3) + wB2(:, 1) - 2 * wB2(:, 2)) / 72;

b0 = wB0(1) + wB0(2)*cosA + wB0(3)*sinA + wB0(4)*cos2A + wB0(5)*sin2A ...
   + wB0(6)*cAcP + wB0(7)*cAsP + wB0(8)*sAcP + wB0(9)*sAsP;
b1 = wB1(1) + wB1(2)*cosA + wB1(3)*sinA + wB1(4)*cos2A + wB1(5)*sin2A ...
   + wB1(6)*cAcP + wB1(7)*cAsP + wB1(8)*sAcP + wB1(9)*sAsP;
b2 = wB2q(1) + wB2q(2)*cosA + wB2q(3)*sinA + wB2q(4)*cos2A + wB2q(5)*sin2A ...
   + wB2q(6)*cAcP + wB2q(7)*cAsP + wB2q(8)*sAcP + wB2q(9)*sAsP;

df = heldDf_mHz - 50;
biasRate_rad_s = b0 + df .* (b1 + df .* b2);

wA0 = cal.ang_ripple_2phi(:);
wA1 = cal.ang_ripple_dph_2phi(:);
r0 = wA0(1)*cosP + wA0(2)*sinP + wA0(3)*cAcP + wA0(4)*cAsP + wA0(5)*sAcP + wA0(6)*sAsP;
r1 = wA1(1)*cosP + wA1(2)*sinP + wA1(3)*cAcP + wA1(4)*cAsP + wA1(5)*sAcP + wA1(6)*sAsP;
angRipple_rad = r0 + dph2_filt .* r1;

% === 7. 严格因果校正方位角积分 ===
biasAcc     = [0; cumsum(biasRate_rad_s(1:end-1)) / HZ];
angCorr_rad = rawAng_rad - angRipple_rad - biasAcc;
end

function y = gyro_iir_prl(phi2_rad, alpha)
% 参考 G:\HRG_WA\Gyro\SDM\IIR.slx 的标量一阶位移 IIR：y[k] = y[k-1] + alpha*(wrap(dphi2[k]) - y[k-1])。
N = numel(phi2_rad);
y = zeros(N, 1);
acc = 0;
for k = 2:N
    d = phi2_rad(k) - phi2_rad(k-1);
    dw = atan2(sin(d), cos(d));
    acc = acc + alpha * (dw - acc);
    y(k) = acc;
end
end

function s = gyro_cic_sum(u, L)
% 参考 G:\HRG_WA\Gyro\SDM\CIC.slx 的梳状差分 + 单位延迟累加器 (Delay(L) + Sum(+-) + UnitDelay)。
N = numel(u);
s = zeros(N, 1);
acc = 0;
for k = 1:N
    if k > L
        comb = u(k) - u(k - L);
    else
        comb = u(k);
    end
    acc = acc + comb;
    s(k) = acc;
end
end
