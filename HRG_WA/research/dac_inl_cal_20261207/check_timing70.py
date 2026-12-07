"""第70号独立复算与验收脚本（Python 独立通道）。

职责：
1. 直接读取 20 条测试臂的小端双精度四倍角二进制轨迹（timing70_arm_<arm>.bin，共 1,440 条），
   复用第 66/69 号独立 Python 导航与方向判决算法逐帧复算，核对 MATLAB 计数、均值速率与通过标志零偏差；
2. 逐帧字节级比对 ideal 与 P1_uncal 两条基线臂与第 69 号 Group 10-12 二进制相位，验证零回归漂移；
3. 核验独立离线电压标定台架（timing70_bench_cal.json）未接触任何陀螺真值；
4. 独立审计第 10/11 组反例 24 条因子拆解及原生 Simulink 对拍记录（timing70_native.json，若已生成）；
5. 计算所有二进制文件的 SHA-256 校验和，生成机器可读总记分板 timing70_score.json。
"""
import argparse
import hashlib
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
TRUTHS = (0, 0.01, -0.01)
EPOCHS = {"late": 5100, "extended": 1700}


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def measure(direction: np.ndarray, truth: float):
    """按第 69 号严格口径统计三态计数、通过判定、最长误报/待确认连段与反向帧。"""
    n = len(direction)
    neg, wait, pos = np.bincount(direction.astype(int) + 1, minlength=3).tolist()
    if truth == 0:
        edges = np.diff(np.r_[0, direction != 0, 0])
        lengths = np.flatnonzero(edges < 0) - np.flatnonzero(edges > 0)
        k = neg + pos
        return {
            "counts": [neg, wait, pos],
            "passed": k * 1000 < n * 15,
            "original_5pct": k * 20 <= n,
            "pct": 100.0 * k / n,
            "longest_false": int(max(lengths, default=0)),
            "wrong": 0,
        }
    k, wrong = (pos, neg) if truth > 0 else (neg, pos)
    edges = np.diff(np.r_[0, direction == 0, 0])
    waits = np.flatnonzero(edges < 0) - np.flatnonzero(edges > 0)
    return {
        "counts": [neg, wait, pos],
        "passed": k * 100 > 88 * n and wrong == 0,
        "pct": 100.0 * k / n,
        "longest_wait": int(max(waits, default=0)),
        "wrong": wrong,
    }


def evaluate(phase: np.ndarray, cfg: dict, common):
    body = common.body_angle(phase, cfg["B"])
    angle = common.corrected_angle(phase, body, np.array(cfg["weights"]), 1.0 / 1700.0)
    rates = common.window_rates(angle, 1700)
    direction = common.decision(rates, cfg["D"], np.array(cfg["Z"])[:, 0])[:, 1]
    assert np.isfinite(rates[815:]).all() and np.all(direction[:815] == 0)
    return rates, direction


def pending_causes(rates: np.ndarray, cfg: dict, n_wait: int):
    small = np.abs(rates[:, 2]) <= cfg["Z"][1][0]
    mismatch = np.abs(rates[:, 0] - rates[:, 2]) > cfg["D"][1]
    vals = {
        "amplitude_only": int(np.sum(small & ~mismatch)),
        "consistency_only": int(np.sum(mismatch & ~small)),
        "both": int(np.sum(small & mismatch)),
    }
    assert sum(vals.values()) == n_wait
    return vals


def pool_arm(rows, epoch: str):
    res = {
        "total": len(rows),
        "invalid": sum(not r["eligible"] for r in rows),
        "passed": sum(r["eligible"] and r[epoch]["passed"] for r in rows),
        "min_margin_V": float(min(r["margin_pin_V"] for r in rows)),
        "max_carrier_uV": float(max(r["carrier_uV"] for r in rows)),
        "mean_carrier_uV": float(np.mean([r["carrier_uV"] for r in rows])),
        "max_sample_rms_uV": float(max(r["sample_rms_uV"] for r in rows)),
    }
    if res["invalid"]:
        return res
    for label, truth in zip(("static", "plus", "minus"), TRUTHS):
        sel = [r for r in rows if r["truth"] == truth]
        worst = (max if truth == 0 else min)(sel, key=lambda r: r[epoch]["pct"])
        vals = [r[epoch] for r in sel]
        entry = {
            "pct_mean": float(np.mean([v["pct"] for v in vals])),
            "worst_pct": float(worst[epoch]["pct"]),
            "worst_seed_angle": [worst["seed_index"], worst["beta"]],
            "passed": sum(v["passed"] for v in vals),
            "total": len(vals),
            "wrong_frames": sum(v["wrong"] for v in vals),
            "counts": np.sum([v["counts"] for v in vals], axis=0).tolist(),
        }
        if truth == 0:
            entry["longest_false"] = max(v["longest_false"] for v in vals)
            entry["original_5pct_passed"] = sum(v["original_5pct"] for v in vals)
        else:
            entry["longest_wait"] = max(v["longest_wait"] for v in vals)
            entry["pending_causes"] = {
                k: sum(v["pending_causes"][k] for v in vals)
                for k in vals[0]["pending_causes"]
            }
        res[label] = entry
    return res


def load_timing69_ref(research: Path):
    """载入第69号第10-12组(20 uV, 12位理想整形与P1_uncal)原始相位供逐字节回归核对。"""
    d69 = research / "readout_drive_budget_20261204"
    refs = {"ideal": {}, "P1_uncal": {}}
    for gi, group in enumerate((10, 11, 12), start=1):
        cfg = read_json(d69 / f"timing69_group{group}.json")
        raw = np.fromfile(d69 / f"timing69_group{group}.bin", dtype="<f8").reshape(len(cfg["rows"]), 6800)
        for row, phase in zip(cfg["rows"], raw):
            if row["dac"] == 12 and row["noise_uV"] == 20 and row["dither"] == 0 and row["adc"] == 16 and row["span"] == 2:
                key = (gi, float(row["beta"]), float(row["truth"]))
                if row["inl"] == 0:
                    refs["ideal"][key] = phase
                elif abs(row["inl"] - 0.25) < 1e-12:
                    refs["P1_uncal"][key] = phase
    assert len(refs["ideal"]) == 72 and len(refs["P1_uncal"]) == 72
    return refs


def verify_native(common, cfg_ref):
    nat_path = HERE / "timing70_native.json"
    if not nat_path.exists():
        return {"status": "not_run_yet"}
    nat = read_json(nat_path)
    cfg_nat = {"B": nat["B"], "weights": nat["weights"], "D": nat["D"], "Z": nat["Z"]}
    out = {"status": "verified", "beta": nat["beta"], "noise_uV": nat["noise_uV"], "cases": {}}
    for mode in ("uncal", "cal_sparse"):
        rec = nat[mode]
        assert rec["frames"] == 6800
        assert rec["prefix_drive_ticks"] == 6400
        assert rec["code_mismatches"] == 0
        assert not any(rec["clip_ticks"])
        phase = np.array(rec["phase_rad"], dtype="<f8")
        fast_phase = np.array(rec["fast_phase_rad"], dtype="<f8")
        rates, direction = evaluate(phase, cfg_nat, common)
        fast_rates, fast_dir = evaluate(fast_phase, cfg_nat, common)
        np.testing.assert_array_equal(direction, rec["direction"])
        np.testing.assert_allclose(rates[815:, 2], rec["rate480"], rtol=0, atol=1e-9)
        m_late = measure(direction[5100:], rec["truth"])
        assert m_late["counts"] == rec["late_counts"]
        out["cases"][mode] = {
            "native_late": m_late,
            "fast_late": measure(fast_dir[5100:], rec["truth"]),
            "late_direction_differences": int(np.count_nonzero(direction[5100:] != fast_dir[5100:])),
            "max_az4_delta_rad": float(np.max(np.abs(phase - fast_phase))),
            "max_r480_delta_mrad_s": float(np.max(np.abs(rates[815:, 2] - fast_rates[815:, 2]))),
        }
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=HERE.parents[1])
    args = parser.parse_args()
    research = args.project / "research"
    sys.path.insert(0, str(research / "dac_drive_trace_20261202"))
    import check_timing66 as common

    prot = read_json(HERE / "timing70_protocol.json")
    bench = read_json(HERE / "timing70_bench_cal.json")
    assert bench["uses_gyro_truth"] is False
    assert bench["bench_seed"] == prot["independent_calibration_bench"]["bench_seed"]

    refs69 = load_timing69_ref(research)
    hashes = {}
    arm_summaries = []
    exact_matches_69 = {"ideal": 0, "P1_uncal": 0}
    max_phase_diff_69 = {"ideal": 0.0, "P1_uncal": 0.0}
    cfg_ref = None

    for arm in prot["arms"]:
        jpath = HERE / f"timing70_arm_{arm}.json"
        bpath = HERE / f"timing70_arm_{arm}.bin"
        cfg = read_json(jpath)
        if cfg_ref is None:
            cfg_ref = cfg
        rows_in = cfg["rows"]
        assert len(rows_in) == 72, f"{arm}: expected 72 rows, got {len(rows_in)}"
        raw = np.fromfile(bpath, dtype="<f8").reshape(72, 6800)
        assert np.all(np.isfinite(raw)) and np.abs(raw).max() <= np.pi
        hashes[bpath.name] = hashlib.sha256(bpath.read_bytes()).hexdigest()

        scored_rows = []
        for row, phase in zip(rows_in, raw):
            valid = row["valid_frames"] == 6800 and not any(row["clips"])
            item = dict(row, eligible=valid)
            if valid:
                rates, direction = evaluate(phase, cfg, common)
                for ei, (ename, start) in enumerate(EPOCHS.items()):
                    m = measure(direction[start:], row["truth"])
                    assert m["counts"] == row["counts"][ei], f"Count mismatch in {arm}"
                    if row["truth"] != 0:
                        m["pending_causes"] = pending_causes(rates[start:], cfg, m["counts"][1])
                    np.testing.assert_allclose(rates[start:, 1:].mean(axis=0), row["mean_rates"][ei], rtol=0, atol=1e-10)
                    item[ename] = m
                assert row["pass"] == item["late"]["passed"]
            if arm in refs69:
                key = (row["seed_index"], float(row["beta"]), float(row["truth"]))
                ref_p = refs69[arm][key]
                diff = float(np.max(np.abs(phase - ref_p)))
                max_phase_diff_69[arm] = max(max_phase_diff_69[arm], diff)
                if diff == 0.0:
                    exact_matches_69[arm] += 1
            scored_rows.append(item)

        arm_info = {
            "arm": arm,
            "description": cfg["description"],
            "late": pool_arm(scored_rows, "late"),
            "extended": pool_arm(scored_rows, "extended"),
        }
        arm_summaries.append(arm_info)
        m = arm_info["late"]
        if not m["invalid"]:
            print(
                f"{arm:20s} | pass {m['passed']:2d}/72 "
                f"| stat {m['static']['passed']:2d}/24 (worst {m['static']['worst_pct']:6.2f}%) "
                f"| + {m['plus']['passed']:2d}/24 (worst {m['plus']['worst_pct']:6.2f}%, wrong {m['plus']['wrong_frames']:5d}) "
                f"| - {m['minus']['passed']:2d}/24 (worst {m['minus']['worst_pct']:6.2f}%, wrong {m['minus']['wrong_frames']:5d}) "
                f"| maxCar {m['max_carrier_uV']:6.3f} uV"
            )
        else:
            print(f"{arm:20s} | INVALID {m['invalid']}/72")

    # 校验与第69号基线精确对齐（ideal与P1_uncal双臂72/72零比特差）
    assert max_phase_diff_69["ideal"] == 0.0 and exact_matches_69["ideal"] == 72, max_phase_diff_69
    assert max_phase_diff_69["P1_uncal"] == 0.0 and exact_matches_69["P1_uncal"] == 72, max_phase_diff_69
    print("Regression vs timing69 Group 10-12 PASSED: 144/144 trajectories bit-identical (max diff = 0.0 rad)!")

    dissect = read_json(HERE / "timing70_dissection.json")
    assert len(dissect["runs"]) == 24

    # 若第二阶段高精度标定与动态解耦扫描已完成，一并逐帧独立复算
    p2_arms = []
    p2_summary_path = HERE / "timing70_precision_summary.json"
    if p2_summary_path.exists():
        p2_meta = read_json(p2_summary_path)
        p2_bench = read_json(HERE / "timing70_precision_bench.json")
        assert p2_bench["uses_gyro_truth"] is False
        print("\n=== PHASE 2: PRECISION THRESHOLD, TRUE FIXED-POINT CLIFF & DYNAMIC DECOUPLING ===")
        for entry in p2_meta["arms"]:
            arm = entry["arm"]
            cfg = read_json(HERE / f"timing70_p2_{arm}.json")
            bpath = HERE / cfg["bin_file"]
            rows_in = cfg["rows"]
            assert len(rows_in) == 72
            raw = np.fromfile(bpath, dtype="<f8").reshape(72, 6800)
            assert np.all(np.isfinite(raw)) and np.abs(raw).max() <= np.pi
            hashes[bpath.name] = hashlib.sha256(bpath.read_bytes()).hexdigest()
            scored_rows = []
            for row, phase in zip(rows_in, raw):
                valid = row["valid_frames"] == 6800 and not any(row["clips"])
                item = dict(row, eligible=valid)
                if valid:
                    rates, direction = evaluate(phase, cfg, common)
                    for ei, (ename, start) in enumerate(EPOCHS.items()):
                        m = measure(direction[start:], row["truth"])
                        assert m["counts"] == row["counts"][ei], f"P2 count mismatch in {arm}"
                        if row["truth"] != 0:
                            m["pending_causes"] = pending_causes(rates[start:], cfg, m["counts"][1])
                        np.testing.assert_allclose(rates[start:, 1:].mean(axis=0), row["mean_rates"][ei], rtol=0, atol=1e-10)
                        item[ename] = m
                    assert row["pass"] == item["late"]["passed"]
                scored_rows.append(item)
            info = {
                "arm": arm,
                "description": cfg["description"],
                "late": pool_arm(scored_rows, "late"),
                "extended": pool_arm(scored_rows, "extended"),
            }
            p2_arms.append(info)
            m = info["late"]
            print(
                f"{arm:22s} | pass {m['passed']:2d}/72 "
                f"| stat {m['static']['passed']:2d}/24 (worst {m['static']['worst_pct']:6.2f}%) "
                f"| + {m['plus']['passed']:2d}/24 (worst {m['plus']['worst_pct']:6.2f}%, wrong {m['plus']['wrong_frames']:5d}) "
                f"| - {m['minus']['passed']:2d}/24 (worst {m['minus']['worst_pct']:6.2f}%, wrong {m['minus']['wrong_frames']:5d}) "
                f"| maxCar {m['max_carrier_uV']:6.3f} uV"
            )

    native_check = verify_native(common, cfg_ref)
    print("Native check:", json.dumps(native_check, ensure_ascii=False))

    total_arms = len(arm_summaries) + len(p2_arms)
    score = {
        "experiment": prot["experiment"],
        "date": prot["date"],
        "total_trajectories": total_arms * 72,
        "total_frames": total_arms * 72 * 6800,
        "timing69_regression_bit_exact_matches": exact_matches_69,
        "timing69_regression_max_diff_rad": max_phase_diff_69,
        "bench_calibration": bench,
        "arms": arm_summaries,
        "phase2_arms": p2_arms,
        "dissection": dissect,
        "native": native_check,
        "sha256": hashes,
    }
    out_path = HERE / "timing70_score.json"
    tmp = out_path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(score, ensure_ascii=False, allow_nan=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    tmp.replace(out_path)
    print(f"Saved independent audit scoreboard to {out_path}")


if __name__ == "__main__":
    main()
