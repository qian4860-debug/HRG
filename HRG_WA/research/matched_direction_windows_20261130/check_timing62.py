"""从候选角度独立核验双窗标定、匿名发布、反转确认和同一静止预算下的权衡。"""
import argparse
from collections import defaultdict
import importlib.util
import json
from pathlib import Path

import numpy as np


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def module(path):
    spec = importlib.util.spec_from_file_location(path.stem, path)
    loaded = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(loaded)
    return loaded


def equal_rates(a, b):
    assert a.shape == b.shape and np.array_equal(np.isfinite(a), np.isfinite(b))
    delta = float(np.nanmax(np.abs(a-b)))
    assert delta < 1e-7, delta
    return delta


def thresholds(rates, q):
    """按全部静止帧的联合预算计算幅值门槛，平票在严格的大于比较下留作待定。"""
    n = len(rates)
    rank = int(np.ceil(q["difference_quantile"]*n))
    quota = np.floor(n*np.array(q["joint_false_budgets"])).astype(int)
    D, Z, hits = [], [], []
    for i in (1, 2):
        difference = np.abs(rates[:, 0]-rates[:, i])
        d = np.sort(difference)[rank-1]
        keep = difference <= d
        magnitudes = np.abs(rates[keep, i])
        z = np.sort(magnitudes)[::-1][quota]
        D.append(d)
        Z.append(z)
        hits.append((magnitudes[:, None] > z).sum(axis=0))
    return np.array(D), np.array(Z), np.array(hits), rank, quota


def calibration(folder, s, fit):
    q = s["calibration"]
    raw = read(folder/"timing62_calibration.json")
    t = np.array(raw["time_s"])
    dt = 1/s["frame_rate_Hz"]
    widths = np.rint(np.array(s["windows_s"])/dt).astype(int)
    assert raw["revision"] == s["revision"] and len(t) == q["frames"]
    assert np.allclose(np.diff(t), dt, rtol=0, atol=1e-12)
    samples, direct, design, seeds = [], [], set(), set()
    for row in raw["rows"]:
        angle = np.array(row["angle_rad"], float)
        candidate = np.array(row["candidate_valid"], bool)
        ref = fit(t, angle, candidate, dt, widths)
        actual = np.array(row["rates"], float)
        equal_rates(ref, actual)
        k = q["angles_deg"].index(row["beta_deg"])*q["repetitions"] + row["rep"]
        assert np.array_equal(row["seeds"], np.array(q["seeds_base"])+k*np.array(q["seed_stride"]))
        seeds.add(tuple(row["seeds"]))
        design.add((row["beta_deg"], tuple(row["offset_16"]), row["rep"]))
        samples.append(actual[q["skip_frames"]:])
        direct.append(ref[q["skip_frames"]:])
    expected = {(a, tuple(o), r) for a in q["angles_deg"] for o in s["offset_16"] for r in range(1, q["repetitions"]+1)}
    assert len(raw["rows"]) == len(design) == 16 and design == expected and len(seeds) == 8
    pool = np.concatenate(samples)
    assert len(pool) == raw["n_retained"] == 40000 and np.isfinite(pool).all()
    D, Z, counts, rank, quotas = thresholds(pool, q)
    refD, refZ, _, _, _ = thresholds(np.concatenate(direct), q)
    assert np.allclose(D, raw["D"], rtol=0, atol=1e-13) and np.allclose(Z, raw["Z"], rtol=0, atol=1e-13)
    assert np.allclose(D, refD, rtol=0, atol=1e-10) and np.allclose(Z, refZ, rtol=0, atol=1e-10)
    assert rank == raw["rank_D"] and np.array_equal(quotas, raw["quota"])
    assert np.array_equal(counts, raw["false_counts"]) and np.all(counts <= quotas)
    print("D", D, "Z", Z.tolist(), "joint counts", counts.tolist(), "/", len(pool), flush=True)
    return np.array(raw["D"]), np.array(raw["Z"]), seeds


def release(rates, D, Z):
    """数值的一列是 240 ms 估计，方向分别用自身候选的符号，允许与该数值异号。"""
    finite = np.isfinite(rates)
    direction = np.zeros((len(rates), 4), int)
    for j in range(4):
        w = j%2
        estimate = rates[:, w+1]
        ok = finite[:, 0] & finite[:, 1] & finite[:, w+1]
        ok &= (np.abs(estimate) > Z[w, j//2]) & (np.abs(rates[:, 0]-estimate) <= D[w])
        direction[ok, j] = np.sign(estimate[ok]).astype(int)
    return rates[:, 1], direction


def blind_outputs(folder, s, D, Z, fit):
    """只读匿名包，先重算连续性、三条斜率和四个实际方向声明，再允许接触工况钥匙。"""
    raw = read(folder/"timing62_blind.json")
    dt = 1/s["frame_rate_Hz"]
    lengths = np.rint(np.array(s["windows_s"])/dt).astype(int)
    t = np.array(raw["t"])
    assert raw["revision"] == s["revision"] and len(t) == s["holdout"]["frames"] and 0 < t[0] < dt
    assert np.allclose(t-t[0], np.arange(len(t))*dt, rtol=0, atol=1e-12)
    by_id = {}
    fit_delta = 0.
    for row in raw["rows"]:
        assert set(row) == {"id","angle_rad","candidate_valid","rates","ready_bits","positive_bits","negative_bits","clip_ticks"}
        r = np.asarray(row["rates"], float)
        valid = np.asarray(row["candidate_valid"], bool)
        ref = fit(t, np.asarray(row["angle_rad"], float), valid, dt, lengths)
        fit_delta = max(fit_delta, equal_rates(r, ref))
        ready = np.isfinite(r)
        assert valid.all() and row["clip_ticks"] == [0, 0]
        assert np.array_equal(ready.argmax(axis=0), lengths-1)
        assert np.array_equal(ready @ [1,2,4], row["ready_bits"])
        v, d = release(r, D, Z)
        assert np.array_equal((d>0) @ [1,2,4,8], row["positive_bits"])
        assert np.array_equal((d<0) @ [1,2,4,8], row["negative_bits"])
        assert row["id"] not in by_id
        by_id[row["id"]] = (r, v, d)
    assert set(by_id) == set(range(1,89))
    return t, by_id, fit_delta


def regions(s, family, polarity, edges, physical):
    """反转从物理转速第一次真实变号算起。稳态需在正负两段各到达目标后再等待完整 480 ms。"""
    frame = np.arange(len(physical))
    z = s["scoring"]
    if family == "zero":
        return {"zero_steady": frame >= z["zero_skip_frames"]}, None
    first = int(np.flatnonzero((frame>=edges[1]) & (physical*polarity<0))[0])
    steady = np.zeros(len(frame), bool)
    peak = np.max(np.abs(physical))
    for j, sign in enumerate((polarity, -polarity)):
        at = int(np.flatnonzero((frame>=edges[j]) & (frame<edges[j+1]) & (physical==sign*peak))[0])
        tail = (frame>=at+z["settle_frames"]) & (frame<edges[j+1])
        assert tail.any()
        steady |= tail
    return {family+"_reverse": (frame>=first)&(frame<first+z["transition_frames"]), family+"_steady":steady}, first


def paired_dwell(trajectories):
    """先在同一条轨迹、同一物理反转上做差，再统计中位数。未在回零前确认的轨迹单独计数。"""
    both = [(a,b) for a,b in trajectories if a is not None and b is not None]
    diff = [b-a for a,b in both]
    return {"both":len(both), "only_240":sum(a is not None and b is None for a,b in trajectories),
            "only_480":sum(a is None and b is not None for a,b in trajectories),
            "neither":sum(a is None and b is None for a,b in trajectories),
            "median_480_minus_240_ms":float(np.median(diff)) if diff else None,
            "min_ms":min(diff, default=None), "max_ms":max(diff, default=None)}


def native_parity(n, s, t, physical, r, d, mask, D, Z):
    """原生门先与自身输入严格对拍，再定位整机两条实现之间所有方向分歧及其阈值裕量。"""
    assert np.allclose(n["t"], t, rtol=0, atol=1e-12) and np.array_equal(n["physical_urad_s"], physical)
    assert n["clip_ticks"] == [0,0] and n["own_angle_fit_max_delta"] < 1e-7
    native = np.asarray(n["rates"], float)
    v, signed = release(native, D, Z)
    assert np.array_equal(np.isfinite(native) @ [1,2,4], n["ready_bits"])
    assert np.array_equal(v, np.array(n["numeric"], float), equal_nan=True)
    assert np.array_equal(np.isfinite(v), n["numeric_valid"]) and np.array_equal(signed, n["direction"])
    assert np.array_equal(np.isfinite(r), np.isfinite(native))
    bad = signed != d
    boundaries = []
    crossed = [0, 0]
    for i, j in zip(*np.where(bad)):
        w = j%2
        def margin(x):
            return [float(abs(x[i,w+1])-Z[w,j//2]), float(D[w]-abs(x[i,0]-x[i,w+1]))]
        mf, mn = margin(r), margin(native)
        for threshold in (0,1):
            crossed[threshold] += int(mf[threshold]*mn[threshold] <= 0)
        boundaries.append({"frame0":int(i), "policy":s["policies"][j], "truth_urad_s":int(physical[i]),
                           "fast":int(d[i,j]), "native":int(signed[i,j]),
                           "fast_Z_D_margin":mf, "native_Z_D_margin":mn})
    return {"family":n["family"], "frames":len(t), "own_input_exact":True,
            "native_angle_fit_delta_mrad_s":n["own_angle_fit_max_delta"],
            "rate_max_delta_mrad_s":np.nanmax(np.abs(r-native), axis=0).tolist(),
            "numeric_valid_mismatches":int(np.count_nonzero(np.isfinite(r[:,1])!=np.isfinite(v))),
            "direction_mismatches":bad.sum(axis=0).tolist(), "reversal_direction_mismatches":bad[mask].sum(axis=0).tolist(),
            "distinct_disagreement_frames":int(np.any(bad,axis=1).sum()), "crossings_Z_D":crossed, "boundary_frames":boundaries}


def score(folder, s, D, Z, cal_seeds, fit, previous):
    t, estimates, fit_delta = blind_outputs(folder, s, D, Z, fit)
    key = read(folder/"timing62_key.json")
    native = read(folder/"timing62_native.json")
    assert key["revision"] == native["revision"] == s["revision"] and native["gate_cases"] == 31
    gap = native["gap_test"]
    widths = np.array([136,408,816])
    assert np.array_equal(gap["initial_ready_indices1"], widths) and gap["numeric_valid_480_pending_frames"] == 2040
    assert np.array_equal(gap["invalid_recovery_indices1"], np.array(gap["invalid_indices1"])[:,None]+widths)
    assert np.array_equal(gap["timestamp_recovery_indices1"], gap["timestamp_gap_index1"]-1+widths)
    q = s["holdout"]
    z = s["scoring"]
    dt = 1/s["frame_rate_Hz"]
    pol = s["policies"]
    groups = defaultdict(lambda:defaultdict(list))
    paired = defaultdict(lambda:defaultdict(list))
    details, comparisons = [], []
    static_traces = []
    ids, design, seeds = set(), set(), set()
    for label in key["rows"]:
        k, idx = label["seq"], label["id"]
        angle, offset = label["beta_deg"], tuple(label["offset_16"])
        family, sign, edges, physical = previous.truth_series(s, k)
        assert (family,sign,(k-1)//11+1) == (label["family"],label["polarity"],label["rep"])
        assert np.array_equal(label["edges0"],edges)
        seed = tuple(label["seeds"])
        assert np.array_equal(seed,np.array(q["seeds_base"])+k*np.array(q["seed_stride"])) and seed not in cal_seeds
        assert idx not in ids
        ids.add(idx); design.add((k,angle,offset)); seeds.add(seed)
        r, v, d = estimates[idx]; truth = physical*.001
        masks, first = regions(s,family,sign,edges,physical)
        per_trace = {}
        for group, mask in masks.items():
            results = {}
            for j, p in enumerate(pol):
                w = j%2
                one = previous.measures(v,d[:,j],mask,truth,z["abs_error_mrad_s"])
                confirmed = d[:,j] != 0
                conflict = mask & confirmed & (d[:,j] != np.sign(v))
                one["declared_numeric_conflicts"] = int(conflict.sum())
                one["conflicts_direction_correct"] = int((conflict & (d[:,j]==np.sign(truth)) & (truth!=0)).sum())
                # 镜像诊断用真实正负方向拆分分母，检查弱速总体覆盖是否隐藏单边失效。
                for polarity, suffix in ((1,"positive"),(-1,"negative")):
                    same = mask & (np.sign(truth)==polarity)
                    one[suffix+"_frames"] = int(same.sum())
                    one[suffix+"_correct"] = int((same & (d[:,j]==polarity)).sum())
                usable = mask & np.isfinite(v)
                near = np.abs(r[:,w+1]) <= Z[w,j//2]
                both = np.isfinite(r[:,0]) & np.isfinite(r[:,w+1])
                one["pending_missing_window"] = int((usable & ~both).sum())
                one["pending_inside_Z"] = int((usable & both & near).sum())
                one["pending_difference_only"] = int((usable & both & ~near & ~confirmed).sum())
                assert sum(one[h] for h in ("pending_missing_window","pending_inside_Z","pending_difference_only")) == one["numeric_pending"]
                if group.endswith("_reverse"):
                    one["dwell_ms"] = previous.dwell_ms(t,v,d[:,j],truth,first,edges[2],dt,z["abs_error_mrad_s"],z["dwell_frames"])
                results[p] = one
                groups[group][p].append(one)
            if group.endswith("_reverse"):
                for i in (0,2):
                    paired[group][pol[i]].append((results[pol[i]]["dwell_ms"],results[pol[i+1]]["dwell_ms"]))
            per_trace[group] = results
        if family == "zero":
            # 重叠回归窗使误报可能成串。记录最长同向误报，保留轨迹/种子，作为描述性诊断。
            stationary = d[masks["zero_steady"]]
            longest = []
            for column in stationary.T:
                edges_run = np.r_[0, np.flatnonzero(np.diff(column)!=0)+1, len(column)]
                lengths = np.diff(edges_run)[column[edges_run[:-1]]!=0]
                longest.append(int(lengths.max(initial=0)))
            static_traces.append({"id":idx,"beta_deg":angle,"offset_16":list(offset),"rep":label["rep"],"seeds":list(seed),
                                  "mean_rate_240_480_mrad_s":r[masks["zero_steady"],1:].mean(axis=0).tolist(),
                                  "positive_counts":(stationary>0).sum(axis=0).tolist(),
                                  "negative_counts":(stationary<0).sum(axis=0).tolist(),"max_same_false_frames":longest})
        details.append({"id":idx,"family":family,"seq":k,"beta_deg":angle,"offset_16":list(offset),"groups":per_trace})
        for n in native["runs"]:
            if (k,angle,offset) == (n["seq"],n["beta_deg"],tuple(n["offset_16"])):
                assert n["family"] == family
                parity = native_parity(n,s,t,physical,r,d,masks[family+"_reverse"],D,Z)
                parity["id"] = idx
                comparisons.append(parity)
    expected = {(k,a,tuple(o)) for k in range(1,23) for a in q["angles_deg"] for o in s["offset_16"]}
    assert design == expected and ids == set(estimates) and len(seeds) == 22
    assert {n["family"] for n in comparisons} == {"ramp300","step10"} and len(comparisons)==2
    # 两条揭盲后的复核只考察留出集已经发现的静止误报。每条均重新执行完整的零转速原生闭环。
    static_repeat = []
    for i, angle in enumerate(q["angles_deg"], start=1):
        report = read(folder/f"timing62_zero_native_{i}.json")
        n = report["run"]
        label = next(x for x in key["rows"] if (x["seq"],x["beta_deg"],x["offset_16"]) == (11,angle,[0,8]))
        assert report["revision"] == s["revision"] and n["family"] == "zero" and n["seeds"] == label["seeds"]
        assert n["seq"] == 11 and n["beta_deg"] == angle and n["offset_16"] == [0,8]
        r,v,d = estimates[label["id"]]
        physical = np.zeros(len(t),int)
        evidence = native_parity(n,s,t,physical,r,d,np.zeros(len(t),bool),D,Z)
        evidence.pop("reversal_direction_mismatches")
        use = np.arange(len(t)) >= z["zero_skip_frames"]
        native_r = np.asarray(n["rates"],float)
        evidence.update(id=label["id"],beta_deg=angle,seq=11,steady_frames=int(use.sum()),
                        fast_false_counts=np.count_nonzero(d[use],axis=0).tolist(),
                        native_false_counts=np.count_nonzero(np.asarray(n["direction"])[use],axis=0).tolist(),
                        fast_mean_240_480_mrad_s=r[use,1:].mean(axis=0).tolist(),
                        native_mean_240_480_mrad_s=native_r[use,1:].mean(axis=0).tolist())
        static_repeat.append(evidence)
    pool = {g:{p:previous.summarize(rows) for p,rows in arms.items()} for g,arms in groups.items()}
    # 同一个 240 ms 数值出口，全部稳态及反转评分的可用帧、异号帧和平方误差应完全一致。
    for arms in pool.values():
        for keyname in ("opportunities","numeric","numeric_wrong_sign","conditional_error_rms_mrad_s"):
            assert len({m[keyname] for m in arms.values()})==1
    studies = {}
    for b, budget in enumerate(s["calibration"]["joint_false_budgets"]):
        a, h = pol[2*b:2*b+2]
        false = [pool["zero_steady"][p]["false_direction_fraction"] for p in (a,h)]
        gap_abs = abs(false[1]-false[0])
        comparable = max(false)<=z["static_false_ceiling"] and gap_abs<=z["max_realized_rate_gap"]
        change = {f:100*(pool[f+"_steady"][h]["correct_confirmed_coverage"]-pool[f+"_steady"][a]["correct_confirmed_coverage"])
                  for f in ("step10","step30","step60")}
        studies[a] = {"training_budget":budget,"static_false_fraction_240_480":false,"absolute_gap_pp":100*gap_abs,
                      "both_within_training_budget":max(false)<=budget,"similar_realized_risk":bool(comparable),
                      "weak_gain_pp":change,"paired_reversal_dwell":{g:paired_dwell(vv[a]) for g,vv in paired.items()}}
    board = {"revision":s["revision"],"protocol_commit":"5383df9","calibration_commit":"84bc8c1",
             "D_mrad_s":D.tolist(),"Z_mrad_s":Z.tolist(),"calibration_frames":40000,
             "holdout_trajectories":len(design),"holdout_frames":len(design)*len(t),"max_independent_fit_delta_mrad_s":fit_delta,
             "initial_ready_frame1":widths.tolist(),"groups":pool,"comparisons":studies,"native_parity":comparisons,
             "gate_cases":native["gate_cases"],"gap_test":gap,"static_trace_bursts":static_traces,
             "posthoc_static_native":static_repeat,"per_trajectory":details}
    (folder/"timing62_scoreboard.json").write_text(json.dumps(board,indent=2,allow_nan=False)+"\n",encoding="utf-8",newline="\n")
    print(json.dumps(studies,indent=1),flush=True)
    print("native mismatches",[(x["family"],x["direction_mismatches"]) for x in comparisons],flush=True)


def main():
    folder = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", type=Path, default=folder.parents[1])
    parser.add_argument("--calibration-only", action="store_true")
    args = parser.parse_args()
    research = args.project/"research"
    prior = module(research/"causal_rate_windows_20261128"/"check_timing59.py")
    previous = module(research/"direction_status_blind_20261130"/"check_timing61.py")
    s = read(folder/"timing62_protocol.json")
    D, Z, seeds = calibration(folder, s, prior.fit)
    if not args.calibration_only:
        score(folder, s, D, Z, seeds, prior.fit, previous)


if __name__ == "__main__":
    main()
