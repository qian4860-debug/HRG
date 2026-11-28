"""复算冻结的两档因果斜率，并用独立物理时间轴为阶跃、反转、回零逐帧评分。"""
import json
from itertools import product
from pathlib import Path

import numpy as np


def fit(t, angle, valid, dt, lengths):
    """以当前帧为右端直接计算最小二乘，缺帧、无效或未积满时保持未发布。"""
    rate = np.full((len(t), len(lengths)), np.nan)
    usable = np.asarray(valid, dtype=bool) & np.isfinite(angle)
    contiguous = np.abs(np.diff(t) - dt) < max(1e-12, dt * 1e-7)
    for column, n in enumerate(lengths):
        if len(t) < n:
            continue
        angle_windows = np.lib.stride_tricks.sliding_window_view(angle, n)
        valid_windows = np.lib.stride_tricks.sliding_window_view(usable, n).all(axis=1)
        clock_windows = np.lib.stride_tricks.sliding_window_view(contiguous, n-1).all(axis=1)
        x = (np.arange(n, dtype=float) - (n-1)/2) * dt
        slopes = np.einsum("ij,j->i", angle_windows, x) * (1000 / np.dot(x, x))
        rate[n-1:, column] = np.where(valid_windows & clock_windows, slopes, np.nan)
    return rate


def latency(t, mask, edge):
    indices = np.flatnonzero(mask)
    return None if not len(indices) else round(float(1000*(t[indices[0]]-edge)), 6)


def score(t, rate, edge, end, target, absolute_limit, dwell):
    """全部延时从实际物理边沿算起。连续达标用首次积满 dwell 帧的时刻。"""
    keep = (t >= edge) & (t < end)
    times, value = t[keep], rate[keep]
    issued = np.isfinite(value)
    sign_ok = np.sign(value) == np.sign(target) if target != 0 else np.ones(len(times), bool)
    passed = issued & sign_ok & (np.abs(value - target) <= absolute_limit)
    confirmed = np.zeros(len(times), bool)
    if len(times) >= dwell:
        confirmed[dwell-1:] = np.lib.stride_tricks.sliding_window_view(passed, dwell).all(axis=1)
    first = np.flatnonzero(confirmed)
    failed = issued & ~passed
    # 首次连续达标后仍可再次超差，另记最后一次失效之后持续到段末的进入时间。
    trailing_start = 0 if np.all(passed) else int(np.flatnonzero(~passed)[-1]+1)
    trailing = None
    if len(times) - trailing_start >= dwell:
        trailing = round(float(1000*(times[trailing_start]-edge)),6)
    tail = times >= end-.24
    tail_error = value[tail & issued] - target
    return {
        "frames": len(times), "issued": int(issued.sum()), "withheld": int((~issued).sum()),
        "wrong_sign_issued": None if target == 0 else int((issued & ~sign_ok).sum()),
        "out_of_tolerance_issued": int((issued & (np.abs(value-target)>absolute_limit)).sum()),
        "failed_issued": int(failed.sum()), "last240ms_failed": int(failed[tail].sum()),
        "last240ms_issued": int(issued[tail].sum()),
        "last240ms_error_rms_mrad_s": None if not len(tail_error) else float(np.sqrt(np.mean(tail_error**2))),
        "first_correct_direction_ms": None if target == 0 else latency(times,issued & sign_ok,edge),
        "first_pass_ms": latency(times,passed,edge), "first_dwell_confirm_ms": latency(times,confirmed,edge),
        "failed_after_first_confirm": None if not len(first) else int(failed[first[0]+1:].sum()),
        "final_sustained_entry_ms": trailing,
    }


def comparison(actual, expected, tolerance):
    assert actual.shape == expected.shape and np.array_equal(np.isnan(actual), np.isnan(expected))
    error = float(np.nanmax(np.abs(actual - expected)))
    assert error < tolerance, (error, tolerance)
    return error


def aggregate(records):
    """对同一边沿类型与窗长分别给出各轨迹的中位数、范围与帧数分母。"""
    out = {}
    for key in ["first_correct_direction_ms","first_pass_ms","first_dwell_confirm_ms",
                "final_sustained_entry_ms"]:
        available = [r[key] for r in records if r[key] is not None]
        out[key] = {"n":len(available), "median":None, "min":None, "max":None}
        if available:
            out[key].update(median=round(float(np.median(available)),6), min=min(available), max=max(available))
    for key in ["frames","issued","withheld","wrong_sign_issued","out_of_tolerance_issued",
                "failed_issued","last240ms_failed","last240ms_issued","failed_after_first_confirm"]:
        vals = [r[key] for r in records if r[key] is not None]
        out[key] = sum(vals) if vals else None
    out["trajectories"] = len(records)
    tail_count=out["last240ms_issued"]
    out["last240ms_pooled_error_rms_mrad_s"]=None if not tail_count else float(np.sqrt(
        sum(r["last240ms_issued"]*r["last240ms_error_rms_mrad_s"]**2 for r in records if r["last240ms_issued"])/tail_count))
    return out


def main(folder):
    raw = json.loads((folder/"timing59_sweep.json").read_text(encoding="utf-8"))
    native = json.loads((folder/"timing59_native.json").read_text(encoding="utf-8"))
    fault = json.loads((folder/"timing59_gaps.json").read_text(encoding="utf-8"))
    t = np.array(raw["time_s"], float)
    dt = float(raw["dt_frame_s"])
    widths = np.array(raw["windows_s"], float)
    lengths = np.rint(widths/dt).astype(int)
    edges = np.array([0.,*raw["event_times_s"],raw["duration_s"]])
    dwell = round(raw["dwell_s"]/dt)
    limit, amplitude = raw["absolute_limit_mrad_s"], raw["input_amplitude_mrad_s"]
    assert list(lengths)==[136,408] and dwell==68 and len(t)==3264
    assert np.allclose(edges, np.arange(5)*.48, rtol=0,atol=1e-12)
    assert 0 < t[0] < dt and np.allclose(np.diff(t),dt,rtol=0,atol=1e-12)
    assert raw["replayed58_angle_max_delta_rad"] < 1e-10 and raw["prefix_max_delta"]==0
    assert raw["prefix_rate_max_delta_mrad_s"] < 1e-8
    events = ["initial_zero","start","reverse","stop"]

    def evaluate(rate, polarity):
        targets = [0, polarity*amplitude, -polarity*amplitude, 0]
        return {event:{str(ms):score(t,rate[:,j],edges[i],edges[i+1],targets[i],limit,dwell)
                       for j,ms in enumerate((80,240))} for i,event in enumerate(events)}

    records, seen, seed_pairs = [], set(), {}
    max_recompute, min_margin = 0., float("inf")
    matched = None
    for r in raw["rows"]:
        key = (r["rep"],r["polarity"],r["beta_deg"],tuple(r["offset_16"]))
        assert key not in seen
        seen.add(key)
        seeds = tuple(r["seeds"])
        assert seed_pairs.setdefault(key[:2],seeds)==seeds
        angle, valid = np.array(r["angle_rad"],float), np.array(r["valid"],bool)
        ref = fit(t,angle,valid,dt,lengths)
        delta = comparison(np.array(r["rate_mrad_s"],float),ref,1e-7)
        max_recompute = max(max_recompute,delta)
        min_margin = min(min_margin,r["margin_V"])
        rec = dict(rep=key[0],polarity=key[1],beta_deg=key[2],offset_16=r["offset_16"],seeds=seeds,
                   input_valid_frames=int(valid.sum()),adc_clip_ticks=r["adc_clip_ticks"],
                   dac_clip_ticks=r["dac_clip_ticks"],score=evaluate(ref,key[1]))
        records.append(rec)
        if key == (native["rep"],native["polarity"],native["beta_deg"],tuple(native["offset_16"])):
            matched = ref, angle, valid, rec
    assert seen == set(product((1,2),(1,-1),(39.375,50.625),((0,0),(0,8))))
    assert len(seed_pairs)==4 and len(set(seed_pairs.values()))==4
    assert all(len({v[j] for v in seed_pairs.values()})==4 for j in range(3)) and matched is not None
    summary = {event:{str(ms):aggregate([r["score"][event][str(ms)] for r in records])
                      for ms in (80,240)} for event in events}

    # 用无传感器误差的速度积分做独立镜像实验，分离拟合窗固有的响应延迟。
    ideal_angle = sum(change*np.maximum(0,t-edge) for change,edge in
                      zip((amplitude,-2*amplitude,amplitude),edges[1:4]))/1000
    ideal = fit(t,ideal_angle,np.ones(len(t),bool),dt,lengths)
    ideal_scores = evaluate(ideal,1)
    for j,ms in enumerate((80,240)):
        assert abs(ideal_scores["reverse"][str(ms)]["first_correct_direction_ms"]-ms/2)<2*dt*1000
        assert np.nanmax(np.abs(ideal[(t>1.85),j]))<1e-9
    # 人工丢弃一帧、删除一条时间戳；两个窗口均须在积够本档连续样本后才重新发布。
    good = np.ones(len(t),bool); bad_at = 1000; good[bad_at] = False
    dropout = fit(t,ideal_angle,good,dt,lengths)
    skip = np.arange(len(t)) != bad_at
    missed = fit(t[skip],ideal_angle[skip],good[skip],dt,lengths)
    for j,n in enumerate(lengths):
        assert np.isfinite(dropout[bad_at-1,j]) and np.isnan(dropout[bad_at:bad_at+n,j]).all() and np.isfinite(dropout[bad_at+n,j])
        assert np.isnan(missed[bad_at:bad_at+n-1,j]).all() and np.isfinite(missed[bad_at+n-1,j])
    assert fault["withdrawn_columns"]==[7,8,10] and fault["window_frames"]==list(lengths)
    np.testing.assert_array_equal(fault["initial_ready_indices"],lengths)
    np.testing.assert_array_equal(fault["invalid_recovery_frame_indices"],np.array(fault["invalid_frame_indices"])[:,None]+lengths)
    np.testing.assert_array_equal(fault["gap_recovery_frame_indices"],fault["timestamp_gap_index"]+lengths-1)
    assert fault["native_matlab_max_delta_mrad_s"]<1e-7

    fast, fast_angle, fast_valid, rep = matched
    native_t = np.array(native["time_s"],float); native_angle = np.array(native["angle_rad"],float)
    valid = np.array(native["valid"],bool); nr = np.array(native["rate_mrad_s"],float)
    assert np.array_equal(valid,fast_valid) and np.max(np.abs(native_t-t))<1e-12
    assert np.array_equal(np.asarray(native["ready"],bool),np.isfinite(nr))
    native_fit_delta = comparison(nr,fit(native_t,native_angle,valid,dt,lengths),1e-7)
    assert np.allclose(native["measured_switch_s"],edges[1:4],rtol=0,atol=1e-12)
    assert rep["seeds"]==tuple(native["seeds"]) and rep["adc_clip_ticks"]==native["adc_clip_ticks"] and rep["dac_clip_ticks"]==native["dac_clip_ticks"]
    assert np.array_equal(np.isfinite(fast),np.isfinite(nr))
    nr_score = evaluate(nr,native["polarity"])
    decisions_equal = all(all(nr_score[e][ms][k]==rep["score"][e][ms][k]
                          for k in nr_score[e][ms] if k!="last240ms_error_rms_mrad_s")
                          for e in events for ms in ("80","240"))
    # 只对冻结种子和物理设定的这条原生对拍设回归界，同时核验离散的误发数与恢复时刻。
    fast_angle_delta = float(np.max(np.abs(native_angle-fast_angle)))
    fast_rate_delta = np.nanmax(np.abs(nr-fast),axis=0)
    assert decisions_equal and fast_angle_delta<1e-7 and np.all(fast_rate_delta<1e-4)
    assert all(r["adc_clip_ticks"]==r["dac_clip_ticks"]==0 and r["input_valid_frames"]==len(t) for r in records)
    board = {
        "n_trajectories":len(records),"frames_per_trajectory":len(t),"frames_per_plateau":816,
        "first_frame_time_ms":float(1000*t[0]),"dt_ms":float(1000*dt),
        "dwell_frames":dwell,"absolute_limit_mrad_s":limit,"summary":summary,
        "median_is_over_trajectories_with_measurement":True,
        "pooled_input_valid_frames":sum(r["input_valid_frames"] for r in records),
        "adc_clip_ticks":sum(r["adc_clip_ticks"] for r in records),"dac_clip_ticks":sum(r["dac_clip_ticks"] for r in records),
        "fast_min_adc_margin_V":min_margin,"independent_fit_max_delta_mrad_s":max_recompute,
        "native_quality_gate_test":fault,"ideal_positive_first":ideal_scores,"native":dict(score=nr_score,fast_decisions_equal=decisions_equal,
            actual_switches_s=native["measured_switch_s"],physical_ticks=native["physical_ticks"],
            fast_angle_max_delta_rad=fast_angle_delta,
            fast_rate_max_delta_mrad_s=fast_rate_delta.tolist(),independent_fit_delta_mrad_s=native_fit_delta),
        "trajectories":records,
    }
    (folder/"timing59_scoreboard.json").write_text(json.dumps(board,ensure_ascii=False,indent=2,allow_nan=False)+"\n",encoding="utf-8",newline="\n")
    for event in events:
        for ms,row in summary[event].items():
            print(event,ms,"issued",row["issued"],"wrong",row["wrong_sign_issued"],"failed",row["failed_issued"],
                  "first sign",row["first_correct_direction_ms"]["median"],"dwell",row["first_dwell_confirm_ms"])
    print("native vs fast",board["native"]["fast_rate_max_delta_mrad_s"],decisions_equal)


if __name__ == "__main__":
    main(Path(__file__).resolve().parent)
