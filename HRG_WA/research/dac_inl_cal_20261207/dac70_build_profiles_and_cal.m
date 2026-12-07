function [profiles,cals,report]=dac70_build_profiles_and_cal(protocol,lsb)
% 第70号离线DAC传递误差模型与独立电压标定台架。
% 职责：完全在陀螺闭环之外生成四类真实物理DAC静态传递误差（P1..P4），
% 并仅依赖带有限测量噪声的独立开环电压读数拟合校准查表，严禁接触任何陀螺状态或方向真值。
% 输入：
%   protocol - timing70_protocol.json 解析后的结构体
%   lsb      - 12位DAC标称步长（V），标称 2^-12 = 244.140625 uV
% 输出：
%   profiles - 各误差族的4096x2真实静态INL表（单位：LSB）
%   cals     - 各校准臂的4096x2估计静态INL查表（单位：LSB），用于接入EF误差反馈环
%   report   - 独立台架测点覆盖率、未见码比例及校准前后INL统计（供JSON落盘与Python核验）

codes=(-2048:2047)';
nCodes=numel(codes);
bench=protocol.independent_calibration_bench;
effNoiseLsb=(bench.effective_probe_noise_uV_rms*1e-6)/lsb;

% 校验台架独立噪声换算一致（25 uV / sqrt(16) = 6.25 uV）
assert(abs(bench.single_reading_noise_uV_rms/sqrt(bench.averages_per_probe)-bench.effective_probe_noise_uV_rms)<1e-12);

% --- 1. 生成四类物理DAC真实静态传递误差（单位：LSB，两列分别对应X/Y轴） ---
profiles=struct();
p1=protocol.dac_error_profiles.P1_opp_sin64_0p25;
profiles.P1_opp_sin64_0p25=build_sin_profile(codes,p1);

p2=protocol.dac_error_profiles.P2_opp_sin48_phase_0p50;
profiles.P2_opp_sin48_phase_0p50=build_sin_profile(codes,p2);

p3=protocol.dac_error_profiles.P3_same_sin96_0p50;
profiles.P3_same_sin96_0p50=build_sin_profile(codes,p3);

p4=protocol.dac_error_profiles.P4_unseen_segmented_1p0;
profiles.P4_unseen_segmented_1p0=build_segmented_profile(codes,p4);

% --- 2. 构造稀疏与稠密独立电压测量码点（严禁依赖陀螺轨迹） ---
wLo=bench.dense_range_codes(1);
wHi=bench.dense_range_codes(2);
inWin=(codes>=wLo) & (codes<=wHi);

% 常规稀疏栅格：工作窗[-512,512]内步长4（仅测25%，75%为未见码），窗外步长32含端点
sparseMask=false(nCodes,1);
sparseMask(inWin & mod(codes,bench.sparse_stride_in_window)==0)=true;
sparseMask(~inWin & mod(codes,bench.sparse_outer_stride)==0)=true;
sparseMask([1,nCodes])=true;

% 分段DAC稀疏栅格：在步长4基础上于已知64/256段界加测成对边界码{k-1, k}以识别段跳变
segSparseMask=sparseMask;
if bench.sparse_include_carry_boundaries
    for stepVal=bench.sparse_carry_steps(:)'
        % 仅对主进位段界（64与256）加测界前/界后成对点；16段微跳变留作未见残差考验
        if stepVal>=64
            bd=(mod(codes,stepVal)==0) & inWin;
            bdPrev=circshift(bd,-1);bdPrev(end)=false;
            segSparseMask(bd | bdPrev)=true;
        end
    end
end

denseMask=false(nCodes,1);
denseMask(inWin)=true;
denseMask(~inWin & mod(codes,bench.sparse_outer_stride)==0)=true;
denseMask([1,nCodes])=true;

% --- 3. 使用独立台架随机数流生成开环测量电压并拟合校准LUT ---
rngStream=RandStream('mt19937ar','Seed',bench.bench_seed);
cals=struct();
benchStats=struct();

[cals.P1_cal_sparse,benchStats.P1_cal_sparse]=fit_smooth_cal( ...
    codes,profiles.P1_opp_sin64_0p25,sparseMask,inWin,effNoiseLsb,rngStream,'spline');
[cals.P2_cal_sparse,benchStats.P2_cal_sparse]=fit_smooth_cal( ...
    codes,profiles.P2_opp_sin48_phase_0p50,sparseMask,inWin,effNoiseLsb,rngStream,'spline');
[cals.P3_cal_sparse,benchStats.P3_cal_sparse]=fit_smooth_cal( ...
    codes,profiles.P3_same_sin96_0p50,sparseMask,inWin,effNoiseLsb,rngStream,'spline');
[cals.P4_cal_sparse,benchStats.P4_cal_sparse]=fit_segmented_cal( ...
    codes,profiles.P4_unseen_segmented_1p0,segSparseMask,inWin,effNoiseLsb,rngStream);
[cals.P4_cal_dense,benchStats.P4_cal_dense]=fit_dense_cal( ...
    codes,profiles.P4_unseen_segmented_1p0,denseMask,inWin,effNoiseLsb,rngStream);

% 负对照错误标定：1) P1反号标定（模拟轴极性接反）；2) 过期标定（把P1表错用到P4器件）
cals.P1_wrong_sign=-cals.P1_cal_sparse;
benchStats.P1_wrong_sign=eval_residual(profiles.P1_opp_sin64_0p25,cals.P1_wrong_sign,sparseMask,inWin,lsb);
cals.P4_wrong_stale=cals.P1_cal_sparse;
benchStats.P4_wrong_stale=eval_residual(profiles.P4_unseen_segmented_1p0,cals.P4_wrong_stale,segSparseMask,inWin,lsb);

% 零表占位
cals.zero=zeros(nCodes,2);

report=struct( ...
    'bench_seed',bench.bench_seed, ...
    'uses_gyro_truth',false, ...
    'lsb_V',lsb, ...
    'effective_probe_noise_uV_rms',bench.effective_probe_noise_uV_rms, ...
    'effective_probe_noise_lsb_rms',effNoiseLsb, ...
    'window_codes',[wLo wHi], ...
    'profiles',benchStats);
end

function delta=build_sin_profile(codes,cfg)
% 生成两轴正弦周期INL，允许独立周期、初相与极性幅值。
delta=zeros(numel(codes),2);
for ch=1:2
    delta(:,ch)=cfg.amplitude_lsb(ch)*sin((2*pi/cfg.period(ch))*codes+cfg.phase_rad(ch));
end
end

function delta=build_segmented_profile(codes,cfg)
% 生成非正弦分段电流舵/R-2R DAC静态INL：多项式弯曲 + 256/64/16段进位跳变 + 逐码固定DNL。
u=codes/2048;
delta=zeros(numel(codes),2);
dnlStream=RandStream('mt19937ar','Seed',cfg.dnl_seed);
dnlRaw=(2*rand(dnlStream,numel(codes),2)-1)*cfg.dnl_hash_amp_lsb;
% 去均值保证零码偏置由独立泄漏实验单独考核
seg256=floor(codes/256);
seg64=floor(mod(codes,256)/64)-1.5;
seg16=floor(mod(codes,64)/16)-1.5;
for ch=1:2
    polyPart=cfg.poly_c2_lsb(ch)*(u.^2)+cfg.poly_c3_lsb(ch)*(u.^3);
    % 高位段进位（围绕0码呈现对称/非对称真实电流源失配阶跃）
    step256=cfg.seg256_jump_lsb(ch)*tanh(seg256/2);
    step64=cfg.seg64_jump_lsb(ch)*(seg64/1.5);
    step16=cfg.seg16_jump_lsb(ch)*(seg16/1.5);
    d=polyPart+step256+step64+step16+dnlRaw(:,ch);
    % 使0码基准归零（失调由独立dc_pedestal_offset测试）
    delta(:,ch)=d-d(codes==0);
end
end

function [hat,st]=fit_smooth_cal(codes,truth,mask,inWin,noiseLsb,rngStream,method)
% 仅在mask码点读取带噪声独立电压，用三次样条插值重建全部4096码（工作窗内75%为未见码）。
idx=find(mask);
meas=truth(idx,:)+noiseLsb*randn(rngStream,numel(idx),2);
hat=zeros(size(truth));
for ch=1:2
    hat(:,ch)=interp1(codes(idx),meas(:,ch),codes,method);
end
st=eval_residual(truth,hat,mask,inWin,2^-12);
end

function [hat,st]=fit_segmented_cal(codes,truth,mask,inWin,noiseLsb,rngStream)
% 分段DAC独立电压标定：按64码主段分块，块内仅用观测到的边界与步长4采样点做线性/PCHIP插值，
% 避免跨主进位段界平滑抹掉真实跳变；窗外用步长32分段线性插值。
idx=find(mask);
meas=truth(idx,:)+noiseLsb*randn(rngStream,numel(idx),2);
measFull=nan(size(truth));
measFull(idx,:)=meas;
hat=zeros(size(truth));
for ch=1:2
    % 先在全局按已知观测点填底，再在工作窗内逐64码段独立插值保留段界阶跃
    hat(:,ch)=interp1(codes(idx),meas(:,ch),codes,'linear');
    segStarts=-512:64:448;
    for s0=segStarts
        segIdx=(codes>=s0) & (codes<=s0+63);
        localObs=find(segIdx & mask);
        if numel(localObs)>=2
            hat(segIdx,ch)=interp1(codes(localObs),measFull(localObs,ch),codes(segIdx),'pchip');
        end
    end
end
st=eval_residual(truth,hat,mask,inWin,2^-12);
end

function [hat,st]=fit_dense_cal(codes,truth,mask,inWin,noiseLsb,rngStream)
% 工作窗[-512,512]全码独立电压扫描（每码16次平均，有效噪声6.25 uV），窗外步长32线性插值。
idx=find(mask);
meas=truth(idx,:)+noiseLsb*randn(rngStream,numel(idx),2);
hat=zeros(size(truth));
for ch=1:2
    hat(:,ch)=interp1(codes(idx),meas(:,ch),codes,'linear');
end
st=eval_residual(truth,hat,mask,inWin,2^-12);
end

function st=eval_residual(truth,hat,mask,inWin,lsb)
% 在工作窗[-512,512]内分别统计总码、已测码与严格未见码上的INL峰值与RMS（LSB及uV）。
res=truth-hat;
unseen=inWin & ~mask;
seen=inWin & mask;
st=struct( ...
    'window_total_codes',nnz(inWin), ...
    'window_measured_codes',nnz(seen), ...
    'window_unseen_codes',nnz(unseen), ...
    'window_unseen_pct',100*nnz(unseen)/nnz(inWin), ...
    'true_peak_lsb',max(abs(truth(inWin,:)),[],'all'), ...
    'true_rms_lsb',sqrt(mean(truth(inWin,:).^2,'all')), ...
    'res_all_peak_lsb',max(abs(res(inWin,:)),[],'all'), ...
    'res_all_rms_lsb',sqrt(mean(res(inWin,:).^2,'all')), ...
    'res_all_rms_uV',1e6*lsb*sqrt(mean(res(inWin,:).^2,'all')));
if any(unseen)
    st.res_unseen_peak_lsb=max(abs(res(unseen,:)),[],'all');
    st.res_unseen_rms_lsb=sqrt(mean(res(unseen,:).^2,'all'));
    st.res_unseen_rms_uV=1e6*lsb*st.res_unseen_rms_lsb;
else
    st.res_unseen_peak_lsb=0;
    st.res_unseen_rms_lsb=0;
    st.res_unseen_rms_uV=0;
end
end
