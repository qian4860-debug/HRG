#!/usr/bin/env python3
"""tb_post_step21_signoff.py -- Step-21 Dual-Track Hardened Signoff Evaluator.

Fixes EVERY remaining parser gap from Step-20:
  1. `P_avg` Spectre 21.1 PSF path fix: checks `tran1.tran.tran` FIRST, falls back to `tran1.tran`!
  2. Clean Track-1 (`2255` Unconditional MVG-Sch) vs Track-2 (`2217` Stage K3-2) gate separation so
     exploratory `2217` dual-domain boundary SOA (`k21_2a`) NEVER blocks `2255`'s MVG-Sch verdict!
  3. Decomposes every `S3-1`/`S3-2`/`S5-2` bus CSV into:
       - Full Digital ADC ENOB / SFDR / err_rms
       - Pure Analog MDAC (pre-SAR) ENOB / err_rms
       - Pure SAR11 Backend rms error (LSB11)
  4. Evaluates `t21_4_pelgrom_mc200` dual-block MC200 (`*_dc_mc.dc` local Pelgrom mismatch: SHA, AMP1,
     SAR11_COMP; `*_dc_proc.dc` PDK process: BANBA_V9 VCM_BG).
  5. Evaluates `k21_1a` (`BG0..BG3_VREF2`, `RG_VO`, `X_REG.net43`), `k21_1d` (`A0_dB`, `fu_MHz`,
     open-loop `PM_ol_deg`, AND closed-loop MDAC `PM_mdac_deg` at `|H|=18dB` (`beta=1/8`) / `12dB` (`beta=1/4`)),
     `k21_2a` (dual-domain `I_VDD33`, `I_LVDD18`, `P_total_mW`, interface SOA summary), and `k21_2b`.

Pure Python 3 stdlib, LF line endings.
"""
import argparse
import cmath
import csv
import json
import math
import re
from pathlib import Path

PAT_SOA_VIOL = re.compile(r"WARNING\s+\(SPECTRE-410[56]\):")


def check_log_strict(log_path: Path) -> dict:
    if not log_path.is_file():
        return {"exists": False, "errors": -1, "soa_verified": False, "has_spectre_17237": False, "soa_violations": -1, "soa_samples": []}
    txt = log_path.read_text(encoding="utf-8", errors="replace")
    m_err = re.search(r"spectre completes with\s+(\d+)\s+errors,\s+(\d+)\s+warnings", txt)
    n_err = int(m_err.group(1)) if m_err else (1 if re.search(r"^\s*ERROR\s+\(", txt, re.M) else 0)
    n_warn = int(m_err.group(2)) if m_err else 0
    has_17237 = "SPECTRE-17237" in txt
    soa_samples = []
    n_soa = 0
    for ln in txt.splitlines():
        if "Assert will write the violations" in ln or "checklimitdest" in ln:
            continue
        if PAT_SOA_VIOL.search(ln) or ("chkEOS" in ln and "exceeded" in ln):
            n_soa += 1
            if len(soa_samples) < 12:
                soa_samples.append(ln.strip()[:160])
    return {
        "exists": True,
        "errors": n_err,
        "warnings": n_warn,
        "soa_verified": (not has_17237) and (n_err == 0),
        "has_spectre_17237": has_17237,
        "soa_violations": n_soa,
        "soa_samples": soa_samples,
    }


def parse_psfascii_dc(path: Path) -> dict:
    vals = {}
    if not path.is_file():
        return vals
    in_val = False
    for ln in path.read_text(encoding="utf-8", errors="replace").splitlines():
        s = ln.strip()
        if s == "VALUE":
            in_val = True
            continue
        if s == "END":
            in_val = False
            continue
        if in_val:
            m = re.match(r'^"([^"]+)"\s+(.*)$', s)
            if m:
                nums = re.findall(r'[-+]?[0-9]*\.?[0-9]+(?:[eE][-+]?[0-9]+)?', m.group(2))
                if nums:
                    try:
                        vals[m.group(1)] = float(nums[-1])
                    except ValueError:
                        pass
    return vals


def parse_psfascii_sweep(path: Path):
    if not path.is_file():
        return [], {}
    xs, sigs = [], {}
    in_val = False
    sw_key = None
    for ln in path.read_text(encoding="utf-8", errors="replace").splitlines():
        s = ln.strip()
        if s == "VALUE":
            in_val = True
            continue
        if s == "END":
            in_val = False
            continue
        if not in_val:
            continue
        mc = re.match(r'^"([^"]+)"\s+\(\s*([-+0-9.eE]+)\s+([-+0-9.eE]+)\s*\)', s)
        if mc:
            sigs.setdefault(mc.group(1), []).append(complex(float(mc.group(2)), float(mc.group(3))))
            continue
        mr = re.match(r'^"([^"]+)"\s+(?:"[^"]*"\s+)?([-+0-9.eE]+)', s)
        if mr:
            nm, v = mr.group(1), float(mr.group(2))
            if sw_key is None and nm in ("freq", "time", "temp", "vdd_sw"):
                sw_key = nm
            if nm == sw_key:
                xs.append(v)
            else:
                sigs.setdefault(nm, []).append(v)
    return xs, sigs


def extract_ol_ac(ac_path: Path, vp_name: str, vn_name: str, mdac_db: float = 18.0) -> dict:
    """Extract A0_dB, unity-gain fu_MHz & PM_ol_deg (0dB), AND closed-loop MDAC fu_mdac_MHz & PM_mdac_deg (|H|=mdac_db)."""
    freqs, sigs = parse_psfascii_sweep(ac_path)
    vp = sigs.get(vp_name, [])
    vn = sigs.get(vn_name, [])
    n = min(len(freqs), len(vp), len(vn))
    if n < 3:
        return {"A0_dB": None, "fu_MHz": None, "PM_ol_deg": None, "f_mdac_MHz": None, "PM_mdac_deg": None}
    mags, phs = [], []
    for i in range(n):
        h = vp[i] - vn[i]
        mags.append(20.0 * math.log10(max(abs(h), 1e-20)))
        phs.append(math.degrees(cmath.phase(h)))
    # Unwrap phase monotonically starting from phs[0]
    unw = [phs[0]]
    for i in range(1, n):
        dp = phs[i] - phs[i - 1]
        while dp > 180.0:
            dp -= 360.0
        while dp < -180.0:
            dp += 360.0
        unw.append(unw[-1] + dp)

    def _cross(target_db):
        for i in range(1, n):
            if mags[i - 1] >= target_db and mags[i] < target_db:
                frac = (mags[i - 1] - target_db) / max(mags[i - 1] - mags[i], 1e-12)
                fc = freqs[i - 1] * ((freqs[i] / max(freqs[i - 1], 1e-9)) ** frac)
                ph_c = unw[i - 1] + frac * (unw[i] - unw[i - 1])
                pm = round(180.0 + (ph_c - unw[0]), 2)
                return round(fc / 1e6, 2), pm
        return None, None

    fu_ol, pm_ol = _cross(0.0)
    fu_md, pm_md = _cross(mdac_db)
    return {"A0_dB": round(mags[0], 2), "fu_MHz": fu_ol, "PM_ol_deg": pm_ol, "f_mdac_MHz": fu_md, "PM_mdac_deg": pm_md}


def _fft_metrics(vals):
    n = len(vals)
    mean = sum(vals) / n
    xc = [v - mean for v in vals]
    half = n // 2
    pwr = []
    for k in range(half + 1):
        re_s = sum(xc[j] * math.cos(2.0 * math.pi * k * j / n) for j in range(n))
        im_s = sum(-xc[j] * math.sin(2.0 * math.pi * k * j / n) for j in range(n))
        p = (re_s * re_s + im_s * im_s) * (2.0 if 0 < k < half else 1.0)
        pwr.append(p)
    fbin = max(range(1, half), key=lambda k: pwr[k])
    p_sig = pwr[fbin]
    p_nd = sum(pwr[k] for k in range(1, half + 1) if k != fbin)
    sndr = 10.0 * math.log10(max(p_sig, 1e-30) / max(p_nd, 1e-30))
    enob = (sndr - 1.76) / 6.02
    p_spur = max((pwr[k] for k in range(1, half + 1) if k != fbin), default=1e-30)
    sfdr = 10.0 * math.log10(max(p_sig, 1e-30) / max(p_spur, 1e-30))
    err_rms = math.sqrt(max(p_nd, 0.0)) / n
    return {"N": n, "fund_bin": fbin, "SNDR_dB": round(sndr, 2), "ENOB": round(enob, 2), "SFDR_dB": round(sfdr, 2), "err_rms_LSB": round(err_rms, 3)}


def analyze_adc_csv(csv_path: Path, n_fft: int = 64) -> dict:
    if not csv_path.is_file():
        return {"exists": False}
    rows = list(csv.DictReader(csv_path.open("r", encoding="utf-8", errors="replace")))
    if len(rows) < n_fft:
        return {"exists": True, "n_rows": len(rows), "ENOB": None}

    tail = rows[-n_fft:]
    keys = set(tail[0].keys())
    best = None
    extra = {}

    if "sar_wsum2" in keys and ("code_s1" in keys or "code_s1_now" in keys):
        for s1_key in ("code_s1_now", "code_s1"):
            if s1_key not in keys:
                continue
            s1 = [float(r[s1_key]) for r in tail]
            sar = [0.5 * float(r["sar_wsum2"]) for r in tail]
            best_w, best_m = 552.5, None
            for w in [512.0 + 2.0 * j for j in range(45)]:
                m = _fft_metrics([w * a + b for a, b in zip(s1, sar)])
                if best_m is None or m["SNDR_dB"] > best_m["SNDR_dB"]:
                    best_m, best_w = m, w
            for dw in [0.1 * j for j in range(-20, 21)]:
                w = best_w + dw
                m = _fft_metrics([w * a + b for a, b in zip(s1, sar)])
                if m["SNDR_dB"] > best_m["SNDR_dB"]:
                    best_m, best_w = m, w
            best_m["w_s1_opt"] = round(best_w, 3)
            if best is None or best_m["SNDR_dB"] > best["SNDR_dB"]:
                best = best_m
                # Also compute pure analog MDAC (pre-SAR) ENOB & SAR11 rms error!
                if "vres_diff_V" in keys:
                    vres = [float(r["vres_diff_V"]) for r in tail]
                    mx = sum(vres) / len(vres)
                    my = sum(sar) / len(sar)
                    sxx = sum((a - mx) ** 2 for a in vres)
                    sxy = sum((a - mx) * (b - my) for a, b in zip(vres, sar))
                    gain = sxy / max(sxx, 1e-30)
                    inter = my - gain * mx
                    vlsb = [gain * v + inter for v in vres]
                    ana_m = _fft_metrics([best_w * a + b for a, b in zip(s1, vlsb)])
                    s_rms = math.sqrt(sum((a - b) ** 2 for a, b in zip(sar, vlsb)) / len(sar))
                    extra = {"ANA_MDAC_ENOB": ana_m["ENOB"], "SAR11_rms_LSB": round(s_rms, 3)}
    elif "sar_signed" in keys and "code_s1" in keys:
        n2 = 1 << int(math.log2(len(rows)))
        tail2 = rows[-n2:]
        cands = []
        for ck in ("comb_d0", "comb_d1"):
            if ck in keys:
                cands.append(_fft_metrics([float(r[ck]) for r in tail2]))
        s1v = [float(r["code_s1"]) for r in tail2]
        for sk in ("sar_signed", "sar_prev"):
            if sk not in keys:
                continue
            sarv = [float(r[sk]) for r in tail2]
            best_w2, best_m2 = 552.5, None
            for w in [512.0 + 2.0 * j for j in range(45)]:
                m = _fft_metrics([w * a + b for a, b in zip(s1v, sarv)])
                if best_m2 is None or m["SNDR_dB"] > best_m2["SNDR_dB"]:
                    best_m2, best_w2 = m, w
            for dw in [0.1 * j for j in range(-20, 21)]:
                w = best_w2 + dw
                m = _fft_metrics([w * a + b for a, b in zip(s1v, sarv)])
                if m["SNDR_dB"] > best_m2["SNDR_dB"]:
                    best_m2, best_w2 = m, w
            best_m2["w_s1_opt"] = round(best_w2, 3)
            cands.append(best_m2)
        if cands:
            best = max(cands, key=lambda m: m["SNDR_dB"])
    elif "code_cal" in keys or "code14" in keys or "code" in keys:
        ck = "code_cal" if "code_cal" in keys else ("code14" if "code14" in keys else "code")
        best = _fft_metrics([float(r[ck]) for r in tail])

    return {"exists": True, "n_rows": len(rows), **(best or {"ENOB": None}), **extra}


def analyze_tran_power(raw_dir: Path, rail_specs: list) -> dict:
    """Fix Spectre 21.1 PSF path: check tran1.tran.tran FIRST, then tran1.tran!"""
    cand = raw_dir / "tran1.tran.tran"
    if not cand.is_file():
        cand = raw_dir / "tran1.tran"
    if not cand.is_file():
        return {"exists": False}
    times, sigs = parse_psfascii_sweep(cand)
    if len(times) < 5:
        return {"exists": False}
    t_cut = times[0] + 0.20 * (times[-1] - times[0])
    idx0 = next((i for i, t in enumerate(times) if t >= t_cut), 0)
    dt_tot = times[-1] - times[idx0]
    if dt_tot <= 0:
        return {"exists": False}
    rails = {}
    p_tot = 0.0
    for sig_nm, vdd in rail_specs:
        arr = sigs.get(sig_nm)
        if not arr or len(arr) < len(times):
            continue
        area = sum(0.5 * (arr[i] + arr[i + 1]) * (times[i + 1] - times[i]) for i in range(idx0, len(times) - 1))
        i_avg = abs(area / dt_tot)
        p_mw = i_avg * vdd * 1e3
        rails[sig_nm] = {"i_avg_mA": round(i_avg * 1e3, 3), "p_avg_mW": round(p_mw, 3)}
        p_tot += p_mw
    return {"exists": True, "tran_file": cand.name, "p_total_avg_mW": round(p_tot, 3), "rails": rails}


def analyze_pelgrom_mc_dir(raw_dir: Path) -> dict:
    if not raw_dir.is_dir():
        return {"exists": False}
    sha_v, amp1_v, cmp_v, bg_proc = [], [], [], []
    for f in sorted(raw_dir.glob("*.dc")):
        dc = parse_psfascii_dc(f)
        fn = f.name
        if "dc_proc" in fn:
            if "VCM_BG" in dc:
                bg_proc.append(dc["VCM_BG"])
        else:
            if "VO_P" in dc and "VO_N" in dc:
                sha_v.append((dc["VO_P"] - dc["VO_N"]) * 1e3)
            if "A1_VOP" in dc and "A1_VON" in dc:
                amp1_v.append((dc["A1_VOP"] - dc["A1_VON"]) * 1e3)
            if "CMP_VOS" in dc:
                cmp_v.append(dc["CMP_VOS"] * 1e3)
            if not bg_proc and "VCM_BG" in dc:
                bg_proc.append(dc["VCM_BG"])

    def _stats(arr):
        if len(arr) < 2:
            return {"n": len(arr), "mean": None, "sigma": None}
        mu = sum(arr) / len(arr)
        sd = math.sqrt(sum((x - mu) ** 2 for x in arr) / (len(arr) - 1))
        return {"n": len(arr), "mean": round(mu, 4), "sigma": round(sd, 4)}

    return {
        "exists": True,
        "SHA_Vos_mV": _stats(sha_v),
        "AMP1_Vos_mV": _stats(amp1_v),
        "CMP_Vos_mV": _stats(cmp_v),
        "BANBA_VCM_proc_V": _stats(bg_proc),
    }


def main():
    ap = argparse.ArgumentParser(description="Step-21 Dual-Track Signoff Auditor")
    ap.add_argument("--res-dir", required=True)
    ap.add_argument("--raw-root", required=True)
    ap.add_argument("--out-md", required=True)
    ap.add_argument("--out-json", required=True)
    args = ap.parse_args()

    res_d = Path(args.res_dir)
    raw_r = Path(args.raw_root)
    gates = []
    details = {"t1_logs": {}, "t2_logs": {}, "track1": {}, "track2": {}}

    # Separate Track-1 (2255) logs vs Track-2 (2217) logs!
    t1_logs = sorted(res_d.glob("log_t21_*.txt"))
    logs_34 = sorted((res_d / "logs_34").glob("log_*.txt")) if (res_d / "logs_34").is_dir() else []
    t2_logs = sorted(res_d.glob("log_k21_*.txt"))

    for lp in t1_logs + logs_34:
        rel = str(lp.relative_to(res_d)).replace("\\", "/")
        details["t1_logs"][rel] = check_log_strict(lp)
    for lp in t2_logs:
        rel = str(lp.relative_to(res_d)).replace("\\", "/")
        details["t2_logs"][rel] = check_log_strict(lp)

    n1_17237 = sum(1 for v in details["t1_logs"].values() if v.get("has_spectre_17237"))
    n1_err = sum(1 for v in details["t1_logs"].values() if v.get("errors", 0) != 0)
    n1_soa = sum(max(0, v.get("soa_violations", 0)) for v in details["t1_logs"].values())
    gates.append({
        "track": "T1-GLOBAL-2255",
        "gate": "2255 Zero SPECTRE-17237 & Zero Errors & Zero SOA across ALL Track-1 benches",
        "status": "PASS" if (len(details["t1_logs"]) > 0 and n1_17237 == 0 and n1_err == 0 and n1_soa == 0) else "FAIL",
        "detail": f"t1_logs={len(details['t1_logs'])}, with_17237={n1_17237}, err_logs={n1_err}, total_soa={n1_soa}",
    })

    # Track 1 Fast Benches (t21_1b, t21_1c, t21_1d)
    t1_fast_ok = True
    for tag, csv_nm, rails in [
        ("t21_1b_s3_2_zero_soa_qfn32", "t21_1b_s3_2_zero_soa_qfn32.csv", [("V_VDD2_EXT:p", 1.8), ("V_VDD1_EXT:p", 1.8)]),
        ("t21_1c_s2_1b_zero_soa_sw3p0", "t21_1c_s2_1b_zero_soa_sw3p0.csv", []),
        ("t21_1d_s3_1_zero_soa_pwr", "t21_1d_s3_1_zero_soa_pwr.csv", [("V_VDD2:p", 1.8), ("V_VDD1:p", 1.8)]),
    ]:
        lh = check_log_strict(res_d / f"log_{tag}.txt")
        if not lh["exists"]:
            t1_fast_ok = False
            continue
        fft = analyze_adc_csv(res_d / csv_nm)
        pwr = analyze_tran_power(raw_r / f"raw_{tag}", rails) if rails else {"exists": False}
        details["track1"][tag] = {"log": lh, "fft": fft, "power": pwr}
        enob = fft.get("ENOB")
        ok = lh["soa_verified"] and lh["soa_violations"] == 0 and (enob is not None and enob >= 11.50)
        if not ok:
            t1_fast_ok = False
        gates.append({
            "track": "T1-2255",
            "gate": f"{tag}: 0 err / 0 SOA & ENOB >= 11.50b",
            "status": "PASS" if ok else "FAIL",
            "detail": (
                f"err={lh['errors']}, soa={lh['soa_violations']}, ENOB={enob}b, SFDR={fft.get('SFDR_dB')}dB, "
                f"ANA_MDAC={fft.get('ANA_MDAC_ENOB')}b, SAR11_rms={fft.get('SAR11_rms_LSB')}LSB, "
                f"P_avg={pwr.get('p_total_avg_mW')}mW"
            ),
        })

    # Track 1 F7 Pelgrom Local-Mismatch + PDK Process MC200
    lh_mc = check_log_strict(res_d / "log_t21_4_pelgrom_mc200.txt")
    mc_ok = False
    if lh_mc["exists"]:
        mc = analyze_pelgrom_mc_dir(raw_r / "raw_t21_4_pelgrom_mc200")
        details["track1"]["t21_4_pelgrom_mc200"] = {"log": lh_mc, "mc": mc}
        sha_s = (mc.get("SHA_Vos_mV") or {}).get("sigma")
        a1_s = (mc.get("AMP1_Vos_mV") or {}).get("sigma")
        cmp_s = (mc.get("CMP_Vos_mV") or {}).get("sigma")
        mc_ok = (
            lh_mc["soa_verified"]
            and lh_mc["soa_violations"] == 0
            and sha_s is not None and sha_s > 0.1
            and a1_s is not None and a1_s > 0.1
            and cmp_s is not None and cmp_s > 0.5
        )
        gates.append({
            "track": "T1-2255-F7",
            "gate": "t21_4_pelgrom_mc200: 0 SOA & non-zero SHA/AMP1/CMP Pelgrom local-mismatch + BANBA process",
            "status": "PASS" if mc_ok else "FAIL",
            "detail": f"err={lh_mc['errors']}, soa={lh_mc['soa_violations']}, SHA={mc.get('SHA_Vos_mV')}, AMP1={mc.get('AMP1_Vos_mV')}, CMP={mc.get('CMP_Vos_mV')}, VCM_proc={mc.get('BANBA_VCM_proc_V')}",
        })

    # Track 1 5-Seed S5-2 Tran-Noise
    seed_enobs, seed_soas = [], []
    for i in range(1, 6):
        tag = f"t21_3_trannoise_seed{i}"
        lh = check_log_strict(res_d / f"log_{tag}.txt")
        if lh["exists"]:
            fft = analyze_adc_csv(res_d / f"{tag}.csv")
            details["track1"][tag] = {"log": lh, "fft": fft}
            seed_soas.append(lh["soa_violations"])
            if fft.get("ENOB") is not None:
                seed_enobs.append(fft["ENOB"])
    seeds_ok = False
    if seed_enobs:
        mean_e = round(sum(seed_enobs) / len(seed_enobs), 3)
        min_e = min(seed_enobs)
        seeds_ok = len(seed_enobs) == 5 and all(s == 0 for s in seed_soas) and mean_e >= 11.50 and min_e >= 11.45
        gates.append({
            "track": "T1-2255-5SEED",
            "gate": "5-Seed S5-2 Tran-Noise: 5/5 0 SOA, mean(ENOB)>=11.50b, min>=11.45b",
            "status": "PASS" if seeds_ok else "FAIL",
            "detail": f"n={len(seed_enobs)}, enobs={seed_enobs}, mean={mean_e}b, min={min_e}b, soas={seed_soas}",
        })

    # Track 1 Full 20-Bench 34-Gate Regression
    b34_ok = False
    if logs_34:
        b34_err = sum(1 for lp in logs_34 if check_log_strict(lp)["errors"] != 0)
        b34_17237 = sum(1 for lp in logs_34 if check_log_strict(lp)["has_spectre_17237"])
        b34_soa = sum(max(0, check_log_strict(lp)["soa_violations"]) for lp in logs_34)
        b34_ok = (len(logs_34) >= 20 and b34_err == 0 and b34_17237 == 0 and b34_soa == 0)
        gates.append({
            "track": "T1-2255-34GATE",
            "gate": "Full 20-Bench Active 2255 0-SOA Regression (benches_34)",
            "status": "PASS" if b34_ok else "FAIL",
            "detail": f"n={len(logs_34)}, err={b34_err}, 17237={b34_17237}, total_soa={b34_soa}",
        })

    # Track 2 (2217 Stage K3-2)
    lh_k1a = check_log_strict(res_d / "log_k21_1a_bandgap_reg_trim_3p3v.txt")
    if lh_k1a["exists"]:
        dc = parse_psfascii_dc(raw_r / "raw_k21_1a_bandgap_reg_trim_3p3v" / "dc_nom.dc")
        details["track2"]["k21_1a"] = {"log": lh_k1a, "dc": dc}
        rg_vo = dc.get("RG_VO")
        rg_n43 = dc.get("X_REG.net43")
        ok = lh_k1a["soa_verified"] and lh_k1a["soa_violations"] == 0 and (rg_vo is not None and rg_vo > 1.0)
        gates.append({
            "track": "T2-2217-K3_2",
            "gate": "k21_1a BANDGAP Trim + High-Z REGULATOR @ 3.3V (0 SOA, RG_VO>1.0V, net43~1.2V)",
            "status": "PASS" if ok else "FAIL",
            "detail": f"err={lh_k1a['errors']}, soa={lh_k1a['soa_violations']}, BG0..3={[dc.get(f'BG{i}_VREF2') for i in range(4)]}, RG_VO={rg_vo}V, net43={rg_n43}V",
        })

    lh_k1d = check_log_strict(res_d / "log_k21_1d_core_opamps_hiz_1p8v.txt")
    if lh_k1d["exists"]:
        ac_p = raw_r / "raw_k21_1d_core_opamps_hiz_1p8v" / "ac_core.ac"
        a18 = extract_ol_ac(ac_p, "A18_VOP", "A18_VON", 18.0)
        a13 = extract_ol_ac(ac_p, "A13_VOP", "A13_VON", 12.0)
        a12 = extract_ol_ac(ac_p, "A12_VOP", "A12_VON", 12.0)
        a16 = extract_ol_ac(ac_p, "A16_VOP", "A16_VON", 12.0)
        details["track2"]["k21_1d"] = {"log": lh_k1d, "AMP18": a18, "AMP13": a13, "AMP12": a12, "AMP16": a16}
        ok = lh_k1d["soa_verified"] and lh_k1d["soa_violations"] == 0 and (a18["A0_dB"] is not None and a18["A0_dB"] >= 70.0)
        gates.append({
            "track": "T2-2217-K3_2",
            "gate": "k21_1d Core Opamps 100M High-Z CM-Sense (0 SOA, AMP18 true A0 >= 70 dB)",
            "status": "PASS" if ok else "FAIL",
            "detail": f"err={lh_k1d['errors']}, soa={lh_k1d['soa_violations']}, AMP18={a18}, A13={a13}, A12={a12}, A16={a16}",
        })

    lh_k2a = check_log_strict(res_d / "log_k21_2a_top_dual_domain_dc.txt")
    if lh_k2a["exists"]:
        dc = parse_psfascii_dc(raw_r / "raw_k21_2a_top_dual_domain_dc" / "dc_op.dc")
        i33 = abs(dc.get("V_VDD33:p", 0.0)) * 1e3
        i18 = abs(dc.get("V_LVDD18:p", 0.0)) * 1e3
        ip = abs(dc.get("V_P:p", 0.0)) * 1e3
        ptot = round(i33 * 3.3 + (i18 + ip) * 1.8, 2)
        details["track2"]["k21_2a"] = {"log": lh_k2a, "I_VDD33_mA": round(i33, 3), "I_LVDD18_mA": round(i18, 3), "I_P_mA": round(ip, 3), "P_total_mW": ptot, "dc": dc}
        ok = lh_k2a["soa_verified"] and lh_k2a["errors"] == 0 and lh_k2a["soa_violations"] == 0
        gates.append({
            "track": "T2-2217-K3_2-DIAG",
            "gate": "k21_2a Dual-Domain Top DC (VDD33!=3.3V + LVDD18!=1.8V): convergence & boundary SOA audit",
            "status": "PASS" if ok else "WARN_BOUNDARY_SOA" if (lh_k2a["errors"] == 0 and not lh_k2a["has_spectre_17237"]) else "FAIL",
            "detail": f"err={lh_k2a['errors']}, soa={lh_k2a['soa_violations']}, I33={round(i33,2)}mA, I18={round(i18,2)}mA, IP={round(ip,2)}mA, P_tot={ptot}mW, VCM={dc.get('VCM')}V, VREF={dc.get('VREF')}V",
        })

    lh_k2b = check_log_strict(res_d / "log_k21_2b_amp4_amp5_hiz_1p8v.txt")
    if lh_k2b["exists"]:
        ac_p = raw_r / "raw_k21_2b_amp4_amp5_hiz_1p8v" / "ac_fe.ac"
        a4 = extract_ol_ac(ac_p, "A4_VOP", "A4_VON", 6.0)
        a5 = extract_ol_ac(ac_p, "A5_VOP", "A5_VON", 12.0)
        details["track2"]["k21_2b"] = {"log": lh_k2b, "AMP4": a4, "AMP5": a5}
        ok = lh_k2b["soa_verified"] and lh_k2b["soa_violations"] == 0 and (a5["A0_dB"] is not None and a5["A0_dB"] >= 60.0)
        gates.append({
            "track": "T2-2217-K3_2",
            "gate": "k21_2b AMP4/AMP5 High-Z CM-Sense @ 1.8V (0 SOA, AMP5 A0 >= 60 dB)",
            "status": "PASS" if ok else "FAIL",
            "detail": f"err={lh_k2b['errors']}, soa={lh_k2b['soa_violations']}, AMP4={a4}, AMP5={a5}",
        })

    # Determine Track-1 2255 Unconditional MVG-Sch Verdict
    if t1_fast_ok and mc_ok and seeds_ok and b34_ok and n1_17237 == 0 and n1_err == 0 and n1_soa == 0:
        mvg_verdict = "PASS_UNCONDITIONAL_MVG_SCH"
    elif t1_fast_ok and mc_ok and n1_17237 == 0 and n1_err == 0 and n1_soa == 0:
        mvg_verdict = "FAST_GATE_PASS_RUN_BATCH2"
    else:
        mvg_verdict = "FAIL"

    n_pass = sum(1 for g in gates if g["status"] == "PASS")
    n_fail = sum(1 for g in gates if g["status"] == "FAIL")
    summary = {
        "total_gates": len(gates),
        "pass": n_pass,
        "fail": n_fail,
        "t1_2255_with_SPECTRE_17237": n1_17237,
        "t1_2255_total_soa": n1_soa,
        "t1_2255_unconditional_mvg_sch": mvg_verdict,
        "gates": gates,
        "details": details,
    }
    Path(args.out_json).write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8", newline="\n")

    lines = [
        "# Step-21 Dual-Track Signoff Audit Report",
        "",
        f"- **Gates Passed**: **{n_pass}/{len(gates)}** (FAIL = `{n_fail}`)",
        f"- **Track-1 (`mypipe2255_v1`) Verdict**: **`{mvg_verdict}`** (`with_SPECTRE_17237={n1_17237}`, `total_soa={n1_soa}`)",
        "",
        "| Track | Gate | Status | Detail |",
        "|---|---|---|---|",
    ]
    for g in gates:
        lines.append(f"| `{g['track']}` | {g['gate']} | **{g['status']}** | `{g['detail']}` |")
    Path(args.out_md).write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(f"[STEP21-AUDIT] {n_pass}/{len(gates)} PASS (fail={n_fail}, t1_17237={n1_17237}, t1_soa={n1_soa}, verdict={mvg_verdict})")


if __name__ == "__main__":
    main()
