"""第66号原生Simulink和MATLAB帧核配对审计。只写核对结果，不生成原生采样。"""

import argparse
import json
from pathlib import Path

import numpy as np

from check_timing66 import (body_angle, cols, corrected_angle, decision, iq,
                            load_json, near, quantize, read_frames, window_rates)


def first_tick(mask, ticks):
    """按物理时钟找到两路中任一路发生变化的首拍。"""
    found = np.flatnonzero(np.any(mask, axis=1))
    assert len(found), "驱动记录中未出现预期事件"
    return int(ticks[found[0]]), int(found[0])


def wrapped(a, b):
    """四倍驻波角跨 ±π 时以主值相减。"""
    d = np.subtract(a, b)
    return np.arctan2(np.sin(d), np.cos(d))


def compare(folder):
    native = load_json(folder / "timing66_native.json")
    trace = load_json(folder / "timing66_trace.json")
    n = trace["drive_ticks"]
    frame = trace["frame_ticks"]
    fs = trace["clock_Hz"]
    hz = fs / frame
    near(native["seeds"], trace["seeds"], 0, "扰动种子")
    near(native["Ts_s"], 1/fs, 1e-19, "物理时钟")
    assert native["frame_ticks"] == frame
    assert native["adc_bits"] == trace["adc_bits"] and native["physical_split_Hz"] == trace["split_Hz"]
    near(native["B"], trace["B"], 1e-14, "Bryan 因子")
    near(native["adc_step_V"], trace["adc_step_V"], 1e-17, "共享 ADC 量化步长")
    near(native["dac_rails_V"], trace["rails_V"][2:], 0, "固定 DAC 电压轨")
    angles = sorted(trace["angles_deg"])
    assert sorted((r["beta_deg"], r["dac_bits"], r["speed_mrad_s"]) for r in native["rows"]) == [
        (a, b, 0) for a in angles for b in (14, 16)]
    assert sorted(row["beta_deg"] for row in native["pairs"]) == angles
    assert native["angle_order"] == ["mechanical", "C/V", "ADC"]
    ticks = np.asarray(native["drive_ticks0"])
    prefix = 8
    near(ticks, (frame*np.arange(prefix)[:, None] + np.arange(n)).ravel(), 0, "启动驱动时隙")
    phase0 = np.arctan2(*trace["carrier_first_cos_sin"][::-1])
    phase = phase0 + 2*np.pi*np.arange(n)/n
    carrier = np.column_stack([np.cos(phase), np.sin(phase)])
    summary = {"angles": [], "prefix_frames": prefix, "ticks_per_arm": len(ticks), "tail_frames": 1700}
    for theta in angles:
        pair, = [x for x in trace["pairs"] if x["beta_deg"] == theta and x["speed_mrad_s"] == 0]
        s, = [x for x in native["pairs"] if x["beta_deg"] == theta]
        g = read_frames(folder / pair["csv"])
        near(native["t_frame_s"], g["publish_t_s"], 1e-12, "完整四秒帧发布时间")
        raw, volts, azimuth, flags, arms = [], [], [], [], []
        for i, bits in enumerate((14, 16)):
            record, = [x for x in native["rows"] if x["beta_deg"] == theta and x["dac_bits"] == bits]
            assert not np.any(record["clip_ticks"])
            p = f"b{bits}_"
            native_cmd = np.asarray(record["cmd_V"])
            applied = np.asarray(record["applied_V"])
            phases = np.asarray(record["az4_rad"])
            assert phases.shape == (len(g["frame0"]), 3) and np.all(np.isfinite(phases))
            assert native_cmd.shape == applied.shape == (len(ticks), 2)
            lsb = record["step_V"]; near(lsb, trace["dac_steps_V"][i], 0, "本档 DAC 步长")
            # 两实现各自产生闭环命令。原生码从实测 DAC 节点回读，帧核波形从自身 I/Q 恢复。
            near(quantize(native_cmd, lsb, native["dac_rails_V"]), applied, 0, "原生逐拍量化")
            near(np.asarray(record["codes"])*lsb, applied, 0, "原生有符号码与共同电压单位")
            near(record["error_V"], applied-native_cmd, 1e-15, "原生逐拍误差")
            fast_cmd = np.einsum("fax,sx->fsa", iq(g, p+"raw_iq_V_")[:prefix], carrier).reshape(-1, 2)
            fast_volts = quantize(fast_cmd, lsb, native["dac_rails_V"])
            delta_cmd = np.abs(native_cmd-fast_cmd)
            different = np.any(fast_volts != applied, axis=1)
            # 舍入边界可使两条闭环以后逐码分叉；首个物理差异以前应在同一输入、同一码上。
            anchor = pair["first"]["drive_physical"]["tick0"]
            near(native_cmd[ticks <= anchor], fast_cmd[ticks <= anchor], 1e-11, "首差之前相同前级命令")
            near(applied[ticks <= anchor], fast_volts[ticks <= anchor], 0, "首差之前原生与帧核的实际电压")
            near(fast_volts[::n], cols(g, p+"sample_delivered_V_", ("x", "y"))[:prefix], 0, "帧核驱动首拍")
            # 同一原生数字四倍角独立解缠、频差补偿、滑窗回归、方向门，计数后才与 MATLAB 并排。
            angle = corrected_angle(phases[:, 2], body_angle(phases[:, 2], trace["B"]),
                                    np.asarray(trace["split_calibration"])[:, 1], 1/hz)
            rates = window_rates(angle, hz)
            near(np.asarray(record["rate480_mrad_s"], float), rates[:, 2], 1e-8, "原生480 ms率")
            d = decision(rates, trace["D"], np.asarray(trace["Z"])[:, 0])[:, 1]
            tail = slice(*trace["tail_frame0"])
            zero = int(np.count_nonzero(d[tail])); mean_rate = float(np.mean(rates[tail, 2]))
            assert len(rates[tail]) == record["late_frames"] == summary["tail_frames"]
            assert record["late_false480"] == zero
            near(record["late_rate480_mean_mrad_s"], mean_rate, 1e-8, "原生末秒平均速率")
            fast_d = g[p+"d480_5"]
            fast_angle = cols(g, p, ("mech_az4_rad", "cv_az4_rad", "digital_az4_rad"))
            raw.append(native_cmd); volts.append(applied); azimuth.append(phases); flags.append(zero)
            arms.append({"bits": bits, "prefix_max_command_diff_V": float(np.max(delta_cmd)),
                         "prefix_max_applied_diff_V": float(np.max(np.abs(applied-fast_volts))),
                         "prefix_different_applied_ticks": int(np.count_nonzero(different)),
                         "first_different_applied_tick0": int(ticks[np.flatnonzero(different)[0]]) if np.any(different) else None,
                         "max_abs_az4_delta_native_fast_rad": np.max(np.abs(wrapped(phases, fast_angle)), axis=0).tolist(),
                         "late_mean480_native_fast_mrad_s": [mean_rate, float(np.mean(g[p+"r480"][tail]))],
                         "late_false480_native_fast": [zero, int(np.count_nonzero(fast_d[tail]))],
                         "late_native_fast_direction_disagreements": int(np.count_nonzero(d[tail]!=fast_d[tail]))})
        first, j = first_tick(volts[0] != volts[1], ticks)
        first_fb, _ = first_tick(np.abs(raw[0] - raw[1]) > s["feedback_cmd_tolerance_V"], ticks)
        assert first == s["first_voltage_tick0"] == pair["first"]["drive_physical"]["tick0"]
        assert first_fb == s["first_feedback_cmd_tick0"] and first_fb > first
        near(s["command_V"], raw[0][j], 1e-14, "首差相同命令")
        near(raw[0][:j+1], raw[1][:j+1], 1e-14, "首差以前及该拍控制命令一致")
        near(s["applied14_V"], volts[0][j], 0, "14 位首差实压")
        near(s["applied16_V"], volts[1][j], 0, "16 位首差实压")
        near(s["delta16_minus14_V"], volts[1][j]-volts[0][j], 0, "两档差分电压")
        delta = np.abs(wrapped(azimuth[1], azimuth[0]))
        first_mech = int(np.flatnonzero(delta[:, 0] > 1e-10)[0])
        assert first_mech == s["first_mech_frame0_above_1e_10_rad"]
        near(s["late_peak_abs_az4_delta_rad"], np.max(delta[5100:], axis=0), 1e-14, "末秒机械、C/V与ADC")
        summary["angles"].append({"beta_deg": theta, "first_voltage_tick0": first,
                                  "first_feedback_command_tick_native_fast0": [first_fb, pair["first"]["raw_command"]["tick0"]],
                                  "first_mechanical_observation_frame0": first_mech, "first_voltage_delta_V": s["delta16_minus14_V"],
                                  "late_false_native_14_16": flags, "arms": arms})
    return summary


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--folder", type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument("--write", action="store_true", help="保存逐拍/长程核对摘要")
    args = parser.parse_args()
    data = compare(args.folder)
    rendered = json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False)
    if args.write:
        path = args.folder / "timing66_native_score.json"
        staged = path.with_suffix(".json.tmp")
        staged.write_text(rendered+"\n", encoding="utf-8"); staged.replace(path)
    print(rendered)
