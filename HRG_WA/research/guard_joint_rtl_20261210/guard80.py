"""第80号因果参考相移隔离、时间对齐箱式 I/Q 双源门控、盲角独立发布门槛与加速恢复模块。
严格按已冻结协议 timing80_protocol.json 实现，零接触任何测试/留出集调参：
  1. 有界斜率 EWMA + 干净锚点参考隔离器（修复 #79 阶跃 m+1 / 毛刺 m+2 干净区间误锁死，
     捕获斜坡掩蔽负毛刺，并在盲角真实持续频差阶跃下于 m+2 自动重同步而非永久锁死）；
  2. 复用双 204 帧滑窗的箱式 I/Q (H2+H1, 中心距 425 帧参考窗仅 5.3 ms) 自适应双源新息门控：
     在强可观测角 (s_box >= taper_high_sensitivity) 下同时完成“微幅参考故障剔除 (±0.6 mrad)”
     与“真实物理频差脉冲/阶跃互证放行”；
  3. 复用已冻结标定表 timing76_fit.json 的 taper_high_sensitivity 作为参考不可用时的独立 I/Q
     发布下限（零新魔数，彻底消除 9.125 deg 边缘噪声发布）；
  4. 冷启动 816 帧 / 故障后恢复 G_rec=680 帧（固定 816 帧 OLS 窗，边界泄漏仅 7.4%，零白噪声放大）。
"""
import math
import numpy as np

HZ = 1700
IQ_WIDTH = 408
HALF_W = 204
REF_PERIOD = 425
REF_FIRST_EDGE = 637
GUARD_COLD = 816
GUARD_REC_DEFAULT = 680

# 冻结的 #80 单通道有界斜率保护与箱式双源门控常数（与 timing80_protocol.json 一一对应）
SC_THRESH_MHZ = 0.65
SC_SLOPE_CAP_MHZ = 0.20
SC_EWMA_ALPHA = 0.50
# v2 结构性缺陷修复：取消 dt=2 时的 +0.15 容差膨胀（避免 ±1.2 mrad=0.764 mHz 反向毛刺 m+1 被误接收污染锚点），
# 并将平台一致性重同步门限由 consec>=2 降至 consec>=1（真毛刺反向跳变 2*G>=1.53>>0.65 绝不误触发）。
SC_CURV_MARGIN_MHZ = 0.0
SC_RESYNC_CONSEC = 1
SC_RESYNC_AGREE_MHZ = 0.65

BOX_SIGMA_MULT = 6.0
BOX_CURV_MARGIN_MHZ = 0.12
BOX_GATE_MIN_MHZ = 0.30
BOX_GATE_MAX_MHZ = 1.20
LIN_GATE_MHZ = 1.20

Z_DEFAULT_MRAD_S = 0.08485160462989885
D_DEFAULT_MRAD_S = 0.006774163644984639


def moving_sum(x, w):
    c = np.concatenate(([0.0], np.cumsum(x, dtype=np.float64)))
    return c[w:] - c[:-w]


def basis_1d(az):
    return np.column_stack((
        np.ones_like(az), np.cos(az), np.sin(az),
        np.cos(2.0 * az), np.sin(2.0 * az),
    ))


def basis_2d_compact(az, ph2):
    ca = np.cos(az)
    sa = np.sin(az)
    cp = np.cos(ph2)
    sp = np.sin(ph2)
    return np.column_stack((
        np.ones_like(az), ca, sa,
        np.cos(2.0 * az), np.sin(2.0 * az),
        ca * cp, ca * sp, sa * cp, sa * sp,
    ))


def basis_ang_2phi(az, ph2):
    ca = np.cos(az)
    sa = np.sin(az)
    cp = np.cos(ph2)
    sp = np.sin(ph2)
    return np.column_stack((cp, sp, ca * cp, ca * sp, sa * cp, sa * sp))


def iir_dph2_filter(ph2):
    """与 Gyro/SDM/IIR.slx 及 RTL hrg_five_tdm_core.v 逐拍一致的 1 阶位移 IIR (alpha = 1/64)。"""
    d = np.r_[0.0, np.arctan2(np.sin(np.diff(ph2)), np.cos(np.diff(ph2)))]
    out = np.zeros_like(d)
    y = 0.0
    for i in range(1, len(d)):
        y += (d[i] - y) / 64.0
        out[i] = y
    return out


def iq_dual_window(az, s3, cal):
    """从同一组双 204 帧 CIC 累加和同时输出：
      - 零斜坡滞后线性趋势 I/Q: (3*H2 - H1)/(3*den_H2 - den_H1)
      - 时间对齐箱式 I/Q:       (H2 + H1)/(den_H2 + den_H1)（中心距 425 帧参考窗仅 5.3 ms）
    """
    n = len(s3)
    w_s3 = np.asarray(cal["s3"], dtype=np.float64)
    X1 = basis_1d(az)
    h = X1 @ w_s3
    slope = (h[:, 2] - h[:, 0]) / 12.0
    res = s3 - h[:, 1]

    num204 = moving_sum(res, HALF_W)
    den204 = moving_sum(slope, HALF_W)
    num_h2 = num204[HALF_W:]
    num_h1 = num204[:-HALF_W]
    den_h2 = den204[HALF_W:]
    den_h1 = den204[:-HALF_W]

    k_min = float(cal["min_sensitivity"])

    # 线性趋势 (3*H2 - H1)
    en = 3.0 * num_h2 - num_h1
    ed = 3.0 * den_h2 - den_h1
    s_lin = np.zeros(n, dtype=np.float64)
    s_lin[IQ_WIDTH - 1:] = np.abs(ed) / float(IQ_WIDTH)
    f_lin = np.full(n, 50.0, dtype=np.float64)
    obs_l = np.abs(ed) >= k_min * IQ_WIDTH
    tl = np.full(len(ed), 50.0, dtype=np.float64)
    tl[obs_l] = 50.0 + en[obs_l] / ed[obs_l]
    f_lin[IQ_WIDTH - 1:] = tl
    ok_lin = np.zeros(n, dtype=bool)
    ok_lin[IQ_WIDTH - 1:] = obs_l & np.isfinite(tl) & (np.abs(tl - 50.0) <= 6.0)

    # 箱式 (H2 + H1)
    bn = num_h2 + num_h1
    bd = den_h2 + den_h1
    s_box = np.zeros(n, dtype=np.float64)
    s_box[IQ_WIDTH - 1:] = np.abs(bd) / float(IQ_WIDTH)
    f_box = np.full(n, 50.0, dtype=np.float64)
    obs_b = np.abs(bd) >= k_min * IQ_WIDTH
    tb = np.full(len(bd), 50.0, dtype=np.float64)
    tb[obs_b] = 50.0 + bn[obs_b] / bd[obs_b]
    f_box[IQ_WIDTH - 1:] = tb
    ok_box = np.zeros(n, dtype=bool)
    ok_box[IQ_WIDTH - 1:] = obs_b & np.isfinite(tb) & (np.abs(tb - 50.0) <= 6.0)

    return f_lin, s_lin, ok_lin, f_box, s_box, ok_box


def ols_slope_scalar(x, w):
    """与原生 Simulink 标量零阶/一阶矩递推逐样点等价的严格因果 OLS 斜率 (mrad/s)。"""
    x = np.asarray(x, dtype=np.float64)
    n = len(x)
    scale = 1700.0e3 * 12.0 / float(w * (w * w - 1))
    half = 0.5 * (w - 1)
    # 向量化零阶矩 U 与年龄一阶矩 T（零填充前 w 帧，与 Simulink Delay/UnitDelay 初值 0 严格一致）
    x_pad = np.concatenate((np.zeros(w, dtype=np.float64), x))
    idx = np.arange(len(x_pad), dtype=np.float64)
    s1 = np.concatenate(([0.0], np.cumsum(x_pad, dtype=np.float64)))
    s2 = np.concatenate(([0.0], np.cumsum(idx * x_pad, dtype=np.float64)))
    k = np.arange(n, dtype=np.float64)
    U = s1[w + 1 : w + 1 + n] - s1[1 : 1 + n]
    S2_win = s2[w + 1 : w + 1 + n] - s2[1 : 1 + n]
    # T[k] = sum_{i=k+1}^{k+w} (k + w - i) * x_pad[i]
    T = (k + w) * U - S2_win
    return (half * U - T) * scale


def estimate80(az, s3, phi2, f_ref, ref_valid_in, raw_ang, cal,
               guard_en=True, g_rec=GUARD_REC_DEFAULT,
               z_thr=Z_DEFAULT_MRAD_S, d_thr=D_DEFAULT_MRAD_S,
               curv_margin=SC_CURV_MARGIN_MHZ, resync_consec=SC_RESYNC_CONSEC):
    """第80号完整因果估计链（显式 1D 标量信号接口，与 MATLAB split80_estimate.m 及
    Simulink hrg_wa80_native.slx 逐拍等价）。
    """
    az = np.asarray(az, dtype=np.float64)
    s3 = np.asarray(s3, dtype=np.float64)
    phi2 = np.asarray(phi2, dtype=np.float64)
    f_ref = np.asarray(f_ref, dtype=np.float64)
    ref_valid_in = np.asarray(ref_valid_in, dtype=np.float64)
    raw_ang = np.asarray(raw_ang, dtype=np.float64)
    n = len(az)

    f_lin, s_lin, ok_lin, f_box, s_box, ok_box = iq_dual_window(az, s3, cal)

    k_min = float(cal["min_sensitivity"])
    k_hi = float(cal["taper_high_sensitivity"])
    sig_s3 = float(cal["sigma_s3_frame"])
    sig_ref = float(cal["sigma_ref_mHz"])
    sqrt408 = math.sqrt(float(IQ_WIDTH))

    v_raw = (ref_valid_in > 0.5) & np.isfinite(f_ref) & (np.abs(f_ref - 50.0) <= 6.0)
    val_safe = np.where(v_raw, f_ref, 50.0)

    # 1. 统一因果 425 帧边缘状态机（单通道有界斜率锚点 + 箱式 I/Q 互证/剔除）
    ref_isolated = np.zeros(n, dtype=bool)
    box_corrob = np.zeros(n, dtype=bool)
    sc_resync = np.zeros(n, dtype=bool)
    pred_trace = np.full(n, 50.0, dtype=np.float64)

    has_anchor = False
    last_acc = 50.0
    steps_since = 1
    v_hat = 0.0
    consec_rej = 0
    prev_raw = 50.0
    prev_raw_valid = False

    iso_hold = False
    corrob_hold = False
    resync_hold = False
    pred_hold = 50.0

    for k in range(n):
        if k >= REF_FIRST_EDGE and ((k - REF_FIRST_EDGE) % REF_PERIOD == 0):
            if not guard_en:
                iso_hold = False
                corrob_hold = False
                resync_hold = False
                pred_hold = val_safe[k]
            elif not v_raw[k]:
                iso_hold = False
                corrob_hold = False
                resync_hold = False
                pred_hold = 50.0
                has_anchor = False
                last_acc = 50.0
                steps_since = 1
                v_hat = 0.0
                consec_rej = 0
                prev_raw = 50.0
                prev_raw_valid = False
            else:
                val = float(val_safe[k])
                # 箱式双源门控（强可观测角 s_box >= k_hi）
                box_strong = bool(ok_box[k] and (s_box[k] >= k_hi))
                if box_strong:
                    sig_b = sig_s3 / (sqrt408 * float(s_box[k]))
                    sig_c = math.hypot(sig_b, sig_ref)
                    gate_b = min(BOX_GATE_MAX_MHZ, max(BOX_GATE_MIN_MHZ, BOX_SIGMA_MULT * sig_c + BOX_CURV_MARGIN_MHZ))
                    box_rej = abs(val - float(f_box[k])) > gate_b
                else:
                    box_rej = False

                # 单通道有界斜率预测 + 干净锚点 + 持续阶跃自动重同步
                if has_anchor:
                    dt = steps_since
                    sp = max(-SC_SLOPE_CAP_MHZ, min(SC_SLOPE_CAP_MHZ, v_hat))
                    pred = last_acc + sp * dt
                    tol = SC_THRESH_MHZ + float(curv_margin) * (dt - 1)
                    sc_exc = abs(val - pred) > tol
                    rs_ok = (consec_rej >= int(resync_consec)) and prev_raw_valid and (abs(val - prev_raw) <= SC_RESYNC_AGREE_MHZ)
                    sc_rej = sc_exc and (not rs_ok)
                else:
                    pred = val
                    sc_exc = False
                    rs_ok = False
                    sc_rej = False

                pred_hold = pred
                if box_strong:
                    iso_now = box_rej
                    corrob_hold = (not box_rej) and sc_exc
                    resync_hold = False
                else:
                    iso_now = sc_rej
                    corrob_hold = False
                    resync_hold = sc_exc and rs_ok

                iso_hold = iso_now
                if not iso_now:
                    if has_anchor and steps_since == 1:
                        v_hat = (1.0 - SC_EWMA_ALPHA) * v_hat + SC_EWMA_ALPHA * (val - last_acc)
                    else:
                        v_hat = 0.0
                    last_acc = val
                    has_anchor = True
                    steps_since = 1
                    consec_rej = 0
                else:
                    consec_rej += 1
                    steps_since += 1
                prev_raw = val
                prev_raw_valid = True

        ref_isolated[k] = iso_hold and v_raw[k] if guard_en else False
        box_corrob[k] = corrob_hold and v_raw[k] if guard_en else False
        sc_resync[k] = resync_hold and v_raw[k] if guard_en else False
        pred_trace[k] = pred_hold

    # 2. Fisher 局部加权融合 + 独立 I/Q 发布门槛 (s_lin >= k_hi)
    ramp = np.clip((s_lin - k_min) / (k_hi - k_min), 0.0, 1.0)
    j_iq = np.where(ok_lin, ramp * float(IQ_WIDTH) * (s_lin ** 2) / (5.0 * (sig_s3 ** 2)), 0.0)
    iq_standalone_ok = (ok_lin & (s_lin >= k_hi)) if guard_en else ok_lin

    ref_after_guard = v_raw & (~ref_isolated)
    innov_lin_ok = (~ok_lin) | (np.abs(val_safe - f_lin) <= LIN_GATE_MHZ)
    ref_use = ref_after_guard & innov_lin_ok

    inv_var_ref = 1.0 / (sig_ref ** 2)
    j_ref = np.where(ref_use, inv_var_ref, 0.0)
    j_iq_eff = np.where(ref_use | iq_standalone_ok, j_iq, 0.0)
    j_tot = j_iq_eff + j_ref
    has_j = j_tot > 0.0
    safe_j = np.where(has_j, j_tot, 1.0)
    f_fused = np.where(has_j, (j_iq_eff * np.where(ok_lin, f_lin, 0.0) + j_ref * np.where(ref_use, val_safe, 0.0)) / safe_j, 50.0)
    trusted = has_j & np.isfinite(f_fused) & (np.abs(f_fused - 50.0) <= 6.0)

    # 3. 冷启动 816 帧 / 故障后恢复 g_rec 帧保护门控
    held = np.empty(n, dtype=np.float64)
    ready = np.zeros(n, dtype=bool)
    cur_df = 50.0
    run = 0
    warmed = False
    g_rec_eff = int(g_rec) if guard_en else GUARD_COLD
    for k in range(n):
        if trusted[k]:
            cur_df = float(f_fused[k])
            run += 1
        else:
            run = 0
        held[k] = cur_df
        if not warmed:
            if run >= GUARD_COLD:
                warmed = True
                ready[k] = True
        else:
            if run >= g_rec_eff:
                ready[k] = True

    # 4. 2D (4θ, 2φ) 三结点霍纳偏置 + 因果积分 + 双项 2φ 角度纹波补偿
    X = basis_2d_compact(az, phi2)
    w_b = np.asarray(cal["bias_2d_compact"], dtype=np.float64)
    b0 = X @ w_b[:, 1]
    b1 = X @ ((w_b[:, 2] - w_b[:, 0]) / 12.0)
    b2 = X @ ((w_b[:, 2] + w_b[:, 0] - 2.0 * w_b[:, 1]) / 72.0)
    df = held - 50.0
    bias = b0 + df * (b1 + df * b2)

    dph2_filt = iir_dph2_filter(phi2)
    Xa = basis_ang_2phi(az, phi2)
    w_a0 = np.asarray(cal["ang_ripple_2phi"], dtype=np.float64)
    w_a1 = np.asarray(cal["ang_ripple_dph_2phi"], dtype=np.float64)
    ripple = (Xa @ w_a0) + dph2_filt * (Xa @ w_a1)
    phi_lead = float(cal["k_lead"]) * dph2_filt

    bias_int = np.concatenate(([0.0], np.cumsum(bias[:-1], dtype=np.float64) / float(HZ)))
    corr_ang = raw_ang - bias_int - ripple

    # 5. 80 ms (136) / 480 ms (816) 因果 OLS 斜率 + 方向发布门控
    rate80 = ols_slope_scalar(corr_ang, 136)
    rate480 = ols_slope_scalar(corr_ang, 816)
    release = ready & (np.abs(rate80 - rate480) <= float(z_thr)) & (np.abs(rate480) > float(d_thr))
    direction = np.where(release, np.sign(rate480), 0.0).astype(np.int64)

    return dict(
        held_df=held,
        ready=ready,
        bias=bias,
        ripple=ripple,
        corr_ang=corr_ang,
        phi_lead=phi_lead,
        ref_isolated=ref_isolated,
        box_corrob=box_corrob,
        sc_resync=sc_resync,
        pred_mHz=pred_trace,
        rate80=rate80,
        rate480=rate480,
        direction=direction,
        f_lin=f_lin,
        f_box=f_box,
        s_lin=s_lin,
        s_box=s_box,
        ref_use=ref_use,
    )
