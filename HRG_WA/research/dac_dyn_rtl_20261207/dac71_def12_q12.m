function [u,s,trace]=dac71_def12_q12(raw,s,p,captureTrace)
% 第71号纯整数Q12动态感知误差反馈DAC调制器（D-EF12）及物理模拟输出级模型。
% 职责：
%   1. 数字端全程采用与Verilog RTL（hrg_dac_def12_q12.v）逐比特一致的Q12整数算术：
%      - 1 Q12-LSB = 2^-12 LSB12 = 2^-24 V，与 hrg_five_digital.v 的 Q24 电压原生对齐；
%      - 跨窗冻结二阶带通误差反馈：ah = 2*h - floor(h/16384) - floor(h/1048576)；
%      - 独立开环标定静态查表 dhat_q12（[-2048,2047]）与4个独立阶跃标定动态参数
%        (gamma_rise_q12, gamma_fall_q12, ginv_rise_q12, ginv_fall_q12) 嵌入误差反馈环；
%      - 每帧驱动窗首拍（k=1）将动态历史 y_prev/q_prev/seg_prev 归零，对应模拟DAC从0V切入。
%   2. 模拟端施加数字环不可见的真实物理静态INL（P4分段~1 LSB）、非对称RC动态建立、
%      主进位段毛刺及关断窗跨帧泄漏/直流失调。
%   3. captureTrace=true 时导出每拍Q12输入、输出码与中间状态，供Vivado xsim RTL零差对拍。
if nargin<4,captureTrace=false;end
if isempty(s)
    s=struct('z1_int',[0 0],'z2_int',[0 0],'frames',0,'clipped_samples',0, ...
        'peak_error_state_LSB',0,'carrier_sum_sq_V2',0,'sample_sum_sq_V2',0, ...
        'carrier_sum_V',zeros(2,2),'last_frame_end_V',[0 0]);
end

lsb=p.step; % 2^-12 V
lo=-2048;hi=2047;
scale=4096;halfScale=2048;
nSamp=size(raw,1);
% 转换为精确Q24伏特（即Q12-LSB整数）
v_int=round((raw/lsb)*scale);
code=zeros(nSamp,2);
clips=0;

z1i=s.z1_int;
z2i=s.z2_int;
peak=s.peak_error_state_LSB;
dhat=p.dhat_q12; % 4096x2 整数，单位 2^-12 LSB
calEn=p.cal_en;
dynEn=p.dyn_en;
glCalEn=p.glitch_cal_en;
gR_q=p.gamma_rise_q12;
gF_q=p.gamma_fall_q12;
giR_q=p.ginv_rise_q12;
giF_q=p.ginv_fall_q12;
gl_q=p.glitch_q12;

if captureTrace
    trace=struct('v_int',v_int,'code',zeros(nSamp,2),'z1_after',zeros(nSamp,2),'u_eff_int',zeros(nSamp,2));
else
    trace=[];
end

% --- 1. 数字侧：纯整数Q12 D-EF12（与Verilog逐拍零比特差） ---
for ch=1:2
    h=z1i(ch);
    g=z2i(ch);
    dt=dhat(:,ch);
    gRq=gR_q(ch);gFq=gF_q(ch);
    giRq=giR_q(ch);giFq=giF_q(ch);
    glq=gl_q(ch);
    yPrev=0; % 每帧驱动窗第0拍物理DAC从0V关断态起步
    qPrev=0;
    segPrev=0;
    for k=1:nSamp
        ah=2*h-floor(h/16384)-floor(h/1048576);
        w=v_int(k,ch)+ah-g;
        if dynEn
            duEst=w-yPrev;
            if duEst>=0
                wPre=w+floor((duEst*giRq)/scale);
            else
                wPre=w+floor((duEst*giFq)/scale);
            end
        else
            wPre=w;
        end
        q0=floor((wPre+halfScale)/scale);
        if q0<lo || q0>hi
            q0=max(lo,min(hi,q0));
        end
        if calEn
            d0=dt(q0-lo+1);
            q=floor((wPre-d0+halfScale)/scale);
        else
            q=q0;
        end
        if q<lo || q>hi
            clips=clips+1;
            q=max(lo,min(hi,q));
        end
        if calEn
            yHat=q*scale+dt(q-lo+1);
        else
            yHat=q*scale;
        end
        segNow=floor(q/64);
        if dynEn
            dy=yHat-yPrev;
            if dy>=0
                uEff=yHat-floor((dy*gRq)/scale);
            else
                uEff=yHat-floor((dy*gFq)/scale);
            end
        else
            uEff=yHat;
        end
        if glCalEn && (segNow~=segPrev)
            if q>qPrev
                uEff=uEff+glq;
            elseif q<qPrev
                uEff=uEff-glq;
            end
        end
        code(k,ch)=q;
        g=h;
        h=w-uEff;
        yPrev=yHat;
        qPrev=q;
        segPrev=segNow;
        if captureTrace
            trace.code(k,ch)=q;
            trace.z1_after(k,ch)=h;
            trace.u_eff_int(k,ch)=uEff;
        end
        ahAbs=abs(h)/scale;
        if ahAbs>peak,peak=ahAbs;end
    end
    z1i(ch)=h;
    z2i(ch)=g;
end
s.z1_int=z1i;
s.z2_int=z2i;
s.peak_error_state_LSB=peak;
s.clipped_samples=s.clipped_samples+clips;

% --- 2. 模拟侧：真实物理DAC静态传递误差（数字环不可见） ---
u=zeros(nSamp,2);
for ch=1:2
    u(:,ch)=lsb*(code(:,ch)+p.delta_true(code(:,ch)-lo+1,ch));
end

% --- 3. 模拟侧：非对称RC动态建立 + 主进位段毛刺 ---
if p.phys_settling_en || p.phys_glitch_en
    Ts=p.Ts;
    if p.phys_settling_en
        gR=(p.tau_rise_s/Ts).*(1-exp(-Ts./p.tau_rise_s));
        gF=(p.tau_fall_s/Ts).*(1-exp(-Ts./p.tau_fall_s));
    else
        gR=[0 0];gF=[0 0];
    end
    if p.phys_glitch_en
        glV=p.major_carry_glitch_V;
    else
        glV=[0 0];
    end
    uDyn=u;
    for ch=1:2
        uPrev=0;cPrev=0;segPrev=0;
        for k=1:nSamp
            uk=u(k,ch);ck=code(k,ch);
            du=uk-uPrev;
            if du>=0
                uEff=uk-gR(ch)*du;
            else
                uEff=uk-gF(ch)*du;
            end
            segNow=floor(ck/64);
            if segNow~=segPrev
                uEff=uEff+glV(ch)*sign(ck-cPrev);
            end
            uDyn(k,ch)=uEff;
            uPrev=uk;cPrev=ck;segPrev=segNow;
        end
    end
    u=uDyn;
end

% --- 4. 模拟侧：关断窗跨帧泄漏与差分直流失调 ---
if p.phys_leakage_en
    decay=p.leakage_decay_vec;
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
