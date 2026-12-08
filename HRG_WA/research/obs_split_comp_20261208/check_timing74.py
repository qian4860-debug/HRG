"""第74号独立复算与全维诊断脚本。
覆盖：
  1. Block 0 独立2D标定（B_1D / B_2D_compact / B_2D_full / S3 / dphi + 先验噪声），与第73号重合轨迹逐字节对齐；
  2. Pillar 1（Block 7）：静止残差五因子正交归因（phi0扫描、60s完整2φ周期、阶跃时刻5s/8s、DAC历史消融、基函数阶次）；
  3. Pillar 2（Blocks 1..6）：8种观测/补偿方法同条件对比 + 三类参考故障注入（drop/jump_0p2/stealth_5mrad）+ dphi同源正交边界；
  4. Pillar 3（Block 8）：运动中(t=3.5s)并发频差阶跃镜像压测 + 10.50°跨盲角多速率镜像四元组门禁。
"""
import hashlib
import itertools
import json
from pathlib import Path
import sys
import numpy as np

from split74 import (
    HZ, N12,
    basis_1d, basis_2d_compact, basis_2d_full,
    calibrate, phase_sensor, from_reference, inject_ref_fault,
    iq_channel, dphi_channel, fuse_hard_switch, fuse_fisher,
    guard, correct, bias_rate_from_split,
)

HERE = Path(__file__).resolve().parent
EDGES_MAIN = (0, 4250, 8500, 12750, 17000, 20400)


def read_json(path):
    return json.loads(Path(path).read_text(encoding="utf-8-sig"))


def save_json(name, obj):
    (HERE / name).write_text(
        json.dumps(obj, allow_nan=False, separators=(",", ":")) + "\n",
        encoding="utf-8", newline="\n",
    )


def load_bin_block(prefix_name, hashes):
    prefix = HERE / prefix_name
    meta = read_json(prefix.with_suffix(".json"))
    bpath = prefix.with_suffix(".bin")
    hashes[bpath.name] = hashlib.sha256(bpath.read_bytes()).hexdigest()
    nf = int(meta["frames"])
    rows = meta["rows"]
    data = np.fromfile(bpath, dtype="<f8").reshape(len(rows), 3, nf)
    assert np.isfinite(data).all(), f"Non-finite value in {prefix_name}"
    for r in rows:
        assert int(r["valid"]) == nf and not any(r["clips"]), f"Invalid/clipped row in {prefix_name}: {r}"
    return meta, data


def score_segments(d, rates, ready, sign, edges=EDGES_MAIN, targets=None):
    if targets is None:
        targets = (0, sign, 0, -sign, 0)
    out = []
    for i, (a, b) in enumerate(zip(edges, edges[1:])):
        y = int(targets[i])
        idx = slice(b - HZ, b)
        v = d[idx]
        hit = int((v == y).sum())
        bad = int((v == -y if y else v != 0).sum())
        blocked = int((~ready[idx]).sum())
        ok = bool(not blocked and (hit * 100 > 88 * HZ and not bad if y else bad * 1000 < 15 * HZ))
        run = np.diff(np.r_[0, ((v == 0) & ready[idx]).astype(int), 0])
        longest = int((np.flatnonzero(run == -1) - np.flatnonzero(run == 1)).max(initial=0)) if y else None
        entry = dict(
            target=y, correct=hit, bad=bad, blocked=blocked, passed=ok,
            longest_pending=longest,
            mean480=float(rates[idx, 2].mean()),
            mean80=float(rates[idx, 0].mean()),
        )
        if sign and i > 0:
            prior = bool(np.sum(d[a - 200:a] == targets[i - 1]) >= 180 and d[a - 1] != y)
            z = d[a:b]
            u = np.r_[0, np.cumsum(z == y)]
            ix = np.flatnonzero(u[200:] - u[:-200] == 200)
            good = bool(
                prior and ready[a - 200:b].all() and len(ix)
                and not np.any(z[ix[0]:] == -y if y else z[ix[0]:] != 0)
            )
            entry.update(recovery=good, confirm_s=(int(ix[0]) + 200) / HZ if good else None)
        out.append(entry)
    return out


def verify_parity_with_73(common_mod, p73_dir, hashes):
    """核对第74号与第73号重合轨迹的 az4 与 S3 是否逐字节完全一致。"""
    matched = 0
    for b in range(1, 7):
        m74 = read_json(HERE / f"timing74_b{b}.json")
        m73 = read_json(p73_dir / f"timing73_b{b}.json")
        d74 = np.fromfile(HERE / f"timing74_b{b}.bin", dtype="<f8").reshape(len(m74["rows"]), 3, N12)
        d73 = np.fromfile(p73_dir / f"timing73_b{b}.bin", dtype="<f8").reshape(len(m73["rows"]), 2, N12)
        idx73 = {(r["angle"], r["split"], r["polarity"]): j for j, r in enumerate(m73["rows"])}
        for i, r in enumerate(m74["rows"]):
            key = (r["angle"], r["split"], r["polarity"])
            if key in idx73:
                j = idx73[key]
                np.testing.assert_array_equal(d74[i, 0], d73[j, 0])
                np.testing.assert_array_equal(d74[i, 1], d73[j, 1])
                matched += 1
    assert matched == 162, f"Expected 162 exact matches with #73, got {matched}"
    return matched


def eval_attribution(common_mod, cal, hashes):
    """Pillar 1：静止残差五因子正交归因（phi0扫描、60s完整周期、阶跃移位、DAC消融、1D vs 2D基）。"""
    m7, d7 = load_bin_block("timing74_b7_attrib", hashes)
    m60, d60 = load_bin_block("timing74_b7_long60s", hashes)
    B = float(m7["B"])
    D = m7["D"]
    Z = np.array(m7["Z"])[:, 0]

    def slope_1s(ang, sec):
        seg = ang[sec * HZ:(sec + 1) * HZ]
        t = np.arange(len(seg), dtype=np.float64) / HZ
        t -= t.mean()
        return float(np.dot(t, seg - seg[0]) / np.dot(t, t)) * 1e6

    def eval_curve(raw3, split_after, step_s):
        az, s3, ph2 = raw3
        nf = len(az)
        raw_ang = common_mod.body_angle(az, B)
        truth = np.full(nf, 50.0)
        truth[int(round(step_s * HZ)):] = float(split_after)
        X1 = basis_1d(az)
        X2c = basis_2d_compact(az, ph2)
        X2f = basis_2d_full(az, ph2)
        out = {}
        for name, X, wb in [
            ("1D", X1, cal["bias_1d"]),
            ("2D_compact", X2c, cal["bias_2d_compact"]),
            ("2D_full", X2f, cal["bias_2d_full"]),
        ]:
            ang_c = correct(X, raw_ang, truth, wb)
            rates = common_mod.window_rates(ang_c, HZ)
            dec = common_mod.decision(rates, D, Z)[:, 1]
            tail_bad = int((dec[-HZ:] != 0).sum())
            tail_mean480 = float(rates[-HZ:, 2].mean() * 1000.0)  # urad/s
            n_sec = nf // HZ
            s_1s = [slope_1s(ang_c, s) for s in range(1, n_sec)]
            out[name] = dict(
                tail_mean480_urad_s=tail_mean480,
                tail_bad_frames=tail_bad,
                rms_1s_urad_s=float(np.sqrt(np.mean(np.square(s_1s)))),
                max_abs_1s_urad_s=float(np.max(np.abs(s_1s))),
                slopes_1s_urad_s=[round(x, 3) for x in s_1s],
            )
        # 检查 1D 残差对 [1, cos 2phi, sin 2phi] 的 R^2
        s1d = np.array(out["1D"]["slopes_1s_urad_s"])
        n_sec = nf // HZ
        p_mid = np.array([float(np.unwrap(ph2)[s * HZ:(s + 1) * HZ].mean()) for s in range(1, n_sec)])
        M = np.column_stack((np.ones_like(p_mid), np.cos(p_mid), np.sin(p_mid)))
        coef = np.linalg.lstsq(M, s1d, rcond=None)[0]
        ss_tot = float(np.sum((s1d - s1d.mean()) ** 2))
        r2 = float(1.0 - np.sum((M @ coef - s1d) ** 2) / ss_tot) if ss_tot > 1e-9 else 0.0
        out["r2_1d_vs_2phi"] = r2
        out["amp_2phi_urad_s"] = float(np.hypot(coef[1], coef[2]))
        return out

    attrib_rows = []
    for r, raw3 in zip(m7["rows"], d7):
        res = eval_curve(raw3, r["split"], r["step_s"])
        attrib_rows.append(dict(
            group=r["group"], model=r["model"], angle=r["angle"],
            phi0_deg=round(float(np.rad2deg(r["phi0_rad"])), 2),
            split=r["split"], step_s=r["step_s"],
            **res,
        ))

    long60_rows = []
    for r, raw3 in zip(m60["rows"], d60):
        res = eval_curve(raw3, 50, 5.0)
        # 60s 检验全时段 2..60s 误报率 (98,600帧)
        az, _, ph2 = raw3
        raw_ang = common_mod.body_angle(az, B)
        truth = np.full(len(az), 50.0)
        long_bad = {}
        for name, X, wb in [
            ("1D", basis_1d(az), cal["bias_1d"]),
            ("2D_compact", basis_2d_compact(az, ph2), cal["bias_2d_compact"]),
            ("2D_full", basis_2d_full(az, ph2), cal["bias_2d_full"]),
        ]:
            ang_c = correct(X, raw_ang, truth, wb)
            rates = common_mod.window_rates(ang_c, HZ)
            dec = common_mod.decision(rates, D, Z)[:, 1]
            # 统计 t=2..60s (58s = 98,600帧) 总静止误报帧数与占比
            tot_bad = int((dec[2 * HZ:] != 0).sum())
            long_bad[name] = dict(
                bad_frames_2_to_60s=tot_bad,
                false_pct_2_to_60s=round(100.0 * tot_bad / (len(az) - 2 * HZ), 4),
            )
        long60_rows.append(dict(
            angle=r["angle"], model=r["model"],
            r2_1d_vs_2phi=res["r2_1d_vs_2phi"],
            amp_2phi_urad_s=res["amp_2phi_urad_s"],
            rms_1d_urad_s=res["1D"]["rms_1s_urad_s"],
            max_1d_urad_s=res["1D"]["max_abs_1s_urad_s"],
            rms_2d_compact_urad_s=res["2D_compact"]["rms_1s_urad_s"],
            max_2d_compact_urad_s=res["2D_compact"]["max_abs_1s_urad_s"],
            rms_2d_full_urad_s=res["2D_full"]["rms_1s_urad_s"],
            max_2d_full_urad_s=res["2D_full"]["max_abs_1s_urad_s"],
            long_false=long_bad,
            slopes_1d=res["1D"]["slopes_1s_urad_s"],
            slopes_2d_compact=res["2D_compact"]["slopes_1s_urad_s"],
        ))

    # 汇总阶跃后第 1 秒短时瞬态幅值 (55 - 50 at t_step..t_step+1s)
    step_trans = []
    ss = [r for r in attrib_rows if r["group"] == "step_shift"]
    for ang in sorted(set(r["angle"] for r in ss)):
        for ts in sorted(set(r["step_s"] for r in ss)):
            r50 = next(r for r in ss if r["angle"] == ang and r["step_s"] == ts and r["split"] == 50)
            r55 = next(r for r in ss if r["angle"] == ang and r["step_s"] == ts and r["split"] == 55)
            ix = int(ts) - 1  # slopes_1s starts at sec=1
            step_trans.append(dict(
                angle=ang, step_s=ts,
                spike_1s_1D_urad_s=round(r55["1D"]["slopes_1s_urad_s"][ix] - r50["1D"]["slopes_1s_urad_s"][ix], 3),
                spike_1s_2D_urad_s=round(r55["2D_compact"]["slopes_1s_urad_s"][ix] - r50["2D_compact"]["slopes_1s_urad_s"][ix], 3),
                post_tail_diff_1D_urad_s=round(r55["1D"]["tail_mean480_urad_s"] - r50["1D"]["tail_mean480_urad_s"], 3),
                post_tail_diff_2D_urad_s=round(r55["2D_compact"]["tail_mean480_urad_s"] - r50["2D_compact"]["tail_mean480_urad_s"], 3),
            ))

    return dict(attrib_12s=attrib_rows, long60s=long60_rows, step_transients=step_trans)


def summarize_main(records, proto):
    methods = proto["pillar2_observers"]["methods_compared"]
    splits = proto["pillar2_main_panels"]["split_after_mHz"]
    summary = []
    for panel in (1, 2, 3):
        for split, method in itertools.product(splits, methods):
            grp = [r for r in records if (r["panel"], r["split"], r["method"]) == (panel, split, method)]
            if not grp:
                continue
            parts = {pol: [r for r in grp if r["polarity"] == pol] for pol in (0, 1, -1)}
            m = len(parts[0])
            moving = parts[1] + parts[-1]

            def sc(pool, k):
                segs = [r["segments"][k] for r in pool]
                return dict(
                    total=len(segs),
                    passed=sum(z["passed"] for z in segs),
                    blocked=sum(z["blocked"] for z in segs),
                    bad=sum(z["bad"] for z in segs),
                    recoveries=sum(z.get("recovery", False) for z in segs),
                )

            pairs = []
            for rp, rm, rs in zip(parts[1], parts[-1], parts[0]):
                for k in (1, 3):
                    xp, xm, xs = rp["segments"][k], rm["segments"][k], rs["segments"][k]
                    gain = (xp["mean480"] - xm["mean480"]) / (0.02 * xp["target"])
                    even = (xp["mean480"] + xm["mean480"]) * 500.0  # urad/s
                    stat = xs["mean480"] * 1000.0
                    valid = not (xp["blocked"] or xm["blocked"])
                    quad_ok = bool(valid and 0.9 <= gain <= 1.1 and xp["passed"] and xm["passed"])
                    pairs.append(dict(
                        segment=k, block=rp["block"], angle=rp["angle"],
                        gain=gain, even_urad_s=even, even_minus_static_urad_s=even - stat,
                        valid=valid, gain_ok=bool(valid and 0.9 <= gain <= 1.1), quad_ok=quad_ok,
                    ))

            out = dict(
                panel=panel, split=split, method=method, n=m,
                static=sc(parts[0], 4),
                returns=[sc(moving, 2), sc(moving, 4)],
                motion=[sc(moving, 1), sc(moving, 3)],
                gain_pass=[sum(z["gain_ok"] for z in pairs if z["segment"] == k) for k in (1, 3)],
                quad_pass=[sum(z["quad_ok"] for z in pairs if z["segment"] == k) for k in (1, 3)],
                max_abs_even_urad_s=max((abs(z["even_urad_s"]) for z in pairs if z["valid"]), default=None),
                max_abs_even_minus_static_urad_s=max(
                    (abs(z["even_minus_static_urad_s"]) for z in pairs if z["valid"]), default=None
                ),
                all_tail_pass=sum(all(x["passed"] for x in r["segments"]) for r in grp),
                availability_pct=round(100.0 * float(np.mean([r["available"] for r in grp])), 2),
                post_mae_mHz=max((r["last_mae_mHz"] for r in grp if r["last_mae_mHz"] is not None), default=None),
            )
            summary.append(out)
    return summary


def eval_fault_and_dphi(common_mod, cal, blocks_cache, proto):
    """评估三类参考故障注入(clean/drop/jump_0p2/stealth_5mrad) 与同源 dphi 正交互补边界。"""
    gate = proto["pillar2_observers"]["fisher_fusion"]["innovation_gate_mHz"]
    fault_types = ["clean", "drop", "jump_0p2", "stealth_5mrad"]
    fault_report = []

    # 选取复现角(25.3125, 36.5625)、盲角(9.375, 54.375)与留出角(19.125)在 55 mHz 下测试故障容错
    targets = [(1, 25.3125, "observable_replay"), (1, 36.5625, "observable_replay"),
               (4, 9.375, "blind_axis1"), (4, 54.375, "blind_axis2"),
               (5, 19.125, "observable_holdout")]
    for ft in fault_types:
        for b, ang, tag in targets:
            cfg, sigs = blocks_cache[b]
            B = float(cfg["B"]); D = cfg["D"]; Z = np.array(cfg["Z"])[:, 0]
            j = next(i for i, r in enumerate(cfg["rows"]) if r["angle"] == ang and r["split"] == 55 and r["polarity"] == 0)
            az, s3, ph2 = sigs[j]
            raw_ang = common_mod.body_angle(az, B)
            X1 = basis_1d(az); X2c = basis_2d_compact(az, ph2)
            truth = np.full(N12, 50.0); truth[8500:] = 55.0
            idx_r, vals_r = phase_sensor(truth, 740007 + 100 * cfg["panel"] + cfg["seed_index"])
            vals_f = inject_ref_fault(vals_r, ft, k_idx=20)
            f_ref = from_reference(N12, idx_r, vals_f)
            f_iq, s_bar, iq_ok = iq_channel(X1, s3, cal)
            f_fish, _, ref_use = fuse_fisher(f_iq, s_bar, iq_ok, f_ref, cal, gate_mHz=gate)
            f_hard = fuse_hard_switch(f_iq, iq_ok, f_ref)

            row_res = dict(fault=ft, block=b, angle=ang, role=tag)
            for mname, est in [("ref_2D", f_ref), ("hard_switch_2D", f_hard), ("fisher_2D", f_fish)]:
                held, ready = guard(est)
                ang_c = correct(X2c, raw_ang, held, cal["bias_2d_compact"])
                rates = common_mod.window_rates(ang_c, HZ)
                dec = common_mod.decision(rates, D, Z)[:, 1]
                dec[~ready] = 0
                blocked_post = int((~ready[8500:]).sum())
                bad_tail = int((dec[-HZ:] != 0).sum())
                # 故障窗 [8712, 9562] 全段峰值误差与阶跃稳定后故障段 [9137, 9562] 峰值误差
                peak_err_fault_win = float(np.max(np.abs(held[8712:9562] - truth[8712:9562])))
                peak_err_post_ramp = float(np.max(np.abs(held[9137:9562] - truth[9137:9562])))
                row_res[mname] = dict(
                    blocked_post_step=blocked_post,
                    avail_post_pct=round(100.0 * float(np.mean(ready[8500:])), 2),
                    peak_err_fault_win_mHz=round(peak_err_fault_win, 4),
                    peak_err_post_ramp_mHz=round(peak_err_post_ramp, 4),
                    tail_bad_frames=bad_tail,
                    tail_passed=bool(ready[-HZ:].all() and bad_tail * 1000 < 15 * HZ),
                )
            fault_report.append(row_res)

    # 同源 I/Q 载波相率 dphi 在盲角 (9.375, 54.375) 下的物理边界测试
    dphi_report = []
    cfg4, sigs4 = blocks_cache[4]
    B4 = float(cfg4["B"]); D4 = cfg4["D"]; Z4 = np.array(cfg4["Z"])[:, 0]
    for ang in (9.375, 54.375):
        for sp in (45, 50, 55):
            j = next(i for i, r in enumerate(cfg4["rows"]) if r["angle"] == ang and r["split"] == sp and r["polarity"] == 0)
            az, s3, ph2 = sigs4[j]
            raw_ang = common_mod.body_angle(az, B4)
            X2c = basis_2d_compact(az, ph2)
            truth = np.full(N12, 50.0); truth[8500:] = float(sp)
            for drift in proto["pillar2_observers"]["dphi_ortho_boundary"]["common_mode_drift_mHz"]:
                f_dp = dphi_channel(az, ph2, cal, common_mode_drift_mHz=float(drift))
                held, ready = guard(f_dp)
                ang_c = correct(X2c, raw_ang, held, cal["bias_2d_compact"])
                rates = common_mod.window_rates(ang_c, HZ)
                dec = common_mod.decision(rates, D4, Z4)[:, 1]
                dec[~ready] = 0
                use = ready[-HZ:]
                mae = float(np.abs(held[-HZ:] - truth[-HZ:])[use].mean()) if use.any() else None
                bad_tail = int((dec[-HZ:] != 0).sum())
                dphi_report.append(dict(
                    angle=ang, split=sp, common_mode_drift_mHz=float(drift),
                    avail_post_pct=round(100.0 * float(np.mean(ready[8500:])), 2),
                    last_mae_mHz=round(mae, 4) if mae is not None else None,
                    tail_bad_frames=bad_tail,
                    tail_passed=bool(ready[-HZ:].all() and bad_tail * 1000 < 15 * HZ),
                ))
    return dict(fault_injection=fault_report, dphi_ortho_boundary=dphi_report)


def eval_stress_mirror(common_mod, cal, proto, hashes):
    """Pillar 3：运动中(t=3.5s)并发频差阶跃镜像 + 10.50°跨盲角多速率镜像四元组门禁。"""
    gate = proto["pillar2_observers"]["fisher_fusion"]["innovation_gate_mHz"]

    # 8a: Concurrent step during active +/-0.01 mrad/s motion
    m8a, d8a = load_bin_block("timing74_b8_concurrent", hashes)
    B = float(m8a["B"]); D = m8a["D"]; Z = np.array(m8a["Z"])[:, 0]
    step_f = int(round(float(m8a["step_s"]) * HZ))
    edges_8a = (0, int(1.5 * HZ), int(6.5 * HZ), N12)  # [0..1.5s static, 1.5..6.5s motion (step@3.5s), 6.5..12s return]

    conc_records = []
    for sp in (45, 55):
        truth = np.full(N12, 50.0); truth[step_f:] = float(sp)
        idx_r, vals_r = phase_sensor(truth, 748100 + sp)
        f_ref = from_reference(N12, idx_r, vals_r)
        for ang in sorted(set(r["angle"] for r in m8a["rows"])):
            by_pol = {}
            for pol in (0, 1, -1):
                j = next(i for i, r in enumerate(m8a["rows"]) if r["angle"] == ang and r["split"] == sp and r["polarity"] == pol)
                by_pol[pol] = d8a[j]
            for method in ("new50_2D", "iq_2D", "fisher_2D", "oracle_2D"):
                pol_res = {}
                for pol in (0, 1, -1):
                    az, s3, ph2 = by_pol[pol]
                    raw_ang = common_mod.body_angle(az, B)
                    X1 = basis_1d(az); X2c = basis_2d_compact(az, ph2)
                    f_iq, s_bar, iq_ok = iq_channel(X1, s3, cal)
                    if method == "new50_2D":
                        est = np.full(N12, 50.0)
                    elif method == "iq_2D":
                        est = f_iq
                    elif method == "fisher_2D":
                        est, _, _ = fuse_fisher(f_iq, s_bar, iq_ok, f_ref, cal, gate_mHz=gate)
                    else:
                        est = truth
                    held, ready = guard(est)
                    ang_c = correct(X2c, raw_ang, held, cal["bias_2d_compact"])
                    rates = common_mod.window_rates(ang_c, HZ)
                    dec = common_mod.decision(rates, D, Z)[:, 1]
                    dec[~ready] = 0
                    # 在运动后段 [5.5..6.5s]（阶跃后2..3s）及回零末秒 [11..12s] 评分
                    segs = score_segments(dec, rates, ready, pol, edges=edges_8a, targets=(0, pol, 0))
                    # 也统计阶跃后整个运动持续段 [4.5..6.5s] 的平均速率与反向帧
                    sl_mot = slice(int(5.5 * HZ), int(6.5 * HZ))
                    pol_res[pol] = dict(
                        mot_seg=segs[1], ret_seg=segs[2],
                        mean480_post_step=float(rates[sl_mot, 2].mean()),
                        avail_post=float(np.mean(ready[step_f:])),
                    )
                xp, xm, xs = pol_res[1]["mot_seg"], pol_res[-1]["mot_seg"], pol_res[0]["mot_seg"]
                gain = (xp["mean480"] - xm["mean480"]) / 0.02
                even = (xp["mean480"] + xm["mean480"]) * 500.0
                stat = xs["mean480"] * 1000.0
                valid = not (xp["blocked"] or xm["blocked"])
                conc_records.append(dict(
                    angle=ang, split=sp, method=method, valid=valid,
                    odd_gain=round(gain, 5),
                    even_urad_s=round(even, 4),
                    even_minus_static_urad_s=round(even - stat, 4),
                    plus_correct_pct=round(xp["correct"] / 17.0, 2),
                    minus_correct_pct=round(xm["correct"] / 17.0, 2),
                    wrong_frames=int(xp["bad"] + xm["bad"]),
                    quad_gate_passed=bool(valid and 0.9 <= gain <= 1.1 and xp["passed"] and xm["passed"]),
                    return_recoveries=int(pol_res[1]["ret_seg"].get("recovery", False)) + int(pol_res[-1]["ret_seg"].get("recovery", False)),
                    static_tail_passed=bool(pol_res[0]["ret_seg"]["passed"]),
                ))

    # 8b: Cross blind angle 10.50 deg at +/-0.01, +/-0.1, +/-0.5 mrad/s
    m8b, d8b = load_bin_block("timing74_b8_crossblind", hashes)
    step_b = int(round(float(m8b["step_s"]) * HZ))
    cross_records = []
    for rate in (0.01, 0.1, 0.5):
        for sp in (50, 55):
            truth = np.full(N12, 50.0); truth[step_b:] = float(sp)
            idx_r, vals_r = phase_sensor(truth, 748200 + int(round(rate * 1000)) + sp)
            f_ref = from_reference(N12, idx_r, vals_r)
            by_pol = {}
            for pol in (0, 1, -1):
                j = next(i for i, r in enumerate(m8b["rows"])
                         if abs(r["rate_mrad_s"] - rate) < 1e-12 and r["split"] == sp and r["polarity"] == pol)
                by_pol[pol] = d8b[j]
            for method in ("iq_2D", "fisher_2D", "oracle_2D"):
                pol_res = {}
                for pol in (0, 1, -1):
                    az, s3, ph2 = by_pol[pol]
                    raw_ang = common_mod.body_angle(az, B)
                    X1 = basis_1d(az); X2c = basis_2d_compact(az, ph2)
                    f_iq, s_bar, iq_ok = iq_channel(X1, s3, cal)
                    if method == "iq_2D":
                        est = f_iq
                    elif method == "fisher_2D":
                        est, _, _ = fuse_fisher(f_iq, s_bar, iq_ok, f_ref, cal, gate_mHz=gate)
                    else:
                        est = truth
                    held, ready = guard(est)
                    ang_c = correct(X2c, raw_ang, held, cal["bias_2d_compact"])
                    rates = common_mod.window_rates(ang_c, HZ)
                    dec = common_mod.decision(rates, D, Z)[:, 1]
                    dec[~ready] = 0
                    idx = slice(N12 - HZ, N12)
                    y = pol
                    hit = int((dec[idx] == y).sum())
                    bad = int((dec[idx] == -y if y else dec[idx] != 0).sum())
                    blk = int((~ready[idx]).sum())
                    ok = bool(not blk and (hit * 100 > 88 * HZ and not bad if y else bad * 1000 < 15 * HZ))
                    # 记录实际物理角度起止，验证是否穿越 10.60 deg
                    th_deg = np.rad2deg(np.unwrap(az)) / 4.0
                    pol_res[pol] = dict(
                        mean480=float(rates[idx, 2].mean()),
                        hit=hit, bad=bad, blocked=blk, passed=ok,
                        avail_post=float(np.mean(ready[step_b:])),
                        theta_span_deg=[round(float(th_deg[0]), 4), round(float(th_deg[-1]), 4)],
                    )
                xp, xm, xs = pol_res[1], pol_res[-1], pol_res[0]
                gain = (xp["mean480"] - xm["mean480"]) / (2.0 * rate)
                even = (xp["mean480"] + xm["mean480"]) * 500.0
                stat = xs["mean480"] * 1000.0
                valid = not (xp["blocked"] or xm["blocked"])
                cross_records.append(dict(
                    rate_mrad_s=rate, split=sp, method=method, valid=valid,
                    avail_post_pct=round(100.0 * min(xp["avail_post"], xm["avail_post"]), 2),
                    odd_gain=round(gain, 5),
                    even_urad_s=round(even, 4),
                    even_minus_static_urad_s=round(even - stat, 4),
                    plus_correct_pct=round(xp["hit"] / 17.0, 2),
                    minus_correct_pct=round(xm["hit"] / 17.0, 2),
                    wrong_frames=int(xp["bad"] + xm["bad"]),
                    quad_gate_passed=bool(valid and 0.9 <= gain <= 1.1 and xp["passed"] and xm["passed"]),
                    theta_span_plus=xp["theta_span_deg"],
                    theta_span_minus=xm["theta_span_deg"],
                ))
    return dict(concurrent_step=conc_records, cross_blind_angle=cross_records)


def main():
    common_dir = HERE.parent / "dac_drive_trace_20261202"
    p73_dir = HERE.parent / "split_tracking_20261207"
    sys.path.insert(0, str(common_dir))
    import check_timing66 as common_mod

    proto = read_json(HERE / "timing74_protocol.json")
    hashes = {}

    # 1. 校验与 #73 重合的 162 条轨迹 az4 与 S3 逐字节一致
    matched73 = verify_parity_with_73(common_mod, p73_dir, hashes)
    print(f"[Parity] Exact bit-for-bit match with #73: {matched73}/162 trajectories")

    # 2. Block 0 独立 2D 标定
    m0, d0 = load_bin_block("timing74_b0", hashes)
    cal = calibrate(d0, m0["rows"], float(m0["B"]), proto["calibration"])
    save_json("timing74_fit.json", cal)
    print("\n=== Block 0 Independent 2D Calibration (108 runs: 12 ang x 3 split x 3 phi0) ===")
    for st in cal["stats"]:
        print(
            f"  knot={st['knot']}mHz | RMS(uRad/s): 1D={st['rms_1d_urad_s']:.3f} -> "
            f"2D_compact={st['rms_2d_compact_urad_s']:.3f} -> 2D_full={st['rms_2d_full_urad_s']:.3f} "
            f"| cond(2Dc)={st['cond_2d_compact']:.2f} | rms_s3={st['rms_s3']:.2e}"
        )
    print(f"  sigma_s3_frame={cal['sigma_s3_frame']:.3e}, min_sens={cal['min_sensitivity']:.3e}, sigma_ref={cal['sigma_ref_mHz']:.4f} mHz")

    # 3. Pillar 1 归因评估
    attrib = eval_attribution(common_mod, cal, hashes)
    save_json("timing74_attrib_score.json", attrib)
    print("\n=== Pillar 1: 60 s Full-Cycle 2*phi Attribution ===")
    for r in attrib["long60s"]:
        print(
            f"  ang={r['angle']:7.4f} {r['model']:20s} | R2(2phi)={r['r2_1d_vs_2phi']:.4f} "
            f"| RMS 1D={r['rms_1d_urad_s']:.3f} -> 2Dc={r['rms_2d_compact_urad_s']:.3f} uRad/s "
            f"| 60s false%: 1D={r['long_false']['1D']['false_pct_2_to_60s']}% -> 2Dc={r['long_false']['2D_compact']['false_pct_2_to_60s']}%"
        )

    # 4. Blocks 1..6 主矩阵 8 方法全量评分
    gate = proto["pillar2_observers"]["fisher_fusion"]["innovation_gate_mHz"]
    methods = proto["pillar2_observers"]["methods_compared"]
    records = []
    blocks_cache = {}
    for b in range(1, 7):
        cfg, sigs = load_bin_block(f"timing74_b{b}", hashes)
        blocks_cache[b] = (cfg, sigs)
        B = float(cfg["B"]); D = cfg["D"]; Z = np.array(cfg["Z"])[:, 0]
        refs = {}
        for sp in proto["pillar2_main_panels"]["split_after_mHz"]:
            truth = np.full(N12, 50.0); truth[8500:] = float(sp)
            idx_r, vals_r = phase_sensor(truth, 740007 + 100 * cfg["panel"] + cfg["seed_index"])
            refs[sp] = (truth, from_reference(N12, idx_r, vals_r))
        for r, (az, s3, ph2) in zip(cfg["rows"], sigs):
            raw_ang = common_mod.body_angle(az, B)
            X1 = basis_1d(az)
            X2c = basis_2d_compact(az, ph2)
            truth, f_ref = refs[r["split"]]
            f_iq, s_bar, iq_ok = iq_channel(X1, s3, cal)
            f_hard = fuse_hard_switch(f_iq, iq_ok, f_ref)
            f_fish, _, _ = fuse_fisher(f_iq, s_bar, iq_ok, f_ref, cal, gate_mHz=gate)

            est_map = {
                "new50_1D": (np.full(N12, 50.0), X1, cal["bias_1d"]),
                "iq_1D": (f_iq, X1, cal["bias_1d"]),
                "oracle_1D": (truth, X1, cal["bias_1d"]),
                "iq_2D": (f_iq, X2c, cal["bias_2d_compact"]),
                "ref_2D": (f_ref, X2c, cal["bias_2d_compact"]),
                "hard_switch_2D": (f_hard, X2c, cal["bias_2d_compact"]),
                "fisher_2D": (f_fish, X2c, cal["bias_2d_compact"]),
                "oracle_2D": (truth, X2c, cal["bias_2d_compact"]),
            }
            for mname in methods:
                est, Xm, wb = est_map[mname]
                held, ready = guard(est)
                ang_c = correct(Xm, raw_ang, held, wb)
                rates = common_mod.window_rates(ang_c, HZ)
                dec = common_mod.decision(rates, D, Z)[:, 1]
                dec[~ready] = 0
                use = ready[-HZ:]
                err = np.abs(held[-HZ:] - truth[-HZ:])
                records.append(dict(
                    block=b, panel=cfg["panel"], angle=r["angle"],
                    polarity=r["polarity"], split=r["split"], method=mname,
                    available=float(np.mean(ready[8500:])),
                    last_mae_mHz=float(err[use].mean()) if use.any() else None,
                    decision_sha256=hashlib.sha256((dec + 1 + 4 * ready).astype("u1").tobytes()).hexdigest(),
                    segments=score_segments(dec, rates, ready, r["polarity"]),
                ))

    summary = summarize_main(records, proto)
    print("\n=== Pillar 2: Main Matrix Summary (Panel 1 Replay / Panel 2 Blind / Panel 3 Holdout) ===")
    for s in summary:
        if s["split"] in (45, 50, 55) and s["method"] in ("iq_1D", "oracle_1D", "iq_2D", "fisher_2D", "oracle_2D"):
            print(
                f"  P{s['panel']} f={s['split']:2d} {s['method']:10s} | "
                f"Stat {s['static']['passed']:2d}/{s['static']['total']:2d} | "
                f"Ret [{s['returns'][0]['recoveries']:2d},{s['returns'][1]['recoveries']:2d}]/{s['returns'][0]['total']:2d} | "
                f"Mot2 {s['motion'][1]['passed']:2d}/{s['motion'][1]['total']:2d} | "
                f"Quad2 {s['quad_pass'][1]:2d}/{s['n']:2d} | "
                f"All5 {s['all_tail_pass']:2d}/{s['n']*3:2d} | Av {s['availability_pct']:5.1f}%"
            )

    # 5. 参考故障注入 & 同源 dphi 边界
    fault_dphi = eval_fault_and_dphi(common_mod, cal, blocks_cache, proto)
    save_json("timing74_fault_dphi.json", fault_dphi)
    print("\n=== Pillar 2b: Reference Fault Injection (55 mHz static) ===")
    for r in fault_dphi["fault_injection"]:
        if r["fault"] != "clean":
            print(
                f"  {r['fault']:13s} {r['role']:18s} ang={r['angle']:6.3f} | "
                f"blk(ref/hard/fish)={r['ref_2D']['blocked_post_step']:4d}/{r['hard_switch_2D']['blocked_post_step']:4d}/{r['fisher_2D']['blocked_post_step']:4d} | "
                f"peakErr={r['ref_2D']['peak_err_fault_win_mHz']:.3f}/{r['hard_switch_2D']['peak_err_fault_win_mHz']:.3f}/{r['fisher_2D']['peak_err_fault_win_mHz']:.3f} mHz"
            )

    # 6. Pillar 3 并发阶跃与跨盲角镜像压测
    stress = eval_stress_mirror(common_mod, cal, proto, hashes)
    save_json("timing74_stress_mirror.json", stress)
    print("\n=== Pillar 3a: Concurrent Step During Motion (t_step=3.5s, +/-0.01 mrad/s) ===")
    for r in stress["concurrent_step"]:
        if r["method"] in ("new50_2D", "iq_2D", "fisher_2D"):
            print(
                f"  ang={r['angle']:7.4f} f={r['split']:2d} {r['method']:9s} | "
                f"gain={r['odd_gain']:.4f} even={r['even_urad_s']:+6.2f} dStat={r['even_minus_static_urad_s']:+5.2f} "
                f"wrong={r['wrong_frames']:4d} quadOK={str(r['quad_gate_passed']):5s} ret={r['return_recoveries']}/2"
            )
    print("\n=== Pillar 3b: Cross Blind Angle (10.50 deg start, +/-0.01/0.1/0.5 mrad/s) ===")
    for r in stress["cross_blind_angle"]:
        print(
            f"  rate={r['rate_mrad_s']:4.2f} f={r['split']:2d} {r['method']:9s} | "
            f"av={r['avail_post_pct']:5.1f}% gain={r['odd_gain']:.4f} even={r['even_urad_s']:+6.2f} "
            f"wrong={r['wrong_frames']:4d} quadOK={str(r['quad_gate_passed']):5s} span+={r['theta_span_plus']}"
        )

    save_json("timing74_score.json", dict(
        matched_with_73=matched73,
        sha256=hashes,
        summary=summary,
        records=records,
    ))
    print("\nCHECK_TIMING74_PASS")


if __name__ == "__main__":
    main()
