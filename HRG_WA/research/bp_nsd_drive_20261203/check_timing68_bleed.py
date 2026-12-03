"""比较建议中的泄放积分比与早窗有符号比值，测试一阶指数在采样噪声下的可测性。"""
import json
from pathlib import Path

import numpy as np


def estimate(samples, first, second, signed):
    # 仅早窗扣除尾端直流基线，并在两个窗的均值不足五倍等效噪声时拒绝估计。
    if signed:
        values = samples - samples[:, -32:].mean(axis=1, keepdims=True)
    else:
        values = np.abs(samples)
    x = values[:, first].mean(axis=1)
    y = values[:, second].mean(axis=1)
    threshold = 5 * np.hypot(80e-6, .5 * 2/65536) * np.sqrt(1/8 + 1/32) if signed else 0
    valid = (np.abs(x) > threshold) & (np.abs(y) > threshold) & (x*y > 0) & (np.abs(x) > np.abs(y))
    ratio = y[valid]/x[valid]
    return -(second.start-first.start)/5.44e6/np.log(ratio)


def main():
    # Google 01 的两个闭区间共享第 950 拍；以下用相对第 800 拍的 Python 半开区间精确还原。
    rng = np.random.default_rng(20261203)
    step = 2/65536
    time = np.arange(400)/5.44e6
    records = []
    for cap in (480, 600, 720):
        tau = (1e4/3)*cap*1e-12
        for mv in (0, 1, 10, 80, -80):
            clean = mv*1e-3*np.exp(-time/tau)
            # 独立均匀电压扰动，RMS 取第66号设定。此处把理想尾波直接送入 ADC，无机械回馈。
            noise, dither = rng.uniform(-np.sqrt(3), np.sqrt(3), (2, 512, len(time)))
            adc = np.rint((clean + 80e-6*noise + step*.5*dither)/step)*step
            row = {"cap_pF": cap, "amplitude_mV": mv, "tau_us": tau*1e6,
                   "true_late_ratio": float(np.exp(-100/(5.44e6*tau))),
                   "signal_at_950_uV": float(clean[150]*1e6)}
            for name, a, b, signed in (("late_abs", slice(50,151), slice(150,251), False),
                                        ("early_signed", slice(4,12), slice(12,20), True)):
                est = estimate(adc, a, b, signed)
                # 零激励无可观极点，只统计数值误放行；有信号时分母固定为全部512次。
                row[name] = {"valid": len(est), "within_5pct": int(np.count_nonzero(abs(est/tau-1)<=.05)) if mv else None,
                             "median_us": float(np.median(est)*1e6) if len(est) else None}
                if mv:
                    ideal = estimate(clean[None,:], a, b, signed)
                    if len(ideal):
                        np.testing.assert_allclose(ideal, tau, rtol=1e-10)
            records.append(row)
    result = {"seed": 20261203, "trials_per_cell": 512, "resistance_ohm": 1e4/3,
              "sample_rate_Hz": 5.44e6, "rows": records}
    path = Path(__file__).with_name("timing68_bleed.json")
    path.write_text(json.dumps(result, indent=2, allow_nan=False) + "\n", encoding="utf-8", newline="\n")
    for row in records:
        if row["cap_pF"] == 600:
            print(row)


if __name__ == "__main__":
    main()
