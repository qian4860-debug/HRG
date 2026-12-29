#!/usr/bin/env python3
"""Independent forensic audit of #91-#93 (HRG_WA_unified CSVs, JSONs, SLX XMLs)."""
from __future__ import annotations

import csv
import json
import math
import zipfile
from collections import defaultdict
from pathlib import Path
from xml.etree import ElementTree as ET

ROOT = Path(r"G:\学习资料\HRG\HRG_WA")
UNIFIED = ROOT / "HRG_WA_unified"
TESTS = UNIFIED / "tests"
OUT_DIR = ROOT / "research" / "wa91_93_audit_20261229"

FORBIDDEN_TYPES = {
    "MATLABSystem",
    "M-S-Function",
    "S-Function",
    "SubSystem:MATLAB Function",
    "DiscreteFir",
    "FromWorkspace",
    "BusCreator",
    "BusSelector",
    "Mux",
    "Demux",
}


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open("r", encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def rms(vals: list[float]) -> float:
    return math.sqrt(sum(v * v for v in vals) / len(vals)) if vals else float("nan")


def audit_slx_xml() -> dict:
    strict = json.loads((TESTS / "strictAll93.json").read_text(encoding="utf-8"))
    disk_slx = sorted(UNIFIED.rglob("*.slx"))
    disk_names = {p.stem: p for p in disk_slx}
    strict_names = {m["name"] for m in strict["models"]}

    new_91_93 = sorted(p for p in disk_slx if p.stem.startswith(("WA91_", "WA92_", "WA93_")))
    xml_violations = []
    block_counts = {}
    for p in new_91_93:
        bcount = 0
        with zipfile.ZipFile(p, "r") as zf:
            xml_files = [n for n in zf.namelist() if n.startswith("simulink/systems/") and n.endswith(".xml")]
            for xf in xml_files:
                root = ET.fromstring(zf.read(xf))
                for blk in root.iter("Block"):
                    bcount += 1
                    btype = blk.attrib.get("BlockType", "")
                    if btype in FORBIDDEN_TYPES:
                        xml_violations.append({"model": p.stem, "file": xf, "type": btype, "name": blk.attrib.get("Name", "")})
                    if btype == "SubSystem":
                        for prop in blk.findall("P"):
                            if prop.attrib.get("Name") == "SFBlockType" and prop.text == "MATLAB Function":
                                xml_violations.append({"model": p.stem, "file": xf, "type": "MATLABFunction", "name": blk.attrib.get("Name", "")})
                    if btype == "Gain":
                        for prop in blk.findall("P"):
                            if prop.attrib.get("Name") == "Multiplication" and "Matrix" in (prop.text or ""):
                                xml_violations.append({"model": p.stem, "file": xf, "type": "MatrixGain", "name": blk.attrib.get("Name", "")})
        block_counts[p.stem] = bcount

    return {
        "strictAll93_count": strict["count"],
        "strictAll93_blocks": strict["blocks"],
        "strictAll93_ports": strict["ports"],
        "strictAll93_forbidden": strict["forbidden"],
        "strictAll93_matrix_gains": strict["matrix_gains"],
        "strictAll93_non_scalar": strict["non_scalar"],
        "disk_slx_count": len(disk_slx),
        "missing_from_disk": sorted(strict_names - set(disk_names)),
        "extra_on_disk": sorted(set(disk_names) - strict_names),
        "new_91_93_count": len(new_91_93),
        "new_91_93_xml_violations": xml_violations,
        "new_91_93_block_counts": block_counts,
    }


def audit_91() -> dict:
    p91 = read_csv(TESTS / "pairs91.csv")
    t91 = read_csv(TESTS / "transfer91.csv")
    m91 = read_csv(TESTS / "mirror91.csv")
    o91 = read_csv(TESTS / "order91.csv")
    s91 = read_csv(TESTS / "settle91.csv")
    c91 = read_csv(TESTS / "cv91.csv")

    by_n_std = defaultdict(list)
    matched_std = {}
    for r in p91:
        n = int(r["n"])
        cid = int(r["id"])
        sa = float(r["stdAngle"])
        if cid == 35:
            matched_std[str(n)] = sa
        elif n in (0, 200, 256, 800) and cid in (2, 3, 4, 5, 6, 7, 8, 9, 10, 11):
            by_n_std[str(n)].append(sa)

    # Check noise-PSD analytic prediction
    # N800 nominal ~ 2.7285 urad (from id=2)
    n800_id2 = next(float(r["stdAngle"]) for r in p91 if int(r["n"]) == 800 and int(r["id"]) == 2)
    n200_id2 = next(float(r["stdAngle"]) for r in p91 if int(r["n"]) == 200 and int(r["id"]) == 2)
    n256_id2 = next(float(r["stdAngle"]) for r in p91 if int(r["n"]) == 256 and int(r["id"]) == 2)

    adc_rms = 11.0  # uV
    adc_q = (2e6 / 65536.0) / math.sqrt(12.0)  # 8.8098 uV
    k_scale = n800_id2 / (math.hypot(adc_rms, adc_q) / math.sqrt(800.0))
    pred_n200_unscaled = k_scale * math.hypot(adc_rms, adc_q) / math.sqrt(200.0)
    pred_n200_matched = k_scale * math.hypot(adc_rms * math.sqrt(200 / 800), adc_q) / math.sqrt(200.0)
    pred_n256_unscaled = k_scale * math.hypot(adc_rms, adc_q) / math.sqrt(256.0)
    pred_n256_matched = k_scale * math.hypot(adc_rms * math.sqrt(256 / 800), adc_q) / math.sqrt(256.0)

    return {
        "pairs91_rows": len(p91),
        "transfer91_pass": sum(int(r["pass"]) for r in t91),
        "transfer91_total": len(t91),
        "mirror91_pass": sum(int(r["pass"]) for r in m91),
        "order91_role0_max_neq": max(int(r["neq"]) for r in o91 if int(r["role"]) == 0),
        "order91_role1_max_neq": max(int(r["neq"]) for r in o91 if int(r["role"]) == 1),
        "settle91_pass": sum(int(r["onePeriod"]) for r in s91),
        "cv91_pass": sum(int(r["guardPass"]) for r in c91),
        "noise_psd_forensics": {
            "adc_analog_uV": adc_rms,
            "adc16_quant_uV": round(adc_q, 4),
            "adc16_quant_power_frac_at_matched_N200": round((adc_q ** 2) / ((adc_rms * 0.5) ** 2 + adc_q ** 2), 4),
            "n800_id2_stdAngle": n800_id2,
            "n200_id2_stdAngle": n200_id2,
            "n200_id35_matched_stdAngle": matched_std["200"],
            "n256_id2_stdAngle": n256_id2,
            "n256_id35_matched_stdAngle": matched_std["256"],
            "analytic_pred_n200_unscaled": round(pred_n200_unscaled, 4),
            "analytic_pred_n200_matched": round(pred_n200_matched, 4),
            "analytic_pred_n256_unscaled": round(pred_n256_unscaled, 4),
            "analytic_pred_n256_matched": round(pred_n256_matched, 4),
            "ratio_n200_to_n800": round(n200_id2 / n800_id2, 4),
            "ratio_n256_to_n800": round(n256_id2 / n800_id2, 4),
        },
    }


def audit_92() -> dict:
    out = {}
    for tag, sub in [("base", TESTS), ("ef", TESTS / "EF92")]:
        rows = read_csv(sub / "pairs92_200.csv") + read_csv(sub / "pairs92_256.csv")
        by_nu = defaultdict(list)
        for r in rows:
            by_nu[(int(r["n"]), int(r["unit"]))].append(r)
        summary = {}
        for (n, u), rs in sorted(by_nu.items()):
            summary[f"N{n}_U{u}"] = {
                "pass": sum(int(r["pass"]) for r in rs),
                "total": len(rs),
                "zero_pass": sum(abs(float(r["zero"])) <= 2.0 for r in rs),
                "scale_pass": sum(abs(float(r["scale"]) - 1.0) <= 0.02 for r in rs),
                "dir_pass": sum(int(r["good"]) == 3400 for r in rs),
                "zero_rms": round(rms([float(r["zero"]) for r in rs]), 4),
                "scale_rms_pct": round(rms([(float(r["scale"]) - 1.0) * 100.0 for r in rs]), 4),
            }
        out[tag] = summary
    return out


def audit_93() -> dict:
    p200 = read_csv(TESTS / "pairs93_200.csv")
    p256 = read_csv(TESTS / "pairs93_256.csv")
    e200 = read_csv(TESTS / "events93_200.csv")
    e256 = read_csv(TESTS / "events93_256.csv")
    d93 = read_csv(TESTS / "dac93_pairs.csv")
    ov93 = read_csv(TESTS / "dac93_overload.csv")
    phw = read_csv(TESTS / "phase93_witness.csv")
    php = read_csv(TESTS / "phase93_pair.csv")
    dir_dyn = read_csv(TESTS / "direction93_dynamic.csv")

    # (1) Blind groups 1..6 summary
    blind = {}
    for n_label, rows in [("N200", p200), ("N256", p256)]:
        for ef in (0, 1):
            sub = [r for r in rows if int(r["g"]) <= 6 and int(r["ef"]) == ef]
            blind[f"{n_label}_ef{ef}"] = {
                "cases": len(sub),
                "pass": sum(int(r["pass"]) for r in sub),
                "oldPass": sum(int(r["oldPass"]) for r in sub),
                "zero_rms": round(rms([float(r["zero"]) for r in sub]), 4),
                "scale_rms_pct": round(rms([float(r["scalePct"]) for r in sub]), 4),
                "max_abs_scale_pct": round(max(abs(float(r["scalePct"])) for r in sub), 4),
                "good_sum": sum(int(r["good"]) for r in sub),
                "good_denom": 3400 * len(sub),
                "u50_pass": sum(int(r["pass"]) for r in sub if int(r["unit"]) == 50),
                "u100_pass": sum(int(r["pass"]) for r in sub if int(r["unit"]) == 100),
                "u50_scale_rms": round(rms([float(r["scalePct"]) for r in sub if int(r["unit"]) == 50]), 4),
                "u100_scale_rms": round(rms([float(r["scalePct"]) for r in sub if int(r["unit"]) == 100]), 4),
            }

    # (2) Differential pole groups 7..10 summary
    diff = {}
    for n_label, rows in [("N200", p200), ("N256", p256)]:
        for trk in (0, 1):
            for grp_tag, gset in [("g7_9_diff", {7, 8, 9}), ("g10_ctrl", {10})]:
                sub = [r for r in rows if int(r["g"]) in gset and int(r["track"]) == trk]
                diff[f"{n_label}_{grp_tag}_trk{trk}"] = {
                    "cases": len(sub),
                    "pass": sum(int(r["pass"]) for r in sub),
                    "zero_rms": round(rms([float(r["zero"]) for r in sub]), 4),
                    "scale_rms_pct": round(rms([float(r["scalePct"]) for r in sub]), 4),
                    "valid_sum": sum(int(r["valid"]) for r in sub),
                    "valid_denom": 5100 * len(sub),
                    "good_sum": sum(int(r["good"]) for r in sub),
                    "rev_sum": sum(int(r["rev"]) for r in sub),
                    "fls_sum": sum(int(r["fls"]) for r in sub),
                }

    # (3) Events93 dynamic comparison (92 vs 93 across 32 reversals, 16 stops, 16 starts)
    ev_all = e200 + e256
    by_ev_alg = defaultdict(list)
    for r in ev_all:
        ev = int(r["event"])
        etype = {1: "rev_neg", 2: "stop", 3: "start_neg", 4: "rev_pos"}[ev]
        by_ev_alg[(etype, int(r["algorithm"]))].append(r)

    ev_summary = {}
    for (etype, alg), rs in sorted(by_ev_alg.items()):
        ev_summary[f"{etype}_alg{alg}"] = {
            "count": len(rs),
            "mean_settle_ms": round(sum(float(r["settle_ms"]) for r in rs) / len(rs), 2),
            "max_settle_ms": round(max(float(r["settle_ms"]) for r in rs), 2),
            "mean_opposite": round(sum(int(r["opposite"]) for r in rs) / len(rs), 2),
            "max_opposite": max(int(r["opposite"]) for r in rs),
            "mean_falseStop": round(sum(int(r["falseStop"]) for r in rs) / len(rs), 2),
            "max_falseStop": max(int(r["falseStop"]) for r in rs),
        }

    # Pairwise count of reversals where alg93 had MORE opposite-sign frames than alg92
    rev_worse_opp = 0
    rev_total = 0
    stop_worse_ms = 0
    stop_total = 0
    indexed_ev = {}
    for r in ev_all:
        key = (int(r["n"]), int(r["unit"]), int(r["group"]), int(r["ef"]), int(r["event"]))
        indexed_ev[(key, int(r["algorithm"]))] = r
    for (key, alg), r93 in indexed_ev.items():
        if alg != 93:
            continue
        r92 = indexed_ev[(key, 92)]
        ev = key[4]
        if ev in (1, 4):
            rev_total += 1
            if int(r93["opposite"]) > int(r92["opposite"]):
                rev_worse_opp += 1
        elif ev == 2:
            stop_total += 1
            if float(r93["settle_ms"]) > float(r92["settle_ms"]):
                stop_worse_ms += 1

    # (4) Synthetic direction93_dynamic.csv (24 independent seeds = rows where seed >= 93001)
    syn_ind = [r for r in dir_dyn if int(r["seed"]) >= 93001]
    syn_by_ev = defaultdict(list)
    for r in syn_ind:
        syn_by_ev[r["event"]].append(r)
    syn_summary = {}
    for ev, rs in sorted(syn_by_ev.items()):
        s93 = [float(r["settled_ms"]) for r in rs if r["settled_ms"] != "NaN"]
        s92 = [float(r["settled92_ms"]) for r in rs if r["settled92_ms"] != "NaN"]
        syn_summary[ev] = {
            "n": len(rs),
            "mean_settled92_ms": round(sum(s92) / len(s92), 2) if s92 else None,
            "mean_settled93_ms": round(sum(s93) / len(s93), 2) if s93 else None,
            "max_settled92_ms": round(max(s92), 2) if s92 else None,
            "max_settled93_ms": round(max(s93), 2) if s93 else None,
            "mean_rev92": round(sum(int(r["reverse92"]) for r in rs) / len(rs), 1),
            "mean_rev93": round(sum(int(r["reverse"]) for r in rs) / len(rs), 1),
            "fls92_total": sum(int(r["falseStatic92"]) for r in rs),
            "fls93_total": sum(int(r["falseStatic"]) for r in rs),
        }

    # (5) DAC93 pairs summary
    dac_rnd = [r for r in d93 if r["variant"] == "round"]
    dac_car = [r for r in d93 if r["variant"] == "carry"]
    dac_summary = {
        "round_oddFundLsb_mean": round(sum(float(r["oddFundLsb"]) for r in dac_rnd) / len(dac_rnd), 6),
        "carry_oddFundLsb_mean": round(sum(float(r["oddFundLsb"]) for r in dac_car) / len(dac_car), 6),
        "oddFund_reduction_x": round(
            (sum(float(r["oddFundLsb"]) for r in dac_rnd) / len(dac_rnd))
            / (sum(float(r["oddFundLsb"]) for r in dac_car) / len(dac_car)),
            2,
        ),
        "round_changePct_rms": round(rms([float(r["changePct"]) for r in dac_rnd]), 4),
        "carry_changePct_rms": round(rms([float(r["changePct"]) for r in dac_car]), 4),
        "linear_errPct_rms": round(rms([float(r["linPct"]) for r in dac_rnd]), 4),
        "round_errPct_rms": round(rms([float(r["errPct"]) for r in dac_rnd]), 4),
        "carry_errPct_rms": round(rms([float(r["errPct"]) for r in dac_car]), 4),
        "overload_max_reopen_lsb": max(float(r["firstReopenLsb"]) for r in ov93),
    }

    # (6) PhasePair noise penalty (pole-only test: single vs paired)
    pp_pole = [r for r in php if r["test"] == "pole"]
    pp_summary = {
        "pole_single_mrad_N200": float(pp_pole[0]["single_mrad"]),
        "pole_paired_mrad_N200": float(pp_pole[0]["paired_mrad"]),
        "pole_noise_penalty_x_N200": round(float(pp_pole[0]["paired_mrad"]) / float(pp_pole[0]["single_mrad"]), 3),
        "pole_noise_penalty_x_N256": round(float(pp_pole[1]["paired_mrad"]) / float(pp_pole[1]["single_mrad"]), 3),
        "witnessMismatch_paired_mrad_N200": float(next(r["paired_mrad"] for r in php if r["test"] == "witnessMismatch" and int(r["N"]) == 200)),
        "witness_step_t90_ms_N200": float(next(r["t90_ms"] for r in phw if r["test"] == "step" and int(r["N"]) == 200)),
    }

    return {
        "blind_g1_6": blind,
        "diff_g7_10": diff,
        "events93_summary": ev_summary,
        "events93_pairwise_regressions": {
            "reversals_worse_opposite_frames": f"{rev_worse_opp}/{rev_total}",
            "stops_worse_settle_ms": f"{stop_worse_ms}/{stop_total}",
        },
        "direction93_synthetic_24seeds": syn_summary,
        "dac93_summary": dac_summary,
        "phase93_summary": pp_summary,
    }


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    report = {
        "slx_xml_audit": audit_slx_xml(),
        "exp91_audit": audit_91(),
        "exp92_audit": audit_92(),
        "exp93_audit": audit_93(),
    }
    mat_path = OUT_DIR / "matlab_counterfactuals.json"
    if mat_path.exists():
        report["matlab_counterfactuals"] = json.loads(mat_path.read_text(encoding="utf-8"))

    out_path = OUT_DIR / "wa91_93_forensic_results.json"
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"Wrote forensic audit JSON: {out_path}")
    print("SLX XML violations:", len(report["slx_xml_audit"]["new_91_93_xml_violations"]))
    print("Noise PSD forensics:", json.dumps(report["exp91_audit"]["noise_psd_forensics"], indent=2))
    print("Events93 pairwise regressions:", report["exp93_audit"]["events93_pairwise_regressions"])
    print("DAC93 summary:", json.dumps(report["exp93_audit"]["dac93_summary"], indent=2))
    print("Phase93 summary:", json.dumps(report["exp93_audit"]["phase93_summary"], indent=2))


if __name__ == "__main__":
    main()
