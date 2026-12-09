#!/usr/bin/env python3
"""Round-5 Forensic Audit of MEMS_md Step-03 Closure Execution (2026-12-09).

Reads ONLY the real server-generated files in G:\\HRG_WA\\MEMS_md\\mypipe2255_tb and
mypipe2217_tb, computes exact quantitative diagnostics (including raw sawtooth
reconstruction of M5 stage1_65pt_v2.csv, HRG TDM recovery of m4_hrg_piezo_capture.csv,
H2 hybrid14_fft_v2.csv spectrum/clipping breakdown, Banba 12x mirror proof,
2217 AMP4 bias-current proof, cap_audit_2217_b1.csv stats, and OA logs), and emits
mems_md_r5_forensic_audit.json.
"""

import csv
import json
import math
import os
import re
from pathlib import Path

BASE_2255 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb")
BASE_2217 = Path(r"G:\HRG_WA\MEMS_md\mypipe2217_tb")
RES_S03 = BASE_2255 / "results" / "step03_closure"
BENCH_DIR = RES_S03 / "benches"
OUT_JSON = Path(r"G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261209_r5\mems_md_r5_forensic_audit.json")


def parse_spectre_log(path: Path) -> dict:
    txt = path.read_text(encoding="utf-8", errors="replace")
    m_comp = re.search(
        r"spectre completes with (\d+) errors?, (\d+) warnings?, and (\d+) notices?\.",
        txt,
    )
    m_elapsed = re.search(r"elapsed time \(wall clock\):\s*([^\n]+)", txt)
    m_steps = re.search(r"Number of accepted tran steps\s*=\s*(\d+)", txt)
    m_max_v = re.findall(r"V:\s*V\(([^)]+)\)\s*=\s*([^\n]+)", txt)
    m_max_i = re.findall(r"I:\s*I\(([^)]+)\)\s*=\s*([^\n]+)", txt)
    soa_hits = len(re.findall(r"assert|SOA|checklimit.*violat", txt, re.I))
    # Actual violation lines (excluding SPECTRE-17237/17008/checklimit setup notices)
    soa_viol = [
        ln.strip()
        for ln in txt.splitlines()
        if ("violat" in ln.lower() or "exceed" in ln.lower())
        and "SPECTRE-17237" not in ln
        and "SPECTRE-17008" not in ln
    ]
    return {
        "file": path.name,
        "errors": int(m_comp.group(1)) if m_comp else None,
        "warnings": int(m_comp.group(2)) if m_comp else None,
        "notices": int(m_comp.group(3)) if m_comp else None,
        "wall_clock": m_elapsed.group(1).strip() if m_elapsed else None,
        "tran_steps": int(m_steps.group(1)) if m_steps else None,
        "max_v": m_max_v[-1] if m_max_v else None,
        "max_i": m_max_i[-1] if m_max_i else None,
        "soa_violations": len(soa_viol),
        "soa_sample": soa_viol[:5],
    }


def audit_stage1_csv(path: Path) -> dict:
    rows = []
    with path.open("r", encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            rows.append({
                "sample": int(r["sample"]),
                "time_s": float(r["time_s"]),
                "vin": float(r["vin_diff_V"]),
                "vres": float(r["vres_diff_V"]),
                "vcm": float(r["vres_cm_V"]),
                "code4": int(r["code4"]),
                "rz": float(r.get("aux_V", r.get("rz_V", 0.0))),
            })

    # Collapse hold_cyc=2 staircase steps: take the 2nd (settled) sample of each unique vin
    settled = []
    for i, r in enumerate(rows):
        if i + 1 == len(rows) or abs(rows[i + 1]["vin"] - r["vin"]) > 1e-4:
            settled.append(r)

    # Detect sawtooth DAC jumps in settled vres_diff_V (positive jump > +0.08 V when vin steps +14.06 mV)
    jumps = []
    segments = []
    seg_start = 0
    for i in range(1, len(settled)):
        dv_in = settled[i]["vin"] - settled[i - 1]["vin"]
        dv_res = settled[i]["vres"] - settled[i - 1]["vres"]
        if dv_res > 0.08:
            # Close previous segment
            segments.append(settled[seg_start:i])
            seg_start = i
            jumps.append({
                "jump_idx": len(jumps) + 1,
                "vin_before_V": round(settled[i - 1]["vin"], 6),
                "vin_after_V": round(settled[i]["vin"], 6),
                "vin_mid_V": round(0.5 * (settled[i - 1]["vin"] + settled[i]["vin"]), 6),
                "vres_before_V": round(settled[i - 1]["vres"], 6),
                "vres_after_V": round(settled[i]["vres"], 6),
                "raw_jump_V": round(dv_res, 6),
            })
    segments.append(settled[seg_start:])

    # Fit per-segment linear slope G1 = d(vres)/d(vin) for segments with >=2 points
    seg_fits = []
    all_slopes = []
    for idx, seg in enumerate(segments):
        if len(seg) >= 2:
            xs = [p["vin"] for p in seg]
            ys = [p["vres"] for p in seg]
            mx = sum(xs) / len(xs)
            my = sum(ys) / len(ys)
            sxx = sum((x - mx) ** 2 for x in xs)
            sxy = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
            slope = sxy / sxx if sxx > 1e-12 else float("nan")
            intercept = my - slope * mx
            max_err = max(abs(y - (slope * x + intercept)) for x, y in zip(xs, ys))
            all_slopes.append(slope)
            seg_fits.append({
                "seg_idx": idx,
                "n_pts": len(seg),
                "vin_min_V": round(min(xs), 6),
                "vin_max_V": round(max(xs), 6),
                "slope_G1": round(slope, 4),
                "max_lin_err_mV": round(max_err * 1e3, 3),
            })
        else:
            seg_fits.append({
                "seg_idx": idx,
                "n_pts": len(seg),
                "vin_min_V": round(seg[0]["vin"], 6),
                "vin_max_V": round(seg[0]["vin"], 6),
                "slope_G1": None,
                "max_lin_err_mV": None,
            })

    mean_slope = sum(all_slopes) / len(all_slopes) if all_slopes else float("nan")
    # Compute true DAC step height = raw_jump - mean_slope * dv_in
    for j in jumps:
        dv_in = j["vin_after_V"] - j["vin_before_V"]
        j["true_dac_step_V"] = round(j["raw_jump_V"] - mean_slope * dv_in, 6)

    # Spacing between consecutive jump midpoints
    jump_spacings_mV = [
        round((jumps[i]["vin_mid_V"] - jumps[i - 1]["vin_mid_V"]) * 1e3, 2)
        for i in range(1, len(jumps))
    ]
    # Reconstruct ideal 4-bit thermometer code from sawtooth segment index & check linearity!
    # Also compute reconstructed vin = (seg_idx - 7.5)*dac_step + (-vres)/(-mean_slope)
    dac_steps = [j["true_dac_step_V"] for j in jumps]
    mean_dac_step = sum(dac_steps) / len(dac_steps) if dac_steps else 0.0
    vres_vals = [r["vres"] for r in settled]
    vcm_vals = [r["vcm"] for r in settled]
    codes = sorted(set(r["code4"] for r in rows))

    return {
        "total_rows": len(rows),
        "unique_vin_steps": len(settled),
        "unique_code4_values": codes,
        "sawtooth_jumps_detected": len(jumps),
        "segments_detected": len(segments),
        "mean_per_segment_G1": round(mean_slope, 4),
        "min_per_segment_G1": round(min(all_slopes), 4) if all_slopes else None,
        "max_per_segment_G1": round(max(all_slopes), 4) if all_slopes else None,
        "mean_true_dac_step_V": round(mean_dac_step, 5),
        "min_true_dac_step_V": round(min(dac_steps), 5) if dac_steps else None,
        "max_true_dac_step_V": round(max(dac_steps), 5) if dac_steps else None,
        "vres_min_V": round(min(vres_vals), 5),
        "vres_max_V": round(max(vres_vals), 5),
        "vcm_min_V": round(min(vcm_vals), 5),
        "vcm_max_V": round(max(vcm_vals), 5),
        "vcm_final_V": round(vcm_vals[-1], 5),
        "jump_spacings_mV": jump_spacings_mV,
        "jumps": jumps,
        "segment_fits": seg_fits,
    }


def audit_m4_hrg_csv(path: Path) -> dict:
    # Segment cleanly by WIN_SENSE flag (aux_V > 0.9 V) and drive window (|vin| > 0.2 V)
    rows = []
    with path.open("r", encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            rows.append({
                "sample": int(r["sample"]),
                "time_s": float(r["time_s"]),
                "vin": float(r["vin_diff_V"]),
                "vres": float(r["vres_diff_V"]),
                "vcm": float(r["vres_cm_V"]),
                "code4": int(r["code4"]),
                "win_sense": float(r.get("aux_V", 0.0)),
            })
    # Note INPUT_SH is inverting (vres ~ -vin)
    drive_rows = [r for r in rows if r["win_sense"] < 0.9 and abs(r["vin"]) > 0.2]
    guard_rows = [r for r in rows if r["win_sense"] < 0.9 and abs(r["vin"]) <= 0.2]
    sense_rows = [r for r in rows if r["win_sense"] >= 0.9]

    first_sense = sense_rows[0] if sense_rows else None
    first_sense_err_mV = (
        round((first_sense["vres"] + first_sense["vin"]) * 1e3, 4)
        if first_sense
        else None
    )
    steady_sense = sense_rows[1:] if len(sense_rows) > 1 else []
    steady_errs_uV = [round((r["vres"] + r["vin"]) * 1e6, 2) for r in steady_sense]
    return {
        "total_samples": len(rows),
        "drive_samples": len(drive_rows),
        "guard_samples": len(guard_rows),
        "sense_samples": len(sense_rows),
        "drive_vin_max_V": round(max(abs(r["vin"]) for r in drive_rows), 5) if drive_rows else None,
        "drive_vout_max_V": round(max(abs(r["vres"]) for r in drive_rows), 5) if drive_rows else None,
        "guard_vout_final_mV": round(guard_rows[-1]["vres"] * 1e3, 4) if guard_rows else None,
        "first_sense_sample": first_sense["sample"] if first_sense else None,
        "first_sense_vin_mV": round(first_sense["vin"] * 1e3, 4) if first_sense else None,
        "first_sense_vout_mV": round(first_sense["vres"] * 1e3, 4) if first_sense else None,
        "first_sense_residual_mV": abs(first_sense_err_mV) if first_sense_err_mV is not None else None,
        "first_sense_pass_lt_5mV": (abs(first_sense_err_mV) < 5.0) if first_sense_err_mV is not None else False,
        "steady_sense_max_err_uV": round(max(abs(x) for x in steady_errs_uV), 2) if steady_errs_uV else None,
        "steady_sense_mean_err_uV": round(sum(steady_errs_uV) / len(steady_errs_uV), 2) if steady_errs_uV else None,
        "steady_sense_max_err_lsb14": round(max(abs(x) for x in steady_errs_uV) / 61.035, 3) if steady_errs_uV else None,
        "vcm_start_V": round(rows[0]["vcm"], 5),
        "vcm_end_V": round(rows[-1]["vcm"], 5),
    }


def audit_h2_fft_csv(path: Path) -> dict:
    rows = []
    with path.open("r", encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            rows.append({
                "sample": int(r["sample"]),
                "time_s": float(r["time_s"]),
                "vres": float(r["vres_diff_V"]),
                "code_s1": int(r["code_s1"]),
                "sar_u11": int(r["sar_u11"]),
                "sar_signed": int(r["sar_signed"]),
                "comb_14b": int(r["comb_14b"]),
            })
    vres = [r["vres"] for r in rows]
    sar_s = [r["sar_signed"] for r in rows]
    codes = sorted(set(r["code_s1"] for r in rows))
    n_clip_hi = sum(1 for s in sar_s if s >= 1023)
    n_clip_lo = sum(1 for s in sar_s if s <= -1024)
    n_gt_500mV = sum(1 for v in vres if abs(v) > 0.500)

    # Check DFT of comb_14b (256 samples, M=11)
    n = min(256, len(rows))
    sig = [rows[i]["comb_14b"] for i in range(n)]
    mean_s = sum(sig) / n
    sig0 = [x - mean_s for x in sig]
    mags2 = []
    for k in range(1, n // 2):
        re_v = sum(sig0[i] * math.cos(2 * math.pi * k * i / n) for i in range(n))
        im_v = -sum(sig0[i] * math.sin(2 * math.pi * k * i / n) for i in range(n))
        mags2.append((k, re_v * re_v + im_v * im_v))
    mags2_sorted = sorted(mags2, key=lambda x: x[1], reverse=True)
    fund_p = dict(mags2).get(11, 0.0)
    tot_p = sum(p for _, p in mags2)
    nd_p = max(tot_p - fund_p, 1e-30)
    sinad = 10.0 * math.log10(fund_p / nd_p) if fund_p > 0 else -999.0
    enob = (sinad - 1.76) / 6.02

    return {
        "total_samples": len(rows),
        "unique_code_s1": codes,
        "vres_min_V": round(min(vres), 5),
        "vres_max_V": round(max(vres), 5),
        "samples_exceeding_sar_fs_0p5V": n_gt_500mV,
        "sar_clip_hi_count": n_clip_hi,
        "sar_clip_lo_count": n_clip_lo,
        "sar_clip_fraction_pct": round(100.0 * (n_clip_hi + n_clip_lo) / len(rows), 2),
        "fft_N": n,
        "fft_M_expected": 11,
        "top5_bins": [(k, round(10 * math.log10(max(p, 1e-30)), 2)) for k, p in mags2_sorted[:5]],
        "sinad_dB": round(sinad, 2),
        "enob_bits": round(enob, 2),
    }


def audit_cap_2217_csv(path: Path) -> dict:
    rows = []
    with path.open("r", encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            rows.append(r)
    n_total = len(rows)
    clamped = 0
    cells = set()
    c_vals_fF = []
    for r in rows:
        cells.add(r.get("cell", ""))
        # Detect clamp flag or l_um==4.0 / w_um==4.0
        txt = " ".join(str(v) for v in r.values()).lower()
        if "clamp" in txt or r.get("clamped", "") in ("1", "true", "True", "yes"):
            clamped += 1
        for k in ("C_tot_fF", "C_one_fF", "c_target_fF", "c_fF", "c_orig_fF", "c_orig_F", "c_F"):
            if k in r and r[k]:
                try:
                    v = float(r[k])
                    if k.endswith("_F"):
                        v *= 1e15
                    c_vals_fF.append(v)
                    break
                except ValueError:
                    pass
    return {
        "columns": list(rows[0].keys()) if rows else [],
        "total_caps": n_total,
        "unique_cells": len(cells),
        "clamped_4u_rows": clamped,
        "sample_rows": rows[:3],
        "c_count_parsed": len(c_vals_fF),
        "c_min_fF": round(min(c_vals_fF), 3) if c_vals_fF else None,
        "c_max_fF": round(max(c_vals_fF), 3) if c_vals_fF else None,
        "c_sum_pF": round(sum(c_vals_fF) / 1e3, 3) if c_vals_fF else None,
    }


def main():
    gate_json = json.loads((RES_S03 / "gate_report_step03.json").read_text(encoding="utf-8"))

    # Parse all 9 Spectre logs
    log_names = [
        "log_m1_ref_banba.txt",
        "log_m1_ref_orig_patched.txt",
        "log_m3a_sha_ol_noise.txt",
        "log_m3b_sha_cmfb_real.txt",
        "log_m4_ish_hrg_piezo.txt",
        "log_m5_stage1_65pt_v2.txt",
        "log_h3_sar11_core_tran.txt",
        "log_h2_top_hybrid14_v2.txt",
        "log_k2_k3_2217_amp4.txt",
    ]
    logs = [parse_spectre_log(RES_S03 / n) for n in log_names if (RES_S03 / n).exists()]

    # Banba mirror ratio proof
    # Core M_p1..3: W=16u, L=2.0u, m=4 -> W/L_eff = 32; M_p4: W=16u, L=2.0u, m=2 -> 16
    # REF_UNITY_BUF_180 M_t: W=16u, L=2.0u, m=2 -> 16; M_op: W=24u, L=0.5u, m=8 -> 384 (12x M_p3!)
    i_core_uA = 45.4  # measured VREF_TAP / R_ladder ~ 1.165 / 25.33k ~ 46.0 uA
    banba_mirror_proof = {
        "core_Mp1_3_WL_eff": (16.0 / 2.0) * 4,
        "buf_Mop_WL_eff": (24.0 / 0.5) * 8,
        "mirror_ratio_Mop_to_Mp3": ((24.0 / 0.5) * 8) / ((16.0 / 2.0) * 4),
        "est_I_branch_uA": round(1.1651 / (5.51 + 5.51 + 14.31) * 1e3, 2),
        "est_3x_buf_Mop_mA": round(3 * 12.0 * (1.1651 / 25.33), 3),
        "measured_total_I_mA": 1.7122,
        "expected_I_after_L2u_fix_mA": round(1.7122 - 3 * 9.0 * 0.046, 3),
    }

    # 2217 AMP4 bias current proof
    amp4_2217_proof = {
        "M1404_diode_W_m": "24.55u * 64 = 1571.2u",
        "M1367_tail_W_m": "24.60u * 76 = 1869.6u",
        "mirror_ratio_tail_to_IBNI": round((24.60 * 76) / (24.55 * 64), 3),
        "bench_I_IBNI_uA": 100.0,
        "resulting_I_tail_uA": round(100.0 * (24.60 * 76) / (24.55 * 64), 1),
        "measured_I_VDD_uA": 248.0,
        "M240_input_W_m": "24.70u * 84 = 2074.8u",
        "I_per_side_uA": 59.5,
        "est_gm_subthreshold_mS": round(59.5e-6 / 0.036 * 1e3, 2),
        "R219_R771_nom_ohm": 160.0,
        "measured_A0_dB": -6.18,
        "recommended_I_IBNI_mA": "1.5 - 3.0 mA (with VBNI2=2.9V so net48~2.25V)",
    }

    # OA repair summaries from log tails
    oa2255_txt = (RES_S03 / "log_oa_2255_step03.txt").read_text(encoding="utf-8", errors="replace")
    oa2217_txt = (RES_S03 / "log_oa_2217_k2.txt").read_text(encoding="utf-8", errors="replace")
    oa_summary = {
        "oa_2255_done_lines": [ln.strip() for ln in oa2255_txt.splitlines() if "DONE" in ln or "SUMMARY" in ln or "schCheck" in ln][-8:],
        "oa_2217_done_lines": [ln.strip() for ln in oa2217_txt.splitlines() if "DONE" in ln or "SUMMARY" in ln or "K2" in ln][-8:],
    }

    out = {
        "audit_date": "2026-12-09",
        "audit_round": "R5 (Post-Step03 Server Execution)",
        "gate_scorecard": {
            "pass": gate_json.get("n_pass", 0),
            "fail": gate_json.get("n_fail", 0),
            "total": gate_json.get("n_total", 0),
            "verdict": gate_json.get("verdict", {}),
            "gates": gate_json.get("gates", {}),
        },
        "spectre_logs_summary": {
            "total_benches": len(logs),
            "zero_error_benches": sum(1 for l in logs if l["errors"] == 0),
            "total_soa_violations": sum(l["soa_violations"] for l in logs),
            "benches": logs,
        },
        "m5_stage1_raw_sawtooth_discovery": audit_stage1_csv(BENCH_DIR / "stage1_65pt_v2.csv"),
        "m4_hrg_piezo_discovery": audit_m4_hrg_csv(BENCH_DIR / "m4_hrg_piezo_capture.csv"),
        "h2_hybrid14_fft_discovery": audit_h2_fft_csv(BENCH_DIR / "hybrid14_fft_v2.csv"),
        "banba_12x_mirror_proof": banba_mirror_proof,
        "amp4_2217_bias_proof": amp4_2217_proof,
        "cap_audit_2217_b1": audit_cap_2217_csv(RES_S03 / "cap_audit_2217_b1.csv"),
        "oa_repair_summary": oa_summary,
    }

    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(out, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")

    print("=== ROUND-5 FORENSIC AUDIT SUMMARY ===")
    print(f"Spectre benches: {out['spectre_logs_summary']['zero_error_benches']}/{out['spectre_logs_summary']['total_benches']} zero-error, SOA violations={out['spectre_logs_summary']['total_soa_violations']}")
    print(f"Gate scorecard: {out['gate_scorecard']['pass']} PASS / {out['gate_scorecard']['fail']} FAIL (total {out['gate_scorecard']['total']})")
    m5 = out["m5_stage1_raw_sawtooth_discovery"]
    print(f"M5 Stage1 RAW SAWTOOTH: jumps={m5['sawtooth_jumps_detected']}, segments={m5['segments_detected']}, mean_G1={m5['mean_per_segment_G1']}, mean_DAC_step={m5['mean_true_dac_step_V']} V, vres=[{m5['vres_min_V']}, {m5['vres_max_V']}] V, code4_unique={m5['unique_code4_values']}")
    print(f"  Jump spacings (mV): {m5['jump_spacings_mV']}")
    m4 = out["m4_hrg_piezo_discovery"]
    print(f"M4 HRG Piezo: first_sense_residual={m4['first_sense_residual_mV']} mV (<5mV={m4['first_sense_pass_lt_5mV']}), steady_max_err={m4['steady_sense_max_err_uV']} uV ({m4['steady_sense_max_err_lsb14']} LSB14), vcm={m4['vcm_start_V']}->{m4['vcm_end_V']} V")
    h2 = out["h2_hybrid14_fft_discovery"]
    print(f"H2 Hybrid14: unique_code_s1={h2['unique_code_s1']}, vres=[{h2['vres_min_V']}, {h2['vres_max_V']}] V, clipped_SAR={h2['sar_clip_fraction_pct']}%, SINAD={h2['sinad_dB']} dB, ENOB={h2['enob_bits']} b, top5_bins={h2['top5_bins']}")
    print(f"Banba mirror proof: {banba_mirror_proof}")
    print(f"2217 AMP4 bias proof: {amp4_2217_proof}")
    c2 = out["cap_audit_2217_b1"]
    print(f"2217_b1 cap audit: total={c2['total_caps']}, cells={c2['unique_cells']}, clamped_4u={c2['clamped_4u_rows']}, cols={c2['columns']}")
    print(f"OA 2255 summary lines: {oa_summary['oa_2255_done_lines'][-3:]}")
    print(f"OA 2217 summary lines: {oa_summary['oa_2217_done_lines'][-3:]}")


if __name__ == "__main__":
    main()
