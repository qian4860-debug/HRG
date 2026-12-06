"""从第69号小端四倍角逐帧复算。按独立工况计数，任何失锁或越轨均单列失败。"""
import argparse
import hashlib
import itertools
import json
import sys
from pathlib import Path

import numpy as np


HERE = Path(__file__).resolve().parent
TRUTHS = (0, .01, -.01)
EPOCHS = {"late": 5100, "extended": 1700}


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def measure(direction, truth):
    # 静止误报连段按连续非零声明计算，反号也不会让同一段误报被人为截断。
    n = len(direction)
    neg, wait, pos = np.bincount(direction.astype(int)+1, minlength=3).tolist()
    if truth == 0:
        edges = np.diff(np.r_[0, direction != 0, 0])
        lengths = np.flatnonzero(edges < 0)-np.flatnonzero(edges > 0)
        k = neg+pos
        return dict(counts=[neg, wait, pos], passed=k*1000 < n*15, original_5pct=k*20 <= n, pct=100*k/n,
                    longest_false=int(max(lengths, default=0)), wrong=0)
    k, wrong = (pos, neg) if truth > 0 else (neg, pos)
    # 仅作失效诊断，统计一个窗口内最长连续待确认长度，触及边界时只计窗口内部分。
    edges = np.diff(np.r_[0, direction == 0, 0])
    waits = np.flatnonzero(edges < 0)-np.flatnonzero(edges > 0)
    return dict(counts=[neg, wait, pos], passed=k*100 > 88*n and wrong == 0, pct=100*k/n,
                longest_wait=int(max(waits, default=0)), wrong=wrong)


def evaluate(phase, cfg, common):
    body = common.body_angle(phase, cfg["B"])
    a = common.corrected_angle(phase, body, np.array(cfg["weights"]), 1/1700)
    rates = common.window_rates(a, 1700)
    direction = common.decision(rates, cfg["D"], np.array(cfg["Z"])[:, 0])[:, 1]
    assert np.isfinite(rates[815:]).all() and np.all(direction[:815] == 0)
    return rates, direction


def pending_causes(rates, cfg, n_wait):
    # 两个评分区间都已填满480 ms窗。将待确认帧互斥归类，保留两条件同时未通过的情形。
    small = np.abs(rates[:, 2]) <= cfg["Z"][1][0]
    mismatch = np.abs(rates[:, 0]-rates[:, 2]) > cfg["D"][1]
    values = {"amplitude_only": int(np.sum(small & ~mismatch)),
              "consistency_only": int(np.sum(mismatch & ~small)),
              "both": int(np.sum(small & mismatch))}
    assert sum(values.values()) == n_wait
    return values


def pick(rows):
    # 完全由选参集独立复算。某档失败后，即使更高档偶然通过也不再向上放宽。
    choices = []
    for d in (0, .5):
        for noise in (20, 40, 60, 80):
            group = [r for r in rows if r["dither"] == d and r["noise_uV"] == noise]
            assert len(group) == 36
            if not all(r["pass"] for r in group):
                break
            choices.append((noise, d))
    return max(choices, key=lambda pair: (pair[0], -pair[1])) if choices else (20, 0)


def grid(group, p, choice, follow):
    angles = p["validation_angles_deg"] if 4 <= group <= 6 else p["archived_angles_deg"]
    if group <= 3:
        settings = [(b, n, d, 16, 2, 1, 0) for b, n, d in itertools.product((16, 12), p["noise_uV"], p["dither_rms_lsb"])]
    elif group <= 6:
        settings = [(b, *choice, 16, 2, 1, 0) for b in (16, 12)]
    elif group <= 9:
        converters = [(14, 1.6, 1), (14, 1, .8), (14, 1, 1), (16, 1.2, 1)]
        settings = [(b, *choice, *adc, 0) for b, adc in itertools.product((16, 12), converters)]
        settings += [(12, *choice, 16, 2, 1, m) for m in (.25, 1)]
    else:
        angles = follow["angles_deg"]
        settings = [(b, 20, 0, *params) for b, *params in follow["settings_dac_adc_span_gain_inl"]]
        settings += [(b, 40, 0, 16, 2, 1, 0) for b in (16, 12)]
    return {(beta, t, *config) for beta, t, config in itertools.product(angles, TRUTHS, settings)}


def check_group(group, p, choice, archive, common, hashes, follow):
    # 每个文件按MATLAB列序保存，一列6800帧。验证组号、共同种子、完整矩阵与前版原始相位。
    file = HERE/f"timing69_group{group}.json"
    binary = file.with_suffix(".bin")
    cfg = read(file)
    seedset = p["validation_seeds"] if 4 <= group <= 6 else p["archived_seeds"]
    if group >= 10:
        seedset = follow["seeds"]
    assert cfg["group"] == group and cfg["seed"] == seedset[(group-1) % 3]
    for key in ("D", "Z", "B", "weights"):
        assert cfg[key] == archive[key]
    expected = grid(group, p, choice, follow)
    assert len(cfg["rows"]) == len(expected)
    raw = np.fromfile(binary, dtype="<f8").reshape(len(expected), 6800)
    assert np.all(np.isfinite(raw)) and np.abs(raw).max() <= np.pi
    hashes[binary.name] = hashlib.sha256(binary.read_bytes()).hexdigest()
    old = {(r["beta_deg"], r["truth"], r["bits"]): r for r in archive["rows"] if r["arm"] in ("ef12_shift", "static16")}
    output = []
    for row, phase in zip(cfg["rows"], raw):
        key = tuple(row[k] for k in ("beta", "truth", "dac", "noise_uV", "dither", "adc", "span", "gain", "inl"))
        expected.remove(key)
        score = dict(row, group=group)
        valid = row["valid_frames"] == 6800 and not any(row["clips"])
        score["eligible"] = valid
        if not valid:
            assert not row["counts"] and not row["mean_rates"] and not row["pass"]
            output.append(score)
            continue
        rates, direction = evaluate(phase, cfg, common)
        for i, (name, start) in enumerate(EPOCHS.items()):
            result = measure(direction[start:], row["truth"])
            assert result["counts"] == row["counts"][i]
            if row["truth"]:
                result["pending_causes"] = pending_causes(rates[start:], cfg, result["counts"][1])
            np.testing.assert_allclose(rates[start:, 1:].mean(axis=0), row["mean_rates"][i], rtol=0, atol=1e-10)
            score[name] = result
        assert row["pass"] == score["late"]["passed"]
        if group <= 3 and row["noise_uV"] == 80 and row["dither"] == .5:
            baseline = old.pop(key[:3])
            np.testing.assert_array_equal(phase, baseline["phase_rad"])
            assert row["counts"] == baseline["counts"]
        output.append(score)
    assert not expected and (group > 3 or not old)
    return output


def pool(rows, epoch):
    # 百分数分母包括待确认帧。每项均记录最差工况、真正反向帧和拒绝评分条数。
    result = {"total": len(rows), "invalid": sum(not r["eligible"] for r in rows),
              "min_margin_V": min(r["margin_pin_V"] for r in rows),
              "max_carrier_uV": max(r["carrier_uV"] for r in rows)}
    result["passed"] = sum(r["eligible"] and r[epoch]["passed"] for r in rows)
    if result["invalid"]:
        return result
    for name, truth in zip(("static", "plus", "minus"), TRUTHS):
        selected = [r for r in rows if r["truth"] == truth]
        worst = (max if not truth else min)(selected, key=lambda r: r[epoch]["pct"])
        values = [r[epoch] for r in selected]
        result[name] = {"pct": float(np.mean([v["pct"] for v in values])), "worst_pct": worst[epoch]["pct"],
                        "worst_group_angle": [worst["group"], worst["beta"]],
                        "passed": sum(v["passed"] for v in values), "wrong": sum(v["wrong"] for v in values),
                        "counts": np.sum([v["counts"] for v in values], axis=0).tolist()}
        if not truth:
            result[name]["longest_false"] = max(v["longest_false"] for v in values)
            result[name]["original_5pct_passed"] = sum(v["original_5pct"] for v in values)
        else:
            result[name]["longest_wait"] = max(v["longest_wait"] for v in values)
            result[name]["pending_causes"] = {k: sum(v["pending_causes"][k] for v in values)
                                              for k in values[0]["pending_causes"]}
    return result


def summarize(rows):
    batches = {}
    for row in rows:
        section = ("scan", "validation", "stress", "followup")[(row["group"]-1)//3]
        if section == "followup" and row["noise_uV"] == 40:
            section = "paired_control"
        label = "{dac}d_{noise_uV}u_{dither}lsb_{adc}a_{span}v_{gain}x_{inl}inl".format(**row)
        batches.setdefault((section, label), []).append(row)
    return [{"section": section, "label": label, **{e: pool(batch, e) for e in EPOCHS}}
            for (section, label), batch in batches.items()]


def paired_noise(rows):
    # 同一新角、新种子、同驱动和输入真值逐条比较。独立20 µV五臂验收与附加40 µV对照分开统计。
    paired = {}
    for r in rows:
        if r["group"] < 10 or r["adc"] != 16 or r["inl"]:
            continue
        key = r["group"], r["beta"], r["truth"], r["dac"]
        paired.setdefault(key, {})[r["noise_uV"]] = r
    assert len(paired) == 144
    results = []
    for dac, truth in itertools.product((16, 12), TRUTHS):
        matches = [v for k, v in paired.items() if k[2:] == (truth, dac)]
        assert len(matches) == 24
        shifts, recovered, lost, invalid = [], 0, 0, 0
        for pair in matches:
            lo, hi = pair[20], pair[40]
            if not lo["eligible"] or not hi["eligible"]:
                invalid += 1
                continue
            shifts.append(lo["late"]["pct"]-hi["late"]["pct"])
            recovered += int(lo["pass"] and not hi["pass"])
            lost += int(hi["pass"] and not lo["pass"])
        results.append({"dac": dac, "truth": truth, "invalid_pairs": invalid, "recovered": recovered,
                        "lost": lost, "mean_20_minus_40_pp": float(np.mean(shifts)) if shifts else None})
    return results


def verify_native(common, choice):
    # 原生积分与帧提升算法独立运行。核验各自方向门，同时公布二者的数值和三态差异。
    model = read(HERE/"timing69_native.json")
    cfg = read(HERE/"timing69_group1.json")
    assert (model["noise_uV"], model["dither"]) == choice and model["frames"] == 6800
    assert model["prefix_drive_ticks"] == 6400 and model["code_mismatches"] == 0 and not any(model["clip_ticks"])
    indices = [i for i, r in enumerate(cfg["rows"]) if (r["noise_uV"], r["dither"]) == choice and
               r["beta"] == model["beta"] and r["truth"] == model["truth"] and r["dac"] == model["dac"]]
    assert len(indices) == 1
    ref = np.fromfile(HERE/"timing69_group1.bin", dtype="<f8").reshape(-1, 6800)[indices[0]]
    phase = np.array(model["phase_rad"])
    rates, direction = evaluate(phase, cfg, common)
    other_rates, other_dir = evaluate(ref, cfg, common)
    np.testing.assert_array_equal(direction, model["direction"])
    np.testing.assert_allclose(rates[815:, 2], model["rate480"], rtol=0, atol=1e-9)
    assert measure(direction[5100:], 0)["counts"] == model["late_counts"]
    return {"native": measure(direction[5100:], 0), "fast": measure(other_dir[5100:], 0),
            "all_direction_differences": int(np.count_nonzero(direction != other_dir)),
            "late_direction_differences": int(np.count_nonzero(direction[5100:] != other_dir[5100:])),
            "max_az4_delta_rad": float(np.max(np.abs(phase-ref))),
            "max_r480_delta_mrad_s": float(np.max(np.abs(rates[815:, 2]-other_rates[815:, 2])))}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=HERE.parents[1])
    parser.add_argument("--scan-only", action="store_true", help="只核验选参集，不覆盖正式结果")
    args = parser.parse_args()
    research = args.project/"research"
    sys.path.insert(0, str(research/"dac_drive_trace_20261202"))
    import check_timing66 as common
    prior = research/"bp_nsd_drive_20261203"
    p = read(HERE/"timing69_protocol.json")
    follow = read(HERE/"timing69_followup.json")
    old = read(prior/"timing68_protocol.json")
    assert p["archived_seeds"] == old["seed_rows"][:3] and p["archived_angles_deg"] == old["archived_angles_deg"]
    assert not set(p["validation_angles_deg"]) & set(old["archived_angles_deg"]+old["extra_angles_deg"])
    assert len(set(map(tuple, old["seed_rows"]+p["validation_seeds"]+follow["seeds"]))) == 10
    assert not set(follow["angles_deg"]) & set(old["archived_angles_deg"]+old["extra_angles_deg"]+p["validation_angles_deg"])
    assert follow["noise_uV"] == 20 and follow["dither"] == 0
    assert p["frames"] == 6800 and p["frame_Hz"] == 1700 and p["split_Hz"] == .05
    assert tuple(p["truth_mrad_s"]) == TRUTHS and p["noise_uV"] == [0,20,40,60,80] and p["dither_rms_lsb"] == [0,.5]
    rows, hashes, choice = [], {}, None
    for group in range(1, 4 if args.scan_only else 13):
        archive = read(prior/f"timing68_rep{(group-1)%3+1}.json")
        rows.extend(check_group(group, p, choice, archive, common, hashes, follow))
        if group == 3:
            choice = pick(rows)
            print("Selected noise and dither", choice, flush=True)
    summary = summarize(rows)
    for info in summary:
        m = info["late"]
        print(info["section"], info["label"], m["passed"], "/", m["total"], "invalid", m["invalid"],
              [round(m[k]["worst_pct"], 3) for k in ("static","plus","minus")] if not m["invalid"] else "-")
    if args.scan_only:
        return
    assert len(rows) == 1188 and len(summary) == 39
    native = verify_native(common, choice)
    print("Full native check", native)
    result = {"trajectories": len(rows), "frames": len(rows)*6800, "baseline_phase_matches": 36,
              "choice_noise_uV_dither_lsb": choice, "sha256": hashes, "native": native, "summary": summary,
              "paired_noise": paired_noise(rows), "rows": rows}
    path = HERE/"timing69_score.json"
    tmp = path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(result, allow_nan=False, separators=(",", ":"))+"\n", encoding="utf-8", newline="\n")
    tmp.replace(path)


if __name__ == "__main__":
    main()
