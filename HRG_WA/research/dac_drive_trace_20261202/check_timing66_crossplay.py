"""从逐帧机械四倍角独立复算闭环端点，再比较相同命令历史下改变 DAC 步长的效果。"""
import csv
import gzip
import json
from pathlib import Path

import numpy as np


def endpoint(csv_path, bits, frame_rate, bryan_factor):
    # 单个窗口作中心化最小二乘，末一秒的窗允许使用此前 479 ms 的历史。
    with gzip.open(csv_path, "rt", encoding="utf-8", newline="") as stream:
        column = f"b{bits}_mech_az4_rad"
        phase = np.array([float(row[column]) for row in csv.DictReader(stream)])
    assert len(phase) == 4 * frame_rate
    angle = -np.unwrap(phase - phase[0]) / (4 * bryan_factor)
    n = round(.48 * frame_rate)
    times = (np.arange(n) - (n - 1) / 2) / frame_rate
    windows = np.lib.stride_tricks.sliding_window_view(angle, n)[-frame_rate:]
    rate = 1000 * np.dot(windows - windows.mean(axis=1, keepdims=True), times) / (times @ times)
    return rate.mean(), 1000 * angle[-1]


def main():
    folder = Path(__file__).resolve().parent
    evidence = json.loads((folder / "timing66_trace.json").read_text(encoding="utf-8"))
    results = []
    for pair in evidence["pairs"]:
        if pair["speed_mrad_s"] != 0:
            assert not pair["crossplay"]
            continue
        arm = pair["crossplay"]
        assert [row["command_source_bits"] for row in arm] == [14, 16]
        matrix = np.array([row["last_second_mean_mechanical_480_mrad_s"] for row in arm])
        reference = []
        for i, (row, bits) in enumerate(zip(arm, [14, 16])):
            rate, angle = endpoint(folder / pair["csv"], bits, evidence["settings"]["frame_rate_Hz"], evidence["B"])
            assert row["replay_dac_bits"] == [14, 16]
            assert np.allclose(row["steps_V"], evidence["dac_steps_V"], rtol=0, atol=1e-16)
            assert row["matched_max_mechanical_phase_error_rad"] < 1e-11
            assert abs(rate - matrix[i, i]) < 1e-9
            assert abs(angle - row["final_relative_mechanical_body_angle_mrad"][i]) < 1e-9
            reference.append(float(rate))
        # 对角差有两条路径。对两条路径等权平均，保留交互项以说明分配约定。
        step_effect = matrix[:, 1] - matrix[:, 0]
        history_effect = matrix[1, :] - matrix[0, :]
        diagonal = matrix[1, 1] - matrix[0, 0]
        assert abs(step_effect[0] + history_effect[1] - diagonal) < 1e-12
        assert abs(step_effect[1] + history_effect[0] - diagonal) < 1e-12
        results.append({
            "beta_deg": pair["beta_deg"],
            "rows_command14_16_cols_quantizer14_16_mrad_s": matrix.tolist(),
            "independent_closed_loop_diagonal_mrad_s": reference,
            "quantizer_delta_at_fixed_command_history_mrad_s": step_effect.tolist(),
            "command_history_delta_at_fixed_quantizer_mrad_s": history_effect.tolist(),
            "diagonal_delta_mrad_s": float(diagonal),
            "symmetric_quantizer_contribution_mrad_s": float(step_effect.mean()),
            "symmetric_command_history_contribution_mrad_s": float(history_effect.mean()),
            "interaction_mrad_s": float(step_effect[1] - step_effect[0]),
        })
    assert len(results) == 2
    raw = json.dumps(results, ensure_ascii=False, allow_nan=False, indent=2) + "\n"
    (folder / "timing66_crossplay_score.json").write_text(raw, encoding="utf-8", newline="\n")
    print(raw)


if __name__ == "__main__":
    main()
