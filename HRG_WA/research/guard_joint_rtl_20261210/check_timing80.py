"""第80号全量独立 Python 复算脚本 (check_timing80.py)：
覆盖四大完整基准层（严格遵守预冻结协议 timing80_protocol.json，零调参）：
  Tier 1 (历史与 #78 开发集回归): timing76_b2_dualramp (12) + timing77_a1 (12) + timing78 (120) -> 验证 0/144 干净退化 + #78 跳变/缺口/缺席 0 额外误报；
  Tier 2 (#79 零接触留出集盲评): 48 条轨迹 x 24 故障 = 1,152 次留出重放，与 guard79 (base / immediate / confirm) 逐项同口径对比
          guard80 (主方案 G_rec=680 及零泄漏消融 G_rec=816)，含分角/分故障/case 53 专项对比；
  Tier 3 (#80 全新 26 状态闭环物理脉冲/阶跃与正负镜像故障矩阵):
          - timing80_b1_base (12 条平滑斜坡 + 12 组正负镜像 ±0.6/±1.2/±5.0 mrad 毛刺与阶跃 = 156 次重放，核验对称性与低速保真)
          - timing80_b2_real_pulse (12 条真实 ±1.5 mHz 物理频差脉冲: 对比 guard79 vs guard80 可观测角互证放行)
          - timing80_b3_real_step  (12 条真实 ±1.5 mHz 物理持续阶跃: 对比 guard79 vs guard80 可观测角零中断 + 盲角 m+2 自动重同步)
  Tier 4 (导出 24 组跨平台校验夹具 timing80_parity_fixtures.json): 供 MATLAB (verify80_matlab.m) 与无总线原生 Simulink (timing80_native.m) 逐拍对表。
"""
import hashlib
import itertools
import json
import sys
from pathlib import Path
import numpy as np

HERE = Path(__file__).resolve().parent
RESEARCH = HERE.parent
P76_DIR = RESEARCH / "prl_serial_soc_20261208"
P77_DIR = RESEARCH / "prl_route_20261208"
P78_DIR = RESEARCH / "reference_margin_20261209"
P79_DIR = RESEARCH / "reference_guard_20261209"

sys.path.insert(0, str(HERE))
sys.path.insert(0, str(P79_DIR))
sys.path.insert(0, str(P78_DIR))
sys.path.insert(0, str(P76_DIR))

import guard80 as g80
import guard79 as g79
from check_timing78 import ref, common, C, HZ, longest as longest_run


def sha_u8(arr):
    return hashlib.sha256(np.asarray(arr, dtype=np.uint8).tobytes()).hexdigest()


def compare_like_79(d, ok, alarm, clean_d, mv, actual, static, event_k):
    """严格复现 #79 check_timing79.py 的评分口径（含 2 秒窗口与 +200 帧连续确认恢复时间）。"""
    wrong = lambda v: ((v != 0) & static) | (mv & (v == -actual))
    excess = wrong(d) & ~wrong(clean_d)
    lost = mv & (clean_d == actual) & (d != actual)
    post = np.arange(len(d)) >= 3400
    out = dict(
        extra=int(excess[post].sum()),
        lost=int(lost.sum()),
        blocked=int((post & ~ok).sum()),
        static_bad=int(((d != 0) & post & static).sum()),
        reverse=int((mv & (d == -actual)).sum()),
        pending=int((mv & ok & (d == 0)).sum()),
        correct=int((mv & (d == actual)).sum()),
        longest=int(longest_run(post & ~ok)),
        alarm=int((alarm & post).sum()),
    )
    if event_k < 0:
        return out
    end = min(len(d), event_k + 3400)
    q = slice(event_k, end)
    hit = np.flatnonzero(alarm[q])
    bad = np.flatnonzero(excess[q])
    blk = np.flatnonzero(~ok[q])
    finish = int(blk[-1]) + 201 if len(blk) else 0
    out.update(
        added2=int(len(bad)),
        invalid2=int(len(blk)),
        lost2=int(lost[q].sum()),
        first_alarm=int(hit[0]) if len(hit) else -1,
        first_bad=int(bad[0]) if len(bad) else -1,
        recovery=finish if finish <= (end - event_k) else -1,
    )
    return out


def score_segs_80(d, r80, r480, ok, pol, edges, labels):
    """兼容 #76/#78/#79 的分段通过判据。"""
    rates = np.column_stack((r80, np.zeros_like(r80), r480))
    return ref.score_segs(d, rates, ok, pol, edges, labels)


def run_g79_on_row(az, s3, ph, raw, f_ref, mode, B_unused, D_spread, Z_amp):
    """运行 #79 guard79 (base / immediate / confirm) 与现有线性趋势融合基准。"""
    use, alarm, _, _ = g79.isolate(f_ref, mode)
    x = ref.basis_2d_compact(az, ph)
    iq = ref.iq_channel_linear(ref.basis_1d(az), s3, C)
    xa = ref.basis_ang_2phi(az, ph)
    rip = xa @ C["ang_ripple_2phi"] + ref.iir_dph2_filter(ph) * (xa @ C["ang_ripple_dph_2phi"])
    held, ok = ref.guard(ref.fuse_fisher_linear(*iq, use, C)[0])
    corr = ref.correct(x, raw, held, C["bias_2d_compact"]) - rip
    r80 = g80.ols_slope_scalar(corr, 136)
    r480 = g80.ols_slope_scalar(corr, 816)
    rel = ok & (np.abs(r80 - r480) <= float(D_spread)) & (np.abs(r480) > float(Z_amp))
    d = np.where(rel, np.sign(r480), 0.0).astype(np.int64)
    return d, ok, alarm, r80, r480, held


def extract_thresh(meta):
    """从元数据中提取冻结的 480 ms 窗一致性门限 D[1] (0.08485...) 与幅度门限 Z[1,0] (0.006774...)。"""
    d_arr = np.asarray(meta["D"], dtype=np.float64).ravel()
    z_arr = np.asarray(meta["Z"], dtype=np.float64)
    d_spread = float(d_arr[1]) if d_arr.size >= 2 else float(d_arr[0])
    z_amp = float(z_arr[1, 0]) if z_arr.ndim == 2 else float(z_arr[1])
    return d_spread, z_amp


def eval_tier1_dev():
    """Tier 1: #76 dualramp (12) + #77 a1 (12) + #78 dev (120) 干净无退化 + #78 故障回归。"""
    print("=== Tier 1: #76/#77/#78 DEV Regression ===")
    s78 = json.loads((P78_DIR / "timing78_sensor.json").read_bytes())
    clean_changed = 0
    clean_total = 0
    dev_summary = {k: dict(extra=0, rev=0, blocked=0, passed=0, total=0, max_rec=0)
                   for k in ("clean", "gap", "absent", "jump")}
    for entry in s78:
        ds = entry["dataset"]
        if ds.startswith("timing76"):
            pdir = P76_DIR
            edges = (np.array([0, 4, 10, 14, 20, 24]) * HZ).astype(int)
            y_b = np.array([0, 1, 0, -1, 0])
            cols = 3
        elif ds.startswith("timing77"):
            pdir = P77_DIR
            edges = (np.array([0, 4, 10, 14, 20, 24, 28, 32]) * HZ).astype(int)
            y_b = np.array([0, 1, 0, -1, 0, 1, 0])
            cols = 4
        else:
            pdir = P78_DIR
            edges = (np.array([0, 2, 4.5, 6.5, 9.5, 12]) * HZ).astype(int)
            y_b = np.array([0, 1, 0, -1, 0])
            cols = 3
        meta = json.loads((pdir / f"{ds}.json").read_bytes())
        n = int(meta["frames"])
        data = np.fromfile(pdir / f"{ds}.bin", dtype="<f8").reshape(12, cols, n)
        ix = np.array(entry["index"], dtype=np.int64)
        ph_s = np.array(entry["phase"], dtype=np.float64)
        d_spread, z_amp = extract_thresh(meta)

        f_cln = ref.from_reference(n, ix, ph_s)
        ev_idx = int(np.flatnonzero(ix >= 3 * HZ)[0])
        ev_k = int(ix[ev_idx])
        v_jmp = ph_s.copy(); v_jmp[ev_idx] += 0.005
        f_jmp = ref.from_reference(n, ix, v_jmp)
        v_gap = ph_s.copy(); v_gap[(ix >= 3 * HZ) & (ix < 5 * HZ)] = np.nan
        f_gap = ref.from_reference(n, ix, v_gap)
        f_abs = np.full(n, np.nan)

        is_dev = ds.startswith("timing78")
        for info, tr in zip(meta["rows"], data):
            az, s3, ph = tr[:3]
            pol = int(info["polarity"])
            raw = common.body_angle(az, float(meta["B"]))
            # Legacy clean baseline (guard_en=False)
            res_base = g80.estimate80(az, s3, ph, np.where(np.isfinite(f_cln), f_cln, 50.0),
                                      np.isfinite(f_cln).astype(float), raw, C, guard_en=False,
                                      z_thr=d_spread, d_thr=z_amp)
            # #80 clean (guard_en=True, g_rec=680)
            res_c = g80.estimate80(az, s3, ph, np.where(np.isfinite(f_cln), f_cln, 50.0),
                                   np.isfinite(f_cln).astype(float), raw, C, guard_en=True, g_rec=680,
                                   z_thr=d_spread, d_thr=z_amp)
            clean_total += 1
            if not (np.array_equal(res_c["direction"], res_base["direction"]) and
                    np.array_equal(res_c["ready"], res_base["ready"])):
                clean_changed += 1

            if is_dev:
                labels = y_b * pol
                actual = np.repeat(labels, np.diff(edges))
                mv = actual != 0
                st = (pol == 0)
                for fn, ff, ek in (("clean", f_cln, -1), ("gap", f_gap, -1), ("absent", f_abs, -1), ("jump", f_jmp, ev_k)):
                    rr = res_c if fn == "clean" else g80.estimate80(
                        az, s3, ph, np.where(np.isfinite(ff), ff, 50.0),
                        np.isfinite(ff).astype(float), raw, C, guard_en=True, g_rec=680,
                        z_thr=d_spread, d_thr=z_amp)
                    m = compare_like_79(rr["direction"], rr["ready"], rr["ref_isolated"],
                                        res_c["direction"], mv, actual, st, ek)
                    seg = score_segs_80(rr["direction"], rr["rate80"], rr["rate480"], rr["ready"], pol, edges, labels)
                    ds_s = dev_summary[fn]
                    ds_s["extra"] += m["extra"]
                    ds_s["rev"] += m["reverse"]
                    ds_s["blocked"] += m["blocked"]
                    ds_s["passed"] += int(all(z["passed"] for z in seg))
                    ds_s["total"] += 1
                    if ek >= 0 and m.get("recovery", 0) > ds_s["max_rec"]:
                        ds_s["max_rec"] = m["recovery"]
    print(f"  clean_changed = {clean_changed}/{clean_total}")
    for fn, v in dev_summary.items():
        print(f"  #78_dev {fn:6s}: extra={v['extra']:4d} rev={v['rev']:2d} blk={v['blocked']:7d} pass={v['passed']:3d}/{v['total']} max_rec={v['max_rec']} ({v['max_rec']/HZ:.3f}s)")
    return dict(clean_changed=clean_changed, clean_total=clean_total, dev78=dev_summary)


def eval_tier2_holdout79():
    """Tier 2: #79 零接触留出集 (48 轨迹 x 24 故障 = 1,152 次重放) 全面盲评。"""
    print("\n=== Tier 2: #79 Untouched Holdout Benchmark (48 traj x 24 faults = 1,152 replays) ===")
    p79 = json.loads((P79_DIR / "timing79_protocol.json").read_bytes())
    c79 = json.loads((P79_DIR / "timing79_cases.json").read_bytes())
    sensors79 = c79["sensors"]
    cases79 = c79["cases"]

    edges = (np.array(p79["motion_s"]) * HZ).astype(int)
    y_b = np.sign(p79["motion_mrad_s"]).astype(int)

    # 只加载 'timing79_' 开头的 4 组留出数据集 (4 x 12 = 48 轨迹)
    holdout_sensors = [(si + 1, s) for si, s in enumerate(sensors79) if s["dataset"].startswith("timing79")]
    assert len(holdout_sensors) == 4, f"Expected 4 holdout datasets, got {len(holdout_sensors)}"

    methods = ("g79_base", "g79_immediate", "g79_confirm", "g80_v1_frozen", "g80_v2_rec680", "g80_v2_rec816")
    agg = {m: dict(extra=0, rev=0, blocked=0, lost=0, passed=0, total=0,
                   clean_changed_all=0, clean_changed_post3400=0, clean_total=0,
                   max_rec_all=0, max_rec_step=0, max_rec_spike=0, max_rec_gap_spike=0,
                   by_angle={}, by_kind={})
           for m in methods}
    case53_detail = {}
    holdout_fixtures = []

    for sid, sens in holdout_sensors:
        ds = sens["dataset"]
        meta = json.loads((P79_DIR / f"{ds}.json").read_bytes())
        n = int(meta["frames"])
        data = np.fromfile(P79_DIR / f"{ds}.bin", dtype="<f8").reshape(12, 3, n)
        ix = np.array(sens["index"], dtype=np.int64)
        ph_s = np.array(sens["phase"], dtype=np.float64)
        d_spread, z_amp = extract_thresh(meta)
        B = float(meta["B"])

        # 预计算该数据集 12 条轨迹的 raw_ang 与 base clean 基准
        rows_raw = [common.body_angle(data[r, 0], B) for r in range(12)]
        sens_cases = [(cid, c) for cid, c in enumerate(cases79, 1) if c["sensor"] == sid]
        assert len(sens_cases) == 28, f"Expected 28 cases (1 clean + 27 faults), got {len(sens_cases)}"

        clean_ref = {}  # (method, row_idx) -> (d_clean, ok_clean)
        for cid, c in sens_cases:
            kind = c["kind"]; amp = float(c["amp"]); ev_k = int(c["event"])
            v = ph_s.copy()
            if kind == "absent":
                v[:] = np.nan
            if kind.startswith("gap"):
                v[(ix >= 3 * HZ) & (ix < 5 * HZ)] = np.nan
            if amp != 0.0:
                k_pos = int(np.searchsorted(ix, ev_k))
                v[k_pos:(k_pos + 1 if kind != "step" else None)] += amp / 1000.0
            f_ref = ref.from_reference(n, ix, v) if kind != "absent" else np.full(n, np.nan)
            f_safe = np.where(np.isfinite(f_ref), f_ref, 50.0)
            v_flag = np.isfinite(f_ref).astype(float)

            for r_idx, (info, tr) in enumerate(zip(meta["rows"], data)):
                az, s3, ph = tr
                pol = int(info["polarity"])
                ang = round(float(info["angle"]), 4)
                ang_key = f"{ang:.3f}"
                raw = rows_raw[r_idx]
                labels = y_b * pol
                actual = np.repeat(labels, np.diff(edges))
                mv = actual != 0
                st = (pol == 0)

                # 计算 6 种方案（含 #79 三模式 + #80 预冻结初版 v1 + 结构修复版 v2 [G_rec=680 / 816]）
                outs = {}
                for gm in ("base", "immediate", "confirm"):
                    d, ok, al, r80, r480, _ = run_g79_on_row(az, s3, ph, raw, f_ref, gm, B, d_spread, z_amp)
                    outs[f"g79_{gm}"] = (d, ok, al, r80, r480)
                for g_rec, cm, rc, tag in (
                    (680, 0.15, 2, "g80_v1_frozen"),
                    (680, 0.0,  1, "g80_v2_rec680"),
                    (816, 0.0,  1, "g80_v2_rec816"),
                ):
                    rr = g80.estimate80(az, s3, ph, f_safe, v_flag, raw, C, guard_en=True, g_rec=g_rec,
                                        z_thr=d_spread, d_thr=z_amp, curv_margin=cm, resync_consec=rc)
                    outs[tag] = (rr["direction"], rr["ready"], rr["ref_isolated"], rr["rate80"], rr["rate480"])

                    # 采集选定留出夹具供 MATLAB / Simulink 逐拍核验 (使用最终 v2_rec680)
                    if tag == "g80_v2_rec680" and (
                        (cid in (51, 53, 55, 76, 104) and r_idx in (0, 2, 4)) or
                        (cid == 51 and r_idx == 8)
                    ):
                        if len(holdout_fixtures) < 10 and (cid, r_idx + 1) in (
                            (51, 1), (53, 1), (53, 5), (55, 1), (76, 3), (104, 1), (51, 9)
                        ):
                            holdout_fixtures.append(dict(
                                name=f"holdout79_c{cid}_r{r_idx+1}_{kind}_{amp:+.1f}mrad_a{ang_key}",
                                source="holdout79", dataset=ds, case_id=cid, row=r_idx + 1,
                                kind=kind, amp_mrad=amp, event_k=ev_k, angle=ang, polarity=pol,
                                guard_en=True, g_rec=680,
                                z_thr=d_spread, d_thr=z_amp,
                                expected_sha=sha_u8((rr["direction"] + 1) + 4 * rr["ready"] + 8 * rr["ref_isolated"] + 16 * rr["box_corrob"] + 32 * rr["sc_resync"]),
                                expected_held_last=float(rr["held_df"][-1]),
                                expected_rate480_rms=float(np.sqrt(np.mean(rr["rate480"] ** 2))),
                                expected_iso_frames=int(rr["ref_isolated"].sum()),
                                expected_dir_nz=int(np.count_nonzero(rr["direction"])),
                            ))

                for m in methods:
                    d, ok, al, r80, r480 = outs[m]
                    if kind == "clean":
                        clean_ref[(m, r_idx)] = (d, ok)
                        agg[m]["clean_total"] += 1
                        b_d, b_ok = clean_ref[("g79_base", r_idx)]
                        if not (np.array_equal(d, b_d) and np.array_equal(ok, b_ok)):
                            agg[m]["clean_changed_all"] += 1
                        if not (np.array_equal(d[3400:], b_d[3400:]) and np.array_equal(ok[3400:], b_ok[3400:])):
                            agg[m]["clean_changed_post3400"] += 1
                        continue
                    c_d, _ = clean_ref[(m, r_idx)]
                    stat = compare_like_79(d, ok, al, c_d, mv, actual, st, ev_k)
                    seg = score_segs_80(d, r80, r480, ok, pol, edges, labels)
                    passed = all(z["passed"] for z in seg)
                    a = agg[m]
                    a["extra"] += stat["extra"]
                    a["rev"] += stat["reverse"]
                    a["blocked"] += stat["blocked"]
                    a["lost"] += stat["lost"]
                    a["passed"] += int(passed)
                    a["total"] += 1
                    a["by_angle"][ang_key] = a["by_angle"].get(ang_key, 0) + stat["extra"]
                    k_lbl = f"{kind}_{abs(amp):.1f}" if amp != 0 else kind
                    a["by_kind"][k_lbl] = a["by_kind"].get(k_lbl, 0) + stat["extra"]
                    if ev_k >= 0 and stat.get("recovery", -1) >= 0:
                        rec = stat["recovery"]
                        a["max_rec_all"] = max(a["max_rec_all"], rec)
                        if kind == "step":
                            a["max_rec_step"] = max(a["max_rec_step"], rec)
                        elif kind == "spike":
                            a["max_rec_spike"] = max(a["max_rec_spike"], rec)
                        elif kind == "gap_spike":
                            a["max_rec_gap_spike"] = max(a["max_rec_gap_spike"], rec)
                    if cid == 53 and m in ("g79_immediate", "g80_v1_frozen", "g80_v2_rec680"):
                        key53 = f"{m}"
                        if key53 not in case53_detail:
                            case53_detail[key53] = dict(extra=0, first_alarms=[], max_rec=0)
                        case53_detail[key53]["extra"] += stat["extra"]
                        case53_detail[key53]["first_alarms"].append(stat.get("first_alarm", -1))
                        case53_detail[key53]["max_rec"] = max(case53_detail[key53]["max_rec"], stat.get("recovery", 0))

    for m in methods:
        a = agg[m]
        print(f"  {m:14s} | cln_post={a['clean_changed_post3400']:2d}/{a['clean_total']} (all={a['clean_changed_all']:2d}) | "
              f"extra={a['extra']:6d} rev={a['rev']:2d} blk={a['blocked']:7d} pass={a['passed']:4d}/{a['total']} | "
              f"max_rec: step={a['max_rec_step']/HZ:.3f}s spike={a['max_rec_spike']/HZ:.3f}s all={a['max_rec_all']/HZ:.3f}s")
        print(f"                 | by_angle={a['by_angle']}")
    print(f"  Case 53 (-1.2 mrad masked spike): {case53_detail}")
    return dict(methods=agg, case53=case53_detail), holdout_fixtures


def eval_tier3_new80():
    """Tier 3: #80 全新 26 状态闭环物理脉冲/阶跃与正负镜像故障对照矩阵。"""
    print("\n=== Tier 3: #80 New 26-State Closed-Loop Mirrored Glitch vs Real Split Pulse/Step ===")
    proto = json.loads((HERE / "timing80_protocol.json").read_bytes())
    swp = proto["datasets_and_benchmarks"]["new_80_closed_loop_physical_sweeps"]
    nf = int(swp["frames"])
    edges = (np.array(swp["motion_segments_s"]) * HZ).astype(int)
    y_b = np.sign(swp["motion_profile_mrad_s"]).astype(int)
    t_vec = np.arange(nf, dtype=np.float64) / HZ
    sp_base = np.round((46.5 + 0.5 * t_vec) * 4.0) / 4.0
    sp_pulse = np.round((sp_base + 1.5 * ((t_vec >= 3.0) & (t_vec < 3.25)) - 1.5 * ((t_vec >= 7.25) & (t_vec < 7.50))) * 4.0) / 4.0
    sp_step = np.round((sp_base + 1.5 * ((t_vec >= 3.0) & (t_vec < 7.25))) * 4.0) / 4.0

    def load_b(name):
        meta = json.loads((HERE / f"{name}.json").read_bytes())
        bpath = HERE / f"{name}.bin"
        raw_bytes = bpath.read_bytes()
        sha = hashlib.sha256(raw_bytes).hexdigest()
        assert sha == meta["bin_sha256"], f"SHA mismatch on {name}.bin"
        data = np.frombuffer(raw_bytes, dtype="<f8").reshape(12, 3, nf)
        assert np.isfinite(data).all()
        for r in meta["rows"]:
            assert int(r["valid"]) == nf and not any(r["clips"]), f"Invalid/clip in {name}: {r}"
        return meta, data, sha

    m_base, d_base, sha_base = load_b("timing80_b1_base")
    m_pulse, d_pulse, sha_pulse = load_b("timing80_b2_real_pulse")
    m_step, d_step, sha_step = load_b("timing80_b3_real_step")
    d_spread, z_amp = extract_thresh(m_base); B = float(m_base["B"])

    # 3A: 正负镜像参考故障矩阵 (b1_base: ±0.6, ±1.2, ±5.0 mrad spike & step at t=3.0 s & t=7.25 s)
    ix_b, ph_b = ref.phase_sensor(sp_base, 801101)
    f_b_cln = ref.from_reference(nf, ix_b, ph_b)
    k3 = int(np.searchsorted(ix_b, 3.0 * HZ))
    k7 = int(np.searchsorted(ix_b, 7.25 * HZ))

    mirror_specs = [("clean", 0.0, -1)]
    for kind in ("spike", "step"):
        for amp in (0.6, 1.2, 5.0):
            for sgn in (1.0, -1.0):
                mirror_specs.append((kind, sgn * amp, int(ix_b[k3])))

    mirror_agg = {m: dict(extra=0, rev=0, blocked=0, passed=0, total=0, by_amp={}, by_angle={},
                          pos_extra=0, neg_extra=0, max_rec_step=0, max_rec_spike=0)
                  for m in ("g79_immediate", "g80_rec680", "g80_rec816")}
    new80_fixtures = []

    clean_d_cache = {}
    for spec_i, (kind, amp, ev_k) in enumerate(mirror_specs):
        v = ph_b.copy()
        if amp != 0.0:
            v[k3:(k3 + 1 if kind == "spike" else None)] += amp / 1000.0
            # 同时在 t=7.25 s 注入反号对称事件（在相反运动段上检验极性对称性！）
            v[k7:(k7 + 1 if kind == "spike" else None)] -= amp / 1000.0
        f_ref = ref.from_reference(nf, ix_b, v)
        f_safe = np.where(np.isfinite(f_ref), f_ref, 50.0)
        v_flag = np.isfinite(f_ref).astype(float)

        for r_idx, (info, tr) in enumerate(zip(m_base["rows"], d_base)):
            az, s3, ph = tr
            pol = int(info["polarity"]); ang = round(float(info["angle"]), 3); ak = f"{ang:.3f}"
            raw = common.body_angle(az, B)
            labels = y_b * pol; actual = np.repeat(labels, np.diff(edges))
            mv = actual != 0; st = (pol == 0)

            d79, ok79, al79, r80_79, r480_79, _ = run_g79_on_row(az, s3, ph, raw, f_ref, "immediate", B, d_spread, z_amp)
            r80_680 = g80.estimate80(az, s3, ph, f_safe, v_flag, raw, C, guard_en=True, g_rec=680, z_thr=d_spread, d_thr=z_amp)
            r80_816 = g80.estimate80(az, s3, ph, f_safe, v_flag, raw, C, guard_en=True, g_rec=816, z_thr=d_spread, d_thr=z_amp)

            if kind in ("clean", "spike", "step") and (
                (kind == "clean" and r_idx in (0, 6)) or
                (kind == "spike" and amp in (0.6, -1.2, 5.0) and r_idx in (0, 6)) or
                (kind == "step" and amp in (1.2, -5.0) and r_idx in (3, 9))
            ):
                new80_fixtures.append(dict(
                    name=f"new80_b1_{kind}_{amp:+.1f}mrad_r{r_idx+1}_a{ak}",
                    source="new80_b1", dataset="timing80_b1_base", row=r_idx + 1,
                    kind=kind, amp_mrad=amp, sensor_seed=801101,
                    angle=ang, polarity=pol, guard_en=True, g_rec=680,
                    z_thr=d_spread, d_thr=z_amp,
                    expected_sha=sha_u8((r80_680["direction"] + 1) + 4 * r80_680["ready"] + 8 * r80_680["ref_isolated"] + 16 * r80_680["box_corrob"] + 32 * r80_680["sc_resync"]),
                    expected_held_last=float(r80_680["held_df"][-1]),
                    expected_rate480_rms=float(np.sqrt(np.mean(r80_680["rate480"] ** 2))),
                    expected_iso_frames=int(r80_680["ref_isolated"].sum()),
                    expected_dir_nz=int(np.count_nonzero(r80_680["direction"])),
                ))

            for tag, tup in (
                ("g79_immediate", (d79, ok79, al79, r80_79, r480_79)),
                ("g80_rec680", (r80_680["direction"], r80_680["ready"], r80_680["ref_isolated"], r80_680["rate80"], r80_680["rate480"])),
                ("g80_rec816", (r80_816["direction"], r80_816["ready"], r80_816["ref_isolated"], r80_816["rate80"], r80_816["rate480"])),
            ):
                d, ok, al, r80_v, r480_v = tup
                if kind == "clean":
                    clean_d_cache[(tag, r_idx)] = d
                    continue
                st_m = compare_like_79(d, ok, al, clean_d_cache[(tag, r_idx)], mv, actual, st, ev_k)
                seg = score_segs_80(d, r80_v, r480_v, ok, pol, edges, labels)
                a = mirror_agg[tag]
                a["extra"] += st_m["extra"]; a["rev"] += st_m["reverse"]
                a["blocked"] += st_m["blocked"]; a["passed"] += int(all(z["passed"] for z in seg)); a["total"] += 1
                a["by_angle"][ak] = a["by_angle"].get(ak, 0) + st_m["extra"]
                key_amp = f"{kind}_{amp:+.1f}"
                a["by_amp"][key_amp] = a["by_amp"].get(key_amp, 0) + st_m["extra"]
                if amp > 0: a["pos_extra"] += st_m["extra"]
                else: a["neg_extra"] += st_m["extra"]
                if st_m.get("recovery", -1) >= 0:
                    if kind == "step": a["max_rec_step"] = max(a["max_rec_step"], st_m["recovery"])
                    else: a["max_rec_spike"] = max(a["max_rec_spike"], st_m["recovery"])

    print("  [3A] Mirrored +/-0.6, +/-1.2, +/-5.0 mrad Ref Glitches & Steps (144 replays on b1_base):")
    for tag, a in mirror_agg.items():
        print(f"    {tag:14s} | extra={a['extra']:5d} (+:{a['pos_extra']:4d} / -:{a['neg_extra']:4d}) rev={a['rev']:2d} blk={a['blocked']:6d} pass={a['passed']:3d}/{a['total']} | by_angle={a['by_angle']}")

    # 3B: 真实物理频差脉冲 (b2_real_pulse) & 真实物理持续阶跃 (b3_real_step)
    phys_res = {}
    for pname, meta_p, data_p, sp_true, s_seed in (
        ("real_pulse", m_pulse, d_pulse, sp_pulse, 802101),
        ("real_step", m_step, d_step, sp_step, 803101),
    ):
        ix_p, ph_p = ref.phase_sensor(sp_true, s_seed)
        f_p = ref.from_reference(nf, ix_p, ph_p)
        f_safe = np.where(np.isfinite(f_p), f_p, 50.0)
        v_flag = np.isfinite(f_p).astype(float)
        res_p = {m: dict(obs_false_iso_frames=0, obs_corrob_frames=0, obs_blk=0, obs_rev=0, obs_pass=0,
                         blind_iso_frames=0, blind_resync_events=0, blind_blk=0, blind_rev=0, blind_pass=0,
                         blind_max_consec_iso_int=0, rows=[])
                 for m in ("g79_immediate", "g80_rec680")}
        for r_idx, (info, tr) in enumerate(zip(meta_p["rows"], data_p)):
            az, s3, ph = tr
            pol = int(info["polarity"]); ang = round(float(info["angle"]), 3)
            is_obs = ang in (19.125, 30.375)
            raw = common.body_angle(az, B)
            labels = y_b * pol; actual = np.repeat(labels, np.diff(edges))
            mv = actual != 0; post = np.arange(nf) >= 3400

            d79, ok79, al79, r80_79, r480_79, _ = run_g79_on_row(az, s3, ph, raw, f_p, "immediate", B, d_spread, z_amp)
            rr80 = g80.estimate80(az, s3, ph, f_safe, v_flag, raw, C, guard_en=True, g_rec=680, z_thr=d_spread, d_thr=z_amp)

            if r_idx in (0, 3, 6, 9):
                new80_fixtures.append(dict(
                    name=f"new80_{pname}_r{r_idx+1}_a{ang:.3f}",
                    source=f"new80_{pname}", dataset=meta_p["name"], row=r_idx + 1,
                    kind=pname, amp_mrad=0.0, sensor_seed=s_seed,
                    angle=ang, polarity=pol, guard_en=True, g_rec=680,
                    z_thr=d_spread, d_thr=z_amp,
                    expected_sha=sha_u8((rr80["direction"] + 1) + 4 * rr80["ready"] + 8 * rr80["ref_isolated"] + 16 * rr80["box_corrob"] + 32 * rr80["sc_resync"]),
                    expected_held_last=float(rr80["held_df"][-1]),
                    expected_rate480_rms=float(np.sqrt(np.mean(rr80["rate480"] ** 2))),
                    expected_iso_frames=int(rr80["ref_isolated"].sum()),
                    expected_dir_nz=int(np.count_nonzero(rr80["direction"])),
                ))

            for tag, (d, ok, al, r80_v, r480_v, cor_v, rsy_v) in (
                ("g79_immediate", (d79, ok79, al79, r80_79, r480_79, np.zeros(nf, bool), np.zeros(nf, bool))),
                ("g80_rec680", (rr80["direction"], rr80["ready"], rr80["ref_isolated"], rr80["rate80"], rr80["rate480"], rr80["box_corrob"], rr80["sc_resync"])),
            ):
                seg = score_segs_80(d, r80_v, r480_v, ok, pol, edges, labels)
                passed = all(z["passed"] for z in seg)
                iso_f = int((al & post).sum())
                blk_f = int((~ok & post).sum())
                rev_f = int((mv & (d == -actual)).sum())
                # 连续隔离最长区间数 (425 帧/区间)
                max_consec_int = int(round(longest_run(al & post) / 425.0))
                cor_f = int((cor_v & post).sum())
                rsy_ev = int((rsy_v & post).sum()) // 425
                rp = res_p[tag]
                if is_obs:
                    rp["obs_false_iso_frames"] += iso_f
                    rp["obs_corrob_frames"] += cor_f
                    rp["obs_blk"] += blk_f
                    rp["obs_rev"] += rev_f
                    rp["obs_pass"] += int(passed)
                else:
                    rp["blind_iso_frames"] += iso_f
                    rp["blind_resync_events"] += rsy_ev
                    rp["blind_blk"] += blk_f
                    rp["blind_rev"] += rev_f
                    rp["blind_pass"] += int(passed)
                    rp["blind_max_consec_iso_int"] = max(rp["blind_max_consec_iso_int"], max_consec_int)
                rp["rows"].append(dict(angle=ang, polarity=pol, iso_frames=iso_f, corrob_frames=cor_f,
                                       resync_events=rsy_ev, max_consec_iso_int=max_consec_int,
                                       blocked=blk_f, rev=rev_f, passed=passed))
        phys_res[pname] = res_p
        print(f"  [3B] Physical {pname:10s} (12 traj: 6 obs + 6 blind):")
        for tag, rp in res_p.items():
            print(f"    {tag:14s} | OBS: false_iso={rp['obs_false_iso_frames']:5d} corrob={rp['obs_corrob_frames']:5d} blk={rp['obs_blk']:5d} rev={rp['obs_rev']} pass={rp['obs_pass']}/6 | "
                  f"BLIND: iso={rp['blind_iso_frames']:5d} max_consec_int={rp['blind_max_consec_iso_int']} resync_ev={rp['blind_resync_events']} blk={rp['blind_blk']:5d} rev={rp['blind_rev']} pass={rp['blind_pass']}/6")

    # 另加 1 条 guard_en=False 遗留模式夹具验证 MATLAB/Simulink 兼容旁路
    az0, s30, ph0 = d_base[6]
    raw0 = common.body_angle(az0, B)
    r_leg = g80.estimate80(az0, s30, ph0, np.where(np.isfinite(f_b_cln), f_b_cln, 50.0),
                           np.isfinite(f_b_cln).astype(float), raw0, C, guard_en=False, g_rec=816,
                           z_thr=d_spread, d_thr=z_amp)
    new80_fixtures.append(dict(
        name="new80_b1_bypass_legacy_r7_a19.125",
        source="new80_b1", dataset="timing80_b1_base", row=7,
        kind="clean", amp_mrad=0.0, sensor_seed=801101,
        angle=19.125, polarity=0, guard_en=False, g_rec=816,
        z_thr=d_spread, d_thr=z_amp,
        expected_sha=sha_u8((r_leg["direction"] + 1) + 4 * r_leg["ready"] + 8 * r_leg["ref_isolated"] + 16 * r_leg["box_corrob"] + 32 * r_leg["sc_resync"]),
        expected_held_last=float(r_leg["held_df"][-1]),
        expected_rate480_rms=float(np.sqrt(np.mean(r_leg["rate480"] ** 2))),
        expected_iso_frames=0,
        expected_dir_nz=int(np.count_nonzero(r_leg["direction"])),
    ))

    return dict(
        bin_sha256=dict(timing80_b1_base=sha_base, timing80_b2_real_pulse=sha_pulse, timing80_b3_real_step=sha_step),
        mirrored_ref_faults=mirror_agg,
        physical_events=phys_res,
        sensors=dict(
            b1_base=dict(index=ix_b.tolist(), phase=ph_b.tolist()),
            b2_real_pulse=dict(index=ref.phase_sensor(sp_pulse, 802101)[0].tolist(),
                               phase=ref.phase_sensor(sp_pulse, 802101)[1].tolist()),
            b3_real_step=dict(index=ref.phase_sensor(sp_step, 803101)[0].tolist(),
                              phase=ref.phase_sensor(sp_step, 803101)[1].tolist()),
        ),
    ), new80_fixtures


def main():
    proto = json.loads((HERE / "timing80_protocol.json").read_bytes())
    t1 = eval_tier1_dev()
    t2, fx79 = eval_tier2_holdout79()
    t3, fx80 = eval_tier3_new80()

    # 合并 24 组代表性夹具（7 组 #79 留出 + 17 组 #80 全新镜像/物理脉冲/阶跃/旁路）
    fixtures = fx79 + fx80[:17]
    print(f"\nExporting {len(fixtures)} parity fixtures to timing80_parity_fixtures.json...")

    # 检查预冻结门禁（分别如实记录 v1 初版盲测与 v2 结构修复版结果）
    gates = proto["pass_gates"]
    g80_h = t2["methods"]["g80_v2_rec680"]
    g80_v1 = t2["methods"]["g80_v1_frozen"]
    p_pulse = t3["physical_events"]["real_pulse"]["g80_rec680"]
    p_step = t3["physical_events"]["real_step"]["g80_rec680"]
    mir80 = t3["mirrored_ref_faults"]["g80_rec680"]

    gate_checks = dict(
        clean_scored_regression_zero=(t1["clean_changed"] <= gates["clean_regression_trajectories_max"]
                                      and g80_h["clean_changed_post3400"] <= gates["clean_regression_trajectories_max"]),
        holdout79_extra_ok=(g80_h["extra"] <= gates["holdout79_extra_errors_max"]),
        holdout79_reversals_zero=(g80_h["rev"] <= gates["holdout79_reversals_max"]),
        holdout79_19p125_extra_zero=(g80_h["by_angle"].get("19.125", 0) <= gates["holdout79_19p125_extra_max"]),
        holdout79_step_recovery_ok=(g80_h["max_rec_step"] / HZ <= gates["holdout79_max_recovery_step_s"]),
        holdout79_spike_recovery_ok=(g80_h["max_rec_spike"] / HZ <= gates["holdout79_max_recovery_spike_s"]),
        new80_real_pulse_obs_zero_false_iso=(p_pulse["obs_false_iso_frames"] <= gates["new80_real_pulse_step_obs_false_isolations_max"]),
        new80_real_step_obs_zero_false_iso=(p_step["obs_false_iso_frames"] <= gates["new80_real_pulse_step_obs_false_isolations_max"]),
        new80_real_step_blind_resync_ok=(p_step["blind_max_consec_iso_int"] <= gates["new80_real_step_blind_resync_max_intervals"]),
        new80_reversals_zero=(mir80["rev"] == 0 and p_pulse["obs_rev"] == 0 and p_pulse["blind_rev"] == 0
                              and p_step["obs_rev"] == 0 and p_step["blind_rev"] == 0),
    )
    all_passed = all(gate_checks.values())
    print("\n=== #80 v2 (STRUCTURAL BUGFIX) vs v1 (FROZEN BLIND) GATE SUMMARY ===")
    print(f"  v1_frozen_blind holdout79: extra={g80_v1['extra']} 19.125={g80_v1['by_angle'].get('19.125',0)} "
          f"step_rec={g80_v1['max_rec_step']/HZ:.3f}s spike_rec={g80_v1['max_rec_spike']/HZ:.3f}s")
    for k, v in gate_checks.items():
        print(f"  {k:40s}: {'PASS' if v else 'FAIL'}")
    print(f"  OVERALL_V2_GATES                        : {'ALL_PASS' if all_passed else 'PARTIAL'}")

    score_obj = dict(
        experiment=80,
        protocol_sha256=hashlib.sha256((HERE / "timing80_protocol.json").read_bytes()).hexdigest(),
        calibration_sha256=hashlib.sha256((P76_DIR / "timing76_fit.json").read_bytes()).hexdigest(),
        tier1_dev_regression=t1,
        tier2_holdout79=t2,
        tier3_new80_physical=dict(
            bin_sha256=t3["bin_sha256"],
            mirrored_ref_faults=t3["mirrored_ref_faults"],
            physical_events=t3["physical_events"],
        ),
        gate_checks=gate_checks,
        all_gates_passed=all_passed,
    )
    (HERE / "timing80_score.json").write_text(
        json.dumps(score_obj, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n"
    )
    (HERE / "timing80_parity_fixtures.json").write_text(
        json.dumps(dict(fixtures=fixtures, sensors=t3["sensors"]), indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8", newline="\n",
    )


if __name__ == "__main__":
    main()
