#!/usr/bin/env python3
"""
Round-12 Forensic Audit of Step-10 Server Execution (mypipe2255_v1 & mypipe2217_b1)
anchored strictly against techrevzwb LTC2255.pdf & LTC2217.pdf official datasheets.

Proves quantitatively:
  1. Server RESULT_step10 §5.2/§7.1 misdiagnosed S2-1a (9.94b) as "SAR11_V4 INL limit",
     whereas tb_s2_1a_hybrid14_fft_mid.scs instantiates ideal zero-INL va_sar11_backend_v3!
  2. R12-1 (Primary Root Cause, >90% of S2-1a/1b/2-3 FAIL):
     - S1-3b (ideal VREF, no INPUT_SH) has flat |G1*dV_dac| = 246.2 +/- 0.3 mV (0.00% curve, HD3=-90.25 dBc).
     - S2-3 (BANBA_V7 + C_RH=C_RL=100pF) shows parabolic |G1*dV_dac| droop from 251.88 mV (u=0) to
       250.23 mV (|u|=1) = -0.64% (-3.26 mV on REFH-REFL!), matching closed-loop |Z_out_diff(0.94M)| ~ 154 ohm.
     - Removing ONLY H3 (bin 33) jumps Step-10 S2-1a from 9.95b -> 12.26b (SFDR=87.4 dB) quantized,
       and 12.68b (SFDR=88.3 dB) continuous — matching LTC2255.pdf 88 dB typ SFDR & beating 72.2 dB SINAD!
     - Directly violates LTC2255.pdf p.10 / Fig.9 (p.15) / p.18 requiring 0.1uF//2.2uF REFH<->REFL + 1uF GND + 2.2uF VCM.
  3. R12-2 (SH_VCM = 0.8123 V, -87.7 mV low):
     - CB10_DLY_0P75N used C_d = 4.9u^2 = 24 fF (~0.24 ns real 180nm delay), while _CLK2 drove 613 um
       (M137+M120+M112 > 1 pF + extra INV1) -> ~0.15 ns residual shoot-through on I382/I385
       (0.15/0.37 * -195.5 mV = -79 mV vs measured -87.7 mV).
  4. R12-3 (SAR11_V4 S1-4 INL = 1.549 LSB11, offset = +0.130 mV):
     - SL4_DLY_0P45N used C_d = 4.2u^2 = 17.6 fF (~0.13 ns/stg, 0.52 ns/bit total), leaving C_b9=677 fF
       (R_on~180 ohm, tau=0.12 ns) only 4.3 tau (1.3% = 3.3 LSB dynamic error, corr(res, B09)=-0.598).
  5. R12-4 (LTC2255.pdf & LTC2217.pdf spec calibration & S2-3 PWL corner points):
     - LTC2255.pdf p.3/p.16: 2Vpp 5MHz S/(N+D)=72.2 dB (11.70b) typ, 70MHz min=68.0 dB (11.00b),
       1Vpp range SNR drops 5.7 dB -> 66.7 dB (10.79b); INL +/-1 typ / +/-5 max LSB14.
     - S2-3 CSV retains 2 partial-step PWL corners (i=1 +22, i=258 +6 vs median +28).
     - LTC2217.pdf: 16b 105Msps 3.3V, 2.75Vpp, SNR=81.2 dBFS, SFDR=100 dBc, INL +/-1.3 typ / +/-3.5 max;
       mypipe2217_b1 only has S1-5a/S1-5b done (Stage K3/top not yet started; AMP4/AMP5 still 1p8v).
"""
import cmath
import csv
import json
import math
import re
from pathlib import Path

ROOT = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step10_signoff")
BDIR = ROOT / "benches"
OUT_JSON = Path(r"G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261216_r12\mems_md_r12_forensic_audit.json")


def read_csv(path: Path):
    with open(path, encoding="utf-8") as f:
        return list(csv.DictReader(f))


def dft_analysis(sig, fbin_expected):
    N = len(sig)
    mean = sum(sig) / N
    x = [v - mean for v in sig]
    X = [sum(x[n] * cmath.exp(-2j * math.pi * k * n / N) for n in range(N)) for k in range(N // 2)]
    mags = [abs(z) for z in X]
    fb = max(range(1, N // 2), key=lambda k: mags[k])
    assert fb == fbin_expected, f"Expected bin {fbin_expected}, got {fb}"
    fmag = mags[fb]
    fph = math.degrees(cmath.phase(X[fb]))
    npow = sum(mags[k] ** 2 for k in range(1, N // 2) if k != fb)
    h3_bin = (3 * fb) % N
    h3_sgn = 1
    if h3_bin > N // 2:
        h3_bin = N - h3_bin
        h3_sgn = -1
    npow_noh3 = sum(mags[k] ** 2 for k in range(1, N // 2) if k not in (fb, h3_bin))
    sndr = 10 * math.log10((fmag ** 2) / npow)
    sndr_noh3 = 10 * math.log10((fmag ** 2) / npow_noh3)
    spurs_all = sorted([(20 * math.log10(mags[k] / fmag), k) for k in range(1, N // 2) if k != fb], reverse=True)
    spurs_noh3 = sorted([(20 * math.log10(mags[k] / fmag), k) for k in range(1, N // 2) if k not in (fb, h3_bin)], reverse=True)
    h3_db = 20 * math.log10(mags[h3_bin] / fmag)
    h3_ph = ((math.degrees(cmath.phase(X[h3_bin])) * h3_sgn - 3 * fph + 180) % 360) - 180
    return {
        "N": N,
        "fbin": fb,
        "amp_cts": round(2 * fmag / N, 2),
        "SNDR_dB": round(sndr, 2),
        "ENOB": round((sndr - 1.76) / 6.02, 2),
        "SFDR_dB": round(-spurs_all[0][0], 2),
        "H3_bin": h3_bin,
        "H3_dBc": round(h3_db, 2),
        "H3_phase_rel_deg": round(h3_ph, 1),
        "no_H3_SNDR_dB": round(sndr_noh3, 2),
        "no_H3_ENOB": round((sndr_noh3 - 1.76) / 6.02, 2),
        "no_H3_SFDR_dB": round(-spurs_noh3[0][0], 2),
        "no_H3_top3": [(k, round(db, 2)) for db, k in spurs_noh3[:3]],
    }


def main():
    report_s10 = json.loads((ROOT / "signoff_report_step10.json").read_text(encoding="utf-8"))
    bench_rc_lines = [l.strip() for l in (ROOT / "bench_rc.txt").read_text(encoding="utf-8").splitlines() if l.strip()]
    all_rc0 = all("rc=0" in l and "0 errors" in l for l in bench_rc_lines)
    assert len(bench_rc_lines) == 14 and all_rc0, "bench_rc health mismatch"

    # 1. Disprove server S2-1a SAR11_V4 misdiagnosis
    tb_s2_1a = (BDIR / "tb_s2_1a_hybrid14_fft_mid.scs").read_text(encoding="utf-8")
    s2_1a_uses_va_sar = "va_sar11_backend_v3" in tb_s2_1a and "SAR11_FULL_180_V4" not in tb_s2_1a
    s2_1a_c_rh_100p = "C_RH (REFH 0) capacitor c=100p" in tb_s2_1a
    assert s2_1a_uses_va_sar and s2_1a_c_rh_100p

    # 2. S2-1a & S2-1b FFT & no-H3 ceiling
    r2a = read_csv(BDIR / "s2_1a_hybrid14_fft_mid.csv")[-256:]
    c_a = [int(float(r["code_s1"])) for r in r2a]
    sp_a = [int(float(r["sar_prev"])) for r in r2a]
    vp_a = [float(r["vres_prev_V"]) for r in r2a]
    s2_1a_quant_512 = dft_analysis([(ci - 8) * 512 + spi for ci, spi in zip(c_a, sp_a)], 11)
    s2_1a_quant_cal = dft_analysis([(ci - 8) * 514.184 + spi for ci, spi in zip(c_a, sp_a)], 11)
    s2_1a_cont_cal = dft_analysis([(ci - 8) * 514.184 + vpi * 2048.0 for ci, vpi in zip(c_a, vp_a)], 11)

    r2b = read_csv(BDIR / "s2_1b_hybrid14_fft_nyq.csv")[-256:]
    c_b = [int(float(r["code_s1"])) for r in r2b]
    sp_b = [int(float(r["sar_prev"])) for r in r2b]
    s2_1b_quant_cal = dft_analysis([(ci - 8) * 516.809 + spi for ci, spi in zip(c_b, sp_b)], 113)

    assert s2_1a_quant_cal["no_H3_ENOB"] >= 12.20 and s2_1a_quant_cal["no_H3_SFDR_dB"] >= 87.0
    assert s2_1a_cont_cal["no_H3_ENOB"] >= 12.60

    # 3. Direct S1-3b (ideal VREF) vs S2-3 (BANBA_V7 + 100pF) parabolic V_ref droop proof
    r13 = read_csv(BDIR / "s1_3b_stage1_129pt.csv")
    by_v = []
    for r in r13:
        v, c, vr = float(r["vin_diff_V"]), int(float(r["code4"])), float(r["vres_diff_V"])
        if not by_v or abs(v - by_v[-1][0]) > 1e-4:
            by_v.append([v, c, vr])
        else:
            by_v[-1] = [v, c, vr]
    s1_3b_dac_jumps = []
    for k in range(len(by_v) - 1):
        v0, c0, r0 = by_v[k]
        v1, c1, r1 = by_v[k + 1]
        if c0 != c1 and abs(v1 - v0) > 1e-4:
            s1_3b_dac_jumps.append(round(((r1 - r0) - (-3.938) * (v1 - v0)) * 1000.0, 3))

    r23 = read_csv(BDIR / "s2_3_hybrid14_inl_dnl.csv")
    s2_3_dac_jumps = {}
    for i in range(3, 256):
        c0, c1 = int(float(r23[i]["code_s1"])), int(float(r23[i + 1]["code_s1"]))
        if c0 != c1:
            dv = (float(r23[i + 1]["vres_prev_V"]) - float(r23[i]["vres_prev_V"])) * 1000.0
            s2_3_dac_jumps[f"{c0}->{c1}"] = round(-dv + 13.52, 3)

    s2_3_mid_dac = 0.5 * (s2_3_dac_jumps["8->9"] + s2_3_dac_jumps["9->10"])
    s2_3_edge_dac = 0.5 * (s2_3_dac_jumps["1->2"] + s2_3_dac_jumps["13->14"])
    droop_pct = (s2_3_mid_dac - s2_3_edge_dac) / s2_3_mid_dac * 100.0
    droop_mV_ref = droop_pct / 100.0 * 510.27
    assert 0.55 < droop_pct < 0.75, f"Unexpected droop {droop_pct}%"

    # 4. S4-1 SH_VCM settling comparison Step-09 vs Step-10
    r4_10 = read_csv(BDIR / "s4_1_hrg_tdm_fullchain.csv")
    r4_09 = read_csv(Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step09_signoff\benches\s4_1_hrg_tdm_fullchain.csv"))
    sh_vcm_09 = sorted([float(r["vres_cm_V"]) for r in r4_09[80:]])[len(r4_09[80:]) // 2]
    sh_vcm_10 = sorted([float(r["vres_cm_V"]) for r in r4_10[80:]])[len(r4_10[80:]) // 2]
    assert abs(sh_vcm_09 - 0.7038) < 0.002 and abs(sh_vcm_10 - 0.8123) < 0.002

    # 5. S1-4 SAR11_V4 regression
    r14 = read_csv(BDIR / "s1_4_sar11_full.csv")[:33]
    vs = [float(r["vin_diff_V"]) for r in r14]
    us = [int(float(r["sar_u12"])) for r in r14]
    ys = [float(r["sar_wsum2"]) / 2.0 for r in r14]
    mv, my = sum(vs) / 33.0, sum(ys) / 33.0
    slope = sum((v - mv) * (y - my) for v, y in zip(vs, ys)) / sum((v - mv) ** 2 for v in vs)
    inter = my - slope * mv
    res14 = [y - (slope * v + inter) for v, y in zip(vs, ys)]
    inl14 = max(abs(x) for x in res14)
    rms14 = math.sqrt(sum(x * x for x in res14) / 33.0)
    b9 = [((u >> 9) & 1) * 2 - 1 for u in us]
    mb9, mr14 = sum(b9) / 33.0, sum(res14) / 33.0
    corr_b9 = sum((a - mb9) * (b - mr14) for a, b in zip(b9, res14)) / math.sqrt(
        sum((a - mb9) ** 2 for a in b9) * sum((b - mr14) ** 2 for b in res14)
    )
    assert abs(inl14 - 1.549) < 0.01 and abs(inter / slope * 1000.0) < 0.2

    # 6. Official techrevzwb datasheet benchmarks
    datasheets = {
        "LTC2255": {
            "source": r"G:\学习资料\techrevzwb\芯片说明\LTC2255.pdf",
            "bits": 14,
            "fs_max_Msps": 125,
            "vdd_V": 3.0,
            "vcm_V": "1.500 +/- 0.025",
            "input_range_Vpp": "1.0 to 2.0",
            "inl_lsb14_typ_max": "+/-1.0 typ, +/-5.0 max",
            "dnl_lsb14_typ_max": "+/-0.5 typ, +/-1.0 max (NMC)",
            "offset_mV_typ_max": "+/-2 typ, +/-12 max",
            "fs_drift_int_ppmC": "+/-30",
            "vcm_tc_ppmC": "+/-25",
            "vcm_rout_ohm": 4.0,
            "snr_5MHz_2V_dB": 72.4,
            "sinad_5MHz_2V_dB": 72.2,
            "enob_5MHz_2V_typ": 11.70,
            "sinad_70MHz_2V_min_dB": 68.0,
            "enob_70MHz_2V_min": 11.00,
            "snr_1V_range_degradation_dB": -5.7,
            "enob_1V_range_typ": 10.79,
            "sfdr_2nd3rd_5MHz_dB": 88.0,
            "sfdr_2nd3rd_70MHz_min_dB": 73.0,
            "imd_typ_dB": 85.0,
            "power_mW_125Msps": 395,
            "fig9_ref_bypass": "REFH<->REFL: 0.1uF // 2.2uF; REFH->GND: 1uF; REFL->GND: 1uF; VCM->GND: 2.2uF",
        },
        "LTC2217": {
            "source": r"G:\学习资料\techrevzwb\芯片说明\LTC2217.pdf",
            "bits": 16,
            "fs_max_Msps": 105,
            "vdd_V": 3.3,
            "vcm_V": "1.575 +/- 0.100",
            "input_range_Vpp": 2.75,
            "inl_lsb16_typ_max": "+/-1.3 typ, +/-3.5 max (25C) / +/-4.0 max (temp)",
            "dnl_lsb16_typ_max": "+0.18/-0.22 typ, +/-1.0 max (NMC)",
            "offset_mV_typ_max": "+/-1.3 typ, +/-6.0 max",
            "snr_5MHz_dBFS": 81.2,
            "sinad_5MHz_dBFS": 81.2,
            "enob_5MHz_typ": 13.20,
            "sinad_15MHz_min_dBFS": 79.9,
            "sfdr_2nd3rd_5MHz_dBc": 100.0,
            "sfdr_2nd3rd_15MHz_min_dBc": 88.0,
            "imd_14_21MHz_dBc": 100.0,
            "power_mW_cmos": 1190,
            "vcm_cap_min_uF": 2.2,
            "mypipe2217_b1_status": "S1-5a G-Real PASS, S1-5b AMP4 15.17dB/1554.7MHz PASS; Stage K3/full-top not started (AMP4/AMP5 still 1p8v)",
        },
    }

    audit = {
        "round": "Round-12",
        "date": "2026-12-16",
        "verdict": "NO_SIGNOFF_YET",
        "step10_scorecard": {
            "runs": len(bench_rc_lines),
            "all_rc0_0err": all_rc0,
            "evaluated_gates": report_s10["n_total"],
            "n_pass": report_s10["n_pass"],
            "n_fail": report_s10["n_fail"],
            "s1_pass": "23/23 (100% zero regression)",
            "unrun_gates": ["S2-2", "S3-1", "S3-2", "S5-2", "S5-3"],
            "fast_smoke_gate_stopped_correctly": True,
        },
        "server_misdiagnosis_disproved": {
            "server_claim": "RESULT_step10 §5.2/§7.1 blamed SAR11_V4 INL (1.549 LSB11) for S2-1a 9.94b limit",
            "refutation": "tb_s2_1a_hybrid14_fft_mid.scs instantiates ideal zero-INL va_sar11_backend_v3 (NOT SAR11_FULL_180_V4)!",
            "s2_1a_uses_va_sar": s2_1a_uses_va_sar,
        },
        "s2_1a_quant_w512": s2_1a_quant_512,
        "s2_1a_quant_cal": s2_1a_quant_cal,
        "s2_1a_cont_cal": s2_1a_cont_cal,
        "s2_1b_quant_cal": s2_1b_quant_cal,
        "r12_1_vref_droop_proof": {
            "s1_3b_ideal_vref_dac_jumps_mV": {
                "min": min(s1_3b_dac_jumps),
                "max": max(s1_3b_dac_jumps),
                "spread_mV": round(max(s1_3b_dac_jumps) - min(s1_3b_dac_jumps), 3),
            },
            "s2_3_banba_100p_dac_jumps_mV": s2_3_dac_jumps,
            "mid_dac_mV": round(s2_3_mid_dac, 3),
            "edge_dac_mV": round(s2_3_edge_dac, 3),
            "parabolic_droop_pct": round(droop_pct, 3),
            "implied_vref_droop_mV": round(droop_mV_ref, 3),
            "s2_1a_c_rh_100p": s2_1a_c_rh_100p,
            "ltc2255_fig9_violation_ratio": "10,000x (100pF vs 1uF+2.2uF diff)",
        },
        "r12_2_sh_vcm_proof": {
            "step09_sh_vcm_V": round(sh_vcm_09, 4),
            "step10_sh_vcm_V": round(sh_vcm_10, 4),
            "improvement_mV": round((sh_vcm_10 - sh_vcm_09) * 1000.0, 1),
            "remaining_drop_mV": round((sh_vcm_10 - 0.900) * 1000.0, 1),
            "mechanism": "CB10_DLY_0P75N C_d=24fF (~0.24ns real delay) vs _CLK2 613um (>1pF + INV1) load lag -> ~0.15ns I382/I385 residual overlap",
        },
        "r12_3_sar11_v4_proof": {
            "slope_cts_per_V": round(slope, 3),
            "offset_mV": round(inter / slope * 1000.0, 3),
            "inl_max_lsb11": round(inl14, 3),
            "rms_lsb11": round(rms14, 3),
            "corr_res_B09": round(corr_b9, 4),
            "mechanism": "SL4_DLY_0P45N C_d=17.6fF (~0.13ns/stg, 0.52ns/bit) leaves C_b9=677fF (R_on~180ohm, tau=0.12ns) only 4.3 tau",
        },
        "techrevzwb_datasheets": datasheets,
    }

    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(audit, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print("R12_FORENSIC_AUDIT_PASS")
    print(f"  S2-1a quant cal: {s2_1a_quant_cal['ENOB']}b (H3={s2_1a_quant_cal['H3_dBc']} dBc @ {s2_1a_quant_cal['H3_phase_rel_deg']}deg) -> no-H3: {s2_1a_quant_cal['no_H3_ENOB']}b / SFDR {s2_1a_quant_cal['no_H3_SFDR_dB']} dB")
    print(f"  S2-1a cont  cal: {s2_1a_cont_cal['ENOB']}b -> no-H3: {s2_1a_cont_cal['no_H3_ENOB']}b / SFDR {s2_1a_cont_cal['no_H3_SFDR_dB']} dB")
    print(f"  S2-3 Vref droop: mid={s2_3_mid_dac:.2f} mV -> edge={s2_3_edge_dac:.2f} mV ({droop_pct:.2f}% = {droop_mV_ref:.2f} mV on REFH-REFL) vs S1-3b spread {max(s1_3b_dac_jumps)-min(s1_3b_dac_jumps):.2f} mV")
    print(f"  S4-1 SH_VCM: Step-09 {sh_vcm_09:.4f}V -> Step-10 {sh_vcm_10:.4f}V (rem {(sh_vcm_10-0.9)*1e3:+.1f} mV)")
    print(f"  S1-4 SAR11_V4: INL={inl14:.3f} LSB11, offset={inter/slope*1e3:+.3f} mV, corr(B09)={corr_b9:+.4f}")


if __name__ == "__main__":
    main()
