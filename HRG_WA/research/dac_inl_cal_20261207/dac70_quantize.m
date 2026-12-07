function [u,s]=dac70_quantize(raw,s,p)
% 第70号跨窗冻结二阶带通误差反馈DAC模型（支持独立标定LUT预失真、真定点整数算术、
% 非对称动态建立与进位毛刺、以及关断窗泄漏/直流失调）。
% 职责：接收一帧驱动窗800x2的理想模拟电压raw（单位V），在数字端仅依据独立离线标定表
% delta_hat执行跨窗冻结误差反馈，随后按真实物理DAC表delta_true及动态建立/泄漏产出实际电压u。
% 关键约定：
%   1. 当 delta_hat==0 且 fxp_frac_bits==0 时，数字端与 timing68_quantize 逐拍比特完全等价。
%   2. 驱动关断期间（帧内其余2400拍）保持两级误差状态 z1/z2 不清零、不推进。
%   3. 单位：raw、u、step 为 V；delta_hat、delta_true 为当前档 LSB；时间常数 tau 为 s。

if isempty(s)
    s=struct('z1',[0 0],'z2',[0 0],'z1_int',[0 0],'z2_int',[0 0], ...
        'frames',0,'clipped_samples',0,'peak_error_state_LSB',0, ...
        'carrier_sum_sq_V2',0,'sample_sum_sq_V2',0,'carrier_sum_V',zeros(2,2), ...
        'last_frame_end_V',[0 0]);
end

lsb=p.step;
lo=p.low_code;
hi=p.high_code;
nSamp=size(raw,1);
v=raw/lsb;
code=zeros(nSamp,2);
clips=0;

% --- 1. 数字侧：跨窗冻结二阶误差反馈 + 独立标定DAC电平查表 ---
if p.shape
    if p.fxp_frac_bits>0
        % 真定点整数算术实现（对应RTL移位加，无浮点反馈乘法）：
        % Q(fxp_frac_bits) 表示小数位宽，系数 a = 2 - 2^-14 - 2^-20 用算术右移floor实现。
        F=p.fxp_frac_bits;
        scale=2^F;
        halfScale=scale/2;
        yhat_int=p.yhat_int; % 预量化后的(4096x2)整数表，单位 2^-F LSB
        z1i=s.z1_int;
        z2i=s.z2_int;
        peak=s.peak_error_state_LSB;
        v_int=round(v*scale);
        for ch=1:2
            hi_s=z1i(ch);
            gi_s=z2i(ch);
            ytab=yhat_int(:,ch);
            for k=1:nSamp
                ah=2*hi_s-floor(hi_s/16384)-floor(hi_s/1048576);
                wi=v_int(k,ch)+ah-gi_s;
                q0=floor((wi+halfScale)/scale);
                if q0<lo || q0>hi
                    clips=clips+1;
                    q0=max(lo,min(hi,q0));
                end
                best_q=q0;
                best_err=abs(wi-ytab(q0-lo+1));
                if q0>lo
                    ec=abs(wi-ytab(q0-lo));
                    if ec<best_err,best_err=ec;best_q=q0-1;end
                end
                if q0<hi
                    ec=abs(wi-ytab(q0-lo+2));
                    if ec<best_err,best_q=q0+1;end
                end
                code(k,ch)=best_q;
                gi_s=hi_s;
                hi_s=wi-ytab(best_q-lo+1);
                ahAbs=abs(hi_s)/scale;
                if ahAbs>peak,peak=ahAbs;end
            end
            z1i(ch)=hi_s;
            z2i(ch)=gi_s;
        end
        s.z1_int=z1i;
        s.z2_int=z2i;
        s.z1=z1i/scale;
        s.z2=z2i/scale;
        s.peak_error_state_LSB=peak;
    else
        % 双精度浮点误差反馈（含独立标定电平 y_hat = q + delta_hat(q)）
        z1=s.z1;
        z2=s.z2;
        peak=s.peak_error_state_LSB;
        a=p.coefficient;
        y_hat=p.y_hat;
        hasCal=p.has_cal;
        for ch=1:2
            h=z1(ch);
            g=z2(ch);
            ytab=y_hat(:,ch);
            for k=1:nSamp
                w=v(k,ch)+a*h-g;
                q0=round(w);
                if q0<lo || q0>hi
                    clips=clips+1;
                    q0=max(lo,min(hi,q0));
                end
                if hasCal
                    % 3点邻域精搜最近标定电平，保证非单调或>0.5 LSB分段跳变时误差最小
                    best_q=q0;
                    best_err=abs(w-ytab(q0-lo+1));
                    if q0>lo
                        ec=abs(w-ytab(q0-lo));
                        if ec<best_err,best_err=ec;best_q=q0-1;end
                    end
                    if q0<hi
                        ec=abs(w-ytab(q0-lo+2));
                        if ec<best_err,best_q=q0+1;end
                    end
                    q=best_q;
                    y_actual_est=ytab(q-lo+1);
                else
                    q=q0;
                    y_actual_est=q;
                end
                code(k,ch)=q;
                g=h;
                h=w-y_actual_est;
                if abs(h)>peak,peak=abs(h);end
            end
            z1(ch)=h;
            z2(ch)=g;
        end
        s.z1=z1;
        s.z2=z2;
        s.peak_error_state_LSB=peak;
    end
else
    % 静态量化对照分支（如16位静态DAC或理想连续驱动）
    if p.ideal_continuous
        u=min(hi*lsb,max(lo*lsb,raw));
        err=u-raw;
        projection=p.project*err;
        s.frames=s.frames+1;
        s.carrier_sum_sq_V2=s.carrier_sum_sq_V2+sum(projection.^2,'all');
        s.sample_sum_sq_V2=s.sample_sum_sq_V2+sum(err.^2,'all');
        s.carrier_sum_V=s.carrier_sum_V+projection;
        return
    end
    code=round(v);
    clips=nnz(code<lo | code>hi);
    code=min(hi,max(lo,code));
end
s.clipped_samples=s.clipped_samples+clips;

% --- 2. 模拟侧：真实物理DAC静态传递误差（数字环不可见） ---
u=zeros(nSamp,2);
for ch=1:2
    u(:,ch)=lsb*(code(:,ch)+p.delta_true(code(:,ch)-lo+1,ch));
end

% --- 3. 模拟侧可选：非对称动态RC建立误差 + 主进位段切换毛刺 ---
if p.settling_en
    Ts=p.Ts;
    tauR=p.tau_rise_s;
    tauF=p.tau_fall_s;
    gR=(tauR/Ts).*(1-exp(-Ts./tauR));
    gF=(tauF/Ts).*(1-exp(-Ts./tauF));
    glitchV=p.major_carry_glitch_V;
    uDyn=u;
    for ch=1:2
        uPrev=0; % 驱动窗起始时DAC从关断0电平切入
        cPrev=0;
        segPrev=0;
        for k=1:nSamp
            uk=u(k,ch);
            ck=code(k,ch);
            du=uk-uPrev;
            if du>=0
                uEff=uk-gR(ch)*du;
            else
                uEff=uk-gF(ch)*du;
            end
            segNow=floor(ck/64);
            if segNow~=segPrev
                uEff=uEff+glitchV(ch)*sign(ck-cPrev);
            end
            uDyn(k,ch)=uEff;
            uPrev=uk;
            cPrev=ck;
            segPrev=segNow;
        end
    end
    u=uDyn;
end

% --- 4. 模拟侧可选：关断窗残余跨帧泄漏与差分直流平台失调 ---
if p.leakage_en
    decay=p.leakage_decay_vec; % 800x1 指数衰减包络
    for ch=1:2
        u(:,ch)=u(:,ch)+p.dc_offset_V(ch)+p.bleed_ratio(ch)*s.last_frame_end_V(ch)*decay;
    end
end
s.last_frame_end_V=u(end,:);

% --- 5. 统计实际施加电压相对理想指令的6.8 kHz载波投影误差与全频段RMS ---
err=u-raw;
projection=p.project*err;
s.frames=s.frames+1;
s.carrier_sum_sq_V2=s.carrier_sum_sq_V2+sum(projection.^2,'all');
s.sample_sum_sq_V2=s.sample_sum_sq_V2+sum(err.^2,'all');
s.carrier_sum_V=s.carrier_sum_V+projection;
end
