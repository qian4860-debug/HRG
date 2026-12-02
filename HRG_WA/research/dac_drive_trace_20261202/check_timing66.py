"""独立核验第 66 号镜像角实验。复算只读取 MATLAB 的原始导出及原有标定。"""

import argparse
import gzip
import json
from pathlib import Path

import numpy as np


def load_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def read_frames(path):
    """按文件中的物理列名读取，保持二进制双精度及初始未就绪帧的 NaN。"""
    with gzip.open(path, "rt", encoding="utf-8-sig", newline="") as stream:
        header = stream.readline().strip().split(",")
        data = np.loadtxt(stream, delimiter=",", ndmin=2)
    assert len(header) == len(set(header)) == data.shape[1], path
    return dict(zip(header, data.T))


def near(actual, required, atol, subject):
    """同名节点须在绝对物理容差内闭合，拒绝 NaN 与实数误比。"""
    np.testing.assert_allclose(actual, required, rtol=0, atol=atol, equal_nan=True, err_msg=subject)


def quantize(volts, lsb, rails):
    # MATLAB 的 round 在正负半码处均远离零，先舍入再套用同一对实际电压轨。
    bins = np.asarray(volts, dtype=float) / lsb
    rounded = np.copysign(np.floor(np.abs(bins) + .5), bins)
    return np.clip(rounded * lsb, *rails)


def body_angle(phase, bryan_factor):
    # 机械/CV/ADC 导出四倍驻波角，以同一初始零点展开，得到各节点机体等效角。
    delta = np.diff(phase)
    wrapped_delta = np.arctan2(np.sin(delta), np.cos(delta))
    return np.r_[0., np.cumsum(-wrapped_delta / (4 * bryan_factor))]


def corrected_angle(phase, raw_angle, split_weights, dt):
    # 数字相位在 k 帧提供偏置估计，角度校正只能累计到 k-1，避免偷看后一帧。
    basis = np.column_stack((np.ones(len(phase)), np.cos(phase), np.sin(phase),
                             np.cos(2 * phase), np.sin(2 * phase)))
    bias_rad_s = basis @ split_weights
    return raw_angle - np.r_[0., np.cumsum(bias_rad_s[:-1]) * dt]


def window_rates(angle, hz):
    # 等间隔窗内的解析最小二乘斜率，首次可用的位置为窗长减一，单位 mrad/s。
    result = np.full((len(angle), 3), np.nan)
    for column, interval in enumerate((.08, .24, .48)):
        length = round(interval * hz)
        axis = np.arange(length, dtype=float) - (length - 1)/2
        weights = axis * (1000 * hz / np.dot(axis, axis))
        result[length - 1:, column] = np.correlate(angle, weights, mode="valid")
    return result


def decision(rates, d, z):
    # 原冻结门同时检查短窗一致性与该长窗的幅值阈值，返回有符号三态。
    output = np.zeros((len(rates), 2), dtype=np.int8)
    for i in range(2):
        long_rate = rates[:, i + 1]
        ready = np.isfinite(rates[:, 1]) & (np.abs(long_rate) > z[i])
        ready &= np.abs(rates[:, 0] - long_rate) <= d[i]
        output[ready, i] = np.sign(long_rate[ready]).astype(np.int8)
    return output


def replay_drive(raw, observed, table, steps, rails, phase, frame_ticks):
    """从两路命令 I/Q 合成整窗逐拍电压并量化。raw 结构为[帧,位宽,X/Y,I/Q]。"""
    n = len(phase)
    basis = np.column_stack((np.cos(phase), np.sin(phase)))
    near(2 * basis.T @ basis / n, np.eye(2), 1e-12, "驱动窗不是完整的正交载波周期")
    first, peak_error, half_steps = None, 0., 0
    event_ticks = {}
    upper = np.zeros((2, 2), dtype=int)
    lower = np.zeros_like(upper)
    # 按块合成完整物理拍，避免保存数千万个浮点样本。两档先各自取码，再在同一电压单位相减。
    for start in range(0, len(raw), 64):
        stop = min(start + 64, len(raw))
        cmds = raw[start:stop]
        waves = cmds[..., 0, None] * basis[:, 0] + cmds[..., 1, None] * basis[:, 1]
        volts = np.empty_like(waves)
        for version, lsb in enumerate(steps):
            arr = waves[:, version]
            half_steps += int(np.count_nonzero(np.abs(np.mod(arr / lsb, 1.) - .5) < 2e-11))
            lower[version] += (arr < rails[0]).sum(axis=(0, 2))
            upper[version] += (arr > rails[1]).sum(axis=(0, 2))
            volts[:, version] = quantize(arr, lsb, rails)
        projected = np.stack([np.sum(volts * basis[:, axis], axis=-1) * (2 / n)
                              for axis in range(2)], axis=-1)
        deviation = float(np.max(np.abs(projected - observed[start:stop])))
        peak_error = max(peak_error, deviation)
        # 第三条实际命令回放到 16 位网格，得到以 14 位轨道为基准的直接项与反馈项。
        common = quantize(waves[:, 0], steps[1], rails)
        terms = {"direct": common-volts[:, 0], "feedback": volts[:, 1]-common,
                 "total": volts[:, 1]-volts[:, 0]}
        for name, v in terms.items():
            projection = np.stack([np.sum(v * basis[:, k], axis=-1) * 2/n for k in range(2)], axis=-1)
            peak_error = max(peak_error, float(np.max(np.abs(projection-table[name+"_iq"][start:stop]))))
            near(np.sqrt((v*v).mean(axis=-1)), table[name+"_rms"][start:stop], 1e-12, name+" RMS")
        near((terms["direct"]*terms["feedback"]).mean(axis=-1), table["cross"][start:stop], 1e-17, "量化/反馈交叉项")
        for name, active in (("raw_command", np.abs(waves[:, 1]-waves[:, 0]) > 1e-12),
                             ("feedback_physical", terms["feedback"] != 0)):
            if name not in event_ticks:
                ix = np.argwhere(np.any(active, axis=1))
                if len(ix):
                    r, slot = map(int, ix[0]); event_ticks[name] = (start+r)*frame_ticks+slot
        for k, bit in enumerate((14, 16)):
            observed_rms = table[f"arm{bit}_rms"][start:stop]
            near(np.sqrt(((volts[:, k]-waves[:, k])**2).mean(axis=-1)), observed_rms, 1e-12, "量化误差 RMS")
        # 首差按帧和物理时隙找最先一拍，再定位变化的轴，不能把两种位宽的码字直接相减。
        if first is None:
            changed = np.any(volts[:, 0] != volts[:, 1], axis=1)
            indices = np.argwhere(changed)
            if len(indices):
                r, slot = map(int, indices[0])
                actual = volts[r, :, :, slot]
                nominal = waves[r, :, :, slot]
                axis = int(np.argmax(np.abs(actual[1] - actual[0])))
                view = slice(max(0, slot - 5), min(n, slot + 30))
                first = {"frame0": start + r, "slot0": slot, "tick0": (start+r)*frame_ticks+slot,
                         "command_V": nominal.tolist(), "applied_V": actual.tolist(),
                         "codes": (actual / np.array(steps)[:, None]).tolist(),
                         "plot_axis0": axis, "plot_slots": np.arange(n)[view].tolist(),
                         "plot_commands_V": waves[r, :, axis, view].tolist(),
                         "plot_volts_V": volts[r, :, axis, view].tolist()}
    assert first is not None and not np.any(lower+upper), "首个分歧缺失，或命令电压越轨"
    # 若将直接驱动电压反算到近似的半码舍入边界，需要单看该拍，避免据浮点重建伪造首差。
    assert peak_error < 1e-12, (peak_error, half_steps)
    return first, event_ticks, peak_error, half_steps


def cols(frame, prefix, roles):
    return np.column_stack([frame[prefix+k] for k in roles])


def iq(frame, prefix):
    # 次序与物理轴保持一致，末维依次为余弦/正弦，便于恢复载波电压。
    return cols(frame, prefix, ("xc", "xs", "yc", "ys")).reshape(-1, 2, 2)


def check_pair(folder, trace, pair):
    """逐帧核对时间轴、三角观测、两个风险预算、每拍电压重放与首次差异。"""
    g = read_frames(folder / pair["csv"])
    fs = trace["clock_Hz"]
    frame_ticks, n = trace["frame_ticks"], trace["drive_ticks"]
    hz = fs/frame_ticks
    frames = np.arange(6800)
    publish_offset = trace["valid_end_tick0_exclusive"] + trace["adc_latency_ticks"]
    near(g["frame0"], frames, 0, "零基帧号")
    near(g["drive_tick0"], frames*frame_ticks, 0, "驱动帧")
    near(g["publish_tick0"], frames*frame_ticks+publish_offset, 0, "检测结果发布时间")
    near(g["drive_t_s"], g["drive_tick0"]/fs, 1e-14, "驱动时间")
    near(g["publish_t_s"], g["publish_tick0"]/fs, 1e-14, "发布时间")
    assert trace["tail_frame0"] == [5100, 6800]
    assert not any(pair["clip_ticks"]) and min(pair["min_adc_margin_V"]) > 0
    steps = trace["dac_steps_V"]; rails = trace["rails_V"][2:]; axis = ("x", "y")
    table, raw, delivered, scores = {}, [], [], []
    phase0 = np.arctan2(*trace["carrier_first_cos_sin"][::-1])
    phase = phase0 + 2*np.pi*np.arange(n)/n
    for k, bit in enumerate((14, 16)):
        p = f"b{bit}_"
        sample = cols(g, p+"sample_raw_V_", axis)
        code = cols(g, p+"sample_code_", axis)
        u = cols(g, p+"sample_delivered_V_", axis)
        near(code, np.rint(code), 0, "整数 DAC 码")
        near(u, code*steps[k], 0, "逐帧首拍码值/LSB")
        near(u, quantize(sample, steps[k], rails), 0, "逐帧实际 DAC 电压")
        near(cols(g, p+"sample_err_V_", axis), u-sample, 1e-15, "逐帧首拍误差")
        raw.append(iq(g, p+"raw_iq_V_")); delivered.append(iq(g, p+"delivered_iq_V_"))
        near(iq(g, p+"err_iq_V_"), delivered[-1]-raw[-1], 1e-13, "载波误差分量")
        table[f"arm{bit}_rms"] = cols(g, p+"rms_err_V_", axis)
        near(g[p+"valid"], 1, 0, "四秒全程帧有效")
        digi = g[p+"digital_az4_rad"]
        body = body_angle(digi, trace["B"])
        angle = corrected_angle(digi, body, np.array(trace["split_calibration"])[:, 1], 1/hz)
        near(g[p+"raw_body_rad"], body, 2e-12, "数字角的独立解缠")
        near(g[p+"corrected_body_rad"], angle, 2e-12, "50 mHz 标定的因果积分")
        rates = window_rates(angle, hz)
        near(rates, cols(g, p, ("r80", "r240", "r480")), 1e-9, "80/240/480 ms 最小二乘")
        result = np.column_stack([decision(rates, trace["D"], z) for z in np.asarray(trace["Z"]).T])
        near(result, cols(g, p, ("d240_5", "d480_5", "d240_2p5", "d480_2p5")), 0, "冻结门限")
        final = result[5100:]; expected = pair["tail"][k]
        assert expected["bits"] == bit
        near((final > 0).sum(axis=0), expected["positive"], 0, "正方向发布")
        near((final < 0).sum(axis=0), expected["negative"], 0, "负方向发布")
        near(rates[5100:].mean(axis=0), expected["mean_rates_mrad_s"], 1e-10, "末秒均值")
        scores.append({"bits": bit, "late_rate_mrad_s": rates[5100:].mean(axis=0).tolist(),
                       "late_positive480": int(np.sum(final[:, 1] > 0)), "late_negative480": int(np.sum(final[:, 1] < 0)),
                       "late_pending480": int(np.sum(final[:, 1] == 0))})
    for name in ("direct", "feedback", "total"):
        table[name+"_iq"] = iq(g, name+"_iq_V_")
        table[name+"_rms"] = cols(g, name+"_rms_V_", axis)
    table["cross"] = cols(g, "cross_mean_V2_", axis)
    # RMS 不能相加，直接项与反馈项的交叉乘积必须同时保留。
    near(table["total_rms"]**2, table["direct_rms"]**2+table["feedback_rms"]**2+2*table["cross"], 1e-17, "能量分解")
    near(table["total_iq"], table["direct_iq"]+table["feedback_iq"], 1e-14, "I/Q 分解")
    e, ticks, projection_max, half = replay_drive(np.stack(raw, axis=1), np.stack(delivered, axis=1),
                                                  table, steps, rails, phase, frame_ticks)
    first = pair["first"]; event = first["drive_physical"]
    assert e["tick0"] == event["tick0"] and e["frame0"] == event["frame0"] and e["slot0"] == event["slot0"]
    assert event["equal_prior_drive_samples"] == e["frame0"]*n+e["slot0"]
    assert event["max_earlier_voltage_delta_V"] == 0
    for k, bit in enumerate((14, 16)):
        near(e["command_V"][k], event[f"raw{bit}_V"], 1e-13, "独立重放的首次命令")
        near(e["applied_V"][k], event[f"delivered{bit}_V"], 0, "独立重放的首次实际电压")
        near(e["codes"][k], event[f"code{bit}"], 0, "独立重放的首次实际码值")
        prefix = np.atleast_2d(event[f"prefix_raw{bit}_V"])
        near(quantize(prefix, steps[k], rails), np.atleast_2d(event[f"prefix_code{bit}"])*steps[k], 0, "首差前缀")
    assert first["raw_command"]["tick0"] == ticks["raw_command"]
    assert first["feedback_physical"]["tick0"] == ticks["feedback_physical"]
    for channel in ("adc_input", "adc_code"):
        ae = first[channel]; j = ae["frame0"]; slot = ae["slot0"]
        assert trace["valid_start_tick0"] <= slot < trace["valid_end_tick0_exclusive"]
        assert ae["tick0"] == j*frame_ticks + slot
        near(ae["aperture_t_s"], (ae["tick0"]+np.array([0., .5]))/fs, 1e-14, "孔径时戳")
        for k, bit in enumerate((14, 16)):
            near(quantize(ae[f"raw{bit}_V"], trace["adc_step_V"], trace["rails_V"][:2]),
                 np.array(ae[f"code{bit}"])*trace["adc_step_V"], 0, "ADC 事件码")
        values = "raw{}_V" if channel == "adc_input" else "code{}"
        diff = np.abs(np.subtract(ae[values.format(16)], ae[values.format(14)]))
        first_axis = int(np.flatnonzero(diff > (1e-12 if channel=="adc_input" else 0))[0])
        assert ae["first_axis"] == first_axis + 1
        near(ae["first_aperture_t_s"], ae["aperture_t_s"][first_axis], 1e-14, "首次 ADC 差异的孔径时刻")
    for ch in ("mech", "cv", "digital"):
        d = g[f"b16_{ch}_az4_rad"] - g[f"b14_{ch}_az4_rad"]
        delta = np.arctan2(np.sin(d), np.cos(d))
        f = int(np.flatnonzero(abs(delta)>trace["angle_difference_rad_threshold"])[0])
        assert first[ch]["tick0"] == g["publish_tick0"][f] and first[ch]["frame0"] == f
        near(delta[f], first[ch]["wrapped_delta_rad"], 1e-15, "首个可分辨角度观测")
    # 作图只取非重叠的 50 帧段，展示实际两轴平均的 RMS，门判统计仍使用所有有效原始帧。
    display_rms = {name: np.sqrt(np.mean(table[name+"_rms"].reshape(-1, 50, 2)**2, axis=(1, 2))).tolist()
                   for name in ("direct", "feedback", "total")}
    return {"csv":pair["csv"], "beta_deg":pair["beta_deg"], "speed_mrad_s":pair["speed_mrad_s"],
            "max_projection_error_V":projection_max, "near_half_code_samples":half,
            "first_drive":e, "first_ticks":{name: ev["tick0"] for name, ev in first.items()},
            "rms_display_V":display_rms, "tail_scores":scores}


def main():
    local = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--folder", type=Path, default=local)
    parser.add_argument("--project", type=Path, default=local.parents[1])
    parser.add_argument("--matlab-only", action="store_true", help="仅校验 MATLAB 轨迹，不作为原生模型通过的回执")
    args = parser.parse_args()
    trace = load_json(args.folder/"timing66_trace.json")
    archives = args.project/"research"
    prior = load_json(archives/"zero_angle_attribution_20261201"/"timing65_protocol.json")
    old_cal = load_json(archives/"matched_direction_windows_20261130"/"timing62_calibration.json")
    old_split = load_json(archives/"three_angle_observation_20261115"/"split_bias_verification.json")
    near(trace["split_calibration"], next(x["calibration_rad_s"] for x in old_split["modes"] if x["mode"]=="tdm_shared"), 1e-16, "历史频差校准")
    for key in ("D", "Z"):
        near(trace[key], old_cal[key], 0, "已冻结的原始方向门")
    assert trace["angles_deg"] == [32.578125, 57.421875] and sum(trace["angles_deg"]) == 90
    assert set(trace["angles_deg"]).isdisjoint(prior["angles_deg"]+prior["holdout_angles_deg"])
    assert not any(seed == trace["seeds"] for seed in prior["holdout_seeds"]+prior["paired_seeds"])
    assert trace["seeds"] == [90172651,92815657,94923709] and trace["speeds_mrad_s"] == [0,.01,-.01]
    assert trace["adc_bits"] == 16 and trace["dac_bits"] == [14,16] and trace["split_Hz"] == .05
    near([trace["clock_Hz"],trace["frame_ticks"],trace["drive_ticks"]], [5440000,3200,800], 0, "模型时序")
    near(trace["dac_steps_V"], [1/16384,1/65536], 0, "相同满量程下的步长")
    assert trace["noise_V"]==80e-6 and trace["dither_LSB"]==.5 and trace["adc_step_V"] == 2/65536
    pairs = trace["pairs"]
    design = {(p["beta_deg"],p["speed_mrad_s"]) for p in pairs}
    assert len(pairs)==len(design)==6 and design=={(a,s) for a in trace["angles_deg"] for s in trace["speeds_mrad_s"]}
    case_scores = []
    for pair in pairs:
        result = check_pair(args.folder, trace, pair)
        print(f"{pair['csv']}: first {result['first_drive']['tick0']}, max {result['max_projection_error_V']:.2e} V", flush=True)
        case_scores.append(result)
    score = {"revision":66, "units":{"rates":"mrad/s", "voltage":"V"}, "frames_per_case":6800,
             "tail_frames":1700,"frame_rate_hz":1700,"clock_hz":trace["clock_Hz"],
             "drive_samples_per_arm":len(pairs)*6800*800,"pairs":case_scores}
    # 原生回执通过单独的逐拍检查器复算，不能把原生文件存在本身视作通过。
    if not args.matlab_only:
        import subprocess
        import sys
        subprocess.run([sys.executable, "-B", str(Path(__file__).with_name("check_timing66_native.py")),
                        "--folder", str(args.folder)], check=True)
    # 记分板仅存本检查器的模型量值。原生对照回执由独立检查器存放，以免误归因。
    target = args.folder/"timing66_audit.json"
    temp = target.with_suffix(".json.tmp")
    temp.write_text(json.dumps(score,ensure_ascii=False,allow_nan=False,indent=1)+"\n",encoding="utf-8")
    temp.replace(target)
    print("Independent replay and gates verified", flush=True)


if __name__ == "__main__":
    main()
