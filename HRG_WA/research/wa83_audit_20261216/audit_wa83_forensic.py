#!/usr/bin/env python3
"""Independent forensic audit of codex_md Experiment #83 (HRG_WA_unified & 83_弱观测频差与参考相位可辨识性_20261216.md)."""
import collections
import csv
import hashlib
import json
import subprocess
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def main() -> None:
    repo = Path(r"G:\学习资料\HRG")
    root = repo / "HRG_WA"
    uni = root / "HRG_WA_unified"
    out_dir = root / "research" / "wa83_audit_20261216"
    out_dir.mkdir(parents=True, exist_ok=True)

    # 1. Git tracking hygiene in HRG_WA_unified (zero .bin / .mat / .slxc)
    tracked = subprocess.check_output(
        ["git", "-C", str(repo), "-c", "safe.directory=G:/学习资料/HRG", "ls-files", "HRG_WA/HRG_WA_unified"],
        text=True,
    ).splitlines()
    tracked = [x.strip() for x in tracked if x.strip()]
    bad_ext = [x for x in tracked if x.endswith((".bin", ".mat", ".slxc"))]

    # 2. Independent XML strict audit across ALL SLX files in HRG_WA_unified
    strict_ban = {
        "MATLABFcn", "InterpretedMATLABFcn", "MATLABSystem", "S-Function", "M-S-Function",
        "FromWorkspace", "Mux", "Demux", "Selector", "Concatenate", "DiscreteFir",
        "VectorConcatenate", "MatrixConcatenate", "Reshape", "LookupNDDirect",
        "Goto", "From", "ModelReference",
        "BusCreator", "BusSelector", "BusAssignment", "BusToVector", "BusElementIn", "BusElementOut",
    }
    slx_files = sorted(uni.rglob("*.slx"), key=lambda p: p.relative_to(uni).as_posix())
    strict83 = json.loads((uni / "tests/strict83.json").read_text(encoding="utf-8"))
    strict_map = {m["name"]: m for m in strict83["models"]}

    slx_audit = []
    forbidden_hits = []
    matrix_gain_hits = []
    int_dt_blocks = collections.Counter()
    for p in slx_files:
        rel = p.relative_to(uni).as_posix()
        cnt = collections.Counter()
        dt_used = collections.Counter()
        with zipfile.ZipFile(p) as z:
            for name in z.namelist():
                if name.startswith("simulink/systems/") and name.endswith(".xml"):
                    el = ET.fromstring(z.read(name))
                    for blk in el.findall(".//Block"):
                        bt = blk.attrib.get("BlockType", "?")
                        cnt[bt] += 1
                        if bt in strict_ban or bt.startswith("Bus") or bt.endswith("ToBus"):
                            forbidden_hits.append((rel, bt, blk.attrib.get("Name", "")))
                        if bt == "Gain":
                            mult = next((pr.text for pr in blk.findall("P") if pr.attrib.get("Name") == "Multiplication"), "")
                            if "Matrix" in mult:
                                matrix_gain_hits.append((rel, blk.attrib.get("Name", ""), mult))
                        if bt == "DataTypeConversion":
                            odt = next((pr.text for pr in blk.findall("P") if pr.attrib.get("Name") == "OutDataTypeStr"), "")
                            dt_used[odt] += 1
                            int_dt_blocks[odt] += 1
        st = strict_map.get(p.stem, {})
        slx_audit.append({
            "file": rel,
            "sha256_prefix": sha256_file(p)[:16],
            "xml_blocks": sum(cnt.values()),
            "compiled_blocks": st.get("blocks"),
            "compiled_ports": st.get("ports"),
            "inputs": st.get("inputs"),
            "outputs": st.get("outputs"),
            "dt_conversions": dict(dt_used),
        })

    # 3. Verify all JSON test artifacts
    plant83 = json.loads((uni / "tests/plant83_result.json").read_text(encoding="utf-8"))
    afe83 = json.loads((uni / "tests/afe83_results.json").read_text(encoding="utf-8"))
    afe_sw = json.loads((uni / "tests/afe83_sweep_results.json").read_text(encoding="utf-8"))
    ch83 = json.loads((uni / "tests/channels83_results.json").read_text(encoding="utf-8"))
    nat83 = json.loads((uni / "tests/native83.json").read_text(encoding="utf-8"))
    sum83 = json.loads((uni / "tests/summary83.json").read_text(encoding="utf-8"))
    com83 = json.loads((uni / "fixtures/common83_evidence.json").read_text(encoding="utf-8"))
    pair83 = json.loads((uni / "fixtures/pair83_evidence.json").read_text(encoding="utf-8"))

    # Verify WA_Guard_Nav.slx SHA-256 if recorded in native83.json
    nav_sha = sha256_file(uni / "readout/WA_Guard_Nav.slx")
    nav_sha_match = (nat83.get("slx_sha256") == nav_sha) if "slx_sha256" in nat83 else None

    # 4. Deep dissection of scores83.csv (2,688 rows!)
    rows = list(csv.DictReader((uni / "tests/scores83.csv").open(encoding="utf-8")))
    csv_cols = list(rows[0].keys()) if rows else []

    holdout_by_arm_kind = collections.defaultdict(lambda: collections.defaultdict(lambda: collections.Counter()))
    holdout_by_arm_angle_kind = collections.defaultdict(lambda: collections.defaultdict(lambda: collections.Counter()))
    holdout_by_arm_angle = collections.defaultdict(lambda: collections.defaultdict(lambda: collections.Counter()))
    dev_by_arm_angle_kind = collections.defaultdict(lambda: collections.defaultdict(lambda: collections.Counter()))
    ramp_30375 = collections.defaultdict(lambda: collections.defaultdict(list))
    ramp_weak_holdout = collections.defaultdict(lambda: collections.defaultdict(list))
    reject_details_u005 = []

    for r in rows:
        is_dev = int(float(r["dev"])) == 1
        arm = r["arm"]
        kind = r["kind"]
        ang = r["angle"]
        row_id = int(float(r["row"]))
        ramp_dir = "up" if row_id <= 24 else "down"

        def to_int(val):
            try:
                f = float(val)
                return 0 if f != f else int(f)
            except Exception:
                return 0

        sbad = to_int(r["staticBad"])
        mrev = to_int(r["motionReverse"])
        astop = to_int(r["afterStop"])
        gap = to_int(r["gap"])
        afr = to_int(r["angleFrames"])
        arej = to_int(r["allReject"])

        if not is_dev:
            c = holdout_by_arm_kind[arm][kind]
            c["tracks"] += 1
            c["staticBad"] += sbad
            c["motionReverse"] += mrev
            c["afterStop"] += astop
            c["gap"] += gap
            c["angleFrames"] += afr
            c["allReject"] += arej

            ca = holdout_by_arm_angle[arm][ang]
            ca["tracks"] += 1
            ca["staticBad"] += sbad
            ca["motionReverse"] += mrev
            ca["gap"] += gap
            ca["allReject"] += arej

            cak = holdout_by_arm_angle_kind[arm][f"{ang}_{kind}"]
            cak["staticBad"] += sbad
            cak["motionReverse"] += mrev
            cak["gap"] += gap
            cak["allReject"] += arej

            if arm == "wa83_c005" and arej > 0:
                reject_details_u005.append({
                    "row": row_id, "lag": r["lag"], "kind": kind, "angle": ang,
                    "pol": r["pol"], "allReject": arej, "code1": r["code1"], "code2": r["code2"],
                    "staticBad": sbad, "motionReverse": mrev,
                })
            if kind == "clean" and ang in ("9.375", "55.6"):
                ramp_weak_holdout[arm][ramp_dir].append(float(r["dfBias"]))
        else:
            cd = dev_by_arm_angle_kind[arm][f"{ang}_{kind}"]
            cd["staticBad"] += sbad
            cd["motionReverse"] += mrev
            cd["gap"] += gap
            if kind == "clean" and ang == "30.375":
                ramp_30375[arm][ramp_dir].append({
                    "row": row_id, "lag": int(float(r["lag"])), "pol": int(float(r["pol"])),
                    "dfBias": round(float(r["dfBias"]), 5),
                    "dfRms": round(float(r["dfRms"]), 5),
                    "angleMax_urad": round(float(r["angleMax_urad"]), 3),
                })

    # Summarize 30.375 up vs down means per arm
    ramp_30375_summary = {}
    for arm, d in ramp_30375.items():
        ramp_30375_summary[arm] = {}
        for rd in ("up", "down"):
            lst = d.get(rd, [])
            if lst:
                ramp_30375_summary[arm][rd] = {
                    "mean_dfBias_mHz": round(sum(x["dfBias"] for x in lst) / len(lst), 5),
                    "mean_dfRms_mHz": round(sum(x["dfRms"] for x in lst) / len(lst), 5),
                    "mean_angleMax_urad": round(sum(x["angleMax_urad"] for x in lst) / len(lst), 3),
                }

    ramp_weak_summary = {
        arm: {rd: round(sum(vals) / len(vals), 5) for rd, vals in d.items() if vals}
        for arm, d in ramp_weak_holdout.items()
    }

    # 5. Deterministic mathematical proof of Bug 1A in identify83.m (prev = f corruption on sustained 2-packet fault!)
    # Simulate identify83 core loop on a 2-packet sustained +1.5 mHz ref glitch (no physical change, weak or strong!)
    def sim_identify83_sustained_fault():
        # 5 consecutive clean packets at 50.0 mHz, then 2 corrupted packets at 51.5 mHz, then 2 clean at 50.0 mHz
        # Strong zone (k=1e-4 >= kHi), physical truth stays 50.0 mHz (r=0, k=1e-4)
        vals = [50.0, 50.0, 50.0, 50.0, 51.5, 51.5, 50.0, 50.0]
        r_true = [0.0] * len(vals)
        k_true = [1e-4] * len(vals)
        prev = 50.0
        a = 0.0
        b = 1e-4
        pass_flag = False
        v = 0.0
        trace = []
        for idx, f in enumerate(vals):
            r = r_true[idx]
            k = k_true[idx]
            pair = idx > 0
            j = f - prev
            edge = pair and abs(j) >= 0.65
            code = 0
            if edge:
                z = (r - a - (prev - 50.0) * (k - b)) / k
                B = 0.45
                if abs(j) - 2 * B > 0:
                    if abs(z - j) <= B:
                        code = 1
                    elif abs(z) <= B:
                        code = -1
            if pair and (not edge) and pass_flag:
                v = max(-0.20, min(0.20, (v + j) * 0.5))
            else:
                v = 0.0
            pass_flag = (not edge) or (code == 1)
            trace.append({
                "pkt": idx, "f_in": f, "prev_used": prev, "j": round(j, 3),
                "edge": edge, "code": code, "allowed": pass_flag,
            })
            # BUGGY line 51 of identify83.m: unconditionally overwrites prev = f even when code == -1!
            a, b, prev = r, k, f
        return trace

    sustained_fault_proof = sim_identify83_sustained_fault()

    report = {
        "audit_date": "2026-12-16",
        "target_experiment": 83,
        "git_hygiene": {
            "tracked_count": len(tracked),
            "bad_ext_files": bad_ext,
            "pass_zero_bin_mat": len(bad_ext) == 0,
        },
        "strict_xml_audit_15_slx": {
            "slx_count": len(slx_files),
            "compiled_blocks_total": strict83["blocks"],
            "compiled_ports_total": strict83["ports"],
            "forbidden_hits": forbidden_hits,
            "matrix_gain_hits": matrix_gain_hits,
            "data_type_conversions_summary": dict(int_dt_blocks),
            "models": slx_audit,
        },
        "native83_slx_sha_match": nav_sha_match,
        "plant83_summary": plant83,
        "afe83_summary": afe83,
        "channels83_summary": ch83,
        "afe_sweep_summary": afe_sw,
        "common83_evidence": com83,
        "scores83_csv_columns": csv_cols,
        "scores83_row_count": len(rows),
        "holdout_by_arm_kind": {m: {k: dict(v) for k, v in d.items()} for m, d in holdout_by_arm_kind.items()},
        "holdout_by_arm_angle_kind": {m: {k: dict(v) for k, v in d.items()} for m, d in holdout_by_arm_angle_kind.items()},
        "holdout_by_arm_angle": {m: {k: dict(v) for k, v in d.items()} for m, d in holdout_by_arm_angle.items()},
        "ramp_30375_clean_summary": ramp_30375_summary,
        "ramp_weak_holdout_bias_mHz": ramp_weak_summary,
        "u005_holdout_reject_count": len(reject_details_u005),
        "u005_holdout_reject_sample": reject_details_u005[:8],
        "sustained_fault_prev_overwrite_bug_proof": sustained_fault_proof,
    }

    assert report["git_hygiene"]["pass_zero_bin_mat"]
    assert len(forbidden_hits) == 0
    assert len(matrix_gain_hits) == 0

    out_json = out_dir / "wa83_forensic_audit.json"
    out_json.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")

    print("WA83_FORENSIC_AUDIT_PASS")
    print(f"SLX: {len(slx_files)}, blocks: {strict83['blocks']}, ports: {strict83['ports']}, forbidden: {len(forbidden_hits)}, matgain: {len(matrix_gain_hits)}")
    print("\n=== HOLDOUT BY ARM & KIND (staticBad / motionReverse / gap / allReject) ===")
    for m in sorted(holdout_by_arm_kind.keys()):
        tot_sb = sum(d["staticBad"] for d in holdout_by_arm_kind[m].values())
        tot_mr = sum(d["motionReverse"] for d in holdout_by_arm_kind[m].values())
        tot_gp = sum(d["gap"] for d in holdout_by_arm_kind[m].values())
        print(f"  [{m:12s}] TOTAL sbad={tot_sb:5d} mrev={tot_mr:4d} gap={tot_gp:2d}")
        for cls in ["clean", "pulse", "phase", "step"]:
            d = holdout_by_arm_kind[m].get(cls, {})
            if d:
                print(f"    {cls:6s}: sbad={d['staticBad']:5d} mrev={d['motionReverse']:4d} astop={d['afterStop']:5d} gap={d['gap']:2d} rej={d['allReject']:3d}")
    print("\n=== HOLDOUT BY ARM & ANGLE & KIND (sbad/mrev/gap/rej > 0) ===")
    for m in ["v81_iq", "v82", "unknown", "tight"]:
        if m in holdout_by_arm_angle_kind:
            print(f"  [{m}]")
            for ak, v in sorted(holdout_by_arm_angle_kind[m].items()):
                if v["staticBad"] > 0 or v["motionReverse"] > 0 or v["allReject"] > 0:
                    print(f"    {ak:14s}: sbad={v['staticBad']:5d} mrev={v['motionReverse']:4d} gap={v['gap']:2d} rej={v['allReject']:2d}")
    print("\n=== DEV 30.375 deg CLEAN UP vs DOWN RAMP ===")
    for arm, d in sorted(ramp_30375_summary.items()):
        print(f"  [{arm:12s}]", d)
    print("\n=== HOLDOUT WEAK (9.375/55.6) CLEAN dfBias mHz (UP vs DOWN) ===")
    for arm, d in sorted(ramp_weak_summary.items()):
        print(f"  [{arm:12s}]", d)
    print("\n=== PLANT83 & AFE83 KEY RESULTS ===")
    print("  plant83:", {k: v for k, v in plant83.items() if not isinstance(v, list)})
    print("  afe83:", afe83)
    print("  channels83:", ch83)


if __name__ == "__main__":
    main()
