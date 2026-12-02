"""按初角、真值和种子拆开核对 480 ms 方向，避免合并后掩盖局部失效。"""
import json
from pathlib import Path
import numpy as np
from check_timing66 import body_angle, corrected_angle, decision, read_frames, window_rates


def main():
    folder = Path(__file__).resolve().parent
    trace = json.loads((folder / "timing66_trace.json").read_text(encoding="utf-8"))
    extra = json.loads((folder / "timing66_seed_repeat.json").read_text(encoding="utf-8"))
    hz = trace["settings"]["frame_rate_Hz"]
    thresholds = np.array(trace["Z"])[:, 0]
    weights = np.array(trace["split_calibration"])[:, 1]
    rows = []
    states16 = {}

    def score(rep, beta, speed, bits, phase):
        body = body_angle(phase, trace["B"])
        adjusted = corrected_angle(phase, body, weights, 1 / hz)
        rates = window_rates(adjusted, hz)
        state = decision(rates, trace["D"], thresholds)[:, 1]
        if bits == 16:
            states16[rep, beta, speed] = (state, rates)
        counts = []
        means = []
        for start in (5100, 1700):
            counts.append(np.bincount((state[start:] + 1).astype(int), minlength=3).tolist())
            means.append(rates[start:, 1:].mean(axis=0).tolist())
        rows.append(dict(rep=rep, beta_deg=beta, truth_mrad_s=speed, bits=bits,
                         counts_negative_pending_positive=counts, mean_240_480_mrad_s=means))
        return np.array(counts), np.array(means)

    for trial in trace["pairs"]:
        frame = read_frames(folder / trial["csv"])
        for rates in trial["tail"]:
            bits = rates["bits"]
            counts, _ = score(0, trial["beta_deg"], trial["speed_mrad_s"], bits, frame[f"b{bits}_digital_az4_rad"])
            assert counts[0, 0] == rates["negative"][1] and counts[0, 2] == rates["positive"][1]
    for trial in extra["rows"]:
        assert trial["seeds"] == extra["seeds"][trial["rep"] - 1] and trial["clip_ticks"] == [0, 0]
        assert trial["valid_frames"] == 6800 and len(trial["phase_rad"]) == 6800
        cnt, mean = score(trial["rep"], trial["beta_deg"], trial["truth_mrad_s"], trial["bits"], np.array(trial["phase_rad"]))
        np.testing.assert_array_equal(cnt, trial["counts_negative_pending_positive"])
        np.testing.assert_allclose(mean, trial["mean_240_480_mrad_s"], rtol=0, atol=1e-10)
    assert len({(r["rep"], r["beta_deg"], r["truth_mrad_s"], r["bits"]) for r in rows}) == len(rows) == 36
    groups = []
    for beta in trace["angles_deg"]:
        for speed in trace["speeds_mrad_s"]:
            selected = sorted((r for r in rows if r["beta_deg"] == beta and r["truth_mrad_s"] == speed),
                              key=lambda r: (r["bits"], r["rep"]))
            counts = np.array([r["counts_negative_pending_positive"] for r in selected]).reshape(2, 3, 2, 3)
            assert np.all(counts.sum(axis=3) == [1700, 5100])
            # 零速取非零声明率；正负真值均取同向声明率，反向另行计数。
            if speed == 0:
                metric = counts[:, :, :, 0] + counts[:, :, :, 2]
            else:
                metric = counts[:, :, :, 2 if speed > 0 else 0]
            wrong = counts[:, :, :, 0 if speed > 0 else 2] if speed else None
            item = dict(beta_deg=beta, truth_mrad_s=speed, statistic="false" if speed == 0 else "correct",
                        last_second_counts_by_bits_then_seeds=metric[:, :, 0].tolist(),
                        pooled_percent_per_bits_then_epoch=(100 * metric.sum(axis=1) / [5100, 15300]).tolist(),
                        wrong_by_bits_then_epoch=wrong.sum(axis=1).tolist() if wrong is not None else None)
            groups.append(item)
            print(beta, speed, item["last_second_counts_by_bits_then_seeds"], np.round(item["pooled_percent_per_bits_then_epoch"], 2))
    # 仅从末秒超预算的静止工况提取连续同符号误报段。同时查看同初角、同种子注入弱速后的发布决定。
    # 时间段按零基物理帧半开区间保存；若一段从末秒左边界开始，起点可能受评分窗截断。
    episodes = []
    for (rep, beta, truth), (static, _) in states16.items():
        late = static[5100:]
        if truth != 0 or np.count_nonzero(late) <= .05 * len(late):
            continue
        starts = np.r_[0, 1 + np.flatnonzero(np.diff(late))]
        spans = []
        for left, stop in zip(starts, np.r_[starts[1:], len(late)]):
            sign = int(late[left])
            if not sign:
                continue
            i, j = 5100 + int(left), 5100 + int(stop)
            term = dict(start_frame0=i, stop_frame0_exclusive=j, signed_direction=sign,
                        frames=j-i, duration_ms=1000*(j-i)/hz)
            for v, name in ((-.01, "negative"), (.01, "positive")):
                decisions, rates = states16[rep, beta, v]
                # 门同时要求长窗超过中性区、短长窗一致。将两项同时失败单列，避免重复计数。
                magnitude = np.abs(rates[i:j, 2]) > thresholds[1]
                agree = np.abs(rates[i:j, 0] - rates[i:j, 2]) <= trace["D"][1]
                rejects = [int(np.count_nonzero(m)) for m in ((~magnitude)&agree, magnitude&(~agree), (~magnitude)&(~agree))]
                cnt = np.bincount(decisions[i:j]+1, minlength=3).tolist()
                assert sum(rejects) == cnt[1]
                term[name] = dict(counts_negative_pending_positive=cnt,
                                  pending_magnitude_only_agreement_only_both=rejects)
            spans.append(term)
        assert sum(s["frames"] for s in spans) == np.count_nonzero(late)
        episodes.append(dict(rep=rep, beta_deg=beta, static_false_frames=int(np.count_nonzero(late)), spans=spans))
    data = {"bits": [14, 16], "seeds": [trace["seeds"], *extra["seeds"]], "epochs_s": [[3, 4], [1, 4]],
            "rows": rows, "groups": groups, "over_budget_static_episodes_16bit": episodes}
    (folder / "timing66_seed_score.json").write_text(json.dumps(data, indent=2, allow_nan=False) + "\n",
                                                      encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
