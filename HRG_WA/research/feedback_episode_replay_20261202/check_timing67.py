"""从第67号逐帧四倍角复算反馈支路替换的门判、节点偏离和后验事件计数。"""

import argparse
import gzip
import json
import sys
from pathlib import Path

import numpy as np


ARMS = ("a16q16", "a14q16", "a16q14", "a14q14")
NODES = ("mech", "cv", "digital")
TOLERANCES = (1e-12, 1e-10, 1e-8)


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def frames(path):
    """按物理列名读取 CSV，保留未就绪时的 NaN。"""
    with gzip.open(path, "rt", encoding="utf-8", newline="") as f:
        names = f.readline().strip().split(",")
        values = np.loadtxt(f, delimiter=",", ndmin=2)
    assert len(set(names)) == len(names) == values.shape[1]
    return dict(zip(names, values.T))


def counts(d):
    assert np.all(np.isin(d, [-1, 0, 1]))
    return np.bincount(d.astype(int) + 1, minlength=3).tolist()


def near(x, y, tol):
    np.testing.assert_allclose(x, y, rtol=0, atol=tol, equal_nan=True)


def circular_delta(x, y):
    return np.arctan2(np.sin(x-y), np.cos(x-y))


def first_over(values, threshold, start):
    """未观察到超限时输出 null，区分首帧与整个区间未触发。"""
    hits = np.flatnonzero(np.abs(values[start:]) > threshold)
    return int(start + hits[0]) if hits.size else None


def factorial(values):
    """两条替换路径等权。输入依次是基线、仅换幅度、仅换正交、两者都换。"""
    base, amp, quad, both = values
    a = .5 * ((amp-base) + (both-quad))
    q = .5 * ((quad-base) + (both-amp))
    assert abs(a + q - (both-base)) < 1e-10
    return {"amplitude":float(a), "quadrature":float(q),
            "interaction":float(both-amp-quad+base), "joint_minus_base":float(both-base)}


def readout(audit66, phases, phase_reference, parameters):
    """给三个探针应用同一数字参考的频差扣除量，得到可比较的内部速率与声明。"""
    hz, bryan, weights, d, z = parameters
    corrected = audit66.corrected_angle(phase_reference, audit66.body_angle(phases, bryan), weights, 1/hz)
    rates = audit66.window_rates(corrected, hz)
    direction = audit66.decision(rates, d, z)[:, 1]
    return corrected, rates, direction


def node_score(audit66, baseline, parameters, sl):
    """统计16/16回放的机械、干净C/V、数字读出在同一频差扣除下的表现；门限沿用数字域。"""
    out = {}
    for node in NODES:
        _, rates, direction = readout(audit66, baseline[node], baseline["digital"], parameters)
        out[node] = {"signed_counts":counts(direction[sl]), "mean_r80_r480":rates[sl][:, [0,2]].mean(axis=0).tolist()}
    return out


def audit_drive(data, arm, start, step, rails, quantize):
    """恢复交叉支路和各帧全部800个实际驱动拍，核对无符号差值峰值、最早分歧槽。"""
    def source(bits, part):
        # 命令向量按余弦 X/Y、正弦 X/Y 排列，幅度支路含维振分量。
        return np.column_stack([data[f"src{bits}_{part}_{axis}"] for axis in ("xc","yc","xs","ys")])

    amplitude = arm[1:3]
    quadrature = arm[-2:]
    reference = source("16","total")
    commands = source(amplitude,"total") if amplitude==quadrature else source(amplitude,"a")+source(quadrature,"q")
    phase = 2*np.pi*np.arange(800)/800
    def synthesize(IQ):
        return IQ[:, :2, None]*np.cos(phase) + IQ[:, 2:, None]*np.sin(phase)
    for name in ("14","16"):
        near(source(name,"a")+source(name,"q"), source(name,"total"), 1e-12)
    prefix = arm+"_"
    near(data[prefix+"cmd_delta_V"][:start],0,0)
    near(data[prefix+"drive_delta_V"][:start],0,0)
    for i in range(start,len(reference),64):
        idx=slice(i,i+64)
        u=synthesize(commands[idx]); v=synthesize(reference[idx])
        actual=quantize(u,step,rails); baseline=quantize(v,step,rails)
        changed = (actual != baseline).any(axis=1)
        earliest = np.where(changed.any(axis=1), changed.argmax(axis=1), -1)
        near(data[prefix+"cmd_delta_V"][idx],np.max(abs(u-v),axis=(1,2)),2e-15)
        near(data[prefix+"drive_delta_V"][idx],np.max(abs(actual-baseline),axis=(1,2)),0)
        near(data[prefix+"first_slot0"][idx],earliest,0)


def score_case(folder, case, audit66, parameters, old_phase, old_event):
    data = frames(folder/case["csv"])
    start, event, stop = [int(case[k]) for k in ("start_frame0", "episode_frame0", "stop_frame0")]
    assert event-start == 816 and old_event["start_frame0"] == event and old_event["stop_frame0_exclusive"] == stop
    near(data["frame0"], np.arange(stop), 0)
    hz = parameters[0]
    near(np.diff(data["t_s"]), np.ones(stop-1)/hz, 2e-14)
    sl = slice(event, stop)
    baseline = {node:data["a16q16_"+node] for node in NODES}
    near(circular_delta(baseline["digital"], old_phase[:stop]), 0, 1e-12)
    delta_series = []
    means, emitted, rows = [], [], []
    for arm in ARMS:
        audit_drive(data,arm,start,1/65536,(-.5,.5-1/16384),audit66.quantize)
        pre = arm+"_"
        digital = data[pre+"digital"]
        angle, rates, direction = readout(audit66, digital, digital, parameters)
        near(angle, data[pre+"angle"], 3e-12)
        near(rates, np.column_stack([data[pre+k] for k in ("r80","r240","r480")]), 1e-9)
        near(direction, data[pre+"d480"], 0)
        phase_deltas = {k:circular_delta(data[pre+k], baseline[k]) for k in NODES}
        for dphi in phase_deltas.values():
            near(dphi[:start], 0, 1e-13)
        command = data[pre+"cmd_delta_V"]; drive = data[pre+"drive_delta_V"]; slots = data[pre+"first_slot0"]
        assert np.all((slots == -1) | ((slots >= 0) & (slots < 800) & (slots == np.floor(slots))))
        near(slots >= 0, np.abs(drive) > 0, 0)
        di = first_over(drive, 0., start)
        tick = int(di*3200+slots[di]) if di is not None else None
        if tick is not None:
            # 驱动窗先于同帧的三角观测发布，干预前不能产生机械相位效应。
            for arr in phase_deltas.values():
                near(arr[:di], 0, 1e-12)
        cnt = counts(direction[sl])
        rmeans = rates[sl].mean(axis=0)
        means.append(rmeans[2]); emitted.append(cnt[0]+cnt[2])
        mag = np.abs(rates[sl, 2]) > parameters[4][1]
        agree = np.abs(rates[sl, 0]-rates[sl, 2]) <= parameters[3][1]
        rejects = [int(np.count_nonzero(mask)) for mask in ((~mag)&agree, mag&(~agree), (~mag)&(~agree))]
        assert sum(rejects) == cnt[1]
        row = {"arm":arm, "first_drive_tick0":tick, "first_command_frame0_over_1pV":first_over(command, 1e-12, start),
               "first_phase_frame0_by_tolerance":{k:[first_over(a, tol, start) for tol in TOLERANCES] for k,a in phase_deltas.items()},
               "peak_phase_difference_rad":{k:float(np.max(abs(a[start:]))) for k,a in phase_deltas.items()},
               "lookback_negative_pending_positive":counts(direction[start:event]),
               "event_negative_pending_positive":cnt, "event_pending_magnitude_agreement_both":rejects,
               "event_mean_r80_r240_r480_mrad_s":rmeans.tolist()}
        rows.append(row)
        recorded = next(r for r in case["arms"] if r["tag"] == arm)
        assert recorded["clips"] == [0,0] and recorded["valid_count"] == stop
        near(recorded["episode_counts_neg_wait_pos"], cnt, 0)
        near(recorded["episode_mean_rate_mrad_s"], rmeans, 1e-9)
        assert recorded["events"]["drive_tick0"] == (-1 if tick is None else tick)
        expected = [row["first_phase_frame0_by_tolerance"][k][0] for k in NODES]
        near(recorded["events"]["phase_frames0"], [-1 if j is None else j for j in expected], 0)
        delta_series.append(phase_deltas["mech"])
    truth = case["truth_mrad_s"]
    if truth:
        expected = old_event["positive" if truth>0 else "negative"]["counts_negative_pending_positive"]
    else:
        expected = [stop-event if old_event["signed_direction"] < 0 else 0, 0,
                    stop-event if old_event["signed_direction"] > 0 else 0]
    assert rows[0]["event_negative_pending_positive"] == expected
    score = {"beta_deg":case["beta_deg"], "truth_mrad_s":truth, "start_frame0":start,"event_frame0":event,"stop_frame0":stop,
             "branches":rows,"readout16":node_score(audit66, baseline, parameters, sl),
             "factorial_mean_r480_mrad_s":factorial(means),"factorial_emitted_frames":factorial(emitted),
             "plot_mechanical_delta_urad":[],"plot_baseline_readout_rates_mrad_s":[]}
    if truth == 0:
        # 静止事件使用全部帧画曲线；跨三种真值的图直接使用有符号帧数，未作视觉抽样。
        score["plot_mechanical_delta_urad"] = (np.column_stack(delta_series)[start:,1:]*1e6).tolist()
        probe_rates = [readout(audit66, baseline[k], baseline["digital"], parameters)[1][start:, 2] for k in NODES]
        score["plot_baseline_readout_rates_mrad_s"] = np.column_stack(probe_rates).tolist()
    return score


def main():
    home = Path(__file__).resolve().parent
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--folder", type=Path, default=home)
    ap.add_argument("--project", type=Path, default=home.parents[1])
    opt = ap.parse_args()
    prior = opt.project/"research"/"dac_drive_trace_20261202"
    sys.path.insert(0,str(prior))
    import check_timing66 as audit66
    trace = read(prior/"timing66_trace.json")
    scores66 = read(prior/"timing66_seed_score.json")
    extra = read(prior/"timing66_seed_repeat.json")
    frozen = read(opt.project/"research"/"matched_direction_windows_20261130"/"timing62_calibration.json")
    near(frozen["D"],trace["D"],0); near(frozen["Z"],trace["Z"],0)
    params = (1700, trace["B"], np.asarray(trace["split_calibration"])[:,1], np.asarray(frozen["D"]), np.asarray(frozen["Z"])[:,0])
    p = read(opt.folder/"timing67_protocol.json")
    run = read(opt.folder/"timing67_replay.json")
    cases = run["cases"]
    design = {(e["beta_deg"],speed) for e in p["cases"] for speed in p["truth_mrad_s"]}
    assert len(cases)==len(design)==6 and {(c["beta_deg"],c["truth_mrad_s"]) for c in cases} == design
    results = []
    for c in cases:
        beta, speed = c["beta_deg"], c["truth_mrad_s"]
        setting = next(r for r in p["cases"] if r["beta_deg"]==beta)
        assert setting["seeds"] == c["seeds"] and setting["event_frame0"] == [c["episode_frame0"],c["stop_frame0"]]
        rep = scores66["seeds"].index(c["seeds"])
        episode = next(g for g in scores66["over_budget_static_episodes_16bit"] if g["rep"]==rep and g["beta_deg"]==beta)
        longest = max(episode["spans"], key=lambda r:r["frames"])
        if rep:
            reference = next(r for r in extra["rows"] if (r["rep"],r["beta_deg"],r["truth_mrad_s"],r["bits"])==(rep,beta,speed,16))
            phase = np.asarray(reference["phase_rad"])
        else:
            pair = next(r for r in trace["pairs"] if r["beta_deg"]==beta and r["speed_mrad_s"]==speed)
            phase = frames(prior/pair["csv"])["b16_digital_az4_rad"]
        result = score_case(opt.folder,c,audit66,params,phase,longest)
        results.append(result)
        print(beta,speed,[r["event_negative_pending_positive"] for r in result["branches"]],flush=True)
    out = {"arms":list(ARMS),"phase_tolerances_rad":list(TOLERANCES),"direction_count_order":["negative","pending","positive"],
           "frame_rate_Hz":params[0],"magnitude_threshold480_mrad_s":float(params[4][1]),"cases":results}
    path = opt.folder/"timing67_audit.json"; temp = path.with_suffix(".json.tmp")
    temp.write_text(json.dumps(out,ensure_ascii=False,allow_nan=False,indent=1)+"\n",encoding="utf-8",newline="\n")
    temp.replace(path)


if __name__ == "__main__":
    main()
