"""第72号。由四倍角独立复算每一帧方向，复核第71号原规则，分开记录切换、确认和末秒错误。"""
from pathlib import Path
import argparse
import hashlib
import json
import sys
import numpy as np

HERE = Path(__file__).resolve().parent
HZ = 1700


def read(f):
    return json.loads(f.read_text(encoding="utf-8-sig"))


def fit_probe(data, n):
    # 由双极性电压独立恢复拟合系数，检查量化后的每个抽头。两次标定用同一夹具。
    assert not data["uses_gyro_truth"] and np.isclose(data["Ts"], 1/5440000, atol=1e-16, rtol=0)
    t = np.arange(n)/5440000
    diff = (np.array(data["pos_V"])-data["neg_V"])/.2
    assert diff.shape == (n, 2)
    fit = np.polyfit(t[:128], np.log(abs(diff[:128])), 1)
    tau = -1/fit[0]
    amp = np.sign(diff[0])*np.exp(fit[1])
    np.testing.assert_allclose(tau, data["tau_s"], rtol=1e-11)
    np.testing.assert_allclose(amp, data["amplitude"], rtol=1e-11)
    taps = np.rint(amp*np.exp(-t[:, None]/tau)*2**24)
    np.testing.assert_array_equal(taps, data["tap_q24"])
    assert abs(taps).max() < 32768


def event(d, seg, previous, original, eligible):
    # 固定首次连续200拍，后续违反即失败，禁止另找更晚的成功区间。
    a, b = (round(seg[s]*HZ) for s in ("start_s","end_s"))
    v = d[a:b]
    target = seg["expected_dir"]
    correct = v == target
    cs = np.r_[0, np.cumsum(correct)]
    starts = np.flatnonzero(cs[200:]-cs[:-200] == 200)
    first = int(starts[0]) if len(starts) else None
    wrong = v == -target if target else v != 0
    after = int(wrong[first:].sum()) if first is not None else 0
    legacy = first is not None and after == 0
    assert legacy == original["recovered"] and after == original["wrong_after_rec"]
    assert original["name"] == seg["name"]
    if first is None:
        assert original["recovery_s"] is None
    else:
        assert abs(first/HZ-original["recovery_s"]) < 1e-10
    tail = v[-HZ:]
    hit = int(np.count_nonzero(tail == target))
    assert abs(hit*100/HZ-original["tail_hit_pct"]) < 1e-9
    bad = int(np.count_nonzero(tail == -target if target else tail != 0))
    tail_ok = (hit*100>88*HZ and bad==0) if target else bad*1000<15*HZ
    # 上一状态必须在跳变前确实成立，排除方向卡死导致的零延迟假通过。确认时刻以帧末计。
    prior = bool(a and np.sum(d[a-200:a] == previous) >= 180 and d[a-1] != target)
    ok = bool(eligible and legacy and prior)
    return dict(legacy=legacy, precondition=prior, transition=ok, first=first,
                confirm_s=(first+200)/HZ if ok else None, tail_ok=bool(eligible and tail_ok),
                tail_bad=bad, tail_hits=hit, after=after)


def aggregate(rows, i):
    events = [x["segments"][i] for x in rows]
    values = [x["confirm_s"] for x in events if x["transition"]]
    r = {key: sum(x[key] for x in events) for key in ("legacy","precondition","transition","tail_ok","tail_bad")}
    r.update(median_s=float(np.median(values)) if values else None,
             worst_tail_hits=min(x["tail_hits"] for x in events))
    return r


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--ref", type=Path, help="本地缓存的第66、71号依赖")
    ap.add_argument("--partial", action="store_true", help="只检查已完成的臂，不落盘")
    args = ap.parse_args()
    research = HERE.parent
    prior = args.ref or research/"dac_dyn_rtl_20261207"
    sys.path[:0] = [str(prior), str(args.ref or research/"dac_drive_trace_20261202")]
    import check_timing66 as common
    from check_timing71 import evaluate
    p = read(HERE/"timing72_protocol.json")
    old = read(prior/"timing71_protocol.json")
    cal = read(prior/"timing71_arm_P4_all_phys_def12.json")
    baseline = {v["mode"]:v["runs"] for v in read(prior/"timing71_transient.json")["modes"]}
    tr = old["transient_recovery"]
    assert tr["frames"]==20400 and tr["hold_consecutive_frames"]==200
    assert p["holdout_seed"] not in old["panel"]["seeds"]
    assert not set(p["holdout_angles_deg"]) & set(old["panel"]["angles_deg"])
    out = []; matches = 0
    for panel in (1, 2):
        panel2 = panel == 2
        arms = p["holdout_arms"] if panel2 else p["arms"]
        seeds = [p["holdout_seed"]] if panel2 else old["panel"]["seeds"]
        angles = p["holdout_angles_deg"] if panel2 else tr["angles_deg"]
        probe = HERE/f"timing72_probe{panel}.json"
        if args.partial and not probe.exists():
            continue
        fit_probe(read(probe),800)
        assert read(probe) == read(HERE/"timing72_probe1.json")
        for arm in arms:
            path = HERE/f"timing72_p{panel}_{arm}.json"
            if args.partial and not path.exists():
                continue
            cfg = read(path)
            assert cfg["panel"] == panel and cfg["mode"] == arm
            assert all(cfg[k]==cal[k] for k in ("B","weights","D","Z"))
            assert len(cfg["rows"]) == len(seeds)*len(angles)
            binary = path.with_suffix(".bin")
            phases = np.fromfile(binary, dtype="<f8").reshape(len(cfg["rows"]),20400)
            assert np.isfinite(phases).all() and abs(phases).max()<=np.pi
            records = []
            for j,(row, phase) in enumerate(zip(cfg["rows"],phases)):
                assert row["beta"] == angles[j%len(angles)] and row["seed"] == seeds[j//len(angles)]
                eligible = row["valid"] == 20400 and not any(row["clips"])
                # 原始相位可复算的前提是整程锁定，失效时拒绝给出看似有效的恢复时间。
                assert eligible, (panel, arm, j, row["valid"], row["clips"])
                _,d = evaluate(phase, cfg, common)
                np.testing.assert_array_equal(d, np.frombuffer(row["direction"].encode(),dtype=np.uint8).astype(int)-49)
                if panel==1 and arm in ("m7","m7_heat"):
                    prev = baseline["P4_all_phys_def12" if arm=="m7" else "P4_def12_therm_5mHz"][j]
                    assert row["beta"]==prev["beta"] and prev["seed_index"]==j//len(angles)+1
                    assert row["segments"]==prev["segments"] and row["clips"]==prev["clips"]
                    matches+=1
                events = [event(d, seg, tr["segments"][i-1]["expected_dir"],row["segments"][i],eligible)
                          for i,seg in enumerate(tr["segments"])]
                records.append(dict(beta=row["beta"], seed=row["seed"], segments=events))
            summary = [aggregate(records,i) for i in range(1,5)]
            result = dict(panel=panel,arm=arm,n=len(records),sha256=hashlib.sha256(binary.read_bytes()).hexdigest(),
                          max_carrier_uV=max(x["carrier_uV"] for x in cfg["rows"]),events=summary,records=records)
            out.append(result)
            print(panel,arm,round(result["max_carrier_uV"],4),
                  *[[x[key] for x in summary] for key in ("legacy","transition","tail_ok","tail_bad")])
    if args.partial:
        return
    assert len(out)==19 and matches==24 and sum(x["n"] for x in out)==178
    result=dict(trajectories=178,frames=178*20400,prior_segments_matched=matches*5,results=out)
    (HERE/"timing72_score.json").write_text(json.dumps(result,allow_nan=False,separators=(",",":"))+"\n",
                                            encoding="utf-8",newline="\n")


if __name__=="__main__":
    main()
