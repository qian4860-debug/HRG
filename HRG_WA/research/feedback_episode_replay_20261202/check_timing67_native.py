"""对齐原生支路的实际驱动帧，与原生历史轨迹及快速模型作独立核对。"""
import argparse
import csv
import gzip
import json
from pathlib import Path
import sys

import numpy as np


def compare(folder, project):
    """原生检测帧产生后一帧的驱动。四分量以实际施加的驱动帧为索引。"""
    prior = project / "research/dac_drive_trace_20261202"
    sys.path.insert(0, str(prior))
    from check_timing66 import body_angle, corrected_angle, decision, window_rates

    path = folder / "timing67_native.json"
    n = json.loads(path.read_text(encoding="utf-8"))
    base = json.loads((prior / "timing66_native.json").read_text(encoding="utf-8"))
    raw66 = json.loads((prior / "timing66_trace.json").read_text(encoding="utf-8"))
    current = json.loads((folder / "timing67_replay.json").read_text(encoding="utf-8"))
    row, = (r for r in current["cases"] if r["beta_deg"] == n["beta_deg"] and r["truth_mrad_s"] == 0)
    native66, = (r for r in base["rows"] if r["dac_bits"] == 16 and r["beta_deg"] == n["beta_deg"])
    assert n["seeds"] == row["seeds"] == base["seeds"] and n["dac_bits"] == 16 and n["total_frames"] == 6800
    assert n["command_order"] == ["Xcos", "Ycos", "Xsin", "Ysin"] and not any(n["clip_ticks"])
    idx = np.arange(row["start_frame0"], row["stop_frame0"])
    np.testing.assert_array_equal(idx, n["drive_frame0"])
    event = idx >= row["episode_frame0"]
    assert np.count_nonzero(event) == 99 and idx.size == 915
    # 每帧控制支路和原生总命令为同一时刻的两个不同求和次序，允许浮点舍入尾差。
    amp = np.array(n["amplitude_with_feedforward_V"])
    quad = np.array(n["quadrature_V"])
    total = np.array(n["total_command_V"])
    np.testing.assert_allclose(amp + quad, total, rtol=0, atol=1e-12)
    t = np.array(n["observation_t_s"])
    src = np.array(n["command_capture_t_s"])
    np.testing.assert_allclose((t-src)/n["ts_s"], base["frame_ticks"]+n["publish_minus_capture_ticks"], atol=1e-7, rtol=0)
    # 从第66号四秒原生数字角独立重建方向。先使用全部历史，避免在事件边缘重置滤波。
    phase = np.array(native66["az4_rad"])
    np.testing.assert_allclose(n["az4_rad"], phase[idx], rtol=0, atol=2e-14)
    digit = phase[:, 2]
    angle = corrected_angle(digit, body_angle(digit, base["B"]), np.asarray(raw66["split_calibration"])[:, 1], 1/1700)
    rates = window_rates(angle, 1700)
    state = decision(rates, raw66["D"], np.asarray(raw66["Z"])[:, 0])[:, 1]
    np.testing.assert_allclose(rates[idx, 2], n["rate480_mrad_s"], rtol=0, atol=1e-8)
    np.testing.assert_array_equal(state[idx], n["direction480"])
    assert np.count_nonzero(state[5100:]) == n["late_false480"] == native66["late_false480"]
    # 检查对应的快速闭环支路和总命令，输出实测差值，不强制两个独立闭环逐帧相同。
    with gzip.open(folder / row["csv"], "rt", encoding="utf-8", newline="") as stream:
        records = [r for r in csv.DictReader(stream) if int(r["frame0"]) >= idx[0]]
    np.testing.assert_array_equal([int(r["frame0"]) for r in records], idx)
    signed = np.array([int(r["a16q16_d480"]) for r in records])
    compare_arms = {}
    for name, cols, reference in (("amplitude", "a", amp), ("quadrature", "q", quad), ("total", "total", total)):
        fast = np.array([[float(r[f"src16_{cols}_{v}"]) for v in ("xc", "yc", "xs", "ys")] for r in records])
        delta = reference - fast
        compare_arms[name] = {
            "native_peak_abs_V": float(np.max(np.abs(reference))),
            "fast_peak_abs_V": float(np.max(np.abs(fast))),
            "native_minus_fast_rms_V": float(np.sqrt(np.mean(delta**2))),
            "native_minus_fast_max_abs_V": float(np.max(np.abs(delta))),
        }
    return {
        "beta_deg": n["beta_deg"], "physical_split_Hz": base["physical_split_Hz"],
        "test_truth_mrad_s": 0, "lookback_and_episode_frames": len(idx),
        "native_capture_tick0": n["diagnostic"]["capture_tick0"],
        "branch_closure_all_frames_V": n["diagnostic"]["closure_V"],
        "held_delay_all_frames_V": n["diagnostic"]["held_delay_error_V"],
        "prefix_drive_ticks": n["diagnostic"]["drive_ticks"],
        "prefix_quantized_drive_error_V": n["diagnostic"]["quantized_drive_error_V"],
        "native_rate_vs_existing_recomputed_max_mrad_s": float(np.max(np.abs(rates[idx, 2]-n["rate480_mrad_s"]))),
        "drive_lookback_window": [int(idx[0]), int(idx[-1])+1],
        "episode_native_counts_neg_wait_pos": np.bincount(state[idx][event]+1, minlength=3).tolist(),
        "episode_fast_counts_neg_wait_pos": np.bincount(signed[event]+1, minlength=3).tolist(),
        "episode_native_fast_state_disagreements": int(np.count_nonzero(state[idx][event] != signed[event])),
        "branch_voltages": compare_arms,
    }


if __name__ == "__main__":
    folder = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=folder.parents[1])
    args = parser.parse_args()
    output = json.dumps(compare(folder, args.project), indent=2, allow_nan=False) + "\n"
    temp = folder / "timing67_native_score.json.tmp"
    temp.write_text(output, encoding="utf-8", newline="\n")
    temp.replace(folder / "timing67_native_score.json")
    print(output)
