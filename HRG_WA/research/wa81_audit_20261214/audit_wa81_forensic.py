#!/usr/bin/env python3
"""Independent forensic audit of codex_md Experiment #81 (reference_event_20261212)
and analytical verification of the ZOH lag bias root cause.
"""
import csv
import hashlib
import json
import os
import subprocess
import zipfile
import xml.etree.ElementTree as ET
import numpy as np


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    repo_root = r"G:\学习资料\HRG"
    proj_root = os.path.join(repo_root, "HRG_WA")
    dir81 = os.path.join(proj_root, "research", "reference_event_20261212")
    dir80 = os.path.join(proj_root, "research", "guard_joint_rtl_20261210")
    fit76_path = os.path.join(proj_root, "research", "prl_serial_soc_20261208", "timing76_fit.json")
    out_path = os.path.join(proj_root, "research", "wa81_audit_20261214", "wa81_forensic_audit.json")

    # 1. Git tracking hygiene (zero .bin files committed)
    tracked = subprocess.check_output(
        [
            "git",
            "-C",
            repo_root,
            "-c",
            "safe.directory=G:/学习资料/HRG",
            "ls-files",
            "HRG_WA/research/reference_event_20261212",
        ],
        text=True,
    ).splitlines()
    tracked = [x.strip() for x in tracked if x.strip()]
    tracked_bins = [x for x in tracked if x.endswith(".bin")]

    # 2. Load JSON artifacts & SHA-256 verification
    v81 = json.load(open(os.path.join(dir81, "verify81_native.json"), encoding="utf-8"))
    sm_meta = json.load(open(os.path.join(dir81, "smoke81_pulse.json"), encoding="utf-8"))
    sm_sc = json.load(open(os.path.join(dir81, "smoke81_score.json"), encoding="utf-8"))
    pr81 = json.load(open(os.path.join(dir81, "probe81.json"), encoding="utf-8"))
    jt81 = json.load(open(os.path.join(dir81, "jitter81.json"), encoding="utf-8"))
    sc81 = json.load(open(os.path.join(dir81, "timing81_score.json"), encoding="utf-8"))

    slx81_sha = sha256_file(os.path.join(dir81, "hrg_wa81_native.slx"))
    slx80_sha = sha256_file(os.path.join(dir80, "hrg_wa80_native.slx"))
    bin81_sha = sha256_file(os.path.join(dir81, "smoke81_pulse.bin"))

    hash_checks = {
        "hrg_wa81_native_sha256": slx81_sha,
        "hrg_wa81_native_match": slx81_sha == v81["slx_sha256"],
        "hrg_wa80_native_sha256": slx80_sha,
        "hrg_wa80_native_untouched": slx80_sha == v81["old_slx_sha256"],
        "smoke81_pulse_bin_sha256": bin81_sha,
        "smoke81_pulse_bin_match_all": (
            bin81_sha == sm_meta["bin_sha256"] == sm_sc["bin_sha256"] == pr81["bin_sha256"]
        ),
    }

    # 3. XML block-type audit of hrg_wa81_native.slx
    forbidden = {
        "MATLABFcn",
        "InterpretedMATLABFcn",
        "MATLABSystem",
        "S-Function",
        "FromWorkspace",
        "BusCreator",
        "BusSelector",
        "BusAssignment",
        "BusToVector",
        "Mux",
        "Demux",
        "Selector",
        "Concatenate",
        "DiscreteFir",
        "VectorConcatenate",
        "Reshape",
    }
    xml_block_counts = {}
    with zipfile.ZipFile(os.path.join(dir81, "hrg_wa81_native.slx")) as z:
        for name in z.namelist():
            if name.endswith(".xml") and "systems/" in name:
                root = ET.fromstring(z.read(name))
                for blk in root.findall(".//Block"):
                    bt = blk.attrib.get("BlockType", "?")
                    xml_block_counts[bt] = xml_block_counts.get(bt, 0) + 1
    xml_forbidden_hits = sorted(set(xml_block_counts.keys()) & forbidden)

    # 4. Jitter81 table verification
    jitter_summary = {}
    for pat in ["fixed0", "fixed1", "fixed2", "fixed17", "fixed20", "alternating01", "bounded017"]:
        g = jt81[pat]
        jitter_summary[pat] = {
            "v80_extra": int(g["v80"]["fault"]["extra"]),
            "p1_extra": int(g["p1"]["fault"]["extra"]),
            "buffered_extra": int(g["buffered"]["fault"]["extra"]),
            "p1_static_bad": int(g["p1"]["fault"]["static_bad"]),
            "buffered_static_bad": int(g["buffered"]["fault"]["static_bad"]),
            "p1_blocked": int(g["p1"]["fault"]["blocked"]),
            "buffered_blocked": int(g["buffered"]["fault"]["blocked"]),
        }

    # 5. ZOH lag bias analytical derivation vs empirical probe81 & timing81_tracks.csv
    fit = json.load(open(fit76_path, encoding="utf-8"))
    wB2 = np.array(fit["bias_2d_compact"], dtype=float)
    if wB2.shape[0] != 9:
        wB2 = wB2.T
    wS3 = np.array(fit["s3"], dtype=float)
    if wS3.shape[0] != 5:
        wS3 = wS3.T
    sigS3 = float(fit["sigma_s3_frame"])
    sigRef = float(fit["sigma_ref_mHz"])
    kMin = float(fit["min_sensitivity"])
    kHi = float(fit["taper_high_sensitivity"])
    jRef = 1.0 / (sigRef ** 2)

    csv_rows = list(csv.DictReader(open(os.path.join(dir81, "timing81_tracks.csv"), encoding="utf-8")))
    signed_b1_b3 = {}
    for ds in ["timing80_b1_base", "timing80_b2_real_pulse", "timing80_b3_real_step"]:
        signed_b1_b3[ds] = {}
        for ang in ["9.375", "19.125", "30.375"]:
            entries = []
            for pol in ["0", "1", "-1"]:
                sp = [
                    float(r["corr_post_end_urad"])
                    for r in csv_rows
                    if r["dataset"] == ds
                    and r["angle_deg"] == ang
                    and r["polarity"] == pol
                    and r["method"] == "v81_pub"
                    and (ds != "timing80_b1_base" or r["kind"] == "clean")
                ]
                si = [
                    float(r["corr_post_end_urad"])
                    for r in csv_rows
                    if r["dataset"] == ds
                    and r["angle_deg"] == ang
                    and r["polarity"] == pol
                    and r["method"] == "v81_iq"
                    and (ds != "timing80_b1_base" or r["kind"] == "clean")
                ]
                if sp and si:
                    entries.append(
                        {
                            "polarity": int(pol),
                            "pub_urad": round(sp[0], 4),
                            "iq_urad": round(si[0], 4),
                            "diff_pub_minus_iq_urad": round(sp[0] - si[0], 4),
                        }
                    )
            signed_b1_b3[ds][ang] = entries

    zoh_theory = []
    # Observe smoke81 diffs for 15 deg and 60 deg (row 4/5/6 and 10/11/12)
    smoke_diffs = {}
    for deg, idxs in [(15.0, [3, 4, 5]), (60.0, [9, 10, 11])]:
        diffs = [
            pr81["nominal"]["tracks"][i]["post_abs_end_urad"]
            - pr81["prefer_iq"]["tracks"][i]["post_abs_end_urad"]
            for i in idxs
        ]
        smoke_diffs[deg] = round(float(np.mean(diffs)), 4)

    for deg in [9.375, 10.6, 15.0, 19.125, 30.375, 55.6, 60.0]:
        az = 4.0 * np.deg2rad(deg)
        X5 = np.array([1.0, np.cos(az), np.sin(az), np.cos(2 * az), np.sin(2 * az)])
        X9 = np.array([1.0, np.cos(az), np.sin(az), np.cos(2 * az), np.sin(2 * az), 0.0, 0.0, 0.0, 0.0])
        s3_slope = float(X5 @ ((wS3[:, 2] - wS3[:, 0]) / 12.0))
        b1 = float(X9 @ ((wB2[:, 2] - wB2[:, 0]) / 12.0))
        s = abs(s3_slope)
        ramp = min(1.0, max(0.0, (s - kMin) / (kHi - kMin)))
        jIq = ramp * 408.0 * (s ** 2) / (5.0 * (sigS3 ** 2)) if s >= kMin else 0.0
        w_ref = jRef / (jRef + jIq) if s >= kHi else 1.0
        # 425-frame boxcar held 425 frames -> nominal mean lag 0.25 s -> -0.125 mHz on +0.5 mHz/s ramp
        pred_10s_ideal_zoh = w_ref * 0.125 * b1 * 10.0 * 1e6
        obs_diff = None
        if deg in smoke_diffs:
            obs_diff = smoke_diffs[deg]
        elif str(deg) in signed_b1_b3["timing80_b1_base"]:
            obs_diff = round(
                float(np.mean([e["diff_pub_minus_iq_urad"] for e in signed_b1_b3["timing80_b1_base"][str(deg)]])),
                4,
            )
        zoh_theory.append(
            {
                "angle_deg": deg,
                "s3_slope": s3_slope,
                "dbias_ddf_urad_per_s_mHz": round(b1 * 1e6, 4),
                "j_iq": round(jIq, 2),
                "w_ref_fisher": round(w_ref, 4),
                "pred_10s_ideal_zoh_urad": round(pred_10s_ideal_zoh, 3),
                "observed_pub_minus_iq_urad": obs_diff,
            }
        )

    # 6. Probe81 summary
    probe_summary = {
        arm: {"near_zero": pr81[arm]["near_zero"], "away": pr81[arm]["away"]}
        for arm in ["nominal", "iq_only", "offline_no_phase_noise", "prefer_iq"]
    }

    report = {
        "audit_date": "2026-12-14",
        "target_experiment": 81,
        "git_hygiene": {
            "tracked_file_count": len(tracked),
            "tracked_bin_files": tracked_bins,
            "pass_zero_bin": len(tracked_bins) == 0,
        },
        "hash_checks": hash_checks,
        "native_slx_audit": {
            "compiled_blocks": int(v81["blocks_checked"]),
            "compiled_scalar_ports": int(v81["scalar_ports"]),
            "root_inports": int(v81["root_scalar_inports"]),
            "root_outports": int(v81["root_scalar_outports"]),
            "simulations": int(v81["simulations"]),
            "frames": int(v81["frames"]),
            "discrete_mismatch_count": int(v81["discrete_mismatch_count"]),
            "xml_forbidden_hits": xml_forbidden_hits,
            "xml_block_types": dict(sorted(xml_block_counts.items())),
        },
        "jitter81_verified": jitter_summary,
        "probe81_verified": probe_summary,
        "signed_end_error_b1_to_b3": signed_b1_b3,
        "zoh_lag_root_cause_proof": {
            "sigma_s3_frame": sigS3,
            "sigma_ref_mHz": sigRef,
            "j_ref": round(jRef, 2),
            "by_angle": zoh_theory,
        },
        "timing81_key_totals": {
            meth: {
                grp: {
                    "total": int(sc81[meth][grp]["total"]),
                    "static_bad": int(sc81[meth][grp]["static_bad"]),
                    "extra": sc81[meth][grp]["extra"],
                    "motion_ok": int(sc81[meth][grp]["motion_ok"]),
                    "motion_bad": int(sc81[meth][grp]["motion_bad"]),
                    "passed": int(sc81[meth][grp]["passed"]),
                    "coverage": round(float(sc81[meth][grp]["coverage"]), 6),
                    "pub_valid_end": sc81[meth][grp]["pub_valid_end"],
                    "max_rec80": sc81[meth][grp]["max_rec80"],
                    "max_correct200": sc81[meth][grp]["max_correct200"],
                    "return_bad": int(sc81[meth][grp]["return_bad"]),
                }
                for grp in ["h79_clean", "h79_24", "h79_27", "b1_mirror", "b2_pulse", "b3_step"]
            }
            for meth in ["v80", "v81", "v81_pub", "v81_iq"]
        },
    }

    assert report["git_hygiene"]["pass_zero_bin"]
    assert all(
        [
            hash_checks["hrg_wa81_native_match"],
            hash_checks["hrg_wa80_native_untouched"],
            hash_checks["smoke81_pulse_bin_match_all"],
        ]
    )
    assert len(xml_forbidden_hits) == 0
    assert report["native_slx_audit"]["discrete_mismatch_count"] == 0

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(report, f, ensure_ascii=False, indent=2)
        f.write("\n")

    print("WA81_FORENSIC_AUDIT_PASS")
    for row in zoh_theory:
        print(
            f"  ang={row['angle_deg']:6.3f} deg | w_ref={row['w_ref_fisher']:.4f} "
            f"| ideal_zoh={row['pred_10s_ideal_zoh_urad']:+6.2f} urad "
            f"| obs_diff={row['observed_pub_minus_iq_urad']}"
        )


if __name__ == "__main__":
    main()
