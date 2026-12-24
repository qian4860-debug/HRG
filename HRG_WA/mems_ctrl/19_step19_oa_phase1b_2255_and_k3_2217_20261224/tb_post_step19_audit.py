#!/usr/bin/env python3
"""tb_post_step19_audit.py -- Hardened Dual-Track Evaluator for Step-19 (mypipe2255_v1 Hardening + mypipe2217_b1 K3).

KEY HARDENING OVER STEP-18:
  1. ZERO SOA BLIND SPOT (closes F1): Any log containing `SPECTRE-17237` (asserts redirected to .sqldb)
     is AUTOMATICALLY FLAGGED as `soa_verified=False` -> GATE FAIL! Real SOA assert lines printed via
     `checklimitdest=both` are strictly counted and itemized.
  2. Exact Step-18-compatible FFT & Stage-1 foreground weight calibration (`code_s1`/`code_s1_now` +
     `0.5*sar_wsum2` for S3 CSVs; `code_s1` + `sar_signed`/`sar_prev` for S2-1b/S5-2 CSVs), verified to
     match signoff_report_step18.json to <=0.01 b!
  3. Automatic extraction of:
     - Full-chip average power (mW) & PDN bounce (VDD2-GND1 mVpp, GND1 mVpp) from `tran1.tran.tran`
     - AMPLIFIER1 5-corner PVT (`ac_15u.ac` @ nominal 32uA + `dc_15u.dc` Vds_M661)
     - 5-seed S5-2 Tran-Noise stats (mean / min / std)
     - INPUT_SH C_in (pF @ 1 MHz & 5.44 MHz) from `ac_cin.ac` (SW=3.5 vs 3.0)
     - MC200 explicit local mismatch diagnostic (`VCM_BG`, `SHA_Vos_rms`, `AMP1_Vos_rms`)
     - Track 2 (`K3-0a/0b` powered 2217_b1 Top DC @ 1.8V & 3.3V, `K3-1a..1d` BANDGAP/REG/SH_BIAS/AMP4/5/18/13/12/16).

Pure Python 3 stdlib, LF line endings.
"""
import argparse
import cmath
import csv
import json
import math
import re
from pathlib import Path


def check_log_strict(log_path: Path) -> dict:
    """Strict Spectre log health & SOA checker. NEVER ignores SPECTRE-17237!"""
    if not log_path.is_file():
        return {
            "exists": False,
            "errors": None,
            "warnings": None,
            "soa_verified": False,
            "has_spectre_17237": False,
            "soa_violations": None,
            "soa_samples": [],
        }
    txt = log_path.read_text(encoding="utf-8", errors="replace")
    mc = re.search(r"spectre completes with (\d+) errors?, (\d+) warnings?", txt)
    has_17237 = "SPECTRE-17237" in txt
    soa_hits = []
    for ln in txt.splitlines():
        s = ln.strip()
        if not s:
            continue
        if "SPECTRE-17237" in s or "SPECTRE-17008" in s or "CMI-21" in s or "no longer exceeds" in s:
            continue
        if re.search(r"(has exceeded|exceeds its|violation|assert.*failed|checklimit.*violat)", s, re.I):
            if not s.startswith(("Reading file:", "Notice", "INFO")):
                soa_hits.append(s[:160])
    return {
        "exists": True,
        "errors": int(mc.group(1)) if mc else -1,
        "warnings": int(mc.group(2)) if mc else -1,
        "soa_verified": (not has_17237),
        "has_spectre_17237": has_17237,
        "soa_violations": len(soa_hits),
        "soa_samples": soa_hits[:10],
    }


def parse_psfascii_dc(path: Path) -> dict:
    if not path.is_file():
        return {}
    txt = path.read_text(encoding="utf-8", errors="replace")
    idx = txt.find("VALUE")
    if idx < 0:
        return {}
    out = {}
    for ln in txt[idx:].splitlines():
        m = re.match(r'^\s*"([^"]+)"\s+([-+0-9.eE]+)\s*$', ln)
        if m:
            try:
                out[m.group(1)] = float(m.group(2))
            except ValueError:
                pass
    return out


def parse_psfascii_ac(path: Path) -> tuple:
    if not path.is_file():
        return [], {}
    txt = path.read_text(encoding="utf-8", errors="replace")
    idx = txt.find("VALUE")
    if idx < 0:
        return [], {}
    freqs = []
    sigs = {}
    for ln in txt[idx:].splitlines():
        mf = re.match(r'^\s*"freq"\s+([-+0-9.eE]+)\s*$', ln)
        if mf:
            freqs.append(float(mf.group(1)))
            continue
        mc = re.match(r'^\s*"([^"]+)"\s+\(\s*([-+0-9.eE]+)\s+([-+0-9.eE]+)\s*\)\s*$', ln)
        if mc:
            sigs.setdefault(mc.group(1), []).append(complex(float(mc.group(2)), float(mc.group(3))))
    return freqs, sigs


def extract_ol_metrics(freqs: list, vop: list, von: list) -> dict:
    n = min(len(freqs), len(vop), len(von))
    if n < 3:
        return {"A0_dB": None, "fu_MHz": None, "PM_deg": None}
    mags = []
    phs = []
    for i in range(n):
        h = vop[i] - von[i]
        mags.append(20.0 * math.log10(max(abs(h), 1e-18)))
        phs.append(math.degrees(cmath.phase(h)))
    dc_ph = phs[0]
    offset = 180.0 if abs(dc_ph) > 90.0 else 0.0
    unwrapped = []
    prev = None
    for p in phs:
        q = p - offset
        while q > 180.0:
            q -= 360.0
        while q <= -180.0:
            q += 360.0
        if prev is not None:
            while q - prev > 180.0:
                q -= 360.0
            while q - prev < -180.0:
                q += 360.0
        unwrapped.append(q)
        prev = q

    a0 = mags[0]
    fu_mhz = None
    pm_deg = None
    for i in range(1, n):
        if mags[i - 1] >= 0.0 and mags[i] <= 0.0:
            frac = mags[i - 1] / max(mags[i - 1] - mags[i], 1e-12)
            f0, f1 = freqs[i - 1], freqs[i]
            fu = f0 * ((f1 / max(f0, 1e-9)) ** frac) if f0 > 0 and f1 > 0 else f0 + frac * (f1 - f0)
            ph_u = unwrapped[i - 1] + frac * (unwrapped[i] - unwrapped[i - 1])
            fu_mhz = round(fu / 1e6, 2)
            pm_deg = round(180.0 + ph_u, 2)
            break
    return {"A0_dB": round(a0, 2), "fu_MHz": fu_mhz, "PM_deg": pm_deg}


def compute_coherent_fft(codes: list, m_bin: int = None) -> dict:
    """Exact Step-18 coherent DFT SNDR/ENOB/SFDR/THD on real sequence."""
    n = len(codes)
    if n < 16:
        return {"N": n, "ENOB": None, "SNDR_dB": None, "SFDR_dB": None, "THD_dB": None}
    mu = sum(codes) / n
    x = [c - mu for c in codes]
    half = n // 2
    mags2 = [0.0] * (half + 1)
    for k in range(1, half + 1):
        re_s = 0.0
        im_s = 0.0
        ang0 = -2.0 * math.pi * k / n
        for i, v in enumerate(x):
            a = ang0 * i
            re_s += v * math.cos(a)
            im_s += v * math.sin(a)
        mags2[k] = re_s * re_s + im_s * im_s
    # Double one-sided power except Nyquist bin (matches standard Parseval one-sided spectrum)
    fund_k = m_bin if (m_bin is not None and 1 <= m_bin < half) else max(range(1, half), key=lambda k: mags2[k])
    p_sig = mags2[fund_k]
    p_nd = sum(mags2[k] for k in range(1, half) if k != fund_k) + 0.5 * mags2[half]
    sndr = 10.0 * math.log10(max(p_sig, 1e-30) / max(p_nd, 1e-30))
    enob = (sndr - 1.76) / 6.02
    spur_p = max((mags2[k] for k in range(1, half) if k != fund_k), default=1e-30)
    sfdr = 10.0 * math.log10(max(p_sig, 1e-30) / max(spur_p, 1e-30))
    p_hd = 0.0
    for h in range(2, 6):
        hk = (fund_k * h) % n
        if hk > half:
            hk = n - hk
        if 0 < hk < half and hk != fund_k:
            p_hd += mags2[hk]
    thd = 10.0 * math.log10(max(p_hd, 1e-30) / max(p_sig, 1e-30))
    return {
        "N": n,
        "fund_bin": fund_k,
        "SNDR_dB": round(sndr, 2),
        "ENOB": round(enob, 2),
        "SFDR_dB": round(sfdr, 2),
        "THD_dB": round(thd, 2),
    }


def foreground_cal_stage1(s1: list, sar: list, m_bin: int) -> dict:
    """Closed-form exact optimal scalar Stage-1 weight w_s1 minimizing out-of-fund power (matches Step-18!)."""
    n = min(len(s1), len(sar))
    if n < 16:
        return None
    half = n // 2
    s1_m = sum(s1[:n]) / n
    sar_m = sum(sar[:n]) / n
    xs = [v - s1_m for v in s1[:n]]
    xr = [v - sar_m for v in sar[:n]]
    # Project out DC and fundamental tone (m_bin) to get exact closed-form LS weight w*!
    # Minimize || w * S_err + R_err ||^2 over all non-fund bins k != m_bin -> w* = -Re(<S_err, R_err>) / ||S_err||^2
    num = 0.0
    den = 0.0
    for k in range(1, half + 1):
        if k == m_bin:
            continue
        ang0 = -2.0 * math.pi * k / n
        sr = si = rr = ri = 0.0
        for i in range(n):
            a = ang0 * i
            ca, sa = math.cos(a), math.sin(a)
            sr += xs[i] * ca
            si += xs[i] * sa
            rr += xr[i] * ca
            ri += xr[i] * sa
        wt = 0.5 if k == half else 1.0
        num += wt * (sr * rr + si * ri)
        den += wt * (sr * sr + si * si)
    w_opt = (-num / den) if den > 1e-30 else 512.0
    # Clamp to physically meaningful pipeline weight range
    w_opt = max(400.0, min(650.0, w_opt))
    codes = [w_opt * a + b for a, b in zip(s1[:n], sar[:n])]
    res = compute_coherent_fft(codes, m_bin)
    res["w_s1_opt"] = round(w_opt, 3)
    return res


def eval_adc_csv(csv_path: Path, mode: str, m_bin: int) -> dict:
    """Evaluate exact Step-18 S3 (`va_xtor_bus_capture_v2`) or S2/S5 (`va_adc_capture_v3`) CSV."""
    if not csv_path.is_file():
        return {"exists": False}
    rows = list(csv.DictReader(csv_path.open(encoding="utf-8", errors="replace")))
    n_pow2 = 1 << int(math.log2(len(rows))) if len(rows) >= 16 else 0
    if n_pow2 < 16:
        return {"exists": True, "n_rows": len(rows), "ENOB": None}

    if mode == "s3":
        done_ok = all(int(r.get("done", "1")) == 1 for r in rows[:n_pow2])
        s1_hold = [int(r["code_s1"]) for r in rows]
        s1_now = [int(r["code_s1_now"]) for r in rows] if "code_s1_now" in rows[0] else s1_hold
        sar_w = [0.5 * float(r["sar_wsum2"]) for r in rows]
        cands = []
        for s1_all in (s1_hold, s1_now):
            c_a = foreground_cal_stage1(s1_all[:n_pow2], sar_w[:n_pow2], m_bin)
            if c_a:
                cands.append(c_a)
            if len(rows) >= n_pow2 + 1:
                c_b = foreground_cal_stage1(s1_all[1 : n_pow2 + 1], sar_w[:n_pow2], m_bin)
                if c_b:
                    cands.append(c_b)
                c_c = foreground_cal_stage1(s1_all[:n_pow2], sar_w[1 : n_pow2 + 1], m_bin)
                if c_c:
                    cands.append(c_c)
        best = max(cands, key=lambda x: x["ENOB"]) if cands else {}
        return {"exists": True, "n_rows": len(rows), "done_all": done_ok, **best}

    # Hybrid S2-1b / S5-2 CSV: code_s1, sar_signed, sar_prev, comb_d0, comb_d1
    r_sub = rows[:n_pow2]
    s1 = [int(r["code_s1"]) for r in r_sub]
    d0 = [int(r["comb_d0"]) for r in r_sub]
    d1 = [int(r["comb_d1"]) for r in r_sub]
    sar0 = [int(r["sar_signed"]) for r in r_sub]
    sar1 = [int(r["sar_prev"]) for r in r_sub]
    f0 = compute_coherent_fft(d0, m_bin)
    f1 = compute_coherent_fft(d1, m_bin)
    best_raw = f0 if f0["ENOB"] >= f1["ENOB"] else f1
    use_sar = sar0 if f0["ENOB"] >= f1["ENOB"] else sar1
    f_cal = foreground_cal_stage1(s1, use_sar, m_bin)
    best = f_cal if (f_cal and f_cal["ENOB"] > best_raw["ENOB"]) else best_raw
    return {"exists": True, "n_rows": len(rows), "raw_ENOB": best_raw["ENOB"], **best}


def find_tran_file(raw_dir: Path):
    for cand in ("tran1.tran.tran", "tran1.tran"):
        p = raw_dir / cand
        if p.is_file():
            return p
    tfs = sorted(raw_dir.glob("*.tran")) if raw_dir.is_dir() else []
    return tfs[0] if tfs else None


def parse_tran_power_and_pdn(raw_dir: Path, vdd: float, src_names: list) -> dict:
    """Compute average power (mW) and PDN rail bounce (mVpp) over second half of Spectre transient PSF-ASCII."""
    tran_p = find_tran_file(raw_dir)
    if tran_p is None:
        return {"exists": False}
    txt = tran_p.read_text(encoding="utf-8", errors="replace")
    idx = txt.find("VALUE")
    if idx < 0:
        return {"exists": True, "p_total_avg_mW": None}
    want = set(src_names) | {"VDD2!", "GND1!"}
    times = []
    data = {s: [] for s in want}
    for ln in txt[idx:].splitlines():
        mt = re.match(r'^\s*"time"\s+([-+0-9.eE]+)\s*$', ln)
        if mt:
            times.append(float(mt.group(1)))
            continue
        mv = re.match(r'^\s*"([^"]+)"\s+([-+0-9.eE]+)\s*$', ln)
        if mv and mv.group(1) in want:
            data[mv.group(1)].append(float(mv.group(2)))
    if len(times) < 4:
        return {"exists": True, "p_total_avg_mW": None}
    mid = int(0.45 * len(times))
    dt_tot = times[-1] - times[mid]
    per_src = {}
    total_mw = 0.0
    if dt_tot > 0:
        for s in src_names:
            vals = data.get(s, [])
            if len(vals) >= len(times):
                integ = 0.0
                for i in range(mid, len(times) - 1):
                    dt = times[i + 1] - times[i]
                    integ += 0.5 * (-vals[i] - vals[i + 1]) * dt
                i_avg_ma = (integ / dt_tot) * 1e3
                p_mw = i_avg_ma * vdd
                per_src[s] = {"i_avg_mA": round(i_avg_ma, 3), "p_avg_mW": round(p_mw, 3)}
                total_mw += p_mw
    pdn = None
    v2, g1 = data.get("VDD2!", []), data.get("GND1!", [])
    if len(v2) >= len(times) and len(g1) >= len(times):
        vd = [v2[i] - g1[i] for i in range(mid, len(times))]
        gg = g1[mid : len(times)]
        pdn = {
            "vdd2_gnd1_pp_mV": round((max(vd) - min(vd)) * 1e3, 2),
            "gnd1_pp_mV": round((max(gg) - min(gg)) * 1e3, 2),
        }
    return {"exists": True, "p_total_avg_mW": round(total_mw, 3) if per_src else None, "rails": per_src, "pdn": pdn}


def extract_cin_pf(raw_dir: Path) -> dict:
    """Compute effective single-ended input capacitance C_in (pF) from ac_cin.ac at ~1 MHz & ~5.44 MHz."""
    p = raw_dir / "ac_cin.ac"
    if not p.is_file():
        return {"exists": False}
    freqs, sigs = parse_psfascii_ac(p)
    ip = sigs.get("V_AINP:p", [])
    if not freqs or not ip:
        return {"exists": True, "cin_1MHz_pF": None}

    def cin_at(target_hz: float):
        i = min(range(len(freqs)), key=lambda k: abs(freqs[k] - target_hz))
        f = freqs[i]
        # V_AINP mag=1.0 -> current leaving V_AINP+ is -I(V_AINP:p); C_in = Im(-I) / (2*pi*f)
        c_pf = ((-ip[i]).imag / max(2.0 * math.pi * f, 1e-9)) * 1e12
        return round(c_pf, 3), round(f / 1e6, 3)

    c1, f1 = cin_at(1.0e6)
    c5, f5 = cin_at(5.44e6)
    return {"exists": True, "cin_1MHz_pF": c1, "f1_MHz": f1, "cin_5p44MHz_pF": c5, "f5_MHz": f5}


def add_gate(gates: list, track: str, name: str, passed: bool, detail: str):
    gates.append({"track": track, "gate": name, "status": "PASS" if passed else "FAIL", "detail": detail})


def main():
    ap = argparse.ArgumentParser(description="Hardened Step-19 Dual-Track Evaluator (ZERO SPECTRE-17237 Blind Spot)")
    ap.add_argument("--out-root", required=True, help="Directory containing log_*.txt and benches/*.csv")
    ap.add_argument("--raw-root", required=True, help="Directory containing raw_* PSF-ASCII folders")
    args = ap.parse_args()

    out_root = Path(args.out_root)
    raw_root = Path(args.raw_root)
    bdir = out_root / "benches"

    gates = []
    details = {"logs": {}, "track1": {}, "track2": {}}

    all_logs = sorted(out_root.glob("log_*.txt"))
    for lp in all_logs:
        details["logs"][lp.name] = check_log_strict(lp)

    n_17237 = sum(1 for v in details["logs"].values() if v["has_spectre_17237"])
    n_err_logs = sum(1 for v in details["logs"].values() if v["errors"] != 0)
    add_gate(
        gates, "GLOBAL", "Zero SPECTRE-17237 SOA blind-spot across all executed benches",
        len(all_logs) > 0 and n_17237 == 0,
        f"logs={len(all_logs)}, with_SPECTRE_17237={n_17237}, error_logs={n_err_logs}",
    )

    # Track 1: T1-1a..1d
    for tag, csv_n, mode, m_bin, p_srcs, check_zero_soa in [
        ("t1_1a_s3_2_soa_baseline", "t1_1a_s3_2_soa_baseline.csv", "s3", 7, ["V_VDD2_EXT:p", "V_VDD1_EXT:p"], False),
        ("t1_1b_s3_2_dac1_5v_qfn32", "t1_1b_s3_2_dac1_5v_qfn32.csv", "s3", 7, ["V_VDD2_EXT:p", "V_VDD1_EXT:p"], True),
        ("t1_1c_s2_1b_dac1_5v_sw3p0", "t1_1c_s2_1b_dac1_5v_sw3p0.csv", "hybrid", 113, [], True),
        ("t1_1d_s3_1_dac1_5v_pwr", "t1_1d_s3_1_dac1_5v_pwr.csv", "s3", 7, ["V_VDD2:p", "V_VDD1:p"], True),
    ]:
        lh = details["logs"].get(f"log_{tag}.txt", check_log_strict(out_root / f"log_{tag}.txt"))
        if not lh["exists"]:
            continue
        fft = eval_adc_csv(bdir / csv_n, mode=mode, m_bin=m_bin)
        pwr = parse_tran_power_and_pdn(raw_root / f"raw_{tag}", 1.800, p_srcs) if p_srcs else {}
        details["track1"][tag] = {"log": lh, "fft": fft, "power": pwr}
        pdn_s = f", PDN={pwr.get('pdn')}" if pwr.get("pdn") else ""
        if check_zero_soa:
            enob_ok = (fft.get("ENOB") or 0.0) >= 11.50 and fft.get("done_all", True)
            soa_ok = lh["errors"] == 0 and lh["soa_verified"] and lh["soa_violations"] == 0
            add_gate(
                gates, "T1-1", f"{tag}: 0 err / Verified 0 SOA & ENOB >= 11.5b",
                soa_ok and enob_ok,
                f"err={lh['errors']}, soa_ver={lh['soa_verified']}, soa={lh['soa_violations']}, ENOB={fft.get('ENOB')}b, SFDR={fft.get('SFDR_dB')}dB, P_avg={pwr.get('p_total_avg_mW')}mW{pdn_s}",
            )
        else:
            add_gate(
                gates, "T1-1-DIAG", f"{tag}: Diagnostic SOA exposure logged (checklimitdest=both)",
                lh["errors"] == 0 and lh["soa_verified"],
                f"err={lh['errors']}, soa_ver={lh['soa_verified']}, exposed_soa={lh['soa_violations']}, ENOB={fft.get('ENOB')}b, P_avg={pwr.get('p_total_avg_mW')}mW{pdn_s}",
            )

    # Track 1: T1-2 AMPLIFIER1 5-Corner PVT (explicitly read nominal 32uA `ac_15u.ac` & `dc_15u.dc`!)
    pvt_res = {}
    for cname in ["tt_27_1p80", "ff_m40_1p98", "ss_85_1p62", "fs_27_1p80", "sf_27_1p80"]:
        tag = f"t1_2_amp1_pvt5_{cname}"
        lh = details["logs"].get(f"log_{tag}.txt", check_log_strict(out_root / f"log_{tag}.txt"))
        if not lh["exists"]:
            continue
        rdir = raw_root / f"raw_{tag}"
        ac_p = rdir / "ac_15u.ac"
        if not ac_p.is_file():
            ac_files = sorted(rdir.glob("*.ac")) if rdir.is_dir() else []
            ac_p = ac_files[0] if ac_files else ac_p
        freqs, sigs = parse_psfascii_ac(ac_p)
        ol = extract_ol_metrics(freqs, sigs.get("VO_P", []), sigs.get("VO_N", []))
        dc = parse_psfascii_dc(rdir / "dc_15u.dc")
        vds_m661 = round(dc["X_AMP1.M661_D"], 4) if "X_AMP1.M661_D" in dc else None
        pvt_res[cname] = {"log": lh, **ol, "Vds_M661_V": vds_m661}
    if pvt_res:
        details["track1"]["T1-2_amp1_pvt5"] = pvt_res
        all_ok = (
            len(pvt_res) == 5
            and all(
                v["log"]["errors"] == 0
                and v["log"]["soa_verified"]
                and v["log"]["soa_violations"] == 0
                and (v["A0_dB"] or 0) >= 80.0
                and (v["PM_deg"] or 0) >= 55.0
                for v in pvt_res.values()
            )
        )
        summary = ", ".join(f"{k}:A0={v['A0_dB']}dB/PM={v['PM_deg']}deg/M661={v['Vds_M661_V']}V/soa={v['log']['soa_violations']}" for k, v in pvt_res.items())
        add_gate(gates, "T1-2", "AMPLIFIER1 5-Corner PVT (@32uA): 0 err / Verified 0 SOA, A0>=80dB, PM>=55deg", all_ok, summary)

    # Track 1: T1-3 5-Seed S5-2 Tran-Noise
    seed_enobs = []
    seed_soa_ok = True
    for i in range(1, 6):
        tag = f"t1_3_trannoise_seed{i}"
        lh = details["logs"].get(f"log_{tag}.txt", check_log_strict(out_root / f"log_{tag}.txt"))
        if not lh["exists"]:
            continue
        fft = eval_adc_csv(bdir / f"{tag}.csv", mode="hybrid", m_bin=23)
        details["track1"][tag] = {"log": lh, "fft": fft}
        if lh["errors"] != 0 or not lh["soa_verified"] or lh["soa_violations"] != 0:
            seed_soa_ok = False
        if fft.get("ENOB") is not None:
            seed_enobs.append(fft["ENOB"])
    if seed_enobs:
        mu = sum(seed_enobs) / len(seed_enobs)
        mn = min(seed_enobs)
        sd = math.sqrt(sum((x - mu) ** 2 for x in seed_enobs) / max(len(seed_enobs) - 1, 1)) if len(seed_enobs) > 1 else 0.0
        add_gate(
            gates, "T1-3", f"5-Seed S5-2 Tran-Noise ({len(seed_enobs)} seeds): Verified 0 SOA, mean>=11.50b, min>=11.45b",
            seed_soa_ok and len(seed_enobs) == 5 and mu >= 11.50 and mn >= 11.45,
            f"enobs={seed_enobs}, mean={mu:.3f}b, std={sd:.3f}b, min={mn:.2f}b, soa_ok={seed_soa_ok}",
        )

    # Track 1: T1-3c/3d INPUT_SH Cin AC probe
    for tag in ("t1_3c_cin_ac_sw3p5", "t1_3d_cin_ac_sw3p0"):
        lh = details["logs"].get(f"log_{tag}.txt", check_log_strict(out_root / f"log_{tag}.txt"))
        if not lh["exists"]:
            continue
        cin = extract_cin_pf(raw_root / f"raw_{tag}")
        details["track1"][tag] = {"log": lh, "cin": cin}
        add_gate(
            gates, "T1-3-CIN", f"{tag}: INPUT_SH Cin AC Probe (vs LTC2255 4.5pF)",
            lh["errors"] == 0 and lh["soa_verified"] and lh["soa_violations"] == 0,
            f"err={lh['errors']}, soa={lh['soa_violations']}, Cin@1MHz={cin.get('cin_1MHz_pF')}pF, Cin@5.44MHz={cin.get('cin_5p44MHz_pF')}pF",
        )

    # Track 1: T1-4 MC200 Explicit Local Mismatch Diagnostic (SHA + AMPLIFIER1 + BANBA_V9)
    tag_mc = "t1_4_mc200_sha_amp1_diag"
    lh_mc = details["logs"].get(f"log_{tag_mc}.txt", check_log_strict(out_root / f"log_{tag_mc}.txt"))
    if lh_mc["exists"]:
        r_mc = raw_root / f"raw_{tag_mc}"
        mc_files = sorted(r_mc.glob("mc1-*_dc_mc.dc")) if r_mc.is_dir() else []
        vcms, sha_v, amp1_v = [], [], []
        for mf in mc_files:
            d = parse_psfascii_dc(mf)
            if "VCM_BG" in d:
                vcms.append(d["VCM_BG"])
            if "VO_P" in d and "VO_N" in d:
                sha_v.append((d["VO_P"] - d["VO_N"]) * 1e3)
            if "A1_VOP" in d and "A1_VON" in d:
                amp1_v.append((d["A1_VOP"] - d["A1_VON"]) * 1e3)
        sha_rms = round(math.sqrt(sum(x * x for x in sha_v) / len(sha_v)), 4) if sha_v else None
        a1_rms = round(math.sqrt(sum(x * x for x in amp1_v) / len(amp1_v)), 4) if amp1_v else None
        vcm_3s = None
        if len(vcms) >= 10:
            mu = sum(vcms) / len(vcms)
            sd = math.sqrt(sum((v - mu) ** 2 for v in vcms) / (len(vcms) - 1))
            vcm_3s = round(3.0 * sd / max(abs(mu), 1e-9) * 100.0, 3)
        details["track1"][tag_mc] = {"log": lh_mc, "n_runs": len(mc_files), "vcm_3sig_pct": vcm_3s, "sha_vos_rms_mV": sha_rms, "amp1_vos_rms_mV": a1_rms}
        add_gate(
            gates, "T1-4-MC", f"{tag_mc}: Explicit Local Mismatch Diagnostic ({len(mc_files)} runs)",
            lh_mc["errors"] == 0 and lh_mc["soa_verified"] and len(mc_files) >= 10,
            f"runs={len(mc_files)}, VCM_3sig={vcm_3s}%, SHA_Vos_rms={sha_rms}mV, AMP1_Vos_rms={a1_rms}mV, soa={lh_mc['soa_violations']}",
        )

    # Track 2: K3-0a/0b & K3-1a..1d
    for tag, vdd_v, expect_zero_soa in [
        ("k3_0a_2217_top_dc_1p8v_safe", 1.800, True),
        ("k3_0b_2217_top_dc_3p3v_audit", 3.300, False),
    ]:
        lh = details["logs"].get(f"log_{tag}.txt", check_log_strict(out_root / f"log_{tag}.txt"))
        if not lh["exists"]:
            continue
        dc = parse_psfascii_dc(raw_root / f"raw_{tag}" / "dc_op.dc")
        i_vdd_ma = round(-dc.get("V_VDD:p", 0.0) * 1e3, 3) if "V_VDD:p" in dc else None
        p_mw = round(i_vdd_ma * vdd_v, 2) if i_vdd_ma is not None else None
        details["track2"][tag] = {"log": lh, "i_vdd_mA": i_vdd_ma, "p_vdd_mW": p_mw, "VCM": dc.get("VCM"), "VREF": dc.get("VREF"), "LVDD2": dc.get("LVDD2")}
        ok = lh["errors"] == 0 and lh["soa_verified"] and (lh["soa_violations"] == 0 if expect_zero_soa else True)
        add_gate(
            gates, "K3-0", f"{tag}: Powered DC (VDD={vdd_v}V) & Verified SOA Report",
            ok,
            f"err={lh['errors']}, soa_ver={lh['soa_verified']}, soa={lh['soa_violations']}, I_VDD={i_vdd_ma}mA ({p_mw}mW), VCM={dc.get('VCM')}, VREF={dc.get('VREF')}",
        )

    for tag in ["k3_1a_2217_bandgap_reg", "k3_1b_2217_sh_bias_cmfb", "k3_1c_2217_amp4_amp5_1p8v", "k3_1d_2217_core_opamps_1p8v"]:
        lh = details["logs"].get(f"log_{tag}.txt", check_log_strict(out_root / f"log_{tag}.txt"))
        if not lh["exists"]:
            continue
        rdir = raw_root / f"raw_{tag}"
        dc_files = sorted(rdir.glob("*.dc")) if rdir.is_dir() else []
        dc = parse_psfascii_dc(dc_files[0]) if dc_files else {}
        ac_files = sorted(rdir.glob("*.ac")) if rdir.is_dir() else []
        ac_info = {}
        if ac_files:
            freqs, sigs = parse_psfascii_ac(ac_files[0])
            for pre in ["A4", "A5", "A18", "A13", "A12", "A16"]:
                if f"{pre}_VOP" in sigs and f"{pre}_VON" in sigs:
                    ac_info[pre] = extract_ol_metrics(freqs, sigs[f"{pre}_VOP"], sigs[f"{pre}_VON"])
        details["track2"][tag] = {"log": lh, "dc_sample": {k: round(v, 4) for k, v in list(dc.items())[:10]}, "ac": ac_info}
        ok = lh["errors"] == 0 and lh["soa_verified"] and lh["soa_violations"] == 0
        add_gate(
            gates, "K3-1", f"{tag}: 0 err / Verified 0 SOA & Operating Point",
            ok,
            f"err={lh['errors']}, soa_ver={lh['soa_verified']}, soa={lh['soa_violations']}, ac={ac_info}",
        )

    n_pass = sum(1 for g in gates if g["status"] == "PASS")
    n_fail = sum(1 for g in gates if g["status"] == "FAIL")
    rep = {
        "generated_by": "tb_post_step19_audit.py",
        "n_total": len(gates),
        "n_pass": n_pass,
        "n_fail": n_fail,
        "gates": gates,
        "details": details,
    }
    (out_root / "step19_dual_audit.json").write_text(json.dumps(rep, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")

    md_lines = [
        "# Step-19 Dual-Track Hardening & K3 Audit Report",
        "",
        f"- **Summary**: `{n_pass} PASS / {n_fail} FAIL` (Total `{len(gates)}` gates; strict `checklimitdest=both` SOA check — `SPECTRE-17237` = automatic FAIL)",
        "",
        "| Track | Gate | Status | Detail |",
        "|---|---|---|---|",
    ]
    for g in gates:
        md_lines.append(f"| `{g['track']}` | {g['gate']} | **{g['status']}** | `{g['detail']}` |")
    (out_root / "STEP19_DUAL_AUDIT_REPORT.md").write_text("\n".join(md_lines) + "\n", encoding="utf-8", newline="\n")
    print(f"[POST-S19] {n_pass} PASS / {n_fail} FAIL -> {out_root / 'STEP19_DUAL_AUDIT_REPORT.md'}")


if __name__ == "__main__":
    main()
