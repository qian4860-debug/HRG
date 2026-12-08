"""第74号估计器与可观测度融合核心。
单位：帧(1700 Hz)、rad、mHz。
严格遵守因果性与数据隔离：全部标定权重与先验方差仅由独立标定组(Block 0)导出，
不接触任何复现、盲角反例、留出或压力测试轨迹。
"""
import numpy as np

HZ = 1700
N12 = 20400
IQ_WIDTH = 408
GUARD_WIDTH = 816
REF_PERIOD = 425
REF_START = 212
SIGMA_REF_MHZ = float(np.sqrt(2.0) * 30e-6 * HZ * 1000.0 / (2.0 * np.pi * REF_PERIOD))


def basis_1d(a):
    """5项一维角度谐波基（与第73号完全一致）。"""
    return np.column_stack((np.ones(len(a)), np.cos(a), np.sin(a), np.cos(2.0 * a), np.sin(2.0 * a)))


def basis_2d_compact(a, p):
    """9项物理最小(4θ, 2φ)二维交叉基（主方案）。"""
    ca, sa = np.cos(a), np.sin(a)
    cp, sp = np.cos(p), np.sin(p)
    return np.column_stack((
        np.ones(len(a)), ca, sa, np.cos(2.0 * a), np.sin(2.0 * a),
        ca * cp, ca * sp, sa * cp, sa * sp,
    ))


def basis_2d_full(a, p):
    """13项扩展(4θ, 2φ)二维基（加入2a*2φ二阶交叉项作对照）。"""
    c2a, s2a = np.cos(2.0 * a), np.sin(2.0 * a)
    cp, sp = np.cos(p), np.sin(p)
    return np.column_stack((
        basis_2d_compact(a, p),
        c2a * cp, c2a * sp, s2a * cp, s2a * sp,
    ))


def basis_dphi(a):
    """3项载波相率正交基 [1, cos a, sin a]。"""
    return np.column_stack((np.ones(len(a)), np.cos(a), np.sin(a)))


def moving_sum(x, width):
    """因果滑窗求和，输出长度 len(x) - width + 1。"""
    cs = np.r_[0.0, np.cumsum(x, dtype=np.float64)]
    return cs[width:] - cs[:-width]


def calibrate(traces, rows, bryan, cfg):
    """仅用独立静态标定组(Block 0: 12角 x 3频差 x 3初载波相位 = 108条)拟合全部参数。"""
    knots = cfg["split_mHz"]
    assert knots == [44, 50, 56]
    start = int(cfg["fit_start"])

    w_1d, w_2dc, w_2df, w_s3, w_dp = [], [], [], [], []
    stats = []
    s3_frame_res_50 = []

    for knot in knots:
        X1, X2c, X2f, Xdp = [], [], [], []
        y_rate, y_s3, y_dp = [], [], []
        s3_runs_50 = []
        for raw, row in zip(traces, rows):
            assert row["polarity"] == 0
            if row["split"] != knot:
                continue
            a = raw[0, start:]
            s3 = raw[1, start:]
            p = raw[2, start:]
            t = np.arange(len(a), dtype=np.float64) / HZ
            t -= t.mean()
            denom = float(np.dot(t, t))
            au = np.unwrap(a)
            pu = np.unwrap(p)
            rate = -float(np.dot(t, au - au[0])) / (4.0 * bryan * denom)
            dphi_mHz = float(np.dot(t, pu - pu[0])) / (4.0 * np.pi * denom) * 1000.0

            b1 = basis_1d(a)
            b2c = basis_2d_compact(a, p)
            b2f = basis_2d_full(a, p)
            bdp = basis_dphi(a)

            X1.append(b1.mean(axis=0))
            X2c.append(b2c.mean(axis=0))
            X2f.append(b2f.mean(axis=0))
            Xdp.append(bdp.mean(axis=0))
            y_rate.append(rate)
            y_s3.append(float(s3.mean()))
            y_dp.append(dphi_mHz)
            if knot == 50:
                s3_runs_50.append((b1, s3))

        X1 = np.array(X1); X2c = np.array(X2c); X2f = np.array(X2f); Xdp = np.array(Xdp)
        y_rate = np.array(y_rate); y_s3 = np.array(y_s3); y_dp = np.array(y_dp)
        assert X1.shape == (36, 5) and X2c.shape == (36, 9) and X2f.shape == (36, 13)

        c1 = np.linalg.lstsq(X1, y_rate, rcond=None)[0]
        c2c = np.linalg.lstsq(X2c, y_rate, rcond=None)[0]
        c2f = np.linalg.lstsq(X2f, y_rate, rcond=None)[0]
        cs3 = np.linalg.lstsq(X1, y_s3, rcond=None)[0]
        cdp = np.linalg.lstsq(Xdp, y_dp, rcond=None)[0]

        w_1d.append(c1); w_2dc.append(c2c); w_2df.append(c2f)
        w_s3.append(cs3); w_dp.append(cdp)

        if knot == 50:
            for b1_run, s3_run in s3_runs_50:
                s3_frame_res_50.append(s3_run - b1_run @ cs3)

        stats.append(dict(
            knot=int(knot),
            cond_1d=float(np.linalg.cond(X1)),
            cond_2d_compact=float(np.linalg.cond(X2c)),
            cond_2d_full=float(np.linalg.cond(X2f)),
            rms_1d_urad_s=float(np.sqrt(np.mean((X1 @ c1 - y_rate) ** 2)) * 1e6),
            rms_2d_compact_urad_s=float(np.sqrt(np.mean((X2c @ c2c - y_rate) ** 2)) * 1e6),
            rms_2d_full_urad_s=float(np.sqrt(np.mean((X2f @ c2f - y_rate) ** 2)) * 1e6),
            max_1d_urad_s=float(np.max(np.abs(X1 @ c1 - y_rate)) * 1e6),
            max_2d_compact_urad_s=float(np.max(np.abs(X2c @ c2c - y_rate)) * 1e6),
            max_2d_full_urad_s=float(np.max(np.abs(X2f @ c2f - y_rate)) * 1e6),
            rms_s3=float(np.sqrt(np.mean((X1 @ cs3 - y_s3) ** 2))),
            rms_dphi_mHz=float(np.sqrt(np.mean((Xdp @ cdp - y_dp) ** 2))),
        ))

    w_1d = np.array(w_1d).T      # (5, 3)
    w_2dc = np.array(w_2dc).T    # (9, 3)
    w_2df = np.array(w_2df).T    # (13, 3)
    w_s3 = np.array(w_s3).T      # (5, 3)
    w_dp = np.array(w_dp).T      # (3, 3)

    grid_a = np.arange(4096) * (2.0 * np.pi / 4096.0)
    slope_s3 = (w_s3[:, 2] - w_s3[:, 0]) / 12.0
    peak_s3_sens = float(np.max(np.abs(basis_1d(grid_a) @ slope_s3)))
    min_sens = 0.10 * peak_s3_sens

    slope_dp = (w_dp[:, 2] - w_dp[:, 0]) / 12.0
    peak_dp_sens = float(np.max(np.abs(basis_dphi(grid_a) @ slope_dp)))

    # 严格从标定组50 mHz帧残差估计 S3 逐帧噪声标准差，作为 Fisher 信息先验
    sigma_s3_frame = float(np.std(np.concatenate(s3_frame_res_50)))
    assert min_sens > 0 and sigma_s3_frame > 0

    return dict(
        knots=knots,
        bias_1d=w_1d.tolist(),
        bias_2d_compact=w_2dc.tolist(),
        bias_2d_full=w_2df.tolist(),
        s3=w_s3.tolist(),
        dphi=w_dp.tolist(),
        peak_s3_sensitivity=peak_s3_sens,
        min_sensitivity=min_sens,
        taper_high_sensitivity=2.0 * min_sens,
        peak_dphi_sensitivity=peak_dp_sens,
        sigma_s3_frame=sigma_s3_frame,
        sigma_ref_mHz=SIGMA_REF_MHZ,
        stats=stats,
    )


def phase_sensor(physical, seed_id, noise_urad=30.0):
    """独立差相合成参考（与第73号接口严格一致，绝不把真值传给下游融合器）。"""
    n = len(physical)
    idx = np.arange(REF_START, n, REF_PERIOD)
    rng = np.random.default_rng(int(seed_id))
    phase = np.r_[0.0, np.cumsum(physical[:-1])] * (2.0 * np.pi / (1000.0 * HZ))
    values = phase[idx] + rng.normal(0.0, noise_urad * 1e-6, len(idx))
    return idx, values


def from_reference(n, idx, values):
    """按连续两采样端点差分输出区间频差（mHz），首两点齐备前保持名义50。"""
    est = np.full(n, 50.0, dtype=np.float64)
    for k in range(1, len(idx)):
        f = (values[k] - values[k - 1]) * HZ * 1000.0 / (2.0 * np.pi * REF_PERIOD)
        end = min(n, int(idx[k]) + REF_PERIOD)
        est[int(idx[k]):end] = f
    return est


def inject_ref_fault(values, fault_type, k_idx=20):
    """向参考采样序列注入单点缺测、0.2 rad 硬跳变或 5 mrad 隐蔽小跳变。"""
    v = values.copy()
    if fault_type == "clean":
        return v
    if fault_type == "drop":
        v[k_idx] = np.nan
    elif fault_type == "jump_0p2":
        v[k_idx] += 0.2
    elif fault_type == "stealth_5mrad":
        v[k_idx] += 0.005
    else:
        raise ValueError(f"Unknown fault_type: {fault_type}")
    return v


def iq_channel(X1, s3, cal):
    """计算 I/Q(S3) 滑窗频差估计、局部灵敏度与有效标志。"""
    n = len(s3)
    w_s3 = np.array(cal["s3"])
    h = X1 @ w_s3
    slope = (h[:, 2] - h[:, 0]) / 12.0
    res = s3 - h[:, 1]

    num = moving_sum(res, IQ_WIDTH)
    den = moving_sum(slope, IQ_WIDTH)
    s_bar = np.zeros(n, dtype=np.float64)
    s_bar[IQ_WIDTH - 1:] = np.abs(den) / IQ_WIDTH

    est = np.full(n, np.nan, dtype=np.float64)
    k_min = cal["min_sensitivity"]
    obs = np.abs(den) >= k_min * IQ_WIDTH
    est_tail = np.full(len(den), np.nan, dtype=np.float64)
    est_tail[obs] = 50.0 + num[obs] / den[obs]
    est[IQ_WIDTH - 1:] = est_tail

    valid = np.isfinite(est) & (est >= 44.0) & (est <= 56.0)
    return est, s_bar, valid


def dphi_channel(a, p, cal, common_mode_drift_mHz=0.0):
    """物理同源正交观测：从解缠 2φ 的408帧滑窗差分估计频差，支持叠加共模热频漂反例。"""
    n = len(a)
    pu = np.unwrap(p)
    # 逐帧相位增量对应 d(2phi)/(4*pi*dt) in mHz，加上共模热频漂（t>=5s 阶跃）
    dp = np.diff(pu, prepend=pu[0]) * (HZ * 1000.0 / (4.0 * np.pi))
    dp[0] = 0.0
    if common_mode_drift_mHz != 0.0:
        dp[5 * HZ:] += common_mode_drift_mHz
    w_dp = np.array(cal["dphi"])
    h = basis_dphi(a) @ w_dp
    slope = (h[:, 2] - h[:, 0]) / 12.0
    res = dp - h[:, 1]

    num = moving_sum(res, IQ_WIDTH)
    den = moving_sum(slope, IQ_WIDTH)
    k_min_dp = 0.10 * cal["peak_dphi_sensitivity"]
    est = np.full(n, np.nan, dtype=np.float64)
    obs = np.abs(den) >= k_min_dp * IQ_WIDTH
    tail = np.full(len(den), np.nan, dtype=np.float64)
    tail[obs] = 50.0 + num[obs] / den[obs]
    est[IQ_WIDTH - 1:] = tail
    # 首帧 diff=0，令完整408窗从索引 408 起有效
    est[:IQ_WIDTH] = np.nan
    return est


def fuse_hard_switch(f_iq, iq_valid, f_ref):
    """对照方案：仅在 I/Q 不可用（盲角/失观/预热）时硬切至独立差相参考。"""
    ref_ok = np.isfinite(f_ref) & (f_ref >= 44.0) & (f_ref <= 56.0)
    out = np.where(iq_valid, f_iq, np.where(ref_ok, f_ref, np.nan))
    return out


def fuse_fisher(f_iq, s_bar, iq_valid, f_ref, cal, gate_mHz=1.2):
    """主方案：基于局部 Fisher 信息的连续可观测度加权融合 + 双源新息故障剔除。"""
    k_min = cal["min_sensitivity"]
    k_hi = cal["taper_high_sensitivity"]
    sigma_s3 = cal["sigma_s3_frame"]
    sigma_ref = cal["sigma_ref_mHz"]

    alpha = np.clip((s_bar - k_min) / (k_hi - k_min), 0.0, 1.0)
    j_iq = np.where(iq_valid, alpha * (IQ_WIDTH * (s_bar ** 2) / (sigma_s3 ** 2)), 0.0)

    ref_raw_ok = np.isfinite(f_ref) & (f_ref >= 44.0) & (f_ref <= 56.0)
    # 双源新息门控：I/Q有效时若参考与I/Q偏离超门限，判定参考瞬态滞后或故障并剔除
    innov_ok = (~iq_valid) | (np.abs(np.where(ref_raw_ok, f_ref, 50.0) - np.where(iq_valid, f_iq, 50.0)) <= gate_mHz)
    ref_use = ref_raw_ok & innov_ok
    j_ref = np.where(ref_use, 1.0 / (sigma_ref ** 2), 0.0)

    j_tot = j_iq + j_ref
    num = j_iq * np.where(iq_valid, f_iq, 0.0) + j_ref * np.where(ref_use, f_ref, 0.0)
    est = np.where(j_tot > 0.0, num / np.where(j_tot > 0.0, j_tot, 1.0), np.nan)
    w_iq = np.where(j_tot > 0.0, j_iq / np.where(j_tot > 0.0, j_tot, 1.0), 0.0)
    return est, w_iq, ref_use


def guard(est):
    """完整性保护门控：与第73号逐帧一致，异常仅保持积分，连续816帧可信才恢复发布。"""
    valid = np.isfinite(est) & (est >= 44.0) & (est <= 56.0)
    last = np.maximum.accumulate(np.where(valid, np.arange(len(est)) + 1, 0))
    held = np.r_[50.0, est][last]
    ok = np.zeros(len(est), dtype=bool)
    ok[GUARD_WIDTH - 1:] = moving_sum(valid.astype(np.int64), GUARD_WIDTH) == GUARD_WIDTH
    return held, ok


def bias_rate_from_split(X, held, w_bias):
    """三结点(44/50/56)拉格朗日二次插值计算静止偏置率(rad/s)。"""
    f = (held - 50.0) / 6.0
    v = X @ np.asarray(w_bias, dtype=np.float64)
    return v[:, 1] + 0.5 * f * (v[:, 2] - v[:, 0]) + 0.5 * (f ** 2) * (v[:, 2] + v[:, 0] - 2.0 * v[:, 1])


def correct(X, raw_angle, held, w_bias):
    """严格因果角度偏置扣除：第k帧只扣到第k-1帧的偏置积分。"""
    b = bias_rate_from_split(X, held, w_bias)
    return raw_angle - np.r_[0.0, np.cumsum(b[:-1]) / HZ]
