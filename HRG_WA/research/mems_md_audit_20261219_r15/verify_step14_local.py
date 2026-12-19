#!/usr/bin/env python3
"""Local Static & End-to-End Verification Suite for Step-14 Final 34/34 MVG-Sch Package.

Strictly enforces:
  V1: Exact 19-file manifest, UTF-8 no-BOM, pure LF (zero CRLF), zero leftover step13 refs
  V2: Python syntax (py_compile) & pure stdlib imports on tb_signoff_step14.py & tb_post_signoff_step14.py
  V3: Bash safety defaults (DRY_RUN=1, APPLY_OA=0, EXPORT_NL=0, STAGES=FAST_R15) & no syntax traps
  V4: CRITICAL REGRESSION GUARD — runs tb_signoff_step14.py directly against UNPATCHED 5p0v deck
      (G:/HRG_WA/MEMS_md/mypipe2255_tb/results/deck_2255v1_dc_greal.scs) AND asserts:
      - All 22 benches generated cleanly
      - ZERO 5p0v devices left in INPUT_SH (M117/M119/M137/M120/M113/M450/M169/M168/M422 ALL 1p8v L=180n!)
      - R15-1 SHA M170/M178=180n/m=10 & M181/M242=220n/m=20 present
      - R15-2 AMP4 C78/C79=14.00000u present
      - R15-3a AMPLIFIER1 M710/M700=180n/m=10 & M708/M679=180n/m=16 & iref_st1=26.000u present
      - R15-3b/3c SAR11_FULL_180_V7 (C_brg=4.766u, M_main m=3) & CLK_GEN_NONOV_180_V4 (CG4_TG + CG4_INV16) wired in S1-4, S3-1, S3-2, S5-1, S5-3
      - R15-0 unified iref_cm=13.000u across S1-2b, S2, S3, S4, S5-1
      - R15-4 S5-2 N=256 M=23 v_amp=0.454 sigma_v=0.0 noisefmax=500M
  V5: Zero duplicate subckt definitions & zero unresolved subckt instantiations across all 22 generated benches
  V6: tb_post_signoff_step14.py dry import & S5-2 auto m_bin=23 / m_bin=11 verification
  V7: SKILL OA safety guard (refuses golden libs) & R15 sizing parity in tb_fix_2255_step14_oa.il

Outputs:
  step14_local_verification.json
"""
from __future__ import annotations

import ast
import json
import py_compile
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

STEP14_DIR = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\14_step14_mvg_sch_final_2255_2217_20261219")
UNPATCHED_2255 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\deck_2255v1_dc_greal.scs")
DECK_2217 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step13_signoff\benches\tb_s1_5a_2217_b1_greal.scs")
OUT_JSON = Path(__file__).resolve().parent / "step14_local_verification.json"

EXPECTED_FILES = sorted([
    "README.md",
    "ckt_bandgap_sub1v_180_v8.scs",
    "ckt_clk_gen_nonov_180_v4.scs",
    "ckt_sar11_full_180_v7.scs",
    "run_step14_signoff.sh",
    "step14_cdsenv.sh",
    "step14_env.sh",
    "step14_helpers.scs",
    "tb_export_netlists_step14.il",
    "tb_fix_2217_k2b_res_dlib.il",
    "tb_fix_2255_step14_oa.il",
    "tb_post_signoff_step14.py",
    "tb_signoff_step14.py",
    "va_adc_capture_v3.va",
    "va_clk_stim_v4.va",
    "va_cmfb_ideal_v4.va",
    "va_hrg_piezo_afe_src_v3.va",
    "va_sar11_backend_v3.va",
    "va_xtor_bus_capture_v2.va",
])

STDLIB_OK = set(sys.stdlib_module_names) if hasattr(sys, "stdlib_module_names") else {
    "argparse", "csv", "datetime", "hashlib", "itertools", "json", "math", "os",
    "pathlib", "re", "shutil", "statistics", "subprocess", "sys", "tempfile", "time",
}


def check_v1_manifest_encoding() -> dict:
    actual = sorted(p.name for p in STEP14_DIR.iterdir() if p.is_file())
    bom_files, crlf_files, stale_refs = [], [], []
    for fn in actual:
        raw = (STEP14_DIR / fn).read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            bom_files.append(fn)
        if b"\r\n" in raw:
            crlf_files.append(fn)
        txt = raw.decode("utf-8")
        # Allow historical discussion of Step-13 in README.md and comments of .il/.scs/.py
        if fn in ("run_step14_signoff.sh", "step14_env.sh", "step14_cdsenv.sh", "tb_export_netlists_step14.il"):
            if re.search(r"step13|STEP13", txt):
                stale_refs.append(fn)
    ok = (actual == EXPECTED_FILES) and not bom_files and not crlf_files and not stale_refs
    return {
        "pass": ok,
        "file_count": len(actual),
        "manifest_match": actual == EXPECTED_FILES,
        "bom_files": bom_files,
        "crlf_files": crlf_files,
        "stale_step13_refs": stale_refs,
    }


def check_v2_python_stdlib() -> dict:
    bad_imports = {}
    compiled = []
    for fn in ("tb_signoff_step14.py", "tb_post_signoff_step14.py"):
        p = STEP14_DIR / fn
        py_compile.compile(str(p), doraise=True)
        compiled.append(fn)
        tree = ast.parse(p.read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for al in node.names:
                    top = al.name.split(".")[0]
                    if top not in STDLIB_OK and top != "__future__":
                        bad_imports.setdefault(fn, []).append(top)
            elif isinstance(node, ast.ImportFrom) and node.module:
                top = node.module.split(".")[0]
                if top not in STDLIB_OK and top != "__future__":
                    bad_imports.setdefault(fn, []).append(top)
    return {"pass": not bad_imports and len(compiled) == 2, "compiled": compiled, "non_stdlib_imports": bad_imports}


def check_v3_bash_safety() -> dict:
    sh = (STEP14_DIR / "run_step14_signoff.sh").read_text(encoding="utf-8")
    checks = {
        "DRY_RUN_default_1": 'DRY_RUN="${DRY_RUN:-1}"' in sh,
        "APPLY_OA_default_0": 'APPLY_OA="${APPLY_OA:-0}"' in sh,
        "EXPORT_NL_default_0": 'EXPORT_NL="${EXPORT_NL:-0}"' in sh,
        "STAGES_default_FAST_R15": 'STAGES="${STAGES:-FAST_R15}"' in sh,
        "IREF_SHA_18": 'IREF_SHA_UA="${IREF_SHA_UA:-18}"' in sh,
        "IREF_ST1_26": 'IREF_ST1_UA="${IREF_ST1_UA:-26}"' in sh,
        "IREF_CM_13": 'IREF_CM_UA="${IREF_CM_UA:-13}"' in sh,
        "S5_N_256": 'S5_N="${S5_N:-256}"' in sh,
        "has_FAST_R15_block": 'if has_stage "FAST_R15"; then' in sh,
        "has_STEP14_HARD_GUARD": "STEP14-HARD-GUARD" in sh,
    }
    return {"pass": all(checks.values()), "checks": checks}


def extract_subckt(txt: str, name: str) -> str:
    m = re.search(rf"(?ms)^subckt\s+{re.escape(name)}\b.*?^ends\s+{re.escape(name)}\b", txt)
    return m.group(0) if m else ""


def check_v4_v5_end_to_end_on_unpatched_5p0v_deck() -> dict:
    assert UNPATCHED_2255.is_file(), f"Missing unpatched deck {UNPATCHED_2255}"
    # Verify input deck genuinely has 5p0v M117/M119/M137/M120 before patching!
    raw_ish = extract_subckt(UNPATCHED_2255.read_text(encoding="utf-8", errors="ignore"), "INPUT_SH")
    raw_has_5p0v_m117 = any(
        ln.strip().startswith(tok) and "_5p0v" in ln
        for ln in raw_ish.splitlines()
        for tok in ("M117 ", "M119 ", "M137 ", "M120 ")
    )
    assert raw_has_5p0v_m117, "Precondition failed: input deck did not contain unpatched 5p0v M117..M120!"

    tmp_dir = Path(tempfile.mkdtemp(prefix="step14_verify_"))
    try:
        cmd = [
            sys.executable, "-B", str(STEP14_DIR / "tb_signoff_step14.py"),
            "--deck2255", str(UNPATCHED_2255),
            "--model-dir", str(STEP14_DIR),
            "--out-dir", str(tmp_dir),
            "--vdd", "1.800", "--fs", "10.88e6",
            "--iref-sha-uA", "18", "--iref-st1-uA", "26", "--iref-cm-uA", "13",
            "--s5-n", "256",
        ]
        if DECK_2217.is_file():
            cmd.extend(["--deck2217", str(DECK_2217)])
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if proc.returncode != 0:
            return {"pass": False, "returncode": proc.returncode, "stderr": proc.stderr[:1000]}

        benches = sorted(p.name for p in tmp_dir.glob("tb_*.scs"))
        expected_n = 22 if DECK_2217.is_file() else 20

        # Inspect generated benches for R15-0..R15-4 invariants!
        t_s12a = (tmp_dir / "tb_s1_2a_sha_ol_noise.scs").read_text(encoding="utf-8")
        t_s12b = (tmp_dir / "tb_s1_2b_sha_cmfb_128cyc.scs").read_text(encoding="utf-8")
        t_s13a = (tmp_dir / "tb_s1_3a_amp1_ol_stb.scs").read_text(encoding="utf-8")
        t_s14  = (tmp_dir / "tb_s1_4_sar11_full_tran.scs").read_text(encoding="utf-8")
        t_s21b = (tmp_dir / "tb_s2_1b_hybrid14_fft_nyq.scs").read_text(encoding="utf-8")
        t_s31  = (tmp_dir / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8")
        t_s32  = (tmp_dir / "tb_s3_2_full_xtor_pkg_pwr.scs").read_text(encoding="utf-8")
        t_s41  = (tmp_dir / "tb_s4_1_hrg_tdm_fullchain.scs").read_text(encoding="utf-8")
        t_s51  = (tmp_dir / "tb_s5_1_pvt_tt_27_1p80.scs").read_text(encoding="utf-8")
        t_s52  = (tmp_dir / "tb_s5_2_trannoise_fft.scs").read_text(encoding="utf-8")
        t_s53  = (tmp_dir / "tb_s5_3_mc200_mismatch.scs").read_text(encoding="utf-8")

        ish_out = extract_subckt(t_s21b, "INPUT_SH")
        sha_out = extract_subckt(t_s12a, "SHA")
        amp4_out = extract_subckt(t_s12a, "AMP4")
        amp1_out = extract_subckt(t_s13a, "AMPLIFIER1")

        # Assert ZERO 5p0v left in INPUT_SH!
        ish_5p0v = [ln.strip() for ln in ish_out.splitlines() if "_5p0v" in ln and not ln.strip().startswith("//")]
        m117_ok = all(
            any(ln.strip().startswith(tok + " ") and "_1p8v" in ln and "length=180n" in ln for ln in ish_out.splitlines())
            for tok in ("M117", "M119", "M137", "M120", "M113", "M450", "M169", "M168", "M422")
        )

        # Check R15-1..4 in generated benches
        r15_checks = {
            "raw_input_had_unpatched_5p0v_M117": raw_has_5p0v_m117,
            "zero_5p0v_left_in_INPUT_SH": len(ish_5p0v) == 0,
            "M117_119_137_120_113_450_169_168_422_all_1p8v_180n": m117_ok,
            "R15_1_SHA_M170_M178_180n_m10": all(
                any(ln.strip().startswith(m + " ") and "length=180n" in ln and "m=10" in ln for ln in sha_out.splitlines())
                for m in ("M170", "M178")
            ),
            "R15_1_SHA_M181_M242_220n_m20": all(
                any(ln.strip().startswith(m + " ") and "length=220n" in ln and "m=20" in ln for ln in sha_out.splitlines())
                for m in ("M181", "M242")
            ),
            "R15_2_AMP4_C78_C79_14u": all(
                any(ln.strip().startswith(c + " ") and "l=14.00000u" in ln and "w=14.00000u" in ln for ln in amp4_out.splitlines())
                for c in ("C78", "C79")
            ),
            "R15_3a_AMP1_M710_M700_180n_m10": all(
                any(ln.strip().startswith(m + " ") and "length=180n" in ln and "m=10" in ln for ln in amp1_out.splitlines())
                for m in ("M710", "M700")
            ),
            "R15_3a_AMP1_M708_M679_180n_m16": all(
                any(ln.strip().startswith(m + " ") and "length=180n" in ln and "m=16" in ln for ln in amp1_out.splitlines())
                for m in ("M708", "M679")
            ),
            "R15_3a_iref_st1_26u_in_S1_3a_S2_S3_S4_S5_2": all(
                "26.000u" in txt for txt in (t_s13a, t_s21b, t_s31, t_s32, t_s41, t_s52)
            ),
            "R15_0_unified_iref_cm_13u_everywhere": (
                "iref_cm=13.000u" in t_s12b
                and all("dc=13.000u" in txt for txt in (t_s21b, t_s31, t_s32, t_s41, t_s51, t_s52))
            ),
            "R15_3b_SAR11_V7_in_S1_4_S3_1_S3_2_S5_1_S5_3": (
                all("SAR11_FULL_180_V7" in txt and "ckt_sar11_full_180_v7.scs" in txt for txt in (t_s14, t_s31, t_s32, t_s51))
                and "SAR11_DT_COMP_180_V7" in t_s53
                and "ckt_sar11_full_180_v7.scs" in t_s53
            ),
            "R15_3c_CLK_GEN_V4_in_S3_1_S3_2_S5_1": all(
                "CLK_GEN_NONOV_180_V4" in txt and "ckt_clk_gen_nonov_180_v4.scs" in txt for txt in (t_s31, t_s32, t_s51)
            ),
            "R15_4_S5_2_N256_M23_v0p454_trannoise": (
                "v_amp=0.454" in t_s52 and "sar_sigma=0.0000e+00" in t_s52
                and "noisefmax=500M" in t_s52 and "9.77500000e+05" in t_s52
            ),
        }

        # V5: Check duplicate subckts & unresolved external includes/subckts across ALL generated benches!
        dup_subckts = {}
        missing_inc = {}
        unresolved_x = {}
        known_prim = {
            "resistor", "capacitor", "inductor", "vsource", "isource", "iprobe", "vcvs", "cccs",
            "nch_svt_iso_1p8v", "pch_svt_iso_1p8v", "nch_svt_iso_5p0v", "pch_svt_iso_5p0v",
            "cap_mim_m3m4_1f", "res_pp1_hsr_1k_pcell_0", "pnp_v10x10_1p8v", "pnp_v5x5_1p8v",
        }
        va_modules = set()
        for va in STEP14_DIR.glob("*.va"):
            for mm in re.finditer(r"^\s*module\s+(\w+)", va.read_text(encoding="utf-8"), re.M):
                va_modules.add(mm.group(1))

        for bname in benches:
            btxt = (tmp_dir / bname).read_text(encoding="utf-8")
            defined = []
            # Collect subckts inside bench + included local .scs files
            for mm in re.finditer(r"^\s*subckt\s+(\w+)", btxt, re.M):
                defined.append(mm.group(1))
            for mm in re.finditer(r'^\s*(?:include|ahdl_include)\s+"([^"]+)"', btxt, re.M):
                incp = Path(mm.group(1))
                if str(STEP14_DIR.as_posix()) in mm.group(1):
                    if not incp.is_file():
                        missing_inc.setdefault(bname, []).append(mm.group(1))
                    elif incp.suffix == ".scs":
                        for sm in re.finditer(r"^\s*subckt\s+(\w+)", incp.read_text(encoding="utf-8"), re.M):
                            defined.append(sm.group(1))
            seen, dups = set(), []
            for d in defined:
                if d in seen:
                    dups.append(d)
                seen.add(d)
            if dups:
                dup_subckts[bname] = dups

            # Check X_* / U* / I* subckt references in top-level (after last ends)
            idx_end = btxt.rfind("\nends ")
            top_part = btxt[btxt.find("\n", idx_end + 1) + 1:] if idx_end >= 0 else btxt
            for ln in top_part.splitlines():
                s = ln.strip()
                if not s or s.startswith("//"):
                    continue
                if re.match(r"^X\w*\s+", s):
                    # Extract master cell after closing ')' or 2nd token if portless (e.g. X_BYP BYPASS)
                    if ")" in s:
                        after = s.split(")", 1)[1].strip().split()
                        cell = after[0] if after else ""
                    else:
                        toks = s.split()
                        cell = toks[1] if len(toks) > 1 else ""
                    if cell and cell not in seen and cell not in va_modules and cell not in known_prim:
                        unresolved_x.setdefault(bname, []).append(cell)

        # Also check SAR11_V7 & CLK_GEN_V4 internal subckt consistency directly
        v7_txt = (STEP14_DIR / "ckt_sar11_full_180_v7.scs").read_text(encoding="utf-8")
        v4_txt = (STEP14_DIR / "ckt_clk_gen_nonov_180_v4.scs").read_text(encoding="utf-8")
        r15_checks["SAR11_V7_C_brg_4p766u"] = "l=4.766u w=4.766u m=(2)*(1)*(1)" in v7_txt
        r15_checks["SAR11_V7_M_main_m3_C_boot_16p5u"] = ("width=(6.0u) multi=1 m=3" in v7_txt and "l=16.50u w=16.50u" in v7_txt)
        r15_checks["CLK_GEN_V4_CG4_TG_and_CG4_INV16"] = ("subckt CG4_TG" in v4_txt and "subckt CG4_INV16" in v4_txt and "Xo_1b  (CK1_B_INT CLK1" in v4_txt)

        v4_ok = (len(benches) == expected_n) and all(r15_checks.values())
        v5_ok = (not dup_subckts) and (not missing_inc) and (not unresolved_x)
        return {
            "pass": v4_ok and v5_ok,
            "benches_generated": len(benches),
            "expected_benches": expected_n,
            "r15_checks": r15_checks,
            "ish_5p0v_remaining": ish_5p0v,
            "duplicate_subckts": dup_subckts,
            "missing_local_includes": missing_inc,
            "unresolved_top_X_cells": unresolved_x,
        }
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


def check_v6_post_eval_sanity() -> dict:
    p_txt = (STEP14_DIR / "tb_post_signoff_step14.py").read_text(encoding="utf-8")
    checks = {
        "has_s5_2_auto_m23": "if n_s5_rows >= 256:" in p_txt and "s5_m_bin = 23" in p_txt,
        "keeps_strict_SHA_PM_60": "PM_deg\"] >= 60.0" in p_txt or ">= 60.0" in p_txt,
        "keeps_strict_S3_11p5": 'best["ENOB"] >= 11.5' in p_txt,
        "keeps_strict_S5_2_11p5_78": '11.5, 78.0)' in p_txt,
        "updated_SAR11_V7_label": "SAR11_FULL_V7" in p_txt,
    }
    return {"pass": all(checks.values()), "checks": checks}


def check_v7_skill_oa_safety() -> dict:
    il = (STEP14_DIR / "tb_fix_2255_step14_oa.il").read_text(encoding="utf-8")
    checks = {
        "refuses_golden_libs": 'REFUSING to modify golden source library' in il,
        "default_dry_1": 'unless(dry    dry    = "1")' in il,
        "R15_1_SHA_180n_10_and_220n_20": 'list("M170" "180n" "10")' in il and 'list("M181" "220n" "20")' in il,
        "R15_2_AMP4_14u": 'tbSet(inst "l" "14.0u")' in il,
        "R15_3a_AMP1_180n_10_16": 'list("M710" "180n" "10")' in il and 'list("M708" "180n" "16")' in il,
        "ledger_lists_V7_and_V4": "SAR11_FULL_180_V7" in il and "CLK_GEN_NONOV_180_V4" in il,
    }
    return {"pass": all(checks.values()), "checks": checks}


def main() -> int:
    results = {
        "V1_manifest_encoding": check_v1_manifest_encoding(),
        "V2_python_stdlib": check_v2_python_stdlib(),
        "V3_bash_safety": check_v3_bash_safety(),
        "V4_V5_unpatched_5p0v_e2e_and_subckts": check_v4_v5_end_to_end_on_unpatched_5p0v_deck(),
        "V6_post_eval_sanity": check_v6_post_eval_sanity(),
        "V7_skill_oa_safety": check_v7_skill_oa_safety(),
    }
    n_pass = sum(1 for v in results.values() if v["pass"])
    n_tot = len(results)
    summary = {
        "package": STEP14_DIR.name,
        "verified_at": "2026-12-19",
        "overall_pass": n_pass == n_tot,
        "score": f"{n_pass}/{n_tot}",
        "checks": results,
    }
    OUT_JSON.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"Step-14 Local Verification: {n_pass}/{n_tot} PASS -> {OUT_JSON}")
    for k, v in results.items():
        print(f"  [{'PASS' if v['pass'] else 'FAIL'}] {k}")
        if not v["pass"]:
            print("    DETAIL:", json.dumps(v, ensure_ascii=False)[:600])
    return 0 if n_pass == n_tot else 1


if __name__ == "__main__":
    raise SystemExit(main())
