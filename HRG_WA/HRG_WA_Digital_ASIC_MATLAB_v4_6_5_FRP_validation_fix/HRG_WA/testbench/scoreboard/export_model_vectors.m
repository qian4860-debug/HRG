function export_model_vectors()
% 按独立 X/Y 的 I/Q 通道逐拍重放 ADC 输入，复位、有效位和抽取相位与旧版一致。
% 以下局部函数直接从当前模型提取。只在写文件时按原有 Q22 和 Q24 列序输出。
addpath(fullfile(pwd,'..','..','..'));
p=HRG_WA_v46_params();
a=readmatrix('dsp_vectors.txt','FileType','text');
f=fopen('model_vectors.txt','w'); assert(f>=0); cleanup=onCleanup(@() fclose(f));
count=0; outputs=0;
for k=1:size(a,1)
 if a(k,1)==0
  st.ncoPhaseWord=0; st.bittrueNcoWrapCount=0;
  st.cicInt=zeros(4,p.asic.cicStages); st.cicCombDelay=zeros(4,p.asic.cicStages);
  st.firDelay=zeros(4,numel(p.asic.firCoefficients));
  st.bittrueCicValidCount=0; st.bittrueFirValidCount=0; count=0;
 elseif a(k,2)
  st.ncoFrequencyHz=a(k,5)*p.sim.fsAdc/2^32;
  [co,si,st]=local_integer_nco_step(st,p,1/p.sim.fsAdc);
  x=a(k,3)/2^16; y=a(k,4)/2^16;
  wl=p.asic.mixerWordLength; fl=p.asic.mixerFractionLength;
  xi=local_fixed(2*x*co,wl,fl); xq=local_fixed(2*x*si,wl,fl);
  yi=local_fixed(2*y*co,wl,fl); yq=local_fixed(2*y*si,wl,fl);
  count=count+1;
  [ci,cq,di,dq,valid,st,~]=local_cic_update(xi,xq,yi,yq,st,p,mod(count,40)==0,40);
  if valid
   [Cx,Sx,Cy,Sy,~,st]=local_fir_update(ci,cq,di,dq,st,p);
   wl=p.asic.demodWordLength; fl=p.asic.demodFractionLength;
   Cx=local_fixed(Cx,wl,fl); Sx=local_fixed(Sx,wl,fl);
   Cy=local_fixed(Cy,wl,fl); Sy=local_fixed(Sy,wl,fl);
   [E,Q,R,S,L,~]=local_invariants(Cx,Sx,Cy,Sy,p);
   fprintf(f,'%.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f\n',...
    Cx*2^22,Sx*2^22,Cy*2^22,Sy*2^22,E*2^24,Q*2^24,R*2^24,S*2^24,L*2^24);
   outputs=outputs+1;
  end
 end
end
fprintf('MATLAB_GOLDEN_OUTPUTS=%d\n',outputs);
if isfile('pi_vectors.txt')
 a=readmatrix('pi_vectors.txt','FileType','text');
 fp=fopen('model_pi_vectors.txt','w');assert(fp>=0);piCleanup=onCleanup(@() fclose(fp));
 for k=1:size(a,1)
  [command,integrator]=local_pi_aw(a(k,1)/2^24,a(k,2)/2^30,a(k,3)/2^16,a(k,4)/2^16,...
   a(k,5)/2^30,a(k,6)/2^30,a(k,7),true,.001);
  fprintf(fp,'%.0f %.0f\n',round(integrator*2^30),round(command*2^30));
 end
 fprintf('MATLAB_PI_OUTPUTS=%d\n',size(a,1));
end
end

function [ncoCos, ncoSin, st] = local_integer_nco_step(st, p, TsAdc) % 执行V4.4整数NCO相位累加和幅度量化。
phaseModulus = 2 ^ p.asic.ncoPhaseBits; % 计算整数相位累加器模数。
phaseIncrement = round(st.ncoFrequencyHz * TsAdc * phaseModulus); % 把NCO频率控制字转换为本ADC拍整数相位增量。
previousWord = st.ncoPhaseWord; % 保存更新前相位字用于回卷检测。
st.ncoPhaseWord = mod(st.ncoPhaseWord + phaseIncrement, phaseModulus); % 按模加法推进整数NCO相位累加器。
if st.ncoPhaseWord < previousWord % 判断本拍是否跨过相位累加器零点。
    st.bittrueNcoWrapCount = st.bittrueNcoWrapCount + 1; % 累加整数NCO回卷次数。
end % 结束NCO回卷计数。
st.ncoPhase = 2 * pi * st.ncoPhaseWord / phaseModulus; % 把整数相位字映射为诊断用弧度相位。
amplitudeScale = 2 ^ (p.asic.ncoAmplitudeBits - 1) - 1; % 计算NCO幅度量化满刻度。
ncoCos = round(cos(st.ncoPhase) * amplitudeScale) / amplitudeScale; % 量化余弦参考，等效硬件CORDIC/LUT幅度输出。
ncoSin = round(sin(st.ncoPhase) * amplitudeScale) / amplitudeScale; % 量化正弦参考，等效硬件CORDIC/LUT幅度输出。
end % 结束整数NCO函数。


function [cicCx, cicSx, cicCy, cicSy, valid, st, saturated] = local_cic_update(mixCx, mixSx, mixCy, mixSy, st, p, decimateNow, decimationRatio) % 执行V4.4四路CIC积分器、抽取和梳状器更新。
saturated = false; % 初始化本样本CIC Q格式饱和标志。
valid = false; % 默认当前ADC样本未到抽取时刻。
out = zeros(4, 1); % 初始化CIC抽取输出。
for stage = 1:p.asic.cicStages % 遍历CIC积分器级联。
    if stage == 1 % 判断是否为第一级积分器。
        inputVector = [mixCx; mixSx; mixCy; mixSy]; % 第一级直接接收混频乘积。
    else % 处理后续积分器。
        inputVector = st.cicInt(:, stage - 1); % 后续级接收前一级积分器输出。
    end % 结束积分器输入选择。
    st.cicInt(:, stage) = st.cicInt(:, stage) + inputVector; % 执行积分器累加。
    [st.cicInt(:, stage), satStage] = local_fixed_vector(st.cicInt(:, stage), p.asic.cicWordLength, p.asic.cicFractionLength); % 对积分器寄存器执行Q格式量化。
    saturated = saturated || satStage; % 合并积分器级饱和状态。
end % 结束CIC积分器级联。
if decimateNow % 判断当前ADC样本是否到达控制域抽取边界。
    combVector = st.cicInt(:, end); % 读取末级积分器输出作为梳状器输入。
    for stage = 1:p.asic.cicStages % 遍历CIC梳状器级联。
        delayedVector = st.cicCombDelay(:, stage); % 读取当前梳状器延迟寄存器。
        differenceVector = combVector - delayedVector; % 执行一阶差分梳状运算。
        st.cicCombDelay(:, stage) = combVector; % 更新当前梳状器延迟寄存器。
        combVector = differenceVector; % 把差分结果送往下一级梳状器。
        [combVector, satStage] = local_fixed_vector(combVector, p.asic.cicWordLength, p.asic.cicFractionLength); % 对梳状器输出执行Q格式量化。
        saturated = saturated || satStage; % 合并梳状器级饱和状态。
    end % 结束CIC梳状器级联。
    cicGain = max((decimationRatio * p.asic.cicDifferentialDelay) ^ p.asic.cicStages, eps); % 计算CIC直流增益。
    out = combVector / cicGain; % 对CIC抽取结果执行直流增益归一化，保持与V4.3块平均解调量一致。
    [out, satNorm] = local_fixed_vector(out, p.asic.firWordLength, p.asic.firFractionLength); % 把CIC归一化输出送入FIR输入Q格式。
    saturated = saturated || satNorm; % 合并归一化输出饱和状态。
    valid = true; % 标记本控制拍CIC输出有效。
    st.bittrueCicValidCount = st.bittrueCicValidCount + 1; % 累加CIC有效输出计数。
end % 结束抽取边界处理。
cicCx = out(1); cicSx = out(2); cicCy = out(3); cicSy = out(4);
end % 结束CIC更新函数。


function [firCx, firSx, firCy, firSy, saturated, st] = local_fir_update(cicCx, cicSx, cicCy, cicSy, st, p) % 执行V4.4 CIC后FIR补偿滤波。
coefficients = p.asic.firCoefficients(:); % 读取FIR列向量系数。
st.firDelay = [[cicCx; cicSx; cicCy; cicSy], st.firDelay(:, 1:end - 1)]; % 推入四路FIR抽头延迟线。
out = st.firDelay * coefficients; % 对四路数据共享同一组FIR系数执行乘加。
[out, saturated] = local_fixed_vector(out, p.asic.firWordLength, p.asic.firFractionLength); % 按FIR输出Q格式量化。
firCx = out(1); firSx = out(2); firCy = out(3); firSy = out(4);
st.bittrueFirValidCount = st.bittrueFirValidCount + 1; % 累加FIR有效输出计数。
end % 结束FIR更新函数。


function [measE, measQ, measR, measS, measL, saturated] = local_invariants(Cx, Sx, Cy, Sy, p) % 由Cx、Sx、Cy和Sy构造全角控制需要的五个不变量。

measE = Cx ^ 2 + Sx ^ 2 + Cy ^ 2 + Sy ^ 2; % 计算主驻波与正交波总能量不变量。
measQ = 2 * (Cx * Sy - Cy * Sx); % 计算主驻波与正交波耦合不变量。
measR = Cx ^ 2 + Sx ^ 2 - Cy ^ 2 - Sy ^ 2; % 计算包含cos(4theta)的驻波方位不变量。
measS = 2 * (Cx * Cy + Sx * Sy); % 计算包含sin(4theta)的驻波方位不变量。
measL = 2 * (Cx * Sx + Cy * Sy); % 计算谐振载波与NCO之间的频率相位误差信号。
saturated = false; % 初始化不变量定点饱和标志。
if p.asic.fixedEnable % 判断是否启用不变量数据路径的定点约束。
    [measE, sat1] = local_fixed(measE, p.asic.invariantWordLength, p.asic.invariantFractionLength); % 量化能量不变量。
    [measQ, sat2] = local_fixed(measQ, p.asic.invariantWordLength, p.asic.invariantFractionLength); % 量化正交不变量。
    [measR, sat3] = local_fixed(measR, p.asic.invariantWordLength, p.asic.invariantFractionLength); % 量化余弦方位不变量。
    [measS, sat4] = local_fixed(measS, p.asic.invariantWordLength, p.asic.invariantFractionLength); % 量化正弦方位不变量。
    [measL, sat5] = local_fixed(measL, p.asic.invariantWordLength, p.asic.invariantFractionLength); % 量化相位误差信号。
    saturated = sat1 || sat2 || sat3 || sat4 || sat5; % 合并五条数据路径的定点饱和标志。
end % 结束不变量定点量化判断。
end % 结束不变量计算函数。


function [y, saturated] = local_fixed_vector(x, wordLength, fractionLength) % 对向量逐元素执行有符号Q格式量化与饱和。
y = zeros(size(x)); % 预分配输出向量。
saturated = false; % 初始化向量饱和标志。
for idx = 1:numel(x) % 遍历向量所有元素。
    [y(idx), sat] = local_fixed(x(idx), wordLength, fractionLength); % 对当前元素执行定点量化。
    saturated = saturated || sat; % 汇总任一元素饱和状态。
end % 结束向量元素循环。
end % 结束向量Q格式量化函数。


function [y, saturated] = local_fixed(x, wordLength, fractionLength) % 执行有符号二进制定点舍入与饱和。
step = 2 ^ (-fractionLength); % 计算定点格式的最小量化步长。
minimum = -2 ^ (wordLength - fractionLength - 1); % 计算有符号定点数的最小可表示值。
maximum = 2 ^ (wordLength - fractionLength - 1) - step; % 计算有符号定点数的最大可表示值。
rounded = round(x / step) * step; % 将输入舍入到最近的定点量化格点。
[y, saturated] = local_clip(rounded, minimum, maximum); % 对舍入结果执行定点范围饱和。
end % 结束定点量化函数。


function [y, saturated] = local_clip(x, lower, upper) % 将标量或向量限制在给定上下界内。
y = min(max(x, lower), upper); % 执行逐元素上下界限制。
saturated = any(x(:) < lower(:)) || any(x(:) > upper(:)); % 判断任一元素是否发生限幅。
end % 结束通用限幅函数。


function [output, integrator, integratorSaturated, outputSaturated, antiWindupActive] = local_pi_aw(errorSignal, integrator, kp, ki, integratorLimit, outputLimit, backCalculationGain, antiWindupEnable, Ts) % 执行条件积分、反算、积分限幅和输出限幅完整PI抗饱和算法。
candidateIntegrator = integrator + errorSignal * Ts; % 先按常规离散积分生成候选积分器状态。
[candidateIntegrator, firstIntegratorSaturation] = local_clip(candidateIntegrator, -abs(integratorLimit), abs(integratorLimit)); % 对候选积分器施加物理状态限幅。
unsaturatedOutput = kp * errorSignal + ki * candidateIntegrator; % 计算尚未执行输出限幅的候选PI控制量。
[saturatedOutput, firstOutputSaturation] = local_clip(unsaturatedOutput, -abs(outputLimit), abs(outputLimit)); % 对候选PI控制量施加执行范围限幅。
drivesPositiveSaturation = unsaturatedOutput > abs(outputLimit) && errorSignal > 0; % 判断当前误差是否会把正向饱和进一步推深。
drivesNegativeSaturation = unsaturatedOutput < -abs(outputLimit) && errorSignal < 0; % 判断当前误差是否会把负向饱和进一步推深。
conditionalHold = antiWindupEnable && (drivesPositiveSaturation || drivesNegativeSaturation); % 形成饱和方向条件积分冻结标志。
if conditionalHold % 判断是否应撤销本拍常规误差积分。
    candidateIntegrator = integrator; % 撤销会加深输出饱和的误差积分增量。
    unsaturatedOutput = kp * errorSignal + ki * candidateIntegrator; % 使用冻结后的积分器重新计算未限幅输出。
    [saturatedOutput, firstOutputSaturation] = local_clip(unsaturatedOutput, -abs(outputLimit), abs(outputLimit)); % 重新计算冻结后的输出饱和状态。
end % 结束条件积分冻结处理。
backCalculationActive = antiWindupEnable && firstOutputSaturation && abs(ki) > eps; % 判断输出饱和时是否允许执行反算泄放。
if backCalculationActive % 判断是否执行输出饱和误差反算。
    candidateIntegrator = candidateIntegrator + backCalculationGain * (saturatedOutput - unsaturatedOutput) / ki * Ts; % 把执行器无法实现的输出差值反算到积分器状态。
end % 结束反算抗饱和处理。
[integrator, secondIntegratorSaturation] = local_clip(candidateIntegrator, -abs(integratorLimit), abs(integratorLimit)); % 对条件积分与反算后的积分器执行最终限幅。
unsaturatedOutput = kp * errorSignal + ki * integrator; % 使用最终积分器重新计算PI控制量。
[output, outputSaturated] = local_clip(unsaturatedOutput, -abs(outputLimit), abs(outputLimit)); % 对最终PI控制量执行输出限幅。
integratorSaturated = firstIntegratorSaturation || secondIntegratorSaturation; % 汇总候选与最终积分器限幅事件。
antiWindupActive = conditionalHold || backCalculationActive; % 汇总条件积分冻结与反算抗饱和动作状态。
end % 结束完整PI抗饱和算法函数。

