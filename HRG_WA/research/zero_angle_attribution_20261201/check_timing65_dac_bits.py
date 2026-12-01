"""独立重建四档 DAC 的速率和原方向出口，逐项再现 14 位留出基线，并按轨迹配对统计。"""
import argparse
import json
from itertools import product
from pathlib import Path

import numpy as np

from check_timing65 import close, corrected, cumulative_angle, module, read


def frame_counts(rates, signed, truth):
    """方向正确、错向、待定及静止误宣向均以全部评分帧为分母。"""
    sign = np.sign(truth)
    confirmed = signed != 0
    return {
        "frames": len(signed), "mean_rates_mrad_s": rates[:, 1:].mean(axis=0).tolist(),
        "positive": (signed > 0).sum(axis=0).tolist(), "negative": (signed < 0).sum(axis=0).tolist(),
        "pending": (~confirmed).sum(axis=0).tolist(),
        "correct": ((sign != 0) & (signed == sign)).sum(axis=0).tolist(),
        "wrong": ((sign != 0) & (signed == -sign)).sum(axis=0).tolist(),
        "false_zero": ((sign == 0) & confirmed).sum(axis=0).tolist()
    }


def pool(cases):
    """计算跨重复/初角的比例，保留可用于按单条轨迹核验的整数分子、分母。"""
    total = sum(row["frames"] for row in cases)
    result = {"frames":total}
    for name in ("positive", "negative", "pending", "correct", "wrong", "false_zero"):
        count = np.sum([row[name] for row in cases], axis=0)
        result[name] = count.tolist()
        result[name + "_fraction"] = (count / total).tolist()
    return result


def describe(rows, betas, reps):
    """每档位数分别给出全组与逐角两组结果，镜像增益以同角同种子的正负数值之差计算。"""
    phases = {}
    for epoch in ("last_second", "last_three_seconds"):
        phase = {}
        for bits in (14, 15, 16, 18):
            group = {(r["beta_deg"], r["rep"], r["speed_mrad_s"]):r["metrics"][epoch]
                     for r in rows if r["dac_bits"] == bits}
            summaries = {}
            for a in [None, *betas]:
                selected = [(key, row) for key, row in group.items() if a is None or key[0] == a]
                groups = {}
                for name, speeds in (("zero", [0]), ("positive", [.01]), ("negative", [-.01]), ("weak", [.01, -.01])):
                    groups[name] = pool([row for key, row in selected if key[2] in speeds])
                summaries["pooled" if a is None else str(a)] = groups
            gains = []
            for a, rep in product(betas, reps):
                pos = np.asarray(group[a, rep, .01]["mean_rates_mrad_s"])
                neg = np.asarray(group[a, rep, -.01]["mean_rates_mrad_s"])
                gains.append({"beta_deg":a, "rep":rep, "gain_240_480":((pos-neg)/.02).tolist()})
            phase[str(bits)] = {"summary":summaries, "paired_gain":gains}
        phases[epoch] = phase
    return phases


def evaluate(folder, project):
    protocol = read(folder/"timing65_protocol.json")
    training = read(folder/"timing65_training.json")
    hold = read(folder/"timing65_holdout.json")
    data = read(folder/"timing65_dac_bits.json")
    assert data["revision"] == protocol["revision"] == hold["revision"] == training["revision"]
    research = project/"research"
    fit = module(research/"causal_rate_windows_20261128"/"check_timing59.py").fit
    gatesdir = research/"matched_direction_windows_20261130"
    release = module(gatesdir/"check_timing62.py").release
    gates = read(gatesdir/"timing62_calibration.json")
    D, Z = np.asarray(gates["D"]), np.asarray(gates["Z"])
    time = np.array(data["t"]); dt = 1/protocol["frame_rate_Hz"]
    close(time, training["t"], 1e-12)
    assert len(time) == protocol["frames"] == 6800
    valid = np.ones(len(time), bool); weights = np.asarray(training["split_weights"])[:, 1]
    old = {(r["beta_deg"], r["rep"], r["speed_mrad_s"]):r for r in hold["rows"]}
    betas = protocol["holdout_angles_deg"]
    reps = [1, 2]
    cases = set(product([14,15,16,18], betas, reps, protocol["holdout_speeds_mrad_s"]))
    seen, results = set(), []
    epoch = [slice(a,b) for a,b in zip(protocol["epoch_starts_frame0"], protocol["epoch_stops_frame0_exclusive"])]
    fit_delta = 0.
    for r in data["rows"]:
        bits = r["dac_bits"]; key = (r["beta_deg"],r["rep"],r["speed_mrad_s"])
        case = (bits,*key)
        assert case in cases and case not in seen
        seen.add(case)
        assert r["seeds"] == protocol["holdout_seeds"][r["rep"]-1]
        assert r["clip_ticks"] == [0,0] and r["valid"] == len(time) and r["min_margin_V"] > 0
        assert r["adc_step_V"] == 2/2**16 and r["dac_step_V"] == 1/2**bits
        close(r["rails_V"], [-1,1-2/2**16,-.5,.5-1/2**14], 1e-15)
        assert np.isclose(r["noise_V"], 80e-6) and r["dither_LSB"] == .5
        az = np.asarray(r["az4"])
        raw = cumulative_angle(az,r["B"])
        signal = corrected(az,raw,weights,dt)
        rates = fit(time,signal,valid,dt,[136,408,816])
        v,d = release(rates,D,Z)
        assert np.array_equal(v,rates[:,1],equal_nan=True)
        avg = np.array([rates[e].mean(axis=0) for e in epoch])
        pos = np.array([(d[e]>0).sum(axis=0) for e in epoch])
        neg = np.array([(d[e]<0).sum(axis=0) for e in epoch])
        close(avg,r["means"],1e-8);fit_delta=max(fit_delta,float(np.max(np.abs(avg-r["means"]))))
        assert np.array_equal(pos,r["positive"]) and np.array_equal(neg,r["negative"])
        if bits == 14:
            base = old[key]; obs = np.asarray(base["obs"])
            close(az,obs[:,2],1e-13);close(raw,obs[:,3],2e-12)
            assert base["seeds"] == r["seeds"] and base["clip_ticks"]==r["clip_ticks"]
            close(base["min_margin_V"],r["min_margin_V"],1e-13)
            close(avg,np.asarray(base["means_mrad_s"])[:,:,2],1e-8)
            assert np.array_equal(pos,np.asarray(base["positive"])[:,:4]) and np.array_equal(neg,np.asarray(base["negative"])[:,:4])
        metrics = {name:frame_counts(rates[e],d[e],r["speed_mrad_s"]) for name,e in
                   (("last_second",slice(5100,None)), ("last_three_seconds",slice(1700,None)))}
        results.append({"dac_bits":bits,"beta_deg":r["beta_deg"],"rep":r["rep"],
                        "speed_mrad_s":r["speed_mrad_s"],"metrics":metrics})
    assert seen == cases and len(results)==48 and len(old)==12
    return {"revision":data["revision"],"kind":"posthoc paired DAC numerical resolution sweep",
            "columns":["240ms_5pct","480ms_5pct","240ms_2.5pct","480ms_2.5pct"],
            "max_independent_epoch_mean_delta_mrad_s":fit_delta,"reproduced_baseline_trajectories":len(old),
            "trajectories":len(results),"frames":len(time)*len(results),
            "comparisons":describe(results,betas,reps),"per_trajectory":results}


if __name__ == "__main__":
    folder = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(); parser.add_argument("--project",type=Path,default=folder.parents[1])
    args = parser.parse_args()
    report = evaluate(folder,args.project)
    (folder/"timing65_dac_bits_score.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n",encoding="utf-8",newline="\n")
    for bits,item in report["comparisons"]["last_second"].items():
        g=item["summary"]["pooled"]
        print(bits,"zero/positive/negative", np.round(100*np.array([g["zero"]["false_zero_fraction"][:2],
              g["positive"]["correct_fraction"][:2],g["negative"]["correct_fraction"][:2]]),3).tolist())
