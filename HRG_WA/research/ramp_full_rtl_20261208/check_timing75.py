"""第75号独立全维复算脚本：
1. Block 1：24 s 连续热频差斜坡（0.2 / 0.5 / ±1.0 mHz/s 双向三角）下对比
   new50_2D / fisher_2D_box / fisher_2D_lin / oracle_2D 的动态跟踪滞后、静止误报、
   双回零与正负镜像四元组门禁；
2. Block 2：共模热频漂 df0 (0 / +50 / +200 mHz) 与 +0.5 mHz/s 连续斜坡同时耦合压力测试，
   量化验证无模拟 PLL 条件下 B_2D_compact(a, 2φ) + fisher_2D_lin 的快速 2φ 抑制与低速保真边界；
3. Block 3：9.375° & 54.375° 双盲角残差成因拆解（ideal_cont / m0 / m7_fix 与 2Dc vs 2Dc+3a）。
"""
import hashlib
import json
from pathlib import Path
import sys
import numpy as np

from split75 import (
    HZ, basis_1d, basis_2d_compact,
    phase_sensor, from_reference,
    iq_channel, iq_channel_linear, fuse_fisher, fuse_fisher_linear,
    guard, correct,
)

HERE = Path(__file__).resolve().parent
P74_DIR = HERE.parent / "obs_split_comp_20261208"
COMMON_DIR = HERE.parent / "dac_drive_trace_20261202"


def read_json(p):
    return json.loads(Path(p).read_text(encoding="utf-8-sig"))


def save_json(name, obj):
    (HERE / name).write_text(
        json.dumps(obj, allow_nan=False, separators=(",", ":")) + "\n",
        encoding="utf-8", newline="\n",
    )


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


def make_ramp_truth(profile_name, nf):
    t = np.arange(nf, dtype=np.float64) / HZ
    if profile_name == "ramp_0p2":
        raw = 47.5 + 0.2 * t
    elif profile_name == "ramp_0p5":
        raw = 45.0 + 0.5 * np.clip(t - 2.0, 0.0, 20.0)
    elif profile_name == "ramp_1p0_tri":
        raw = 45.0 + 1.0 * np.clip(t - 2.0, 0.0, 10.0) - 1.0 * np.clip(t - 12.0, 0.0, 10.0)
    else:
        raise ValueError(profile_name)
    return np.round(raw * 4.0) / 4.0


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
        entry = dict(
            target=y, correct=hit, bad=bad, blocked=blk, passed=ok,
            mean480=float(rates[idx, 2].mean()),
        )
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


def eval_block1_ramps(common, cal, hashes):
    meta, data = load_block("timing75_b1_ramp", hashes)
    nf = int(meta["frames"])
    B = float(meta["B"]); D = meta["D"]; Z = np.array(meta["Z"])[:, 0]
    edges = (0, 4 * HZ, 10 * HZ, 14 * HZ, 20 * HZ, 24 * HZ)
    methods = ("new50_2D", "fisher_2D_box", "fisher_2D_lin", "oracle_2D")
    profiles = ("ramp_0p2", "ramp_0p5", "ramp_1p0_tri")
    angles = sorted(set(r["angle"] for r in meta["rows"]))

    records = []
    pair_rows = []
    for p_idx, pname in enumerate(profiles):
        truth = make_ramp_truth(pname, nf)
        idx_r, vals_r = phase_sensor(truth, 750100 + p_idx)
        f_ref = from_reference(nf, idx_r, vals_r)
        # 校验上坡段 [4..10s] 与下坡/持续坡段 [14..20s] 的动态跟踪误差
        up_sl = slice(4 * HZ, 10 * HZ)
        dn_sl = slice(14 * HZ, 20 * HZ)

        for ang in angles:
            by_pol = {}
            for pol in (0, 1, -1):
                j = next(i for i, r in enumerate(meta["rows"])
                         if r["profile"] == pname and r["angle"] == ang and r["polarity"] == pol)
                by_pol[pol] = data[j]

            for mname in methods:
                pol_res = {}
                for pol in (0, 1, -1):
                    az, s3, ph2 = by_pol[pol]
                    raw_ang = common.body_angle(az, B)
                    X1 = basis_1d(az); X2c = basis_2d_compact(az, ph2)
                    if mname == "new50_2D":
                        est = np.full(nf, 50.0)
                    elif mname == "fisher_2D_box":
                        f_iq, sb, ok_iq = iq_channel(X1, s3, cal)
                        est, _, _ = fuse_fisher(f_iq, sb, ok_iq, f_ref, cal, gate_mHz=1.2)
                    elif mname == "fisher_2D_lin":
                        f_iq, sb, ok_iq = iq_channel_linear(X1, s3, cal)
                        est, _, _ = fuse_fisher_linear(f_iq, sb, ok_iq, f_ref, cal, gate_mHz=1.2)
                    else:
                        est = truth
                    held, ready = guard(est)
                    ang_c = correct(X2c, raw_ang, held, cal["bias_2d_compact"])
                    rates = common.window_rates(ang_c, HZ)
                    dec = common.decision(rates, D, Z)[:, 1]
                    dec[~ready] = 0
                    targets = (0, pol, 0, -pol, 0)
                    segs = score_segs(dec, rates, ready, pol, edges, targets)
                    # 全 22 s (2..24s = 37,400帧) 静止误报率 (pol=0)
                    full_static_bad = int((dec[2 * HZ:] != 0).sum()) if pol == 0 else None
                    # 动态跟踪均值滞后(有符号)与 MAE (mHz)
                    lag_up = float(np.mean(held[up_sl] - truth[up_sl]))
                    mae_up = float(np.mean(np.abs(held[up_sl] - truth[up_sl])))
                    lag_dn = float(np.mean(held[dn_sl] - truth[dn_sl]))
                    mae_dn = float(np.mean(np.abs(held[dn_sl] - truth[dn_sl])))
                    rec = dict(
                        profile=pname, angle=ang, polarity=pol, method=mname,
                        avail_pct=round(100.0 * float(np.mean(ready[2 * HZ:])), 2),
                        lag_up_mHz=round(lag_up, 4), mae_up_mHz=round(mae_up, 4),
                        lag_dn_mHz=round(lag_dn, 4), mae_dn_mHz=round(mae_dn, 4),
                        full_static_bad_2_to_24s=full_static_bad,
                        all5_passed=all(s["passed"] for s in segs),
                        segments=segs,
                    )
                    records.append(rec)
                    pol_res[pol] = rec

                # 镜像四元组门禁（第 1 运动段 [9..10s] 与第 2 运动段 [19..20s]）
                for k_seg in (1, 3):
                    xp = pol_res[1]["segments"][k_seg]
                    xm = pol_res[-1]["segments"][k_seg]
                    xs = pol_res[0]["segments"][k_seg]
                    gain = (xp["mean480"] - xm["mean480"]) / (0.02 * xp["target"])
                    even = (xp["mean480"] + xm["mean480"]) * 500.0
                    stat = xs["mean480"] * 1000.0
                    valid = not (xp["blocked"] or xm["blocked"])
                    pair_rows.append(dict(
                        profile=pname, angle=ang, method=mname, segment=k_seg,
                        odd_gain=round(gain, 5), even_urad_s=round(even, 4),
                        even_minus_static_urad_s=round(even - stat, 4),
                        wrong_frames=int(xp["bad"] + xm["bad"]),
                        quad_ok=bool(valid and 0.9 <= gain <= 1.1 and xp["passed"] and xm["passed"]),
                    ))

    # 汇总表
    summary = []
    for pname in profiles:
        for mname in methods:
            grp = [r for r in records if r["profile"] == pname and r["method"] == mname]
            stat_g = [r for r in grp if r["polarity"] == 0]
            mov_g = [r for r in grp if r["polarity"] != 0]
            obs_stat = [r for r in stat_g if r["angle"] != 9.375]
            prs = [p for p in pair_rows if p["profile"] == pname and p["method"] == mname]
            summary.append(dict(
                profile=pname, method=mname,
                static_tail_pass=f"{sum(r['segments'][4]['passed'] for r in stat_g)}/{len(stat_g)}",
                full22s_static_bad_total=sum(r["full_static_bad_2_to_24s"] for r in stat_g),
                all5_pass=f"{sum(r['all5_passed'] for r in grp)}/{len(grp)}",
                ret1_rec=f"{sum(r['segments'][2]['recovery'] for r in mov_g)}/{len(mov_g)}",
                ret2_rec=f"{sum(r['segments'][4]['recovery'] for r in mov_g)}/{len(mov_g)}",
                quad_pass=f"{sum(p['quad_ok'] for p in prs)}/{len(prs)}",
                wrong_total=sum(p["wrong_frames"] for p in prs),
                gain_min=round(min(p["odd_gain"] for p in prs), 4),
                gain_max=round(max(p["odd_gain"] for p in prs), 4),
                obs_mean_lag_up_mHz=round(float(np.mean([r["lag_up_mHz"] for r in obs_stat])), 4),
                obs_mean_mae_up_mHz=round(float(np.mean([r["mae_up_mHz"] for r in obs_stat])), 4),
                obs_mean_lag_dn_mHz=round(float(np.mean([r["lag_dn_mHz"] for r in obs_stat])), 4),
                obs_mean_mae_dn_mHz=round(float(np.mean([r["mae_dn_mHz"] for r in obs_stat])), 4),
            ))
    return dict(summary=summary, pairs=pair_rows, records=records)


def eval_block2_commondrift(common, cal, hashes):
    meta, data = load_block("timing75_b2_commondrift", hashes)
    nf = int(meta["frames"])
    B = float(meta["B"]); D = meta["D"]; Z = np.array(meta["Z"])[:, 0]
    edges = (0, 3 * HZ, 7 * HZ, 12 * HZ)
    t = np.arange(nf, dtype=np.float64) / HZ
    truth = np.round((45.0 + 0.5 * t) * 4.0) / 4.0
    idx_r, vals_r = phase_sensor(truth, 750200)
    f_ref = from_reference(nf, idx_r, vals_r)

    rows_out = []
    pair_out = []
    for df0 in sorted(set(r["df0_mHz"] for r in meta["rows"])):
        for ang in sorted(set(r["angle"] for r in meta["rows"])):
            by_pol = {}
            for pol in (0, 1, -1):
                j = next(i for i, r in enumerate(meta["rows"])
                         if r["df0_mHz"] == df0 and r["angle"] == ang and r["polarity"] == pol)
                by_pol[pol] = data[j]
            # 测算实际 2*phi 旋转频率 (mHz)
            pu = np.unwrap(by_pol[0][2])
            f_2phi_mHz = float((pu[-1] - pu[HZ]) / (2.0 * np.pi * 11.0) * 1000.0)

            for mname in ("iq_1D_box", "fisher_2D_box", "fisher_2D_lin", "oracle_2D"):
                pol_res = {}
                for pol in (0, 1, -1):
                    az, s3, ph2 = by_pol[pol]
                    raw_ang = common.body_angle(az, B)
                    X1 = basis_1d(az); X2c = basis_2d_compact(az, ph2)
                    if mname == "iq_1D_box":
                        f_iq, sb, ok_iq = iq_channel(X1, s3, cal)
                        est = f_iq; Xm = X1; wb = cal["bias_1d"]
                    elif mname == "fisher_2D_box":
                        f_iq, sb, ok_iq = iq_channel(X1, s3, cal)
                        est, _, _ = fuse_fisher(f_iq, sb, ok_iq, f_ref, cal, gate_mHz=1.2)
                        Xm = X2c; wb = cal["bias_2d_compact"]
                    elif mname == "fisher_2D_lin":
                        f_iq, sb, ok_iq = iq_channel_linear(X1, s3, cal)
                        est, _, _ = fuse_fisher_linear(f_iq, sb, ok_iq, f_ref, cal, gate_mHz=1.2)
                        Xm = X2c; wb = cal["bias_2d_compact"]
                    else:
                        est = truth; Xm = X2c; wb = cal["bias_2d_compact"]
                    held, ready = guard(est)
                    ang_c = correct(Xm, raw_ang, held, wb)
                    rates = common.window_rates(ang_c, HZ)
                    dec = common.decision(rates, D, Z)[:, 1]
                    dec[~ready] = 0
                    segs = score_segs(dec, rates, ready, pol, edges, (0, pol, 0))
                    # 纯静止全段 t=2..12s (17,000帧) 误报数与 1s RMS
                    full_bad = int((dec[2 * HZ:] != 0).sum()) if pol == 0 else None
                    mae_track = float(np.mean(np.abs(held[2 * HZ:] - truth[2 * HZ:])))
                    rec = dict(
                        df0_mHz=df0, angle=ang, polarity=pol, method=mname,
                        f_2phi_mHz=round(f_2phi_mHz, 2),
                        avail_pct=round(100.0 * float(np.mean(ready[2 * HZ:])), 2),
                        mae_mHz=round(mae_track, 4),
                        full_static_bad_2_to_12s=full_bad,
                        all3_passed=all(s["passed"] for s in segs),
                        segments=segs,
                    )
                    rows_out.append(rec)
                    pol_res[pol] = rec
                xp = pol_res[1]["segments"][1]; xm = pol_res[-1]["segments"][1]; xs = pol_res[0]["segments"][1]
                gain = (xp["mean480"] - xm["mean480"]) / 0.02
                even = (xp["mean480"] + xm["mean480"]) * 500.0
                stat = xs["mean480"] * 1000.0
                valid = not (xp["blocked"] or xm["blocked"])
                pair_out.append(dict(
                    df0_mHz=df0, angle=ang, method=mname, f_2phi_mHz=round(f_2phi_mHz, 2),
                    odd_gain=round(gain, 5), even_urad_s=round(even, 4),
                    even_minus_static_urad_s=round(even - stat, 4),
                    wrong_frames=int(xp["bad"] + xm["bad"]),
                    quad_ok=bool(valid and 0.9 <= gain <= 1.1 and xp["passed"] and xm["passed"]),
                    static_tail_ok=bool(pol_res[0]["segments"][2]["passed"]),
                    static_full10s_bad=pol_res[0]["full_static_bad_2_to_12s"],
                    mae_mHz=pol_res[0]["mae_mHz"],
                ))
    return dict(pairs=pair_out, records=rows_out)


def eval_block3_blind_attrib(common, cal, hashes):
    """拆解 9.375° & 54.375° 残差：ideal_cont vs m0 vs m7_fix 与 B_2D_compact(9) vs +3a(11)。"""
    meta, data = load_block("timing75_b3_blind_attrib", hashes)
    nf = int(meta["frames"])
    B = float(meta["B"]); D = meta["D"]; Z = np.array(meta["Z"])[:, 0]
    edges = (0, int(2.5 * HZ), 5 * HZ, int(7.5 * HZ), 10 * HZ, 12 * HZ)

    # 额外从第74号独立标定组(Block 0)拟合 B_2D_compact + 3a (11项) 作为对照（零接触测试集）
    m0 = read_json(P74_DIR / "timing74_b0.json")
    d0 = np.fromfile(P74_DIR / "timing74_b0.bin", dtype="<f8").reshape(len(m0["rows"]), 3, m0["frames"])
    X0_11, y0_50 = [], []
    for raw, row in zip(d0, m0["rows"]):
        if row["split"] != 50:
            continue
        a = raw[0, 3400:]; p = raw[2, 3400:]
        t = np.arange(len(a), dtype=np.float64) / HZ; t -= t.mean(); au = np.unwrap(a)
        y0_50.append(-float(np.dot(t, au - au[0]) / (4.0 * m0["B"] * np.dot(t, t))))
        b11 = np.column_stack((basis_2d_compact(a, p), np.cos(3.0 * a), np.sin(3.0 * a)))
        X0_11.append(b11.mean(axis=0))
    w11_50 = np.linalg.lstsq(np.array(X0_11), np.array(y0_50), rcond=None)[0]

    rows_out = []
    for r, raw3 in zip(meta["rows"], data):
        az, _, ph2 = raw3
        raw_ang = common.body_angle(az, B)
        b9 = basis_2d_compact(az, ph2) @ np.asarray(cal["bias_2d_compact"])[:, 1]
        b11 = np.column_stack((basis_2d_compact(az, ph2), np.cos(3.0 * az), np.sin(3.0 * az))) @ w11_50
        item = dict(angle=r["angle"], model=r["model"], polarity=r["polarity"])
        for tag, bvec in [("2Dc_9", b9), ("2Dc_3a_11", b11)]:
            ang_c = raw_ang - np.r_[0.0, np.cumsum(bvec[:-1]) / HZ]
            rates = common.window_rates(ang_c, HZ)
            dec = common.decision(rates, D, Z)[:, 1]
            ready = np.ones(nf, dtype=bool)
            segs = score_segs(dec, rates, ready, r["polarity"], edges, (0, r["polarity"], 0, -r["polarity"], 0))
            item[tag] = dict(
                seg3_mean480_urad_s=round(segs[3]["mean480"] * 1000.0, 3),
                seg3_correct=segs[3]["correct"],
                seg3_passed=segs[3]["passed"],
                seg4_mean480_urad_s=round(segs[4]["mean480"] * 1000.0, 3),
                seg4_bad=segs[4]["bad"],
                all5_passed=all(s["passed"] for s in segs),
            )
        rows_out.append(item)
    return rows_out


def main():
    sys.path.insert(0, str(COMMON_DIR))
    import check_timing66 as common

    cal = read_json(P74_DIR / "timing74_fit.json")
    hashes = {}

    b1 = eval_block1_ramps(common, cal, hashes)
    print("=== Pillar 1A: 24 s Continuous Thermal Split Ramp Summary ===")
    for s in b1["summary"]:
        print(
            f"  {s['profile']:12s} {s['method']:14s} | Stat={s['static_tail_pass']} (22sBad={s['full22s_static_bad_total']:5d}) "
            f"| All5={s['all5_pass']:5s} | Ret=[{s['ret1_rec']},{s['ret2_rec']}] | Quad={s['quad_pass']:4s} "
            f"| wrong={s['wrong_total']:5d} | gain=[{s['gain_min']:.4f},{s['gain_max']:.4f}] "
            f"| lagUp={s['obs_mean_lag_up_mHz']:+.4f} lagDn={s['obs_mean_lag_dn_mHz']:+.4f} mHz"
        )

    b2 = eval_block2_commondrift(common, cal, hashes)
    print("\n=== Pillar 1B: Coupled Common-Mode Thermal f0 Drift (0 / +50 / +200 mHz) + 0.5 mHz/s Ramp ===")
    for p in b2["pairs"]:
        if p["method"] in ("iq_1D_box", "fisher_2D_box", "fisher_2D_lin"):
            print(
                f"  df0={p['df0_mHz']:+5.0f}mHz ang={p['angle']:7.4f} f2phi={p['f_2phi_mHz']:+6.1f}mHz {p['method']:13s} | "
                f"MAE={p['mae_mHz']:.4f} | gain={p['odd_gain']:.4f} even={p['even_urad_s']:+6.2f} "
                f"wrong={p['wrong_frames']:4d} quadOK={str(p['quad_ok']):5s} stat10sBad={p['static_full10s_bad']:5d}"
            )

    b3 = eval_block3_blind_attrib(common, cal, hashes)
    print("\n=== Pillar 2: 9.375 & 54.375 deg Residual Dissection (ideal vs m0 vs m7_fix, 2Dc vs +3a) ===")
    for r in b3:
        if r["polarity"] in (0, 1):
            c9 = r["2Dc_9"]; c11 = r["2Dc_3a_11"]
            print(
                f"  ang={r['angle']:6.3f} {r['model']:20s} pol={r['polarity']:+d} | "
                f"2Dc(9): seg3={c9['seg3_mean480_urad_s']:+6.2f}(hit={c9['seg3_correct']},ok={c9['seg3_passed']}) seg4={c9['seg4_mean480_urad_s']:+5.2f} | "
                f"+3a(11): seg3={c11['seg3_mean480_urad_s']:+6.2f}(hit={c11['seg3_correct']},ok={c11['seg3_passed']}) seg4={c11['seg4_mean480_urad_s']:+5.2f}"
            )

    save_json("timing75_score.json", dict(
        sha256=hashes,
        ramp_summary=b1["summary"],
        ramp_pairs=b1["pairs"],
        common_drift_pairs=b2["pairs"],
        blind_dissection=b3,
    ))
    print("\nCHECK_TIMING75_PASS")


if __name__ == "__main__":
    main()
