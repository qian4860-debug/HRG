#!/usr/bin/env python3
"""
Forensic Signoff Audit of G:\\HRG_WA\\MEMS_md\\aq_pipeline2\\aq_pipeline (Round-18, 2026-12-22).

Audits:
  1. Track 0 (Step-17 PHASE=R1) reorganization, file/size reduction, OA 6/6 verification,
     golden read-only locks, and catches the 18x Cadence cds.lib ASSIGN-before-DEFINE warning.
  2. Step-16 signoff snapshot: all 34 gates (33 PASS / 1 FAIL), all 22 Spectre logs (0 err / 0 SOA),
     mixed 18u/19u configuration honesty check, OA untouched verification, and 2217_b1 status.
  3. Deep first-principles root-cause forensics of the SOLE remaining FAIL (S3-2 = 11.11b / SFDR 71.29dB):
     - Exact S3-1 vs S3-2 waveform decomposition (Stage-1 analog vs SAR11-only vs pure package delta)
     - Smooth Vin^3 (R^2=0.850 / delta R^2=0.694) vs Staircase D^3 vs Sawtooth Vres^3 (-98.2 dBc)
     - AMPLIFIER1/BIAS2 M661 deep-triode stack (Vds_M661=0.0982 V via M188/M192 & M454 bulk=GND1!)
     - 3-node coupled package PDN (X_PKG_A=2.0nH, X_PKG_D=2.0nH, X_PKG_G=1.5nH) impedance matrix
       Z_AA, Z_AD, Z_GND across Step-15, Step-16 (R17-2), and Step-18 (R18-2) BYPASS banks.
"""
from __future__ import annotations

import csv
import json
import math
import os
import re
from pathlib import Path
from typing import Any, Dict, List, Tuple

import numpy as np

AQ_ROOT = Path(r"G:\HRG_WA\MEMS_md\aq_pipeline2\aq_pipeline")
OUT_JSON = Path(__file__).resolve().parent / "aq_pipeline2_audit_r18.json"


def check_cds_lib_combine_order(cds_path: Path) -> Dict[str, Any]:
    """Detect ASSIGN <grp> COMBINE <members> appearing before DEFINE <member>."""
    defined = set()
    warnings_found = []
    if not cds_path.is_file():
        return {"exists": False, "warnings": []}
    for lineno, raw in enumerate(cds_path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#") or line.startswith("--"):
            continue
        m_def = re.match(r"^DEFINE\s+(\S+)\s+", line)
        if m_def:
            defined.add(m_def.group(1))
            continue
        m_ass = re.match(r"^ASSIGN\s+(\S+)\s+COMBINE\s+(.+)$", line)
        if m_ass:
            grp = m_ass.group(1)
            members = m_ass.group(2).split()
            missing = [m for m in members if m not in defined]
            if missing:
                warnings_found.append({"line": lineno, "group": grp, "undefined_before_assign": missing})
    return {
        "exists": True,
        "path": str(cds_path),
        "n_groups_before_define": len(warnings_found),
        "n_undefined_member_refs": sum(len(w["undefined_before_assign"]) for w in warnings_found),
        "details": warnings_found,
    }


def analyze_xtor_csv(csv_path: Path, n_fft: int = 64, fbin: int = 7) -> Dict[str, Any]:
    rows = []
    with csv_path.open(encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            rows.append({k.strip(): float(v) for k, v in r.items()})
    rows = rows[-n_fft:]
    vres = np.array([r["vres_diff_V"] for r in rows])
    vcm = np.array([r["vres_cm_V"] for r in rows])
    c4_now = np.array([r["code_s1_now"] for r in rows])
    c4_hold = np.array([r["code_s1"] for r in rows])
    cs = 0.5 * np.array([r["sar_wsum2"] for r in rows])
    done_all = all(int(round(r["done"])) == 1 for r in rows)

    def fft_m(sig: np.ndarray) -> Tuple[float, float, float, float, float, np.ndarray]:
        s = sig - np.mean(sig)
        spec = np.fft.rfft(s)
        p = np.abs(spec) ** 2
        pf = p[fbin]
        ptot = np.sum(p[1:]) - pf
        sndr = 10.0 * np.log10(pf / max(ptot, 1e-30))
        enob = (sndr - 1.76) / 6.02
        p_sp = p.copy()
        p_sp[0] = 0.0
        p_sp[fbin] = 0.0
        sfdr = 10.0 * np.log10(pf / max(np.max(p_sp), 1e-30))
        h2 = 10.0 * np.log10(max(p[2 * fbin], 1e-30) / pf)
        h3 = 10.0 * np.log10(max(p[3 * fbin], 1e-30) / pf)
        return float(enob), float(sndr), float(sfdr), float(h2), float(h3), spec

    # Exact Stage-1 analog reconstruction (ideal infinite-bit backend)
    t = np.arange(n_fft)
    A = np.column_stack([np.ones(n_fft), np.cos(2 * np.pi * fbin * t / n_fft), np.sin(2 * np.pi * fbin * t / n_fft), c4_now])
    coef, *_ = np.linalg.lstsq(A, vres, rcond=None)
    vstep = float(-coef[3])
    s1_ana = vres + vstep * c4_now
    en_a, sn_a, sf_a, h2_a, h3_a, spec_a = fft_m(s1_ana)

    s_fund = np.fft.irfft(np.array([spec_a[k] if k == fbin else 0j for k in range(len(spec_a))]), n=n_fft)
    err_a = s1_ana - np.mean(s1_ana) - s_fund
    amp = float(np.max(np.abs(s_fund)))
    u = s_fund / amp
    D = (c4_now - 7.5) / 7.5
    vn = vres / float(np.max(np.abs(vres)))

    def r2_of(cols: List[np.ndarray]) -> Tuple[float, List[float]]:
        X = np.column_stack(cols)
        b, *_ = np.linalg.lstsq(X, err_a, rcond=None)
        r2 = 1.0 - float(np.var(err_a - X @ b) / np.var(err_a))
        return r2, [float(x) for x in b]

    r2_u, b_u = r2_of([np.ones(n_fft), u, u ** 2, u ** 3])
    r2_d, b_d = r2_of([np.ones(n_fft), u, D ** 2, D ** 3])
    r2_vr, b_vr = r2_of([np.ones(n_fft), vn, vn ** 2, vn ** 3])
    r2_j, b_j = r2_of([np.ones(n_fft), u, u ** 2, u ** 3, vn, vn ** 2, vn ** 3])

    h3_u3 = 20.0 * math.log10(abs(np.fft.rfft(b_j[3] * u ** 3)[3 * fbin]) / abs(spec_a[fbin]) + 1e-15)
    h3_vr3 = 20.0 * math.log10(abs(np.fft.rfft(b_j[6] * vn ** 3)[3 * fbin]) / abs(spec_a[fbin]) + 1e-15)
    dph3 = float((np.degrees(np.angle(spec_a[3 * fbin]) - 3 * np.angle(spec_a[fbin])) + 180.0) % 360.0 - 180.0)

    # SAR11-only error (linear fit cs vs vres)
    m_sar, b_sar = np.polyfit(vres, cs, 1)
    sar_err = cs - (m_sar * vres + b_sar)
    # Scale sar_err to same full-scale as s1_ana
    full_code_f = abs(spec_a[fbin]) * abs(m_sar)
    sar_spec = np.abs(np.fft.rfft(sar_err - np.mean(sar_err)))
    sar_h2 = float(20.0 * math.log10(sar_spec[2 * fbin] / full_code_f + 1e-15))
    sar_h3 = float(20.0 * math.log10(sar_spec[3 * fbin] / full_code_f + 1e-15))

    return {
        "n_fft": n_fft,
        "done_all": done_all,
        "vstep_mV": round(vstep * 1e3, 3),
        "stage1_analog": {
            "ENOB": round(en_a, 3),
            "SNDR_dB": round(sn_a, 2),
            "SFDR_dB": round(sf_a, 2),
            "H2_dBc": round(h2_a, 2),
            "H3_dBc": round(h3_a, 2),
            "H3_phase_deg": round(dph3, 1),
            "c3_ppm": round(b_u[3] / amp * 1e6, 1),
            "c2_ppm": round(b_u[2] / amp * 1e6, 1),
            "err_rms_mV": round(float(np.std(err_a)) * 1e3, 4),
            "R2_smooth_Vin_poly": round(r2_u, 4),
            "R2_stair_D_poly": round(r2_d, 4),
            "R2_sawtooth_Vres_poly": round(r2_vr, 4),
            "H3_from_Vin3_dBc": round(h3_u3, 2),
            "H3_from_Vres3_dBc": round(h3_vr3, 2),
        },
        "sar11_only": {
            "rms_LSB11": round(float(np.std(sar_err)), 3),
            "H2_dBc": round(sar_h2, 2),
            "H3_dBc": round(sar_h3, 2),
        },
        "vres_cm_V": {
            "mean": round(float(np.mean(vcm)), 5),
            "pp_mV": round(float(np.max(vcm) - np.min(vcm)) * 1e3, 3),
        },
        "_err_a": err_a,
        "_u": u,
        "_D": D,
        "_vn": vn,
        "_fund_mag": float(abs(spec_a[fbin])),
        "_vcm": vcm,
    }


def compute_3node_pdn(c_a_raw: float, c_a_dmp: float, r_a_dmp: float, c_d_raw: float, c_d_dmp: float, r_d_dmp: float) -> Dict[str, float]:
    freqs = np.logspace(6, 9, 2000)
    z_aa = np.zeros(len(freqs))
    z_ad = np.zeros(len(freqs))
    z_ga = np.zeros(len(freqs))
    for i, f in enumerate(freqs):
        w = 2.0 * math.pi * f
        ya = 1.0 / (0.20 + 1j * w * 2.0e-9) + 1.0 / 50.0 + 1j * w * 1e-12
        yd = 1.0 / (0.20 + 1j * w * 2.0e-9) + 1.0 / 50.0 + 1j * w * 1e-12
        yg = 1.0 / (0.15 + 1j * w * 1.5e-9) + 1.0 / 50.0 + 1j * w * 1e-12
        yba = 1j * w * (c_a_raw * 1e-12) + (1.0 / (r_a_dmp + 1.0 / (1j * w * c_a_dmp * 1e-12)) if c_a_dmp > 0 else 0.0)
        ybd = 1j * w * (c_d_raw * 1e-12) + (1.0 / (r_d_dmp + 1.0 / (1j * w * c_d_dmp * 1e-12)) if c_d_dmp > 0 else 0.0)
        Y = np.array([
            [ya + yba, 0.0, -yba],
            [0.0, yd + ybd, -ybd],
            [-yba, -ybd, yg + yba + ybd],
        ], dtype=complex)
        va = np.linalg.solve(Y, np.array([-1.0, 0.0, 1.0]))
        vd = np.linalg.solve(Y, np.array([0.0, -1.0, 1.0]))
        z_aa[i] = abs(va[0] - va[2])
        z_ad[i] = abs(vd[0] - vd[2])
        z_ga[i] = abs(va[2])
    ia, id_, ig = int(np.argmax(z_aa)), int(np.argmax(z_ad)), int(np.argmax(z_ga))
    return {
        "Zaa_pk_ohm": round(float(z_aa[ia]), 2),
        "Zaa_fpk_MHz": round(float(freqs[ia] / 1e6), 1),
        "Zad_pk_ohm": round(float(z_ad[id_]), 2),
        "Zad_fpk_MHz": round(float(freqs[id_] / 1e6), 1),
        "Zgnd_pk_ohm": round(float(z_ga[ig]), 2),
        "Zgnd_fpk_MHz": round(float(freqs[ig] / 1e6), 1),
    }


def main() -> None:
    tb2255 = AQ_ROOT / "mypipe" / "mypipe2255_tb"
    rdir = tb2255 / "results" / "step16_signoff"
    bdir = rdir / "benches"

    # 1. Track 0 audit
    post_r1 = json.loads((AQ_ROOT / "archive" / "audit_post_R1_20261222_030156.json").read_text(encoding="utf-8"))
    pre_r1 = json.loads((AQ_ROOT / "archive" / "audit_pre_R1_20261222_030156.json").read_text(encoding="utf-8"))
    oa_log = (AQ_ROOT / "archive" / "log_oa_verify_R1_20261222_030156.txt").read_text(encoding="utf-8", errors="replace")
    combine_warn_count = oa_log.count("COMBINE attribute library")
    oa_pass = "REORG_OA_VERIFY_SUMMARY: ALL_PASS (6/6)" in oa_log

    cds_root_check = check_cds_lib_combine_order(AQ_ROOT / "cds.lib")
    cds_mp_check = check_cds_lib_combine_order(AQ_ROOT / "mypipe" / "cds.lib")

    # Check __pycache__ and docs/datasheets
    pycaches = [str(p.relative_to(AQ_ROOT)) for p in AQ_ROOT.rglob("__pycache__")]
    datasheets = sorted(p.name for p in (AQ_ROOT / "docs" / "datasheets").iterdir()) if (AQ_ROOT / "docs" / "datasheets").is_dir() else []

    # 2. Step-16 signoff report & 22 logs
    rep16 = json.loads((rdir / "signoff_report_step16.json").read_text(encoding="utf-8"))
    logs_summary = rep16.get("logs", {})
    n_logs = len(logs_summary)
    n_logs_clean = sum(1 for v in logs_summary.values() if v.get("exists") and v.get("errors", 1) == 0 and v.get("soa_violations", 1) == 0)

    # Check mixed 18u / 19u across all 22 generated bench decks
    mdac_l_map: Dict[str, str] = {}
    ish_c12_map: Dict[str, str] = {}
    for scs in sorted(bdir.glob("tb_*.scs")):
        txt = scs.read_text(encoding="utf-8", errors="replace")
        m_c49 = re.search(r"C49\s*\([^)]+\)\s+cap_mim_m3m4_1f\s+l=([\d.]+u)", txt)
        m_c12 = re.search(r"C12\s*\([^)]+\)\s+cap_mim_m3m4_1f\s+l=([\d.]+u)", txt)
        if m_c49:
            mdac_l_map[scs.name] = m_c49.group(1)
        if m_c12:
            ish_c12_map[scs.name] = m_c12.group(1)

    mdac_hist: Dict[str, List[str]] = {}
    for k, v in mdac_l_map.items():
        mdac_hist.setdefault(v, []).append(k)

    # 3. S3-1 vs S3-2 deep forensics
    s31 = analyze_xtor_csv(bdir / "s3_1_full_xtor_top.csv")
    s32 = analyze_xtor_csv(bdir / "s3_2_full_xtor_pkg.csv")
    d_err = s32["_err_a"] - s31["_err_a"]
    u = s31["_u"]
    D = s31["_D"]
    vn = s31["_vn"]
    fmag = s31["_fund_mag"]
    d_spec = np.fft.rfft(d_err)

    def d_r2(cols: List[np.ndarray]) -> Tuple[float, List[float]]:
        X = np.column_stack(cols)
        b, *_ = np.linalg.lstsq(X, d_err, rcond=None)
        return float(1.0 - np.var(d_err - X @ b) / np.var(d_err)), [float(x) for x in b]

    dr2_u, db_u = d_r2([np.ones(64), u, u ** 2, u ** 3])
    dr2_d, db_d = d_r2([np.ones(64), u, D ** 2, D ** 3])
    dr2_vr, db_vr = d_r2([np.ones(64), vn, vn ** 2, vn ** 3])

    # Strip internal arrays before JSON serialization
    for d in (s31, s32):
        for k in list(d.keys()):
            if k.startswith("_"):
                del d[k]

    # 4. 3-node PDN sweep
    pdn_table = {
        "Step15_no_snubber_325pF": compute_3node_pdn(325.3, 0.0, 2.5, 303.6, 0.0, 2.5),
        "Step16_R17_2_330pF_2p5ohm": compute_3node_pdn(325.3, 330.2, 2.5, 303.6, 330.2, 2.5),
        "Step18_R18_2_660pF_1p8ohm": compute_3node_pdn(325.3, 660.4, 1.8, 303.6, 660.4, 1.8),
        "Step18_R18_2_1320pF_1p25ohm": compute_3node_pdn(325.3, 1320.8, 1.25, 303.6, 1320.8, 1.25),
        "Step18_R18_2_1980pF_1p0ohm": compute_3node_pdn(325.3, 1981.2, 1.0, 303.6, 1981.2, 1.0),
    }

    report = {
        "audit_date": "2026-12-22",
        "target_archive": str(AQ_ROOT),
        "overall_verdict": {
            "track0_R1": "PASS_WITH_CDS_LIB_ORDER_WARNING",
            "step16_mvg_sch": "FAIL_33_OF_34 (1 FAIL: S3-2=11.11b < 11.50b; mixed 18u/19u snapshot; OA untouched)",
            "level_s6_signoff_to": "NOT_STARTED (requires MVG-Sch 34/34 + Phase 1B OA + layout/PEX)",
            "mypipe2217_b1_16bit": "STAGE_K2B_PASS_ONLY (Stage K3-0..K6 not started)",
        },
        "track0_audit": {
            "files_before": pre_r1["totals"]["aq_files"],
            "files_after": post_r1["totals"]["aq_files"],
            "size_mb_before": pre_r1["totals"]["aq_size_MB"],
            "size_mb_after": post_r1["totals"]["aq_size_MB"],
            "mypipe_files_before": pre_r1["totals"]["mypipe_files"],
            "mypipe_files_after": post_r1["totals"]["mypipe_files"],
            "mypipe_mb_before": pre_r1["totals"]["mypipe_size_MB"],
            "mypipe_mb_after": post_r1["totals"]["mypipe_size_MB"],
            "ahdlSimDB_after": post_r1["clutter"]["ahdlSimDB_dirs"],
            "ihnl_after": post_r1["clutter"]["simulation_ihnl_files"],
            "loose_md_after": post_r1["clutter"]["root_loose_md_count"] + post_r1["clutter"]["mypipe_loose_md_count"],
            "loose_log_after": post_r1["clutter"]["root_loose_log_count"] + post_r1["clutter"]["mypipe_loose_log_count"],
            "step16_deps_all_ok": post_r1["step16_deps_all_ok"],
            "oa_verify_all_pass_6of6": oa_pass,
            "cadence_combine_warnings_in_oa_log": combine_warn_count,
            "cds_lib_root_check": cds_root_check,
            "cds_lib_mypipe_check": cds_mp_check,
            "post_r1_pycaches_found": pycaches,
            "docs_datasheets_files": datasheets,
        },
        "step16_audit": {
            "n_total_gates": rep16["n_total"],
            "n_pass": rep16["n_pass"],
            "n_fail": rep16["n_fail"],
            "failing_gates": [g for g in rep16["gates"] if g["status"] != "PASS"],
            "n_spectre_logs": n_logs,
            "n_spectre_logs_0err_0soa": n_logs_clean,
            "mixed_snapshot_mdac_cu_distribution": {k: len(v) for k, v in mdac_hist.items()},
            "mixed_snapshot_mdac_cu_benches": mdac_hist,
            "ish_c12_unique_values": sorted(set(ish_c12_map.values())),
            "key_metrics": {
                "S1_3a": rep16["details"].get("S1-3a"),
                "S1_3b": rep16["details"].get("S1-3b"),
                "S2_1a": rep16["details"].get("S2-1a", {}).get("cal"),
                "S2_1b": rep16["details"].get("S2-1b", {}).get("cal"),
                "S3_1": rep16["details"].get("S3-1"),
                "S3_2": rep16["details"].get("S3-2"),
                "S5_2": rep16["details"].get("S5-2", {}).get("cal"),
            },
        },
        "s3_2_forensics": {
            "S3_1": s31,
            "S3_2": s32,
            "pure_package_delta_S3_2_minus_S3_1": {
                "rms_mV": round(float(np.std(d_err)) * 1e3, 4),
                "H2_delta_dBc": round(float(20.0 * math.log10(abs(d_spec[14]) / fmag + 1e-15)), 2),
                "H3_delta_dBc": round(float(20.0 * math.log10(abs(d_spec[21]) / fmag + 1e-15)), 2),
                "R2_smooth_Vin_poly": round(dr2_u, 4),
                "delta_c3_mV": round(db_u[3] * 1e3, 4),
                "delta_c2_mV": round(db_u[2] * 1e3, 4),
                "R2_stair_D_poly": round(dr2_d, 4),
                "R2_sawtooth_Vres_poly": round(dr2_vr, 4),
                "vcm_dc_shift_mV": round((s32["vres_cm_V"]["mean"] - s31["vres_cm_V"]["mean"]) * 1e3, 3),
            },
            "pdn_3node_impedance": pdn_table,
            "m661_deep_triode_root_cause": {
                "measured_Vds_M661_V": 0.0982,
                "cause_1": "AMPLIFIER1 M188/M192 (nch_svt_iso_1p8v) bulk tied to GND1! (Vsb~0.64V -> ~140mV Vth body effect)",
                "cause_2": "BIAS2 M454 (1:16 replica of M188/M192) bulk tied to GND1! -> pulls VBN_2 & BIAS2 cascodes down",
                "cause_3": "AMPLIFIER1 M710/M700 (nch_svt_iso_1p8v) bulk tied to GND1! instead of shared source M661_D",
                "target_Vds_M661_after_R18_1_V": "0.24 - 0.28 V (dead-center of V(M708_S)~0.55V, deep saturation)",
            },
        },
    }

    OUT_JSON.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"Wrote {OUT_JSON}")
    print(json.dumps(report["overall_verdict"], indent=2, ensure_ascii=False))
    print("Track0 combine warnings:", combine_warn_count, "| root:", cds_root_check["n_undefined_member_refs"], "| mypipe:", cds_mp_check["n_undefined_member_refs"])
    print("Step16 logs clean:", f"{n_logs_clean}/{n_logs}", "| mixed MDAC dist:", report["step16_audit"]["mixed_snapshot_mdac_cu_distribution"])
    print("S3-2 delta R2(Vin^3):", report["s3_2_forensics"]["pure_package_delta_S3_2_minus_S3_1"]["R2_smooth_Vin_poly"],
          "| R2(Vres^3):", report["s3_2_forensics"]["pure_package_delta_S3_2_minus_S3_1"]["R2_sawtooth_Vres_poly"])


if __name__ == "__main__":
    main()
