"""复核第68号固定轨迹计数、Pipeline量程和双片校准可辨识性。所有电路量均为条件估算。"""
import argparse
import json
import math
from pathlib import Path

import numpy as np


def load(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def audit_readout(folder):
    # 每条观测来自同一条控制轨迹，固定基线的累计补偿。另与独立重算的静态16位对照逐例核对。
    raw = load(folder/"timing68_readout.json")
    score = load(folder/"timing68_score.json")
    ref = {(r["rep"], r["beta_deg"], r["truth"]): r for r in score["rows"] if r["arm"] == "static16"}
    labels = raw["labels"]
    assert len(ref) == len(raw["rows"]) == 24 and raw["max_replay_error_rad"] < 1e-12
    assert raw["ranges_Vpp"] == [1, 1.6, 1] and raw["input_gains"] == [1, 1, .8]
    assert raw["tested_ticks_per_row"] == 6800*800
    totals = np.zeros((3, len(labels), 3, 3), dtype=int)
    episodes = []
    for row in raw["rows"]:
        key = row["rep"], row["beta_deg"], row["truth"]
        old = ref.pop(key)
        i = [0, .01, -.01].index(row["truth"])
        windows = row["windows_frame0_exclusive_stop"]
        assert windows[:2] == [[5100, 6800], [1700, 6800]]
        counts = np.asarray(row["counts_neg_wait_pos"])
        assert counts.shape == (len(labels), 3, len(windows)) and np.all(counts >= 0)
        assert np.all(counts.sum(axis=1) == np.diff(windows, axis=1).ravel())
        for k, name in enumerate(("last_second", "seconds_1_to_4")):
            baseline = old["epochs"][name]
            assert counts[labels.index("digital"), :, k].tolist() == baseline["negative_pending_positive"]
        for k in range(len(windows)):
            totals[k, :, i] += counts[:, :, k]
        if len(windows) == 3:
            assert (key[:2], windows[2]) in [((1, 57.421875), [5601, 5700]), ((3, 32.578125), [6750, 6800])]
            if i == 0:
                episodes.append({"angle": key[1], "mean_480_mrad_s": dict(zip(labels, np.array(row["mean_r480_mrad_s"])[:, 2]))})
    assert not ref and len(episodes) == 2
    assert np.all(totals.sum(axis=3) == np.asarray([13600, 40800, 149])[:, None, None])
    result = {}
    for name, table in zip(("last_second", "seconds_1_to_4", "selected_events"), totals):
        result[name] = {}
        for label, counts in zip(labels, table):
            # 保留反向和待确认的原始分母，避免将未发布当成正确。
            rates = np.array([counts[0, 0]+counts[0, 2], counts[1, 2], counts[2, 0]]) / counts.sum(axis=1)
            result[name][label] = {"neg_wait_pos_at_zero_plus_minus": counts.tolist(),
                                  "false_correct_correct_pct": (rates*100).tolist()}
    exceeded = np.array([r["exceeded_ticks"] for r in raw["rows"]])
    peak = float(np.max([r["peak_V"] for r in raw["rows"]]))
    result["static_episode_rates"] = episodes
    result["input_range"] = {"max_abs_V": peak, "tested_ticks": len(exceeded)*raw["tested_ticks_per_row"],
                             "exceeded_ticks": exceeded.sum(axis=0).tolist(),
                             "exceeded_runs": (exceeded > 0).sum(axis=0).tolist(),
                             "max_gain_for_1Vpp_14bit_positive_rail": (.5 - 2**-14)/peak}
    return result


def audit_adc(research):
    # 14位是标称码宽。以满幅正弦和不相关噪声核对估算值，真实SINAD还需要失真与实测带宽。
    s = load(research/"pipeline_sizing_20261203/sizing_audit.json")["sys"]
    assert s["N1"] + s["N2"] - 1 == s["N"] == 14 and s["G1"] == 16 and s["VFS_pp"] == 1
    lsb = s["VFS_pp"]/2**s["N"]
    ktc = math.sqrt(2*1.380649e-23*300.15/s["Cs1"])
    np.testing.assert_allclose([lsb, ktc], [s["LSB"], s["vn_ktc1"]], rtol=.001)
    def bits(noise):
        return (20*math.log10(s["VFS_pp"]/math.sqrt(8)/noise)-1.76)/6.02
    models = {k: bits(s["vn_tot_"+k]) for k in ("GBFC", "CFIA")}
    for k, value in models.items():
        assert abs(value-s["ENOB_"+k+"_1V"]) < .001
    history = load(research/"mypipe_calibration_20261130/mypipe_residue_benchmark.json")
    assert "synthetic" in history["source"]
    first = {k: v["tdm"]["selected"]["firstDifferenceLsb"] for k, v in history.items() if k.startswith("trial")}
    return {"lsb_uV": lsb*1e6, "ktc_diff_uV": ktc*1e6, "noise_only_bits": models,
            "ktc_and_quant_only_bits": bits(math.hypot(ktc, lsb/math.sqrt(12))),
            "synthetic_first_sample_history_delta_own_LSB": first}


def audit_board(research):
    # R3归档仅作设计状态见证。R4对称性、测点与接口估算不能代替最终CAD、连接和带载验证。
    r3 = load(research/"pcb_r3_audit_20261203/r3_audit_summary.json")
    r4 = load(research/"pcb_dual_af1g_r4_blueprint_20261203/dual_af1g_r4_verification.json")
    boards = [r3[n] for n in ("analog_board", "digital_board")]
    assert all(b["signal_copper_tracks"] == 0 and b["stackup"]["copper_layer_count"] == 2 for b in boards)
    gap = r4["r3_tp_gap_reference"]
    assert gap["j50_signal_count"]-gap["covered_source_tps_A_count"] == gap["missing_source_tps_A_count"] == 27
    x = 2*math.pi*6800*600e-12
    assert abs(1/math.hypot(1, 1e5*x)-r4["piezo_6800hz_electrical"]["R2_100k_atten_at_6800Hz"]) < .001
    # 同向正负注入的两列共线。给定两组不同的复传递矩阵，它们在这个输入空间输出相同。
    common = np.array([[1., -1.], [1., -1.]])
    separate = np.array([[1., -1., 0., 0.], [0., 0., 1., -1.]])
    original = np.eye(2, dtype=complex)
    altered = original + np.array([[.02j, -.02j], [.01, -.01]])
    np.testing.assert_allclose(original@common, altered@common)
    measured = altered@separate
    np.testing.assert_allclose(measured@np.linalg.pinv(separate), altered, atol=1e-14)
    assert np.linalg.matrix_rank(common) == 1 and np.linalg.matrix_rank(separate) == 2
    return {"r3_board_mm": [b["stackup"]["total_thickness_mm"] for b in boards],
            "r3_missing_A_source_probes": gap["missing_source_tps_A_count"],
            "ideal_100k_600pF_magnitude": 1/math.hypot(1, x*1e5),
            "ideal_100k_600pF_phase_deg": -math.degrees(math.atan(x*1e5)),
            "max_injection_ratio_error_pct_if_1pct_each": 100*(1.01/.99-1),
            "common_and_separate_complex_ranks": [1, 2],
            "separate_condition": float(np.linalg.cond(separate)),
            "counterexample_separate_response_delta": float(abs(measured-original@separate).max())}


if __name__ == "__main__":
    folder = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=folder.parents[1])
    research = parser.parse_args().project/"research"
    output = {"adc": audit_adc(research), "board": audit_board(research), "readout": audit_readout(folder)}
    path = folder/"timing68_interfaces.json"
    path.write_text(json.dumps(output, indent=2, allow_nan=False)+"\n", encoding="utf-8", newline="\n")
    print(output["adc"], output["board"], output["readout"]["input_range"])
    for epoch in ("last_second", "selected_events"):
        for label, result in output["readout"][epoch].items():
            print(epoch, label, np.round(result["false_correct_correct_pct"], 3))
