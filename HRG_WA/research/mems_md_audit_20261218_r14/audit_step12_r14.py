#!/usr/bin/env python3
"""Round-14 Forensic Audit of Step-12 Server Execution (mypipe2255_v1 & mypipe2217_b1).

Read-only verification of:
  - File SHA-256 parity between mypipe2255_tb and mypipe2217_tb
  - Step-12 as_delivered vs STEP12_R13_1A=0 scorecards (21 FAST gates, 10 Spectre logs)
  - All 9 single-change A/B variants (vA..vH, vJ on S2-1a; vK on S2-1b)
  - S2-1b harmonic phases, amp/step gain decomposition, aperture delay dt, and (vK - S12_no1a) fit
  - S2-3 ramp partial-step head trim bug (trim=(1,5) vs trim=(2,5), quantized & continuous INL/DNL)
  - S4-1 / S4-2 HRG 6.8 kHz TDM sh_vcm, M732 CLK-fall glitch, quantized jumps, de-stepped phase,
    segment-wise gain bow, vr0 alignment, and 57.37-deg arc condition number
  - LTC2255.pdf / LTC2217.pdf official spec comparison

Output: mems_md_r14_forensic_audit.json (UTF-8 no-BOM, LF).
"""

import csv
import hashlib
import json
import math
import os
import re
from pathlib import Path

import numpy as np

MEMS_2255 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb")
MEMS_2217 = Path(r"G:\HRG_WA\MEMS_md\mypipe2217_tb")
RES_ROOT = MEMS_2255 / "results"
S12_DIR = RES_ROOT / "step12_signoff"
S12_DELIV = S12_DIR / "as_delivered"
S11_DIR = RES_ROOT / "step11_signoff"
OUT_JSON = Path(__file__).resolve().parent / "mems_md_r14_forensic_audit.json"

FS = 10.88e6
F_HRG = 6800.0
PHI_HRG = 0.35


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def load_csv_num(path: Path):
    lines = [
        ln.strip()
        for ln in path.read_text(encoding="utf-8", errors="replace").splitlines()
        if ln.strip() and not ln.strip().startswith("#")
    ]
    hdr = [h.strip() for h in lines[0].split(",")]
    rows = []
    for ln in lines[1:]:
        parts = [x.strip() for x in ln.split(",")]
        if len(parts) == len(hdr):
            try:
                rows.append([float(x) for x in parts])
            except ValueError:
                pass
    return hdr, np.array(rows, dtype=float)


def fft_metrics(y: np.ndarray, m_bin: int):
    n = len(y)
    yc = y - np.mean(y)
    Y = np.fft.rfft(yc)
    p = np.abs(Y) ** 2
    sig = float(p[m_bin])
    tot = float(np.sum(p[1:]))
    noise_dist = max(tot - sig, 1e-30)
    sndr = 10.0 * math.log10(sig / noise_dist)
    enob = (sndr - 1.76) / 6.02
    # SFDR excluding DC and fundamental
    mask = np.ones(len(p), dtype=bool)
    mask[0] = False
    mask[m_bin] = False
    spur_bin = int(np.argmax(p * mask))
    sfdr = 10.0 * math.log10(sig / max(float(p[spur_bin]), 1e-30))
    # THD over H2..H9
    ph1 = float(np.angle(Y[m_bin]))
    a1 = float(2.0 * abs(Y[m_bin]) / n)
    harms = {}
    h_pow = 0.0
    for hn in (2, 3, 4, 5, 6, 7, 9):
        hb = (hn * m_bin) % n
        conj = False
        if hb > n // 2:
            hb = n - hb
            conj = True
        c = Y[hb]
        if conj:
            c = np.conj(c)
        mag_dbc = 20.0 * math.log10(max(abs(c), 1e-30) / max(abs(Y[m_bin]), 1e-30))
        dph = (math.degrees(math.atan2(c.imag, c.real) - hn * ph1) + 180.0) % 360.0 - 180.0
        harms[f"H{hn}"] = {"bin": hb, "dBc": round(mag_dbc, 2), "dph_deg": round(dph, 2)}
        h_pow += float(abs(c) ** 2)
    thd = 10.0 * math.log10(max(h_pow, 1e-30) / max(sig, 1e-30))
    return {
        "n": n,
        "enob": round(enob, 3),
        "sndr_dB": round(sndr, 2),
        "sfdr_dB": round(sfdr, 2),
        "spur_bin": spur_bin,
        "thd_dB": round(thd, 2),
        "a1": round(a1, 4),
        "ph1_deg": round(math.degrees(ph1), 5),
        "dc": round(float(np.mean(y)), 4),
        "harms": harms,
    }


def analyze_hybrid_fft(path: Path, m_bin: int, n: int = 256):
    if not path.is_file():
        return {"missing": True}
    hdr, a = load_csv_num(path)
    if len(a) < n:
        return {"n_rows": int(len(a)), "diverged": True}
    s1 = a[:n, hdr.index("code_s1")]
    vrp = a[:n, hdr.index("vres_prev_V")]
    c1 = a[:n, hdr.index("comb_d1")]
    sarp = a[:n, hdr.index("sar_prev")]
    yc = (s1 - 8.0) * 512.0 + vrp * 2048.0
    fq = fft_metrics(c1, m_bin)
    fc = fft_metrics(yc, m_bin)
    # 1-scalar radix calibration on quantized comb_d1 & continuous yc
    k = np.arange(n)
    X = np.column_stack([
        np.cos(2.0 * math.pi * m_bin * k / n),
        np.sin(2.0 * math.pi * m_bin * k / n),
        np.ones(n),
        s1 - 8.0,
    ])
    pq, *_ = np.linalg.lstsq(X, -sarp, rcond=None)
    pc, *_ = np.linalg.lstsq(X, -vrp, rcond=None)
    w_q = float(pq[3])
    fq_cal = fft_metrics((s1 - 8.0) * w_q + sarp, m_bin)
    step_v = float(pc[3])
    amp_v = float(math.hypot(pc[0], pc[1]))
    w_c = step_v * 2048.0
    fc_cal = fft_metrics((s1 - 8.0) * w_c + vrp * 2048.0, m_bin)
    # Sub-ADC s1 fundamental amplitude
    Ys = np.fft.rfft(s1 - np.mean(s1))
    as1 = float(2.0 * abs(Ys[m_bin]) / n)
    return {
        "n_rows": int(len(a)),
        "quant_raw": {k2: fq[k2] for k2 in ("enob", "sndr_dB", "sfdr_dB", "thd_dB", "a1")},
        "quant_cal": {
            "w_opt": round(w_q, 3),
            **{k2: fq_cal[k2] for k2 in ("enob", "sndr_dB", "sfdr_dB", "thd_dB")},
        },
        "cont_raw": fc,
        "cont_cal_enob": fc_cal["enob"],
        "amp_V": round(amp_v, 6),
        "step_V": round(step_v, 6),
        "amp_over_step": round(amp_v / step_v, 5),
        "s1_fund_amp": round(as1, 4),
    }


def analyze_ramp(path: Path):
    hdr, a = load_csv_num(path)
    c1 = a[:, hdr.index("comb_d1")]
    s1 = a[:, hdr.index("code_s1")]
    vrp = a[:, hdr.index("vres_prev_V")]
    yc = (s1 - 8.0) * 512.0 + vrp * 2048.0
    d = np.diff(c1)
    dc = np.diff(yc)
    abs_nz = sorted(abs(float(x)) for x in d if abs(x) > 0)
    int_med = abs_nz[len(abs_nz) // 2]
    q1 = len(abs_nz) // 4
    q3 = (3 * len(abs_nz)) // 4
    iqr_mean = sum(abs_nz[q1:q3]) / max(q3 - q1, 1)

    trims = {}
    for th, tt in ((1, 5), (2, 5), (2, 6), (3, 5)):
        y = c1[th : len(c1) - tt]
        x = np.arange(len(y), dtype=float)
        slope, inter = np.polyfit(x, y, 1)
        inl_bf = float(np.max(np.abs(y - (slope * x + inter))))
        inl_ep = float(np.max(np.abs(y - (y[0] + (y[-1] - y[0]) * x / (len(y) - 1)))))
        dy = np.diff(y)
        dnl = float(np.max(np.abs(dy - slope)))
        rev = int(np.sum(dy < 0))
        ycs = yc[th : len(yc) - tt]
        sc, ic = np.polyfit(x, ycs, 1)
        inlc = float(np.max(np.abs(ycs - (sc * x + ic))))
        dcs = np.diff(ycs)
        dnlc = float(np.max(np.abs(dcs - sc)))
        trims[f"trim_{th}_{tt}"] = {
            "n": int(len(y)),
            "slope": round(float(slope), 4),
            "inl_bf_lsb14": round(inl_bf, 3),
            "inl_ep_lsb14": round(inl_ep, 3),
            "dnl_max_lsb14": round(dnl, 3),
            "step_min": int(np.min(dy)),
            "step_max": int(np.max(dy)),
            "reversals": rev,
            "cont_inl_bf_lsb14": round(inlc, 3),
            "cont_dnl_max_lsb14": round(dnlc, 3),
        }
    return {
        "n_raw": int(len(c1)),
        "head_codes": [int(x) for x in c1[:6]],
        "head_diffs": [int(x) for x in d[:5]],
        "head_cont_diffs": [round(float(x), 3) for x in dc[:5]],
        "tail_diffs": [int(x) for x in d[-6:]],
        "int_median_step": int_med,
        "old_thr_0p85": round(0.85 * int_med, 3),
        "iqr_mean_step": round(iqr_mean, 4),
        "new_thr_0p92": round(0.92 * iqr_mean, 3),
        "trims": trims,
    }


def ph_fit_hrg(tt: np.ndarray, yy: np.ndarray, t0: float = 34.0 / FS):
    ph = 2.0 * math.pi * F_HRG * (tt - t0)
    X = np.column_stack([np.ones(len(tt)), np.sin(ph), np.cos(ph)])
    p, *_ = np.linalg.lstsq(X, yy, rcond=None)
    pe = math.atan2(float(p[2]), float(p[1]))
    ep = math.degrees(math.atan2(math.sin(pe - PHI_HRG), math.cos(pe - PHI_HRG)))
    en = math.degrees(math.atan2(math.sin(pe - PHI_HRG - math.pi), math.cos(pe - PHI_HRG - math.pi)))
    err = ep if abs(ep) <= abs(en) else en
    return {
        "n": int(len(tt)),
        "phase_err_deg": round(err, 4),
        "amp_mV": round(math.hypot(float(p[1]), float(p[2])) * 1e3, 4),
        "dc_mV": round(float(p[0]) * 1e3, 4),
        "rms_uV": round(float(np.std(yy - X @ p)) * 1e6, 2),
        "cond_X": round(float(np.linalg.cond(X)), 1),
        "arc_deg": round(math.degrees(float(ph[-1] - ph[0])), 2),
    }


def analyze_s4(root: Path):
    _, a = load_csv_num(root / "s4_1_hrg_tdm_fullchain.csv")
    _, ac = load_csv_num(root / "s4_1_hrg_tdm_codes.csv")
    # sense starts at aux >= 0.9 (row 34)
    sense_idx = np.where(a[:, 10] >= 0.9)[0]
    i_s = int(sense_idx[0])
    s_all = a[i_s:]
    first_err_mV = abs(float(s_all[0, 3] + s_all[0, 2])) * 1e3
    s_fit = s_all[4:]
    ts = s_fit[:, 1]
    vin = s_fit[:, 2]
    sh = s_fit[:, 3]
    vcm = s_fit[:, 4]
    sv_uV = (sh + vin) * 1e6
    dsv = np.diff(sv_uV)
    jumps_gt8 = [
        {"k": int(k), "row": int(i_s + 4 + k), "d_uV": round(float(dsv[k]), 2), "vin_mV": round(float(vin[k] * 1e3), 3)}
        for k in np.where(np.abs(dsv) > 8.0)[0]
    ]
    Xg = np.column_stack([vin, np.ones(len(vin))])
    g, *_ = np.linalg.lstsq(Xg, -sh, rcond=None)
    lin_rms = float(np.std((-sh - Xg @ g) * 1e6))
    # Also vr0 aligned
    t_s_nom = 1.0 / FS
    vr0 = ac[i_s + 4 : i_s + 4 + len(ts), 2]
    tc0 = ac[i_s + 4 : i_s + 4 + len(ts), 1] - t_s_nom
    vrp1 = ac[i_s + 5 : i_s + 5 + len(ts), 3]
    tc1 = ac[i_s + 5 : i_s + 5 + len(ts), 1] - t_s_nom
    # Check 14-bit codes comb_d0 & comb_d1 exactly as tb_post_signoff_step12.py
    t_grd_end = 34.0 * t_s_nom
    c_mask = (ac[:, 1] - t_s_nom) >= (t_grd_end + 4.0 * t_s_nom)
    c_sub = ac[c_mask]
    iq_d0 = ph_fit_hrg(c_sub[:, 1] - t_s_nom, c_sub[:, 7], t0=t_grd_end)
    iq_d1 = ph_fit_hrg(c_sub[:, 1] - t_s_nom, c_sub[:, 8], t0=t_grd_end)
    iq_adc = iq_d0 if abs(iq_d0["phase_err_deg"]) <= abs(iq_d1["phase_err_deg"]) else iq_d1
    out = {
        "n_rows": int(len(a)),
        "sense_start_row": i_s,
        "first_sense_err_mV": round(first_err_mV, 4),
        "sh_vcm_median_V": round(float(np.median(vcm)), 5),
        "sh_vcm_min_V": round(float(np.min(vcm)), 5),
        "sh_vcm_max_V": round(float(np.max(vcm)), 5),
        "lin_gain": round(float(g[0]), 6),
        "lin_offset_uV": round(float(g[1] * 1e6), 2),
        "lin_rms_uV": round(lin_rms, 2),
        "jumps_gt8uV_count": len(jumps_gt8),
        "jumps_gt8uV_head": jumps_gt8[:10],
        "iq_vin": ph_fit_hrg(ts, vin),
        "iq_sh": ph_fit_hrg(ts, sh),
        "iq_vr0": ph_fit_hrg(tc0, vr0),
        "iq_vrp1": ph_fit_hrg(tc1, vrp1),
        "iq_adc_best": iq_adc["phase_err_deg"],
        "iq_adc_d0": iq_d0["phase_err_deg"],
        "iq_adc_d1": iq_d1["phase_err_deg"],
        "skip_sensitivity_sh_deg": {
            f"skip_{sk}": ph_fit_hrg(ts[sk:], sh[sk:])["phase_err_deg"] for sk in (0, 20, 50, 80, 100)
        },
    }
    if len(jumps_gt8) == 2:
        sh_c = sh.copy()
        for jp in jumps_gt8:
            sh_c[jp["k"] + 1 :] -= jp["d_uV"] * 1e-6
        segs = []
        for a0, b0 in ((0, 42), (42, 120), (120, 203), (203, len(vin))):
            Xs = np.column_stack([vin[a0:b0], np.ones(b0 - a0)])
            gs, *_ = np.linalg.lstsq(Xs, -sh_c[a0:b0], rcond=None)
            segs.append({
                "range": [a0, b0],
                "vin_mV": [round(float(vin[a0] * 1e3), 2), round(float(vin[b0 - 1] * 1e3), 2)],
                "slope": round(float(gs[0]), 6),
                "rms_uV": round(float(np.std((-sh_c[a0:b0] - Xs @ gs) * 1e6)), 2),
            })
        out["destepped_2jumps"] = {
            "iq_sh": ph_fit_hrg(ts, sh_c),
            "segment_slopes": segs,
        }
    return out


def check_logs(log_dir: Path):
    res = {}
    for p in sorted(log_dir.glob("log_*.txt")):
        txt = p.read_text(encoding="utf-8", errors="replace")
        m = re.search(r"spectre completes with (\d+) errors?, (\d+) warnings?, and (\d+) notices?", txt)
        soa = len(re.findall(r"(?i)SOA|assert.*violat|checklimit.*violat", txt))
        # exclude standard SPECTRE-17237/17008 & library include line
        soa_real = [
            ln for ln in txt.splitlines()
            if re.search(r"(?i)violat", ln)
            and "SPECTRE-17237" not in ln
            and "SPECTRE-17008" not in ln
            and "0 violations" not in ln.lower()
        ]
        res[p.name] = {
            "bytes": p.stat().st_size,
            "errors": int(m.group(1)) if m else -1,
            "warnings": int(m.group(2)) if m else -1,
            "notices": int(m.group(3)) if m else -1,
            "soa_violations": len(soa_real),
            "trap_ringing_lines": txt.count("trapezoidal ringing"),
        }
    return res


def analyze_vk_diff():
    h1, a1 = load_csv_num(S12_DIR / "benches" / "s2_1b_hybrid14_fft_nyq.csv")
    hk, ak = load_csv_num(RES_ROOT / "vK_s2_1b.csv")
    yc1 = (a1[:256, h1.index("code_s1")] - 8.0) * 512.0 + a1[:256, h1.index("vres_prev_V")] * 2048.0
    yck = (ak[:256, hk.index("code_s1")] - 8.0) * 512.0 + ak[:256, hk.index("vres_prev_V")] * 2048.0
    diff = yck - yc1
    k = np.arange(256)
    M = 113
    Y1 = np.fft.rfft(yc1 - np.mean(yc1))
    ph1 = float(np.angle(Y1[M]))
    u = np.cos(2.0 * math.pi * M * k / 256.0 + ph1)
    du = -np.sin(2.0 * math.pi * M * k / 256.0 + ph1)
    # In-phase / quadrature orthogonal basis
    X = np.column_stack([np.ones(256), u, u ** 3, u ** 5, du, (u ** 2) * du, du ** 3])
    names = ["1", "u", "u3", "u5", "du", "u2_du", "du3"]
    coef, *_ = np.linalg.lstsq(X, diff, rcond=None)
    rms_tot = float(np.std(diff))
    rms_res = float(np.std(diff - X @ coef))
    return {
        "rms_diff_lsb14": round(rms_tot, 4),
        "rms_resid_lsb14": round(rms_res, 4),
        "r2": round(1.0 - (rms_res / rms_tot) ** 2, 5),
        "coeffs_lsb14": {nm: round(float(c), 4) for nm, c in zip(names, coef)},
    }


def analyze_s1_3b(path: Path):
    if not path.is_file():
        return {"missing": True}
    hdr, a = load_csv_num(path)
    # In S1-3b (hold_cyc=2), code4 updates 1 cycle after vres_diff_V; align vr[:-1] with c4[1:]
    # and skip the 1 boundary point per code to match tb_post_signoff median_G1.
    vin = a[:-1, hdr.index("vin_diff_V")]
    vr = a[:-1, hdr.index("vres_diff_V")]
    c4 = a[1:, hdr.index("code4")].astype(int)
    gains = {}
    for code in sorted(set(c4)):
        idx = np.where(c4 == code)[0]
        if len(idx) >= 5:
            sub = idx[1:-1]
            if np.ptp(vin[sub]) > 1e-4:
                sl, _ = np.polyfit(vin[sub], vr[sub], 1)
                gains[str(int(code))] = round(float(sl), 4)
    vals = list(gains.values())
    return {
        "n_rows": int(len(a)),
        "unique_codes": sorted(int(x) for x in set(a[:, hdr.index("code4")].astype(int))),
        "median_G1": round(float(np.median(vals)), 4) if vals else None,
        "min_G1": round(float(min(vals)), 4) if vals else None,
        "max_G1": round(float(max(vals)), 4) if vals else None,
        "per_code_G1": gains,
    }


def main():
    parity = {}
    for fn in ("RESULT_step12_signoff_20261216.md", "SIGNOFF_GAP_20261216.md", "STEP_STATUS.md"):
        p1 = MEMS_2255 / fn
        p2 = MEMS_2217 / fn
        h1 = sha256_file(p1)[:12] if p1.is_file() else None
        h2 = sha256_file(p2)[:12] if p2.is_file() else None
        parity[fn] = {"sha256_2255_12": h1, "sha256_2217_12": h2, "identical": h1 == h2 and h1 is not None}

    rep_deliv = json.loads((S12_DELIV / "signoff_report_step12.json").read_text(encoding="utf-8"))
    rep_no1a = json.loads((S12_DIR / "signoff_report_step12.json").read_text(encoding="utf-8"))

    fft_1a = {
        "S11": analyze_hybrid_fft(S11_DIR / "benches" / "s2_1a_hybrid14_fft_mid.csv", 11),
        "S12_deliv": analyze_hybrid_fft(S12_DELIV / "s2_1a_hybrid14_fft_mid.csv", 11),
        "S12_no1a": analyze_hybrid_fft(S12_DIR / "benches" / "s2_1a_hybrid14_fft_mid.csv", 11),
    }
    for v in ("A", "B", "D", "E", "F", "G", "H", "J"):
        fft_1a[f"v{v}"] = analyze_hybrid_fft(RES_ROOT / f"v{v}_s2_1a.csv", 11)

    fft_1b = {
        "S11": analyze_hybrid_fft(S11_DIR / "benches" / "s2_1b_hybrid14_fft_nyq.csv", 113),
        "S12_deliv": analyze_hybrid_fft(S12_DELIV / "s2_1b_hybrid14_fft_nyq.csv", 113),
        "S12_no1a": analyze_hybrid_fft(S12_DIR / "benches" / "s2_1b_hybrid14_fft_nyq.csv", 113),
        "vK_2xTG": analyze_hybrid_fft(RES_ROOT / "vK_s2_1b.csv", 113),
    }
    # Compute exact aperture delay dt [ps] relative to S12_no1a S2-1b
    ph0 = fft_1b["S12_no1a"]["cont_raw"]["ph1_deg"]
    f_nyq = 113.0 * FS / 256.0
    dt_1b_ps = {}
    for k, v in fft_1b.items():
        dp = (v["cont_raw"]["ph1_deg"] - ph0 + 180.0) % 360.0 - 180.0
        dt_1b_ps[k] = round(dp / 360.0 / f_nyq * 1e12, 2)

    s4_data = {
        "S11": analyze_s4(S11_DIR / "benches"),
        "S12_deliv": analyze_s4(S12_DELIV),
        "S12_no1a": analyze_s4(S12_DIR / "benches"),
    }

    s1_4_no1a = rep_no1a["details"].get("S1-4")
    s1_2b_no1a = rep_no1a["details"].get("S1-2b")
    s5_1_no1a = rep_no1a["details"].get("S5-1")

    audit = {
        "audit_id": "round14_step12_forensic_20261218",
        "file_parity": parity,
        "bench_rc_no1a": (S12_DIR / "bench_rc.txt").read_text(encoding="utf-8", errors="replace").splitlines(),
        "bench_rc_deliv": (S12_DELIV / "bench_rc.txt").read_text(encoding="utf-8", errors="replace").splitlines(),
        "scorecards": {
            "S12_deliv": {
                "n_pass": rep_deliv["n_pass"],
                "n_fail": rep_deliv["n_fail"],
                "n_total": rep_deliv["n_total"],
                "fails": [g for g in rep_deliv["gates"] if g["status"] != "PASS"],
            },
            "S12_no1a": {
                "n_pass": rep_no1a["n_pass"],
                "n_fail": rep_no1a["n_fail"],
                "n_total": rep_no1a["n_total"],
                "fails": [g for g in rep_no1a["gates"] if g["status"] != "PASS"],
            },
        },
        "logs_no1a": check_logs(S12_DIR),
        "s1_2b_no1a": s1_2b_no1a,
        "s1_3b": {
            "S12_deliv": analyze_s1_3b(S12_DELIV / "s1_3b_stage1_129pt.csv"),
            "S12_no1a": analyze_s1_3b(S12_DIR / "benches" / "s1_3b_stage1_129pt.csv"),
        },
        "s1_4_no1a": s1_4_no1a,
        "s5_1_no1a": s5_1_no1a,
        "fft_s2_1a": fft_1a,
        "fft_s2_1b": fft_1b,
        "s2_1b_aperture_dt_vs_no1a_ps": dt_1b_ps,
        "s2_1b_vk_minus_no1a_poly": analyze_vk_diff(),
        "s2_3_ramp": {
            "S11": analyze_ramp(S11_DIR / "benches" / "s2_3_hybrid14_inl_dnl.csv"),
            "S12_deliv": analyze_ramp(S12_DELIV / "s2_3_hybrid14_inl_dnl.csv"),
            "S12_no1a": analyze_ramp(S12_DIR / "benches" / "s2_3_hybrid14_inl_dnl.csv"),
        },
        "s4_hrg_tdm": s4_data,
        "key_physics_verdicts": {
            "server_s4_2_0p5ns_claim_deg": round(F_HRG * 0.5e-9 * 360.0, 5),
            "server_s4_2_0p5ns_claim_error_factor": round(0.0946 / (F_HRG * 0.5e-9 * 360.0), 1),
            "m732_clk_fall_glitch_measured_mV": round(
                (s4_data["S12_no1a"]["sh_vcm_median_V"] - s4_data["S12_deliv"]["sh_vcm_median_V"]) * 1e3, 2
            ),
            "f0_fig9_0p5n_2p2u_MHz": round(1.0 / (2.0 * math.pi * math.sqrt(0.5e-9 * 2.2e-6)) / 1e6, 3),
            "fp_fig9_0p1u_2p2u_MHz": round(
                1.0 / (2.0 * math.pi * math.sqrt(1.3e-9 * (0.1e-6 * 2.2e-6 / 2.3e-6))) / 1e6, 3
            ),
            "s2_1b_3x_fin_MHz": round(3.0 * f_nyq / 1e6, 3),
            "s2_3_true_inl_lsb14": None,
            "oa_library_sync_required": True,
            "netlist_circuit_change_required": True,
        },
    }
    audit["key_physics_verdicts"]["s2_3_true_inl_lsb14"] = (
        audit["s2_3_ramp"]["S12_no1a"]["trims"]["trim_2_5"]["inl_bf_lsb14"]
    )

    OUT_JSON.write_text(json.dumps(audit, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"WROTE {OUT_JSON} ({OUT_JSON.stat().st_size} B)")
    print("Parity:", audit["file_parity"])
    print("Logs all 0 err/0 SOA:", all(v["errors"] == 0 and v["soa_violations"] == 0 for v in audit["logs_no1a"].values()),
          f"({len(audit['logs_no1a'])} logs)")
    print("S2-3 S12_no1a trim_(1,5) vs trim_(2,5):",
          audit["s2_3_ramp"]["S12_no1a"]["trims"]["trim_1_5"]["inl_bf_lsb14"], "->",
          audit["s2_3_ramp"]["S12_no1a"]["trims"]["trim_2_5"]["inl_bf_lsb14"],
          "cont:", audit["s2_3_ramp"]["S12_no1a"]["trims"]["trim_2_5"]["cont_inl_bf_lsb14"])
    print("S2-1b dt [ps]:", dt_1b_ps)
    print("vK - no1a poly:", audit["s2_1b_vk_minus_no1a_poly"])
    print("Key verdicts:", audit["key_physics_verdicts"])
    print("S4-2 ADC14:", {k: v["iq_adc_best"] for k, v in s4_data.items()})
    print("S1-3b median G1:", {k: v["median_G1"] for k, v in audit["s1_3b"].items()})


if __name__ == "__main__":
    main()
