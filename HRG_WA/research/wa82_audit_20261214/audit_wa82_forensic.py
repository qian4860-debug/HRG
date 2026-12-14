#!/usr/bin/env python3
"""Independent forensic audit of codex_md Experiment #82 (wa82: 120-SLX scalar refactor,
hrg_wa_envelope/carrier, and hrg_wa82_readout 425-frame window experiment).
"""
import collections
import hashlib
import json
import os
import re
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
    out_dir = root / "research" / "wa82_audit_20261214"
    out_dir.mkdir(parents=True, exist_ok=True)

    proj = json.loads((root / "research/scalar_audit_20261213/project.json").read_text(encoding="utf-8"))
    win82 = json.loads((root / "HRG_WA_simulink/readout/evidence/window82.json").read_text(encoding="utf-8"))
    val82 = json.loads((root / "HRG_WA_simulink/evidence/wa82/validation_results.json").read_text(encoding="utf-8"))
    car_c = json.loads((root / "HRG_WA_simulink/tests/check_wa_carrier.json").read_text(encoding="utf-8"))
    car_w = json.loads((root / "HRG_WA_simulink/tests/check_wa_carrier_wave.json").read_text(encoding="utf-8"))
    tdm_s = json.loads((root / "research/scalar_audit_20261213/tdm_residual_serial.json").read_text(encoding="utf-8"))
    head_def = json.loads(
        (root / "HRG_WA_Digital_ASIC_MATLAB_v4_6_5_FRP_validation_fix/HRG_WA/config/head_default.json").read_text(
            encoding="utf-8"
        )
    )

    # 1. Independent XML scan of ALL 120 SLX files with strict (#80/#81) vs relaxed (#82) banlists
    ban_82 = {
        "BusCreator", "BusSelector", "BusAssignment", "BusToVector",
        "BusElementIn", "BusElementOut", "Mux", "Demux", "Selector",
        "Concatenate", "VectorConcatenate", "MatrixConcatenate", "Reshape",
        "MATLABFcn", "InterpretedMATLABFcn",
    }
    extra_strict_80_81 = {
        "M-S-Function", "S-Function", "MATLABSystem", "FromWorkspace", "DiscreteFir",
    }

    slx_files = sorted(
        [p for p in root.rglob("*.slx") if "slprj" not in p.parts and "_work" not in p.parts],
        key=lambda p: p.relative_to(root).as_posix(),
    )

    hash_mismatches = []
    ban82_hits = []
    strict_hits = collections.defaultdict(list)
    block_totals = collections.Counter()
    max_xml_blocks = []
    matrix_gain_files = []
    proj_map = {m["file"]: m for m in proj["models"]}

    for p in slx_files:
        rel = p.relative_to(root).as_posix()
        digest = sha256_file(p)
        if rel not in proj_map or proj_map[rel]["sha256"] != digest:
            hash_mismatches.append(rel)

        cnt = collections.Counter()
        has_mat_gain = False
        with zipfile.ZipFile(p) as z:
            for name in z.namelist():
                if name.startswith("simulink/systems/") and name.endswith(".xml"):
                    raw = z.read(name)
                    el = ET.fromstring(raw)
                    for blk in el.findall(".//Block"):
                        bt = blk.attrib.get("BlockType", "?")
                        cnt[bt] += 1
                        if bt == "Gain":
                            for pr in blk.findall("P"):
                                if pr.attrib.get("Name") == "Multiplication" and pr.text and "Matrix" in pr.text:
                                    has_mat_gain = True
        block_totals.update(cnt)
        if ban_82 & set(cnt.keys()):
            ban82_hits.append((rel, sorted(ban_82 & set(cnt.keys()))))
        for k in extra_strict_80_81:
            if cnt[k] > 0:
                strict_hits[k].append({"file": rel, "count": cnt[k]})
        if has_mat_gain:
            matrix_gain_files.append(rel)
        ports = proj_map[rel]["scalar_ports"] if rel in proj_map else None
        max_xml_blocks.append({"file": rel, "xml_blocks": sum(cnt.values()), "scalar_ports": ports})

    max_xml_blocks.sort(key=lambda x: -(x["scalar_ports"] or 0))

    # 2. Verify whether #80 and #81 frozen SLX files were untouched by #82
    slx80_sha = sha256_file(root / "research/guard_joint_rtl_20261210/hrg_wa80_native.slx")
    slx81_sha = sha256_file(root / "research/reference_event_20261212/hrg_wa81_native.slx")
    slx82_ro_sha = sha256_file(root / "HRG_WA_simulink/readout/hrg_wa82_readout.slx")
    frozen_checks = {
        "hrg_wa80_native_untouched": slx80_sha == "bf4f4985af47457307f42b4b15172e6a4a5df3fe6848e867609feea344c3cb7e",
        "hrg_wa81_native_untouched": slx81_sha == "d47bdfff128c02dd54a246b5cc4e83a9a9d7640e97b84aa00f2e1f1c1d5e19e2"
        or slx81_sha == json.loads((root / "research/reference_event_20261212/verify81_native.json").read_text(encoding="utf-8"))["slx_sha256"],
        "hrg_wa82_readout_sha_match": slx82_ro_sha == win82["slx_sha256"],
    }

    # 3. Check #82 git commit history & .bin tracking
    git_log_82 = subprocess.check_output(
        [
            "git", "-C", str(repo), "-c", "safe.directory=G:/学习资料/HRG",
            "log", "--grep=wa82", "--oneline",
        ],
        text=True,
    ).splitlines()
    tracked_bins_82 = subprocess.check_output(
        [
            "git", "-C", str(repo), "-c", "safe.directory=G:/学习资料/HRG",
            "ls-files", "HRG_WA/HRG_WA_simulink", "HRG_WA/tools/wa82", "HRG_WA/research/scalar_audit_20261213",
        ],
        text=True,
    ).splitlines()
    tracked_bins_82 = [x for x in tracked_bins_82 if x.endswith(".bin")]

    # 4. Analyze window82.json records (prove WHY 408 vs 425 had zero effect on all 36 real-waveform runs)
    win_recs = win82["records"]
    real_recs = [r for r in win_recs if not r["label"].startswith(("all_taps", "endpoint_", "late_"))]
    synth_recs = [r for r in win_recs if r["label"].startswith(("all_taps", "endpoint_", "late_"))]
    real_iso_changed = sum(int(r["iso_changed"]) for r in real_recs)
    real_dir_changed = sum(int(r["direction_changed"]) for r in real_recs)
    max_end_err_delta_urad = max(
        abs(float(r["end_error408_urad"]) - float(r["end_error425_urad"])) for r in real_recs
    )
    synth_summary = [
        {
            "label": r["label"],
            "iso_changed": int(r["iso_changed"]),
            "direction_changed": int(r["direction_changed"]),
            "mean_residual_delta_max": r["mean_residual_delta_max"],
        }
        for r in synth_recs
    ]

    # 5. Check piezo_v10 M-S-Function dependency
    piezo_v10_msfun = [x for x in strict_hits["M-S-Function"] if "piezo_v10" in x["file"]]
    research_msfun = [x for x in strict_hits["M-S-Function"] if x["file"].startswith("research/")]
    layered_msfun = [x for x in strict_hits["M-S-Function"] if "piezo_v10" not in x["file"] and not x["file"].startswith("research/")]

    report = {
        "audit_date": "2026-12-14",
        "target_experiment": 82,
        "wa82_commits": git_log_82,
        "git_zero_bin_tracked": len(tracked_bins_82) == 0,
        "slx_count_disk": len(slx_files),
        "slx_count_project_json": proj["slx"],
        "compiled_ports_project_json": proj["compiled_ports"],
        "sha256_mismatch_count": len(hash_mismatches),
        "sha256_mismatches": hash_mismatches,
        "ban82_xml_violations": ban82_hits,
        "frozen_model_integrity": frozen_checks,
        "strict_80_81_hidden_blocks": {
            "M-S-Function_files": len(strict_hits["M-S-Function"]),
            "M-S-Function_total_blocks": block_totals["M-S-Function"],
            "M-S-Function_breakdown": {
                "piezo_v10": len(piezo_v10_msfun),
                "layered_v2_v9": len(layered_msfun),
                "research_a3_a4_etc": len(research_msfun),
            },
            "S-Function_files": len(strict_hits["S-Function"]),
            "MATLABSystem_files": len(strict_hits["MATLABSystem"]),
            "FromWorkspace_files": len(strict_hits["FromWorkspace"]),
            "DiscreteFir_files": len(strict_hits["DiscreteFir"]),
            "DiscreteFir_total_blocks": block_totals["DiscreteFir"],
            "DiscreteFir_details": strict_hits["DiscreteFir"],
            "matrix_gain_files": matrix_gain_files,
            "Goto_From_total_blocks": block_totals["Goto"] + block_totals["From"],
            "LookupNDDirect_total_blocks": block_totals["LookupNDDirect"],
        },
        "top_10_largest_slx_by_ports": max_xml_blocks[:10],
        "headline_model_parameter_mismatch": {
            "source_json": "HRG_WA_Digital_ASIC_MATLAB_v4_6_5_FRP_validation_fix/HRG_WA/config/head_default.json",
            "envelope_carrier_f0_hz": head_def["mechanical"]["f0_hz"],
            "envelope_carrier_Q": head_def["mechanical"]["quality_factor"],
            "envelope_carrier_split_hz": head_def["mechanical"]["frequency_split_hz"],
            "envelope_carrier_tau_s": round(
                head_def["mechanical"]["quality_factor"] / (3.141592653589793 * head_def["mechanical"]["f0_hz"]), 2
            ),
            "target_piezo_hrg_f0_hz": 6800.0,
            "target_piezo_hrg_Q": 30000.0,
            "target_piezo_hrg_split_hz": 0.050,
            "target_piezo_hrg_tau_s": round(30000.0 / (3.141592653589793 * 6800.0), 2),
        },
        "window82_readout_audit": {
            "compiled_blocks": win82["blocks_checked"],
            "scalar_ports": win82["scalar_ports"],
            "root_inports": win82["root_scalar_inports"],
            "root_outports": win82["root_scalar_outports"],
            "native_runs": win82["native_runs"],
            "native_frames": win82["native_frames"],
            "exact_discrete_mismatches": win82["exact_discrete_mismatches"],
            "late_sample_leak": win82["late_sample_leak"],
            "real_waveform_runs": len(real_recs),
            "real_iso_changed_total": real_iso_changed,
            "real_dir_changed_total": real_dir_changed,
            "real_max_end_err_delta_urad": max_end_err_delta_urad,
            "synthetic_probe_records": synth_summary,
        },
        "validation_and_carrier_summary": {
            "envelope_tests_passed": f"{sum(1 for t in val82['tests'] if t['pass'])}/{len(val82['tests'])}",
            "carrier_const_keys": {k: v for k, v in car_c.items() if not isinstance(v, (list, dict))},
            "carrier_wave_keys": {k: v for k, v in car_w.items() if not isinstance(v, (list, dict))},
            "tdm_residual_serial": {k: v for k, v in tdm_s.items() if not isinstance(v, (list, dict))},
        },
    }

    assert report["git_zero_bin_tracked"]
    assert report["sha256_mismatch_count"] == 0
    assert len(report["ban82_xml_violations"]) == 0
    assert all(frozen_checks.values())

    out_json = out_dir / "wa82_forensic_audit.json"
    out_json.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")

    print("WA82_FORENSIC_AUDIT_PASS")
    print(f"SLX: {len(slx_files)}, ports: {proj['compiled_ports']}, sha_mismatch: {len(hash_mismatches)}, ban82_hits: {len(ban82_hits)}")
    print("Frozen checks:", frozen_checks)
    print("Hidden strict blocks:", json.dumps(report["strict_80_81_hidden_blocks"], ensure_ascii=False))
    print("Param mismatch:", json.dumps(report["headline_model_parameter_mismatch"], ensure_ascii=False))
    print("Window82 real vs synth:", json.dumps(report["window82_readout_audit"], ensure_ascii=False))
    print("Top 5 bloated SLX:", report["top_10_largest_slx_by_ports"][:5])


if __name__ == "__main__":
    main()
