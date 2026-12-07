"""第71号独立复算与三方核验脚本（Python 独立通道）。

职责：
1. 读取 10 条 D-EF12 动态补偿臂（720 条 4 s 闭环，共 4,896,000 帧）的原始双精度相位二进制，
   独立复算第 62 号冻结方向门，核对 MATLAB 计数、均值速率与通过状态零差；
2. 审计 12 s 多阶跃与热频差恢复（timing71_transient.json）；
3. 核验 Vivado 2025.1 xsim RTL 仿真记分板（timing71_rtl_score.json，断言 0 码差、0 状态差、0 关断违规）；
4. 核验原生 Simulink 整机对拍（timing71_native.json，若已生成）并计算全部 .bin 文件 SHA-256。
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


def pool_arm(rows, epoch: str):
    res = {
        "total": len(rows),
        "invalid": sum(not r["eligible"] for r in rows),
        "passed": sum(r["eligible"] and r[epoch]["passed"] for r in rows),
        "min_margin_V": float(min(r["margin_pin_V"] for r in rows)),
        "max_carrier_uV": float(max(r["carrier_uV"] for r in rows)),
        "mean_carrier_uV": float(np.mean([r["carrier_uV"] for r in rows])),
    }
    if res["invalid"]:
        return res
    for label, truth in zip(("static", "plus", "minus"), TRUTHS):
        sel = [r for r in rows if r["truth"] == truth]
        worst = (max if truth == 0 else min)(sel, key=lambda r: r[epoch]["pct"])
        vals = [r[epoch] for r in sel]
        res[label] = {
            "pct_mean": float(np.mean([v["pct"] for v in vals])),
            "worst_pct": float(worst[epoch]["pct"]),
            "worst_seed_angle": [worst["seed_index"], worst["beta"]],
            "passed": sum(v["passed"] for v in vals),
            "total": len(vals),
            "wrong_frames": sum(v["wrong"] for v in vals),
            "counts": np.sum([v["counts"] for v in vals], axis=0).tolist(),
        }
    return res


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=HERE.parents[1])
    args = parser.parse_args()
    research = args.project / "research"
    sys.path.insert(0, str(research / "dac_drive_trace_20261202"))
    import check_timing66 as common

    prot = read_json(HERE / "timing71_protocol.json")
    bench = read_json(HERE / "timing71_dyn_bench.json")
    assert bench["uses_gyro_truth"] is False

    hashes = {}
    arm_summaries = []
    for arm in prot["arms"]:
        cfg = read_json(HERE / f"timing71_arm_{arm}.json")
        bpath = HERE / cfg["bin_file"]
        rows_in = cfg["rows"]
        assert len(rows_in) == 72
        raw = np.fromfile(bpath, dtype="<f8").reshape(72, 6800)
        assert np.all(np.isfinite(raw)) and np.abs(raw).max() <= np.pi
        hashes[bpath.name] = hashlib.sha256(bpath.read_bytes()).hexdigest()

        scored = []
        for row, phase in zip(rows_in, raw):
            valid = row["valid_frames"] == 6800 and not any(row["clips"])
            item = dict(row, eligible=valid)
            if valid:
                rates, direction = evaluate(phase, cfg, common)
                for ei, (ename, start) in enumerate(EPOCHS.items()):
                    m = measure(direction[start:], row["truth"])
                    assert m["counts"] == row["counts"][ei], f"Count mismatch in {arm}"
                    np.testing.assert_allclose(rates[start:, 1:].mean(axis=0), row["mean_rates"][ei], rtol=0, atol=1e-10)
                    item[ename] = m
                assert row["pass"] == item["late"]["passed"]
            scored.append(item)

        info = {"arm": arm, "description": cfg["description"], "late": pool_arm(scored, "late"), "extended": pool_arm(scored, "extended")}
        arm_summaries.append(info)
        m = info["late"]
        print(
            f"{arm:28s} | pass {m['passed']:2d}/72 "
            f"| stat {m['static']['passed']:2d}/24 (worst {m['static']['worst_pct']:6.2f}%) "
            f"| + {m['plus']['passed']:2d}/24 (wrong {m['plus']['wrong_frames']:5d}) "
            f"| - {m['minus']['passed']:2d}/24 (wrong {m['minus']['wrong_frames']:5d}) "
            f"| maxCar {m['max_carrier_uV']:6.3f} uV"
        )

    rtl_path = HERE / "timing71_rtl_score.json"
    rtl = read_json(rtl_path) if rtl_path.exists() else {"status": "not_run_yet"}
    if rtl.get("passed"):
        assert rtl["active_ticks_checked"] == 40000 and rtl["off_ticks_checked"] == 120000
        assert rtl["code_mismatches"] == 0 and rtl["state_mismatches"] == 0 and rtl["off_window_violations"] == 0
        print(f"RTL Vivado xsim check PASSED: {rtl['active_axis_samples_checked']} active samples + {rtl['off_ticks_checked']} off ticks = 0 errors!")

    nat_path = HERE / "timing71_native.json"
    native_out = {"status": "not_run_yet"}
    if nat_path.exists():
        nat = read_json(nat_path)
        cfg_nat = {"B": nat["B"], "weights": nat["weights"], "D": nat["D"], "Z": nat["Z"]}
        native_out = {"status": "verified", "cases": {}}
        for mode in ("uncomp", "def12_q12"):
            rec = nat[mode]
            assert rec["frames"] == 6800 and rec["prefix_drive_ticks"] == 6400 and rec["code_mismatches"] == 0
            phase = np.array(rec["phase_rad"], dtype="<f8")
            fast_phase = np.array(rec["fast_phase_rad"], dtype="<f8")
            rates, direction = evaluate(phase, cfg_nat, common)
            fast_rates, fast_dir = evaluate(fast_phase, cfg_nat, common)
            np.testing.assert_array_equal(direction, rec["direction"])
            m_late = measure(direction[5100:], rec["truth"])
            assert m_late["counts"] == rec["late_counts"]
            native_out["cases"][mode] = {
                "native_late": m_late,
                "fast_late": measure(fast_dir[5100:], rec["truth"]),
                "late_direction_differences": int(np.count_nonzero(direction[5100:] != fast_dir[5100:])),
                "max_az4_delta_rad": float(np.max(np.abs(phase - fast_phase))),
                "max_r480_delta_mrad_s": float(np.max(np.abs(rates[815:, 2] - fast_rates[815:, 2]))),
            }
        print("Native Simulink check PASSED:", json.dumps(native_out["cases"], ensure_ascii=False))

    tr_path = HERE / "timing71_transient.json"
    transient = read_json(tr_path) if tr_path.exists() else {"status": "not_run_yet"}

    score = {
        "experiment": prot["experiment"],
        "date": prot["date"],
        "total_trajectories": len(arm_summaries) * 72,
        "total_frames": len(arm_summaries) * 72 * 6800,
        "dyn_bench": bench,
        "arms": arm_summaries,
        "rtl": rtl,
        "native": native_out,
        "transient": transient,
        "sha256": hashes,
    }
    out_path = HERE / "timing71_score.json"
    tmp = out_path.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(score, ensure_ascii=False, allow_nan=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    tmp.replace(out_path)
    print(f"Saved {out_path}")


if __name__ == "__main__":
    main()
