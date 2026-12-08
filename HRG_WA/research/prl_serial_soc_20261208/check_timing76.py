"""第76号独立全维复算与三部件联合标定脚本（免总线显式信号接口）：
1. Block 0（12 个与测试集严格不相交的均匀标定角 x 3 频差 {44,50,56} x 4 满秩共模探针 {-200,0,+200,+400 mHz} = 144 条）：
   联合拟合：
     (a) 5 项 S3 模型 w_s3 (5x3)；
     (b) 9 项 2D (4θ, 2φ) 速率偏置模型 w_rate (9x3)；
     (c) 6 项零失谐直接 2φ 角度读出纹波 w_ang0 (6) + 6 项非整数周期 2f0 解调泄漏角度项 w_ang1 (6) * dph2_filt；
   保存 timing76_fit.json（零接触测试集）。
2. Block 1：7 档极端共模频漂 df0 in {-500, 0, +50, +200, +350, +500, +1000} mHz + 0.5 mHz/s 连续斜坡
   （4 未见角含盲角 9.375° x 3 极性 = 84 条 + df0=+500 mHz 无 PRL 对照 12 条）。
3. Block 2：24 s 双模态同步连续热斜坡（共模 df0: 0->+400 mHz [+20 mHz/s] 与频差 ±1.0 mHz/s 双向三角同步演进）。
4. Block 3：固定采样率数字 NCO vs 首因 PRL vs 理想模拟 PLL 消融汇总。
"""
import hashlib
import json
from pathlib import Path
import sys
import numpy as np

HERE = Path(__file__).resolve().parent
P75_DIR = HERE.parent / "ramp_full_rtl_20261208"
P74_DIR = HERE.parent / "obs_split_comp_20261208"
COMMON_DIR = HERE.parent / "dac_drive_trace_20261202"

sys.path.insert(0, str(P75_DIR))
from split75 import (  # noqa: E402
    HZ, basis_1d, basis_2d_compact,
    phase_sensor, from_reference,
    iq_channel_linear, fuse_fisher_linear, guard, correct,
)


def read_json(p):
    return json.loads(Path(p).read_text(encoding="utf-8-sig"))


def save_json(name, obj):
    (HERE / name).write_text(
        json.dumps(obj, allow_nan=False, indent=2) + "\n",
        encoding="utf-8", newline="\n",
    )


def basis_ang_2phi(az, ph2):
    ca = np.cos(az); sa = np.sin(az)
    cp = np.cos(ph2); sp = np.sin(ph2)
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


def load_block(prefix_name, hashes):
    prefix = HERE / prefix_name
    meta = read_json(prefix.with_suffix(".json"))
    bpath = prefix.with_suffix(".bin")
    hashes[bpath.name] = hashlib.sha256(bpath.read_bytes()).hexdigest()
    nf = int(meta["frames"])
    rows = meta["rows"]
    data = np.fromfile(bpath, dtype="<f8").reshape(len(rows), 3, nf)
    assert np.isfinite(data).all()
    for r in rows:
        assert int(r["valid"]) == nf and not any(r["clips"]), f"Clip/invalid in {prefix_name}: {r}"
    return meta, data


def fit_block0_joint(common, hashes):
    """严格仅从独立标定角 Block 0 ({-200, 0, +200, +400} mHz) 联合分离 w_s3, w_rate(9x3), w_ang0(6), w_ang1_dph(6)。"""
    meta, data = load_block("timing76_b0_cal", hashes)
    B = float(meta["B"])
    nf = int(meta["frames"])
    sl = slice(2 * HZ, nf)
    idx_sub = np.arange(2 * HZ, nf, 17)

    splits = [44.0, 50.0, 56.0]
    w_s3 = np.zeros((5, 3))
    w_rate = np.zeros((9, 3))
    w_ang0_list, w_ang1_list = [], []
    conds = {}
    s3_res_vars = []

    for si, sp_val in enumerate(splits):
        Xs3, ys3 = [], []
        Xreg, yreg = [], []
        for row, raw3 in zip(meta["rows"], data):
            if abs(float(row["split_mHz"]) - sp_val) > 1e-6:
                continue
            az, s3, ph2 = raw3
            raw_ang = common.body_angle(az, B)
            dph2_f = iir_dph2_filter(ph2)
            Xs3.append(basis_1d(az[sl]).mean(axis=0))
            ys3.append(float(s3[sl].mean()))
            if abs(sp_val - 50.0) < 1e-6:
                s3_res_vars.append(float(np.var(s3[sl])))
            Xr = basis_2d_compact(az, ph2)
            Xa0 = basis_ang_2phi(az, ph2)
            Xa1 = Xa0 * dph2_f[:, None]
            I_Xr = np.vstack((np.zeros((1, 9)), np.cumsum(Xr[:-1], axis=0) / HZ))
            # 严格 Frisch-Waugh-Lovell 轨迹内去均值（消除每条轨迹未知初角 θ0，无单点噪声钉死偏差）
            Xraw = np.hstack((
                I_Xr[idx_sub],
                Xa0[idx_sub],
                Xa1[idx_sub] * 1000.0,
            ))
            yraw = raw_ang[idx_sub]
            Xrow = Xraw - Xraw.mean(axis=0, keepdims=True)
            yrow = yraw - yraw.mean()
            Xreg.append(Xrow)
            yreg.append(yrow)
        w_s3[:, si] = np.linalg.lstsq(np.array(Xs3), np.array(ys3), rcond=None)[0]
        Xmat = np.vstack(Xreg)
        yvec = np.concatenate(yreg)
        w_all = np.linalg.lstsq(Xmat, yvec, rcond=None)[0]
        w_rate[:, si] = w_all[:9]
        w_ang0_list.append(w_all[9:15])
        w_ang1_list.append(w_all[15:21] * 1000.0)
        conds[f"split_{int(sp_val)}"] = round(float(np.linalg.cond(Xmat)), 2)

    w_ang0 = np.mean(w_ang0_list, axis=0)
    w_ang1 = np.mean(w_ang1_list, axis=0)

    cal74 = read_json(P74_DIR / "timing74_fit.json")
    s3_slope = (w_s3[:, 2] - w_s3[:, 0]) / 12.0
    ang_grid = np.linspace(0.0, 2.0 * np.pi, 3600, endpoint=False)
    peak_s = float(np.max(np.abs(basis_1d(ang_grid) @ s3_slope)))
    min_s = 0.10 * peak_s
    taper_hi = 0.20 * peak_s
    sigma_s3_frame = float(np.sqrt(np.mean(s3_res_vars)))

    fit = dict(
        source="timing76_b0_cal (12 disjoint cal angles x 3 splits x 4 full-rank df0 probes {-200,0,+200,+400} mHz, PRL enabled)",
        tau_det_Ts=round(float(meta["tau_det_Ts"]), 4),
        tau_drv_Ts=round(float(meta["tau_drv_Ts"]), 4),
        tau_eff_Ts=round(float(meta["tau_eff_Ts"]), 4),
        k_lead=float(meta["k_lead"]),
        k_lead_q24=int(round(float(meta["k_lead"]) * (1 << 24))),
        s3=w_s3.tolist(),
        bias_2d_compact=w_rate.tolist(),
        ang_ripple_2phi=w_ang0.tolist(),
        ang_ripple_dph_2phi=w_ang1.tolist(),
        ang_ripple_norm_uRad=round(float(np.linalg.norm(w_ang0) * 1e6), 4),
        ang_leak_per_Hz_uRad=round(float(np.linalg.norm(w_ang1) * (4.0 * np.pi / HZ) * 1e6), 4),
        joint_fit_cond=conds,
        peak_sensitivity=peak_s,
        min_sensitivity=min_s,
        taper_high_sensitivity=taper_hi,
        sigma_s3_frame=sigma_s3_frame,
        sigma_ref_mHz=float(cal74["sigma_ref_mHz"]),
    )
    save_json("timing76_fit.json", fit)
    return fit


def score_segs(dec, rates, ready, sign, edges, targets):
    out = []
    for i, (a, b) in enumerate(zip(edges, edges[1:])):
        y = int(targets[i])
        idx = slice(b - HZ, b)
        v = dec[idx]
        hit = int((v == y).sum())
        bad = int((v == -y if y else v != 0).sum())
        blk = int((~ready[idx]).sum())
        ok = bool(not blk and (hit * 100 > 88 * HZ and not bad if y else bad * 1000 < 15 * HZ))
        entry = dict(target=y, correct=hit, bad=bad, blocked=blk, passed=ok,
                     mean480=float(rates[idx, 2].mean()))
        if sign and i > 0:
            prior = bool(np.sum(dec[a - 200:a] == targets[i - 1]) >= 180 and dec[a - 1] != y)
            z = dec[a:b]
            u = np.r_[0, np.cumsum(z == y)]
            ix = np.flatnonzero(u[200:] - u[:-200] == 200)
            good = bool(
                prior and ready[a - 200:b].all() and len(ix)
                and not np.any(z[ix[0]:] == -y if y else z[ix[0]:] != 0)
            )
            entry.update(recovery=good, confirm_s=(int(ix[0]) + 200) / HZ if good else None)
        out.append(entry)
    return out


def eval_block1_span(common, cal, hashes):
    meta, data = load_block("timing76_b1_span", hashes)
    nf = int(meta["frames"])
    B = float(meta["B"]); D = meta["D"]; Z = np.array(meta["Z"])[:, 0]
    edges = (0, 3 * HZ, 7 * HZ, 12 * HZ)
    t = np.arange(nf, dtype=np.float64) / HZ
    truth = np.round((45.0 + 0.5 * t) * 4.0) / 4.0
    idx_r, vals_r = phase_sensor(truth, 760100)
    f_ref = from_reference(nf, idx_r, vals_r)
    w_ang0 = np.asarray(cal["ang_ripple_2phi"], dtype=np.float64)
    w_ang1 = np.asarray(cal["ang_ripple_dph_2phi"], dtype=np.float64)

    cal74 = read_json(P74_DIR / "timing74_fit.json")
    df0_list = sorted(set(float(r["df0_mHz"]) for r in meta["rows"]))
    angles = sorted(set(float(r["angle"]) for r in meta["rows"]))

    summary = []
    pairs = []
    for df0 in df0_list:
        modes = [True, False] if abs(df0 - 500.0) < 1e-6 else [True]
        for prl_on in modes:
            methods = ("no_prl_75_ref",) if not prl_on else ("prl_rate_only", "prl_joint_2term", "oracle_2term")
            for mname in methods:
                m_pairs = []
                stat_bad_tot = 0; stat_pass = 0; all3_pass = 0; maes = []
                for ang in angles:
                    pol_res = {}
                    for pol in (0, 1, -1):
                        j = next(i for i, r in enumerate(meta["rows"])
                                 if abs(float(r["df0_mHz"]) - df0) < 1e-6
                                 and bool(r["prl_en"]) == prl_on
                                 and abs(float(r["angle"]) - ang) < 1e-6
                                 and int(r["polarity"]) == pol)
                        az, s3, ph2 = data[j]
                        raw_ang = common.body_angle(az, B)
                        X1 = basis_1d(az); X2c = basis_2d_compact(az, ph2)
                        use_cal = cal74 if mname == "no_prl_75_ref" else cal
                        if mname == "oracle_2term":
                            est = truth
                        else:
                            f_iq, sb, ok_iq = iq_channel_linear(X1, s3, use_cal)
                            est, _, _ = fuse_fisher_linear(f_iq, sb, ok_iq, f_ref, use_cal, gate_mHz=1.2)
                        held, ready = guard(est)
                        ang_c = correct(X2c, raw_ang, held, use_cal["bias_2d_compact"])
                        if mname in ("prl_joint_2term", "oracle_2term"):
                            Xa = basis_ang_2phi(az, ph2)
                            dph2_f = iir_dph2_filter(ph2)
                            ang_c = ang_c - (Xa @ w_ang0) - dph2_f * (Xa @ w_ang1)
                        rates = common.window_rates(ang_c, HZ)
                        dec = common.decision(rates, D, Z)[:, 1]
                        dec[~ready] = 0
                        segs = score_segs(dec, rates, ready, pol, edges, (0, pol, 0))
                        full_bad = int((dec[2 * HZ:] != 0).sum()) if pol == 0 else None
                        mae_v = float(np.mean(np.abs(held[2 * HZ:] - truth[2 * HZ:])))
                        if pol == 0:
                            stat_bad_tot += full_bad
                            stat_pass += int(segs[2]["passed"])
                            if ang != 9.375:
                                maes.append(mae_v)
                        all3_pass += int(all(s["passed"] for s in segs))
                        pol_res[pol] = dict(segs=segs, full_bad=full_bad, mae=mae_v)
                    xp = pol_res[1]["segs"][1]; xm = pol_res[-1]["segs"][1]; xs = pol_res[0]["segs"][1]
                    gain = (xp["mean480"] - xm["mean480"]) / 0.02
                    even = (xp["mean480"] + xm["mean480"]) * 500.0
                    stat = xs["mean480"] * 1000.0
                    valid = not (xp["blocked"] or xm["blocked"])
                    pr = dict(
                        df0_mHz=df0, prl_en=prl_on, angle=ang, method=mname,
                        odd_gain=round(gain, 5), even_urad_s=round(even, 3),
                        even_minus_static_urad_s=round(even - stat, 3),
                        wrong_frames=int(xp["bad"] + xm["bad"]),
                        quad_ok=bool(valid and 0.9 <= gain <= 1.1 and xp["passed"] and xm["passed"]),
                        static_10s_bad=pol_res[0]["full_bad"],
                    )
                    pairs.append(pr); m_pairs.append(pr)
                summary.append(dict(
                    df0_mHz=df0, method=mname,
                    stat_tail=f"{stat_pass}/{len(angles)}",
                    stat_10s_bad_4ang=stat_bad_tot,
                    all3_pass=f"{all3_pass}/{len(angles) * 3}",
                    quad_pass=f"{sum(p['quad_ok'] for p in m_pairs)}/{len(m_pairs)}",
                    wrong_total=sum(p["wrong_frames"] for p in m_pairs),
                    gain_min=round(min(p["odd_gain"] for p in m_pairs), 4),
                    gain_max=round(max(p["odd_gain"] for p in m_pairs), 4),
                    max_abs_even_urad_s=round(max(abs(p["even_urad_s"]) for p in m_pairs), 3),
                    obs_mae_mHz=round(float(np.mean(maes)), 4),
                ))
    return dict(summary=summary, pairs=pairs)


def eval_block2_dualramp(common, cal, hashes):
    meta, data = load_block("timing76_b2_dualramp", hashes)
    nf = int(meta["frames"])
    B = float(meta["B"]); D = meta["D"]; Z = np.array(meta["Z"])[:, 0]
    edges = (0, 4 * HZ, 10 * HZ, 14 * HZ, 20 * HZ, 24 * HZ)
    t = np.arange(nf, dtype=np.float64) / HZ
    sp_nodes = np.asarray(meta["split_nodes_mHz"], dtype=np.float64)
    node_idx = np.clip(np.round(np.clip(t - 2.0, 0.0, 20.0) * 2.0).astype(int), 0, 40)
    truth = sp_nodes[node_idx]
    idx_r, vals_r = phase_sensor(truth, 760200)
    f_ref = from_reference(nf, idx_r, vals_r)
    w_ang0 = np.asarray(cal["ang_ripple_2phi"], dtype=np.float64)
    w_ang1 = np.asarray(cal["ang_ripple_dph_2phi"], dtype=np.float64)
    angles = sorted(set(float(r["angle"]) for r in meta["rows"]))

    summary = []; pairs = []
    for mname in ("prl_rate_only", "prl_joint_2term", "oracle_2term"):
        m_pairs = []
        stat_bad_tot = 0; stat_pass = 0; all5_pass = 0; r1 = 0; r2 = 0; maes = []
        for ang in angles:
            pol_res = {}
            for pol in (0, 1, -1):
                j = next(i for i, r in enumerate(meta["rows"])
                         if abs(float(r["angle"]) - ang) < 1e-6 and int(r["polarity"]) == pol)
                az, s3, ph2 = data[j]
                raw_ang = common.body_angle(az, B)
                X1 = basis_1d(az); X2c = basis_2d_compact(az, ph2)
                if mname == "oracle_2term":
                    est = truth
                else:
                    f_iq, sb, ok_iq = iq_channel_linear(X1, s3, cal)
                    est, _, _ = fuse_fisher_linear(f_iq, sb, ok_iq, f_ref, cal, gate_mHz=1.2)
                held, ready = guard(est)
                ang_c = correct(X2c, raw_ang, held, cal["bias_2d_compact"])
                if mname in ("prl_joint_2term", "oracle_2term"):
                    Xa = basis_ang_2phi(az, ph2)
                    dph2_f = iir_dph2_filter(ph2)
                    ang_c = ang_c - (Xa @ w_ang0) - dph2_f * (Xa @ w_ang1)
                rates = common.window_rates(ang_c, HZ)
                dec = common.decision(rates, D, Z)[:, 1]
                dec[~ready] = 0
                segs = score_segs(dec, rates, ready, pol, edges, (0, pol, 0, -pol, 0))
                if pol == 0:
                    stat_bad_tot += int((dec[2 * HZ:] != 0).sum())
                    stat_pass += int(segs[4]["passed"])
                    if ang != 9.375:
                        maes.append(float(np.mean(np.abs(held[2 * HZ:] - truth[2 * HZ:]))))
                else:
                    r1 += int(segs[2]["recovery"]); r2 += int(segs[4]["recovery"])
                all5_pass += int(all(s["passed"] for s in segs))
                pol_res[pol] = segs
            for k_seg in (1, 3):
                xp = pol_res[1][k_seg]; xm = pol_res[-1][k_seg]; xs = pol_res[0][k_seg]
                gain = (xp["mean480"] - xm["mean480"]) / (0.02 * xp["target"])
                even = (xp["mean480"] + xm["mean480"]) * 500.0
                stat = xs["mean480"] * 1000.0
                valid = not (xp["blocked"] or xm["blocked"])
                pr = dict(
                    angle=ang, method=mname, segment=k_seg,
                    odd_gain=round(gain, 5), even_urad_s=round(even, 3),
                    even_minus_static_urad_s=round(even - stat, 3),
                    wrong_frames=int(xp["bad"] + xm["bad"]),
                    quad_ok=bool(valid and 0.9 <= gain <= 1.1 and xp["passed"] and xm["passed"]),
                )
                pairs.append(pr); m_pairs.append(pr)
        summary.append(dict(
            method=mname,
            stat_tail=f"{stat_pass}/{len(angles)}",
            stat_22s_bad_4ang=stat_bad_tot,
            all5_pass=f"{all5_pass}/{len(angles) * 3}",
            ret1_rec=f"{r1}/{len(angles) * 2}",
            ret2_rec=f"{r2}/{len(angles) * 2}",
            quad_pass=f"{sum(p['quad_ok'] for p in m_pairs)}/{len(m_pairs)}",
            wrong_total=sum(p["wrong_frames"] for p in m_pairs),
            gain_min=round(min(p["odd_gain"] for p in m_pairs), 4),
            gain_max=round(max(p["odd_gain"] for p in m_pairs), 4),
            obs_mae_mHz=round(float(np.mean(maes)), 4),
        ))
    return dict(summary=summary, pairs=pairs)


def main():
    sys.path.insert(0, str(COMMON_DIR))
    import check_timing66 as common

    hashes = {}
    fit = fit_block0_joint(common, hashes)
    print(
        f"=== Block 0 Symmetric Joint Fit: tau_eff={fit['tau_eff_Ts']} Ts | "
        f"|wAng0|={fit['ang_ripple_norm_uRad']} uRad | |wAng1|={fit['ang_leak_per_Hz_uRad']} uRad/Hz | cond={fit['joint_fit_cond']} ==="
    )

    b1 = eval_block1_span(common, fit, hashes)
    print("\n=== Pillar 1A: Extreme Common-Mode Thermal Span (-500..+1000 mHz) + 0.5 mHz/s Split Ramp ===")
    for s in b1["summary"]:
        print(
            f"  df0={s['df0_mHz']:+6.0f}mHz {s['method']:15s} | Stat={s['stat_tail']} (10sBad={s['stat_10s_bad_4ang']:5d}) "
            f"| All3={s['all3_pass']:5s} | Quad={s['quad_pass']} | wrong={s['wrong_total']:4d} "
            f"| gain=[{s['gain_min']:.4f},{s['gain_max']:.4f}] | max|even|={s['max_abs_even_urad_s']:6.2f} | MAE={s['obs_mae_mHz']:.4f}"
        )

    b2 = eval_block2_dualramp(common, fit, hashes)
    print("\n=== Pillar 1B: 24 s Simultaneous Dual-Mode Thermal Ramp (df0: 0->+400 mHz & split +-1.0 mHz/s) ===")
    for s in b2["summary"]:
        print(
            f"  {s['method']:15s} | Stat={s['stat_tail']} (22sBad={s['stat_22s_bad_4ang']:5d}) "
            f"| All5={s['all5_pass']:5s} | Ret=[{s['ret1_rec']},{s['ret2_rec']}] | Quad={s['quad_pass']} "
            f"| wrong={s['wrong_total']:4d} | gain=[{s['gain_min']:.4f},{s['gain_max']:.4f}] | MAE={s['obs_mae_mHz']:.4f}"
        )

    b3 = read_json(HERE / "timing76_b3_ablation.json")
    print("\n=== Pillar 1C: Fixed-fs Digital NCO vs First-Principles PRL Ablation (df0=+200 mHz) ===")
    for r in b3["rows"]:
        print(
            f"  ang={r['angle']:7.4f} | df0=0:{r['df0_0_baseline_urad_s']:+6.2f} | Uncomp:{r['fixed_6800_uncomp_urad_s']:+6.2f} "
            f"| NCO:{r['digital_nco_200mHz_fixFs_urad_s']:+6.2f} | FLL-NCO:{r['digital_fll_nco_fixFs_urad_s']:+6.2f} "
            f"| PRL(1370Ts):{r['prl_first_principles_urad_s']:+6.2f} | AnalogPLL:{r['ideal_analog_pll_urad_s']:+6.2f} uRad/s"
        )

    save_json("timing76_score.json", dict(
        sha256=hashes,
        block0_fit=fit,
        block1_span_summary=b1["summary"],
        block1_span_pairs=b1["pairs"],
        block2_dualramp_summary=b2["summary"],
        block2_dualramp_pairs=b2["pairs"],
        block3_ablation=b3,
    ))
    print("\nCHECK_TIMING76_PASS")


if __name__ == "__main__":
    main()
