"""从24条留出轨迹重算分窗增益、方向、绝对误差与零速结果，核对MATLAB回执。"""
import argparse
import json
import math
from pathlib import Path
from itertools import product


def verify(data):
    """保持失效轨迹在计划分母；分别输出正负成对和零速的通过数。"""
    bits_set, reps, offsets, rates = (12, 16), (1, 2), ((0, 0), (0, 4)), (-.3, 0, .3)
    seeds = [[32749, 1804289383, 846930887], [65539, 1681692777, 1714636915]]
    assert data["seeds_noiseX_ditherX_ditherY"] == seeds
    assert data["beta_deg"] == 28.125 and data["duration_s"] == .24
    assert data["windows_s"] == [[.02, .06], [.16, .24]]
    assert math.isclose(data["sample_rate_Hz"], 5440000)
    cases = data["rows"]
    idx = {(r["bits"], r["rep"], tuple(r["offset_eighths"]), r["truth_mrad_s"]): r for r in cases}
    groups = {(p["bits"], p["rep"], tuple(p["offset_eighths"])): p for p in data["pairs"]}
    assert len(idx) == len(cases) == 24 and set(idx) == set(product(bits_set, reps, offsets, rates))
    assert len(groups) == len(data["pairs"]) == 8 and set(groups) == set(product(bits_set, reps, offsets))
    for (bits, rep, offset, truth), r in idx.items():
        assert 0 <= r["valid_frames"] <= r["frames"] == 408
        assert math.isclose(r["adc_pin_noise_rms_V"], (10 if bits == 12 else 8) * 1e-5)
        assert math.isclose(r["dither_rms_V"], .5 * 2 / 2**bits)
        assert math.isclose(r["offset_ns"][1], offset[1] * 1e9 / (8 * data["sample_rate_Hz"]))
        valid = (r["frames"] == r["valid_frames"] and r["adc_clip_ticks"] == 0 and r["dac_clip_ticks"] == 0)
        for w, value in enumerate(r["rate_mrad_s"]):
            assert (value is not None) == valid
            error = r["error_mrad_s"][w]
            if valid:
                assert math.isfinite(value) and math.isclose(value - truth, error, abs_tol=1e-12)
            else:
                assert error is None
            assert r["absolute_pass"][w] == (valid and abs(error) <= .25)
    summaries = []
    for bits, offset, w in product(bits_set, offsets, range(2)):
        pair_ok = zero_ok = direction_ok = 0
        gains = []
        for rep in reps:
            row = groups[bits, rep, offset]
            n, z, p = (idx[bits, rep, offset, truth] for truth in rates)
            negative, positive = n["rate_mrad_s"][w], p["rate_mrad_s"][w]
            usable = negative is not None and positive is not None
            if usable:
                gain = (positive - negative) / .6
                gains.append(gain)
                assert math.isclose(row["gain"][w], gain, abs_tol=1e-12)
            else:
                assert row["gain"][w] is None
            directions = usable and negative < 0 < positive
            absolute = p["absolute_pass"][w] and n["absolute_pass"][w]
            pair = directions and absolute and abs(gain - 1) <= .05
            zero = z["absolute_pass"][w]
            assert (directions, absolute, pair, zero, pair and zero) == tuple(
                row[k][w] for k in ("directions", "absolute_pass", "pair_pass", "zero_speed_pass", "all_three_pass")
            )
            pair_ok += pair
            zero_ok += zero
            direction_ok += directions
        summaries.append(dict(bits=bits, offset_eighths=offset, window=w, denominator=len(reps),
                              pair_pass=pair_ok, zero_pass=zero_ok, direction_pass=direction_ok, gains=gains))
    return summaries


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("receipt", type=Path, nargs="?",
                        default=Path(__file__).with_name("aperture_joint_holdout.json"))
    args = parser.parse_args()
    for group in verify(json.loads(args.receipt.read_text(encoding="utf-8"))):
        print(json.dumps(group))
