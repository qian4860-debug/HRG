#!/usr/bin/env python3
"""tb_post_step19_audit.py -- Hardened Dual-Track Evaluator for Step-19 (mypipe2255_v1 Hardening + mypipe2217_b1 K3).

KEY HARDENING OVER STEP-18:
  1. ZERO SOA BLIND SPOT (closes F1): Any log containing `SPECTRE-17237` (asserts redirected to .sqldb)
     is AUTOMATICALLY FLAGGED as `soa_verified=False` -> GATE FAIL! Real SOA assert lines printed via
     `checklimitdest=both` are strictly counted and itemized.
  2. Evaluates Track 1 (`T1-1a..1d` SOA/DAC1-5v/QFN32/Power, `T1-2` AMPLIFIER1 5-corner PVT,
     `T1-3` 5-seed S5-2 Tran-Noise + Cin AC probe, `T1-4` MC200 local mismatch diagnostic).
  3. Evaluates Track 2 (`K3-0a/0b` powered 2217_b1 Top DC @ 1.8V & 3.3V, `K3-1a..1d` BANDGAP/REG/SH_BIAS/AMP4/5/18/13/12/16).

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
    # Count real assert / SOA violation lines printed when checklimitdest=both is active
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
    """Parse scalar DC PSF-ASCII file into {signal_name: float}."""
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
    """Parse AC PSF-ASCII file into (freqs_list, {sig: [complex, ...]})."""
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
    """Compute differential open-loop A0 (dB), fu (MHz), and PM (deg)."""
    n = min(len(freqs), len(vop), len(von))
    if n < 3:
        return {"A0_dB": None, "fu_MHz": None, "PM_deg": None}
    mags = []
    phs = []
    for i in range(n):
        h = vop[i] - von[i]
        mags.append(20.0 * math.log10(max(abs(h), 1e-18)))
        phs.append(math.degrees(cmath.phase(h)))
    # Unwrap phase starting near 0 deg (remove 180 deg inversion if inverting)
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


def compute_fft_metrics(codes: list) -> dict:
    """Coherent DFT SNDR/ENOB/SFDR/THD on real code sequence (power of 2)."""
    n = len(codes)
    if n < 16:
        return {"N": n, "ENOB": None, "SNDR_dB": None, "SFDR_dB": None, "THD_dB": None}
    mu = sum(codes) / n
    x = [c - mu for c in codes]
    mags2 = []
    half = n // 2
    for k in range(half):
        re_s = 0.0
        im_s = 0.0
        ang0 = -2.0 * math.pi * k / n
        for i, v in enumerate(x):
            a = ang0 * i
            re_s += v * math.cos(a)
            im_s += v * math.sin(a)
        mags2.append(re_s * re_s + im_s * im_s)
    # Exclude DC (k=0)
    fund_k = max(range(1, half), key=lambda k: mags2[k])
    p_sig = mags2[fund_k]
    p_nd = sum(mags2[k] for k in range(1, half) if k != fund_k)
    sndr = 10.0 * math.log10(max(p_sig, 1e-30) / max(p_nd, 1e-30))
    enob = (sndr - 1.76) / 6.02
    spur_p = max((mags2[k] for k in range(1, half) if k != fund_k), default=1e-30)
    sfdr = 10.0 * math.log10(max(p_sig, 1e-30) / max(spur_p, 1e-30))
    # First 5 harmonics folded into [1, half-1]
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


def eval_adc_csv(csv_path: Path, n_fft: int = 64) -> dict:
    """Evaluate va_adc_capture_v3 / va_xtor_bus_capture_v2 CSV with optimal stage-1 weight w_s1."""
    if not csv_path.is_file():
        return {"exists": False}
    rows = []
    with csv_path.open(encoding="utf-8", errors="replace") as f:
        r = csv.DictReader(f)
        for row in r:
            rows.append(row)
    if len(rows) < n_fft:
        return {"exists": True, "n_rows": len(rows), "ENOB": None}
    tail = rows[-n_fft:]
    # Support both code_s1/code_sar and single code column
    if "code_s1" in tail[0] and "code_sar" in tail[0]:
        s1 = [float(x["code_s1"]) for x in tail]
        sar = [float(x["code_sar"]) for x in tail]
        # Grid refine w_s1 around 512 / 552
        best = None
        for w in [511.0 + 0.5 * i for i in range(-10, 95)]:
            codes = [w * a + b for a, b in zip(s1, sar)]
            m = compute_fft_metrics(codes)
            if best is None or (m["SNDR_dB"] or -999) > (best["SNDR_dB"] or -999):
                best = dict(m, w_s1_opt=round(w, 2))
        return {"exists": True, "n_rows": len(rows), **best}
    key = "code14" if "code14" in tail[0] else list(tail[0].keys())[-1]
    codes = [float(x[key]) for x in tail]
    return {"exists": True, "n_rows": len(rows), **compute_fft_metrics(codes)}


def parse_tran_avg_power_mw(raw_dir: Path, vdd: float, src_names: list) -> dict:
    """Compute average power (mW) over second half of tran1.tran PSF-ASCII file."""
    tran_p = raw_dir / "tran1.tran"
    if not tran_p.is_file():
        return {"exists": False}
    txt = tran_p.read_text(encoding="utf-8", errors="replace")
    idx = txt.find("VALUE")
    if idx < 0:
        return {"exists": True, "p_avg_mw": None}
    times = []
    cur = {s: [] for s in src_names}
    for ln in txt[idx:].splitlines():
        mt = re.match(r'^\s*"time"\s+([-+0-9.eE]+)\s*$', ln)
        if mt:
            times.append(float(mt.group(1)))
            continue
        for s in src_names:
            if f'"{s}"' in ln:
                mv = re.match(r'^\s*"[^"]+"\s+([-+0-9.eE]+)\s*$', ln)
                if mv:
                    cur[s].append(float(mv.group(1)))
    if len(times) < 4:
        return {"exists": True, "p_avg_mw": None}
    mid = len(times) // 2
    dt_tot = times[-1] - times[mid]
    if dt_tot <= 0:
        return {"exists": True, "p_avg_mw": None}
    per_src = {}
    total_mw = 0.0
    for s in src_names:
        vals = cur[s]
        if len(vals) >= len(times):
            # Current out of positive terminal of vsource is negative -> negate
            integ = 0.0
            for i in range(mid, len(times) - 1):
                dt = times[i + 1] - times[i]
                integ += 0.5 * (-vals[i] - vals[i + 1]) * dt
            i_avg_ma = (integ / dt_tot) * 1e3
            p_mw = i_avg_ma * vdd
            per_src[s] = {"i_avg_mA": round(i_avg_ma, 3), "p_avg_mW": round(p_mw, 3)}
            total_mw += p_mw
    return {"exists": True, "p_total_avg_mW": round(total_mw, 3), "rails": per_src}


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

    # 1. Strictly audit ALL logs (never skip SPECTRE-17237!)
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

    # 2. Track 1: T1-1a..1d (SOA + DAC1 5p0v + QFN32 + Power)
    for tag, csv_n, n_fft, p_srcs, check_zero_soa in [
        ("t1_1a_s3_2_soa_baseline", "t1_1a_s3_2_soa_baseline.csv", 64, ["V_VDD2_EXT:p", "V_VDD1_EXT:p"], False),
        ("t1_1b_s3_2_dac1_5v_qfn32", "t1_1b_s3_2_dac1_5v_qfn32.csv", 64, ["V_VDD2_EXT:p", "V_VDD1_EXT:p"], True),
        ("t1_1c_s2_1b_dac1_5v_sw3p0", "t1_1c_s2_1b_dac1_5v_sw3p0.csv", 256, [], True),
        ("t1_1d_s3_1_dac1_5v_pwr", "t1_1d_s3_1_dac1_5v_pwr.csv", 64, ["V_VDD2:p", "V_VDD1:p"], True),
    ]:
        lh = details["logs"].get(f"log_{tag}.txt", check_log_strict(out_root / f"log_{tag}.txt"))
        if not lh["exists"]:
            continue
        fft = eval_adc_csv(bdir / csv_n, n_fft=n_fft)
        pwr = parse_tran_avg_power_mw(raw_root / f"raw_{tag}", 1.800, p_srcs) if p_srcs else {}
        details["track1"][tag] = {"log": lh, "fft": fft, "power": pwr}
        if check_zero_soa:
            enob_ok = (fft.get("ENOB") or 0.0) >= 11.50
            soa_ok = lh["errors"] == 0 and lh["soa_verified"] and lh["soa_violations"] == 0
            add_gate(
                gates, "T1-1", f"{tag}: 0 err / Verified 0 SOA & ENOB >= 11.5b",
                soa_ok and enob_ok,
                f"err={lh['errors']}, soa_ver={lh['soa_verified']}, soa={lh['soa_violations']}, ENOB={fft.get('ENOB')}b, SFDR={fft.get('SFDR_dB')}dB, P_avg={pwr.get('p_total_avg_mW')}mW",
            )
        else:
            # Diagnostic baseline: record exact SOA count exposed on legacy 1p8v M196..M631
            add_gate(
                gates, "T1-1-DIAG", f"{tag}: Diagnostic SOA exposure logged (checklimitdest=both)",
                lh["errors"] == 0 and lh["soa_verified"],
                f"err={lh['errors']}, soa_ver={lh['soa_verified']}, exposed_soa={lh['soa_violations']}, ENOB={fft.get('ENOB')}b, P_avg={pwr.get('p_total_avg_mW')}mW",
            )

    # 3. Track 1: T1-2 AMPLIFIER1 5-Corner PVT
    pvt_res = {}
    for cname in ["tt_27_1p80", "ff_m40_1p98", "ss_85_1p62", "fs_27_1p80", "sf_27_1p80"]:
        tag = f"t1_2_amp1_pvt5_{cname}"
        lh = details["logs"].get(f"log_{tag}.txt", check_log_strict(out_root / f"log_{tag}.txt"))
        if not lh["exists"]:
            continue
        freqs, sigs = parse_psfascii_ac(raw_root / f"raw_{tag}" / "ac_ol.ac")
        if not freqs:
            # Fallback to any *.ac file
            ac_files = sorted((raw_root / f"raw_{tag}").glob("*.ac")) if (raw_root / f"raw_{tag}").is_dir() else []
            if ac_files:
                freqs, sigs = parse_psfascii_ac(ac_files[0])
        ol = extract_ol_metrics(freqs, sigs.get("VO_P", []), sigs.get("VO_N", []))
        pvt_res[cname] = {"log": lh, **ol}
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
        summary = ", ".join(f"{k}:A0={v['A0_dB']}dB/PM={v['PM_deg']}deg/soa={v['log']['soa_violations']}" for k, v in pvt_res.items())
        add_gate(gates, "T1-2", "AMPLIFIER1 5-Corner PVT: 0 err / Verified 0 SOA, A0>=80dB, PM>=55deg", all_ok, summary)

    # 4. Track 1: T1-3 5-Seed S5-2 Tran-Noise
    seed_enobs = []
    seed_soa_ok = True
    for i in range(1, 6):
        tag = f"t1_3_trannoise_seed{i}"
        lh = details["logs"].get(f"log_{tag}.txt", check_log_strict(out_root / f"log_{tag}.txt"))
        if not lh["exists"]:
            continue
        fft = eval_adc_csv(bdir / f"{tag}.csv", n_fft=256)
        details["track1"][tag] = {"log": lh, "fft": fft}
        if lh["errors"] != 0 or not lh["soa_verified"] or lh["soa_violations"] != 0:
            seed_soa_ok = False
        if fft.get("ENOB") is not None:
            seed_enobs.append(fft["ENOB"])
    if seed_enobs:
        mu = sum(seed_enobs) / len(seed_enobs)
        mn = min(seed_enobs)
        add_gate(
            gates, "T1-3", f"5-Seed S5-2 Tran-Noise ({len(seed_enobs)} seeds): Verified 0 SOA, mean>=11.50b, min>=11.45b",
            seed_soa_ok and len(seed_enobs) == 5 and mu >= 11.50 and mn >= 11.45,
            f"enobs={seed_enobs}, mean={mu:.3f}b, min={mn:.2f}b, soa_ok={seed_soa_ok}",
        )

    # 5. Track 2: K3-0a/0b Powered 2217_b1 Top DC & K3-1a..1d Standalone Blocks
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
        dc_files = sorted((raw_root / f"raw_{tag}").glob("*.dc")) if (raw_root / f"raw_{tag}").is_dir() else []
        dc = parse_psfascii_dc(dc_files[0]) if dc_files else {}
        ac_files = sorted((raw_root / f"raw_{tag}").glob("*.ac")) if (raw_root / f"raw_{tag}").is_dir() else []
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
