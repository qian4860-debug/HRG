"""独立复核第五十五步的 MATLAB 扫描、逐拍基准和原生 Simulink 收据。"""
import argparse
import itertools
import json
import math
from pathlib import Path


BITS = (12, 16)
ANGLES = (28.125, 5.625)
ARMS = ("clean", "noise", "dither", "both")
RATES = (-1, -.3, 0, .3, 1)
WINDOWS = [[.02, .06], [.16, .24]]
ABS_LIMIT = .25
GAIN_LIMIT = .05


def require(condition, message):
    if not condition:
        raise ValueError(message)


def close(x, y, tol=1e-10):
    return math.isclose(x, y, abs_tol=tol, rel_tol=0)


def load(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def indexed(rows, columns):
    """拒绝重复试次，防止字典覆盖掩盖缺项。"""
    result = {}
    for row in rows:
        key = tuple(row[c] for c in columns)
        require(key not in result, f"重复记录 {key}")
        result[key] = row
    return result


def pair_score(pos, neg, amp):
    gain = (pos - neg) / (2 * amp)
    sign = neg < 0 < pos
    absolute = abs(pos - amp) <= ABS_LIMIT and abs(neg + amp) <= ABS_LIMIT
    return gain, sign, absolute, sign and absolute and abs(gain - 1) <= GAIN_LIMIT


def available(row):
    return (row["valid_frames"] == row["frames"] and row["adc_clip_ticks"] == 0
            and row["dac_clip_ticks"] == 0)


def sweep_check(data):
    # 角度、位数、注入方式、种子与真值均参与主键。零速不做符号验收。
    rows = indexed(data["rows"], ("bits", "beta_deg", "arm", "rep", "truth_mrad_s"))
    expected = {(b, a, m, r, v) for b, a, m in itertools.product(BITS, ANGLES, ARMS)
                for r in ((0,) if m == "clean" else (1, 2, 3)) for v in RATES}
    require(set(rows) == expected, "扫描配置缺失或超出计划")
    require(data["windows_s"] == WINDOWS and data["duration_s"] == .24
            and data["sample_rate_Hz"] == 5440000, "采样率、时长或验收窗异常")
    require(data["noise_input_rms_V"] == 1e-5 and data["dither_rms_LSB"] == .5
            and data["baseline_trajectories_matched"] == 15
            and 0 <= data["max_baseline_delta_mrad_s"] < 1e-6, "基线或注入配置异常")
    groups = []
    for b, a, arm in itertools.product(BITS, ANGLES, ARMS):
        reps = (0,) if arm == "clean" else (1, 2, 3)
        cases = [rows[b, a, arm, rep, v] for rep in reps for v in RATES]
        for row in cases:
            gain = 10 if b == 12 else 8
            noise = gain * 1e-5 if arm in ("noise", "both") else 0
            dither = .5 if arm in ("dither", "both") else 0
            require(row["gain"] == gain and close(row["adc_pin_noise_rms_V"], noise)
                    and row["dither_rms_LSB"] == dither, f"注入配置异常 {row}")
            require(row["frames"] == 408 and 0 <= row["valid_frames"] <= 408
                    and min(row["adc_clip_ticks"], row["dac_clip_ticks"]) >= 0,
                    "帧数或削顶计数无效")
            # 双极性有符号码的正端少一个 LSB；峰值的极性决定总和落在哪一端。
            total = row["peak_V"] + row["min_margin_V"]
            require(row["peak_V"] >= 0 and 1 - 2 / 2**b - 1e-10 <= total <= 1 + 1e-10,
                    "量程余量与峰值不闭合")
            rates, errors = row["corrected_rate_mrad_s"], row["corrected_error_mrad_s"]
            require(len(rates) == len(errors) == 2, "验收窗数不符")
            if available(row):
                require(all(v is not None and e is not None and close(v-row["truth_mrad_s"], e)
                            for v, e in zip(rates, errors)), "有效轨迹的速率与误差不一致")
            else:
                require(all(v is None for v in [*rates, *errors]), "拒发轨迹仍带有速率")
        for w in range(len(WINDOWS)):
            scored = [r for r in cases if available(r)]
            pairs = []
            for amp in (.3, 1):
                values = []
                for rep in reps:
                    pos, neg = (rows[b, a, arm, rep, v] for v in (amp, -amp))
                    if available(pos) and available(neg):
                        values.append(pair_score(pos["corrected_rate_mrad_s"][w],
                                                 neg["corrected_rate_mrad_s"][w], amp))
                gains = [v[0] for v in values]
                pairs.append(dict(amplitude_mrad_s=amp, planned=len(reps), scored=len(values),
                                  directions_pass=sum(v[1] for v in values),
                                  both_absolute_pass=sum(v[2] for v in values),
                                  pair_pass=sum(v[3] for v in values),
                                  gain_min=min(gains, default=None), gain_max=max(gains, default=None)))
            zero = [r for r in scored if r["truth_mrad_s"] == 0]
            groups.append(dict(bits=b, gain=cases[0]["gain"], beta_deg=a, arm=arm, window=w,
                               planned=len(cases), scored=len(scored),
                               absolute_pass=sum(abs(r["corrected_error_mrad_s"][w]) <= ABS_LIMIT for r in scored),
                               zero_planned=len(reps),
                               zero_pass=sum(abs(r["corrected_rate_mrad_s"][w]) <= ABS_LIMIT for r in zero),
                               shared_seed_pairs=pairs))
    return rows, groups


def native_check(data, rows):
    # 短记录按所有物理拍比较，长记录按每 64 拍比较码流，所有长记录帧均对拍。
    runs = indexed(data["runs"], ("bits", "arm", "truth_mrad_s", "seconds"))
    expected = {(b, arm, .3, .006) for b, arm in itertools.product(BITS, ARMS)}
    expected |= {(b, "both", v, .24) for b, v in itertools.product(BITS, (-.3, .3))}
    require(set(runs) == expected and data["score_windows_s"] == WINDOWS, "原生覆盖或验收窗不符")
    max_rate_delta = 0.0
    for (b, arm, v, seconds), row in runs.items():
        short = seconds == .006
        layout = (row["trace_decimation"], row["compared_trace_rows"], row["compared_frames"])
        require(layout == ((1, 32641, 10) if short else (64, 20401, 408)), "原生对拍覆盖不符")
        require(row["adc_dac_code_mismatches"] == 0 and row["events_match"] is True, "原生码流/事件失配")
        for field in ("max_azimuth_delta_rad", "body_max_delta_rad"):
            require(0 <= row[field] < 1e-7, f"原生角度失配 {field}")
        native, matlab = row["native_rates_mrad_s"], row["matlab_rates_mrad_s"]
        if short:
            require(native == matlab == [None, None], "短记录超出斜率窗")
        else:
            sweep = rows[b, 28.125, arm, 1, v]["corrected_rate_mrad_s"]
            require(len(native) == len(matlab) == len(sweep) == 2, "长记录验收窗缺失")
            for n, m, s in zip(native, matlab, sweep):
                require(close(n, m, 1e-7) and close(m, s, 1e-7), "原生/逐拍/扫描速率失配")
                max_rate_delta = max(max_rate_delta, abs(n-m), abs(m-s), abs(n-s))
    pairs = indexed(data["pairs"], ("bits",))
    require(set(pairs) == {(12,), (16,)}, "原生成对覆盖不符")
    verified = []
    for b in BITS:
        pair = pairs[b,]
        require(pair["amplitude_mrad_s"] == .3 and all(len(pair[f]) == 2 for f in
                ("native_gain", "directions_ok", "pair_pass")), "原生成对试验配置不符")
        for w in range(2):
            p, n = (runs[b, "both", v, .24]["native_rates_mrad_s"][w] for v in (.3, -.3))
            gain, sign, absolute, passed = pair_score(p, n, .3)
            require(close(gain, pair["native_gain"][w]) and sign == pair["directions_ok"][w]
                    and passed == pair["pair_pass"][w], "原生成对验收重算不符")
            verified.append(dict(bits=b, window=w, corrected_positive_mrad_s=p,
                                 corrected_negative_mrad_s=n, gain=gain, directions_ok=sign,
                                 both_absolute_pass=absolute, pair_pass=passed))
    return dict(short_runs=8, long_runs=4, raw_codes_compared_at_logged_times_only=True,
                adc_dac_code_mismatches=sum(r["adc_dac_code_mismatches"] for r in runs.values()),
                max_azimuth_delta_rad=max(r["max_azimuth_delta_rad"] for r in runs.values()),
                max_body_delta_rad=max(r["body_max_delta_rad"] for r in runs.values()),
                max_rate_delta_mrad_s=max_rate_delta, native_shared_seed_pairs=verified)


def kernel_check(data):
    # 每种位数选择一条 240 ms 的注入记录，将两个通道的所有有效码逐一核对。
    parity = indexed(data["parity"], ("adc_bits",))
    require(set(parity) == {(12,), (16,)}, "内核对拍位数不符")
    for row in parity.values():
        require(row["frames"] == 408 and row["adc_channel_samples"] == row["dac_channel_samples"] == 652800,
                "内核对拍样本数不符")
        require(row["adc_mismatches"] == row["dac_mismatches"] == 0, "内核 ADC 或 DAC 码流失配")
        errors = row["max_candidate_column_differences"]
        require(len(errors) == 10 and all(0 <= x < 1e-7 for x in errors) and
                0 <= row["injected_voltage_check_V"] < 1e-14 and 0 <= row["max_peak_delta_V"] < 1e-7,
                "内核电压或候选量差异超界")
    return data["parity"]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    root = Path(__file__).resolve().parent
    cli.add_argument("--folder", type=Path, default=root)
    cli.add_argument("--native", type=Path, help="原生对拍 JSON，默认位于 --folder")
    args = cli.parse_args()
    data = load(args.folder / "adc_noise_dither.json")
    rows, groups = sweep_check(data)
    native = native_check(load(args.native or args.folder / "native_converter_verification.json"), rows)
    kernel = kernel_check(load(args.folder / "kernel_validation.json"))
    result = dict(scope="Synthetic; arithmetic and coverage checks. Performance failures are retained.",
                  windows_s=WINDOWS, abs_limit_mrad_s=ABS_LIMIT, pair_gain_tolerance=GAIN_LIMIT,
                  trajectories=len(rows), scored_trajectories=sum(available(r) for r in rows.values()),
                  minimum_margin_V=min(r["min_margin_V"] for r in rows.values()), groups=groups,
                  native=native, kernel=kernel)
    target = args.folder / "adc_scoreboard.json"
    target.write_text(json.dumps(result, indent=2, allow_nan=False) + "\n", encoding="utf-8", newline="\n")
    print(f"{target}: {len(rows)} trajectories, {len(groups)} group windows, 12 native runs")


if __name__ == "__main__":
    main()
