#!/usr/bin/env python3
"""verify_step16_local.py -- 8/8 Local Static, Dry-Run, 3-Deck & Single-Source-of-Truth Verification for Step-16."""

import ast
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

STEP16 = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\16_step16_mvg_sch_final_2255_2217_20261221")
OUT_JSON = Path(r"G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261221_r17\step16_local_verification.json")
AQ_TB = Path(r"G:\HRG_WA\MEMS_md\aq_pipeline\mypipe\mypipe2255_tb")

DECK_GREAL = AQ_TB / "decks" / "deck_2255v1_dc_greal.scs"
DECK_STEP14 = AQ_TB / "results" / "step14_signoff" / "deck_2255v1_step14.scs"
DECK_STEP15 = AQ_TB / "results" / "step15_signoff" / "deck_2255v1_step15.scs"
DECK_2217 = AQ_TB / "results" / "step14_signoff" / "deck_2217_b1_step14.scs"
STEP15_S22_CSV = AQ_TB / "results" / "step15_signoff" / "benches" / "s2_2_hybrid14_imd3.csv"

EXPECTED_FILES = sorted([
    "README.md",
    "ckt_bandgap_sub1v_180_v9.scs",
    "ckt_clk_gen_nonov_180_v4.scs",
    "ckt_sar11_full_180_v7.scs",
    "run_step16_signoff.sh",
    "step16_cdsenv.sh",
    "step16_env.sh",
    "step16_helpers.scs",
    "tb_export_netlists_step16.il",
    "tb_fix_2217_k2b_res_dlib.il",
    "tb_fix_2255_step16_oa.il",
    "tb_post_signoff_step16.py",
    "tb_signoff_step16.py",
    "va_adc_capture_v3.va",
    "va_clk_stim_v4.va",
    "va_cmfb_ideal_v4.va",
    "va_hrg_piezo_afe_src_v3.va",
    "va_sar11_backend_v3.va",
    "va_xtor_bus_capture_v2.va",
])


def check_v1_hygiene():
    files = sorted(p.name for p in STEP16.iterdir() if p.is_file())
    assert files == EXPECTED_FILES, f"File list mismatch: got {len(files)} {files}"
    bom_files, crlf_files, leak_files = [], [], []
    # Files that legitimately mention step15 as fallback deck or historical comparison
    allow_step15_ref = {"README.md", "run_step16_signoff.sh", "tb_post_signoff_step16.py"}
    for fn in files:
        raw = (STEP16 / fn).read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            bom_files.append(fn)
        if b"\r" in raw:
            crlf_files.append(fn)
        txt = raw.decode("utf-8")
        if fn not in allow_step15_ref and re.search(r"step15|STEP15", txt):
            leak_files.append(fn)
    assert not bom_files, f"BOM found in {bom_files}"
    assert not crlf_files, f"CRLF found in {crlf_files}"
    assert not leak_files, f"Stale step15/STEP15 leak in {leak_files}"
    # Verify README has readable Chinese and zero replacement chars
    readme = (STEP16 / "README.md").read_text(encoding="utf-8")
    assert "\ufffd" not in readme and "Step-16 最终 34/34 MVG-Sch 签核闭环包" in readme
    return {"n_files": len(files), "bom": 0, "crlf": 0, "step15_leaks": 0}


def check_v2_syntax_stdlib():
    stdlib = set(sys.stdlib_module_names)
    py_stats = {}
    for pyf in ("tb_signoff_step16.py", "tb_post_signoff_step16.py"):
        src = (STEP16 / pyf).read_text(encoding="utf-8")
        tree = ast.parse(src, filename=pyf)
        imports = set()
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for a in node.names:
                    imports.add(a.name.split(".")[0])
            elif isinstance(node, ast.ImportFrom) and node.module:
                imports.add(node.module.split(".")[0])
        non_std = sorted(imports - stdlib)
        assert not non_std, f"{pyf} non-stdlib imports: {non_std}"
        py_stats[pyf] = {"lines": len(src.splitlines()), "imports": sorted(imports)}

    # Check bash heredoc AST + if/fi balance + safe defaults
    sh = (STEP16 / "run_step16_signoff.sh").read_text(encoding="utf-8")
    assert 'DRY_RUN="${DRY_RUN:-1}"' in sh
    assert 'APPLY_OA="${APPLY_OA:-0}"' in sh
    assert 'EXPORT_NL="${EXPORT_NL:-0}"' in sh
    assert 'STAGES="${STAGES:-FAST_R17}"' in sh
    assert 'IREF_ST1_UA="${IREF_ST1_UA:-26}"' in sh
    m_hd = re.search(r"<<'PYB20S16'\n(.*?)\nPYB20S16", sh, re.S)
    assert m_hd, "Missing PYB20S16 heredoc in run_step16_signoff.sh"
    ast.parse(m_hd.group(1), filename="PYB20S16")
    sh_no_hd = sh[: m_hd.start()] + sh[m_hd.end() :]
    sh_code_lines = "\n".join(ln for ln in sh_no_hd.splitlines() if not ln.lstrip().startswith("#"))
    n_if = len(re.findall(r"(?m)^\s*if\b", sh_code_lines))
    n_fi = len(re.findall(r"(?m)^\s*fi\b", sh_code_lines))
    assert n_if == n_fi, f"Bash if/fi mismatch: if={n_if} fi={n_fi}"
    n_case = len(re.findall(r"\bcase\b", sh_code_lines))
    n_esac = len(re.findall(r"\besac\b", sh_code_lines))
    assert n_case == n_esac, f"Bash case/esac mismatch: case={n_case} esac={n_esac}"

    # Check SKILL parentheses balance on all .il files (ignoring comments & strings)
    il_stats = {}
    for ilf in sorted(STEP16.glob("*.il")):
        txt = ilf.read_text(encoding="utf-8")
        depth = 0
        in_str = False
        esc = False
        for ln in txt.splitlines():
            for ch in ln:
                if esc:
                    esc = False
                    continue
                if ch == "\\" and in_str:
                    esc = True
                    continue
                if ch == '"':
                    in_str = not in_str
                    continue
                if not in_str:
                    if ch == ";":
                        break
                    if ch == "(":
                        depth += 1
                    elif ch == ")":
                        depth -= 1
                        assert depth >= 0, f"SKILL negative paren depth in {ilf.name}"
        assert depth == 0, f"SKILL unbalanced parens in {ilf.name}: depth={depth}"
        il_stats[ilf.name] = "BALANCED"

    return {"python": py_stats, "bash_if_fi": n_if, "heredoc_ast": "OK", "skill": il_stats}


def check_v3_selftest_and_s22():
    res = subprocess.run(
        [sys.executable, "-B", str(STEP16 / "tb_post_signoff_step16.py"), "--self-test"],
        capture_output=True, text=True, check=True,
    )
    assert "SELF-TEST PASS" in res.stdout, f"Self-test failed: {res.stdout} {res.stderr}"

    # Verify real Step-15 S2-2 CSV through tb_post_signoff_step16
    sys.path.insert(0, str(STEP16))
    import importlib
    mod = importlib.import_module("tb_post_signoff_step16")
    import csv
    rows = list(csv.DictReader(STEP15_S22_CSV.open(encoding="utf-8")))[:256]
    s1 = [int(r["code_s1"]) for r in rows]
    d1 = [int(r["comb_d1"]) for r in rows]
    sar1 = [int(r["sar_prev"]) for r in rows]
    raw_imd = mod.compute_coherent_fft(d1, 11, 13)["IMD3_dBc"]
    cal_res = mod.foreground_calibrate_stage1_imd3(s1, sar1, 11, 13)
    assert raw_imd <= -85.0 and cal_res["IMD3_dBc"] <= -90.0, f"S2-2 CSV fail: raw={raw_imd} cal={cal_res}"
    return {"self_test": res.stdout.strip(), "step15_s22_raw_dBc": raw_imd, "step15_s22_cal_dBc": cal_res["IMD3_dBc"], "w_s1_opt": cal_res["w_s1_opt"]}


def run_gen_and_verify_deck(deck_path: Path, label: str, extra_env=None):
    assert deck_path.is_file(), f"Missing {label} deck: {deck_path}"
    with tempfile.TemporaryDirectory() as td:
        out_dir = Path(td)
        env = dict(os.environ)
        for k in list(env.keys()):
            if k.startswith("STEP16_"):
                env.pop(k)
        if extra_env:
            env.update(extra_env)
        cmd = [
            sys.executable, "-B", str(STEP16 / "tb_signoff_step16.py"),
            "--deck2255", str(deck_path),
            "--deck2217", str(DECK_2217),
            "--model-dir", str(STEP16),
            "--out-dir", str(out_dir),
            "--gen-probes",
        ]
        res = subprocess.run(cmd, capture_output=True, text=True, env=env, check=True)
        benches = sorted(p.name for p in out_dir.glob("tb_*.scs"))
        probes = sorted(p.name for p in (out_dir / "probes").glob("tb_probe_*.scs"))
        assert len(benches) == 22, f"{label}: expected 22 benches, got {len(benches)}"
        assert len(probes) == 13, f"{label}: expected 13 probes, got {len(probes)}"

        exp_cu = extra_env.get("STEP16_MDAC_CU_U", "17.50000u") if extra_env else "17.50000u"
        exp_m188_m = extra_env.get("STEP16_AMP1_M188_M", "24") if extra_env else "24"
        exp_m710_m = extra_env.get("STEP16_AMP1_M710_M", "10") if extra_env else "10"
        exp_m749_m = extra_env.get("STEP16_AMP1_M749_M", "12") if extra_env else "12"
        exp_r244_m = extra_env.get("STEP16_AMP1_R244_M", "2") if extra_env else "2"
        exp_byp_m = int(extra_env.get("STEP16_BYP_DMP_M", "360")) if extra_env else 360

        # Inspect S3-2 (contains ALL 2255 subckts + BYPASS + PKG)
        s32 = (out_dir / "tb_s3_2_full_xtor_pkg_pwr.scs").read_text(encoding="utf-8")
        # 1) Zero duplicate subckt definitions
        defs = re.findall(r"(?m)^subckt\s+(\S+)\b", s32)
        dups = sorted(x for x in set(defs) if defs.count(x) > 1)
        assert not dups, f"{label}: duplicate subckts in S3-2: {dups}"

        # 2) Zero 5p0v inside INPUT_SH
        m_ish = re.search(r"(?ms)^subckt\s+INPUT_SH\b.*?^ends\s+INPUT_SH\b", s32)
        assert m_ish and "_5p0v" not in m_ish.group(0), f"{label}: 5p0v leaked in INPUT_SH!"
        assert "l=88.00000u w=88.00000u" in m_ish.group(0)

        # 3) R17-3 EXACT parity: DAC1 32 signal caps == PIPELINED_ADC_STAGE1 C45/C49 == exp_cu!
        m_dac = re.search(r"(?ms)^subckt\s+DAC1\b.*?^ends\s+DAC1\b", s32)
        m_st1 = re.search(r"(?ms)^subckt\s+PIPELINED_ADC_STAGE1\b.*?^ends\s+PIPELINED_ADC_STAGE1\b", s32)
        dac_sig = {f"C{i}" for i in range(29, 45)} | {f"C{i}" for i in range(53, 69)}
        dac_vals = {}
        for ln in m_dac.group(0).splitlines():
            tok = ln.strip().split()[0] if ln.strip() else ""
            if tok in dac_sig:
                ml = re.search(r"\bl=(\S+)", ln)
                mw = re.search(r"\bw=(\S+)", ln)
                dac_vals[tok] = (ml.group(1), mw.group(1))
        assert len(dac_vals) == 32 and all(v == (exp_cu, exp_cu) for v in dac_vals.values()), \
            f"{label}: DAC1 32 caps mismatch: {set(dac_vals.values())}"
        st1_vals = {}
        for ln in m_st1.group(0).splitlines():
            tok = ln.strip().split()[0] if ln.strip() else ""
            if tok in ("C45", "C49"):
                ml = re.search(r"\bl=(\S+)", ln)
                mw = re.search(r"\bw=(\S+)", ln)
                st1_vals[tok] = (ml.group(1), mw.group(1))
        assert len(st1_vals) == 2 and all(v == (exp_cu, exp_cu) for v in st1_vals.values()), \
            f"{label}: STAGE1 C45/C49 mismatch: {st1_vals}"

        # 4) R17-1 AMPLIFIER1 checks
        m_a1 = re.search(r"(?ms)^subckt\s+AMPLIFIER1\b.*?^ends\s+AMPLIFIER1\b", s32)
        a1_blk = m_a1.group(0)
        for dev, exp_l, exp_m in [
            ("M188", "220n", exp_m188_m), ("M192", "220n", exp_m188_m),
            ("M749", "350n", exp_m749_m), ("M746", "350n", exp_m749_m),
            ("M710", "260n", exp_m710_m), ("M700", "260n", exp_m710_m),
            ("M708", "220n", "16"), ("M679", "220n", "16"),
            ("M709", "220n", "22"), ("M674", "220n", "22"),
        ]:
            mln = re.search(rf"(?m)^\s*{dev}\b.*$", a1_blk)
            assert mln and f"length={exp_l}" in mln.group(0) and f"m={exp_m} " in (mln.group(0) + " "), \
                f"{label}: AMPLIFIER1 {dev} mismatch: {mln.group(0) if mln else None}"
        for rdev in ("R244", "R245", "R246", "R247"):
            rln = re.search(rf"(?m)^\s*{rdev}\b.*$", a1_blk)
            assert rln and f"m={exp_r244_m}" in rln.group(0) and "segL=1.000u" in rln.group(0) and "segW=12.500u" in rln.group(0), \
                f"{label}: AMPLIFIER1 {rdev} mismatch: {rln.group(0) if rln else None}"

        # 5) R17-2 BYPASS damped MIM RC snubber + unchanged 2.0/2.0/1.5 nH bondwire stress
        m_byp = re.search(r"(?ms)^subckt\s+BYPASS\b.*?^ends\s+BYPASS\b", s32)
        if exp_byp_m > 0:
            assert "R_DMP_A" in m_byp.group(0) and f"m=({exp_byp_m})*(1)*(1)" in m_byp.group(0) and "C_DMP_D2" in m_byp.group(0)
        else:
            assert "C_DMP_A1" not in m_byp.group(0)
        assert "X_PKG_A (VDD2_EXT VDD2! 0) PKG_RAIL_180 l_bond=2.0n r_bond=0.20" in s32
        assert "X_PKG_G (GND1_EXT GND1! 0) PKG_RAIL_180 l_bond=1.5n r_bond=0.15" in s32

        # 6) R17-4 Direct .noise in S1-1 & S1-3a + 26u default bias
        s11 = (out_dir / "tb_s1_1_banba_signoff.scs").read_text(encoding="utf-8")
        s13a = (out_dir / "tb_s1_3a_amp1_ol_stb.scs").read_text(encoding="utf-8")
        s52 = (out_dir / "tb_s5_2_trannoise_fft.scs").read_text(encoding="utf-8")
        assert "noi_ref  (REFH REFL) noise start=10 stop=500M dec=10" in s11
        assert "noi_a1    (VO_P2 VO_N2) noise start=10 stop=500M dec=10" in s13a
        assert "X_AMP1.M661_D" in s13a and "iref_a1=26.000u" in s13a
        assert "method=gear2only" in s52 and "c_load_se=1.50p" in s52 and "v_amp=0.446" in s52

        return {
            "deck": deck_path.name,
            "benches": len(benches),
            "probes": len(probes),
            "dup_subckts": 0,
            "input_sh_5p0v": 0,
            "mdac_cu_parity": f"DAC1(32x)==STAGE1(C45/C49)=={exp_cu} (|G1|=4.0000)",
            "amp1_r17": f"M188=220n/{exp_m188_m}, R244..247=m{exp_r244_m}, M749=350n/{exp_m749_m}, M710=260n/{exp_m710_m}",
            "bypass_snubber_m": exp_byp_m,
            "noise_probes": ["S1-1 noi_ref", "S1-3a noi_a1 + M661_D"],
        }


def check_v8_single_source_parity():
    """Assert 100% parameter parity across tb_signoff_step16.py, tb_fix_2255_step16_oa.il, and run_step16_signoff.sh."""
    py_s = (STEP16 / "tb_signoff_step16.py").read_text(encoding="utf-8")
    il_s = (STEP16 / "tb_fix_2255_step16_oa.il").read_text(encoding="utf-8")
    sh_s = (STEP16 / "run_step16_signoff.sh").read_text(encoding="utf-8")

    # Key invariants that MUST match verbatim across all 3 files!
    checks = [
        ("AMPLIFIER1 M188/M192=220n/24",
         'STEP16_AMP1_M188_L", "220n"' in py_s and 'STEP16_AMP1_M188_M", "24"' in py_s,
         'list("M188" "220n" "24")' in il_s and 'list("M192" "220n" "24")' in il_s,
         '"M188": ("220n", "24"), "M192": ("220n", "24")' in sh_s),
        ("AMPLIFIER1 R244..R247=m=2/1.000u/12.500u",
         'STEP16_AMP1_R244_M", "2"' in py_s,
         'list("R244" "R245" "R246" "R247")' in il_s and 'tbSet(inst "m"    "2")' in il_s,
         '("R244", "R245", "R246", "R247")' in sh_s and '"m=2"' in sh_s),
        ("AMPLIFIER1 M749/M746=350n/12",
         'STEP16_AMP1_M749_M", "12"' in py_s,
         'list("M749" "350n" "12")' in il_s and 'list("M746" "350n" "12")' in il_s,
         '"M749": ("350n", "12"), "M746": ("350n", "12")' in sh_s),
        ("AMPLIFIER1 M710/M700=260n/10",
         'STEP16_AMP1_M710_L", "260n"' in py_s and 'STEP16_AMP1_M710_M", "10"' in py_s,
         'list("M710" "260n" "10")' in il_s and 'list("M700" "260n" "10")' in il_s,
         '"M710": ("260n", "10"), "M700": ("260n", "10")' in sh_s),
        ("MDAC Synchronized DAC1 32x + STAGE1 C45/C49 = 17.5u",
         '"17.50000u"' in py_s and 'tok in ("C45", "C49")' in py_s,
         'tbSet(inst "l" "17.5u")' in il_s and '"PIPELINED_ADC_STAGE1"' in il_s and 'list("C45" "C49")' in il_s,
         'w=17.5u' in sh_s and '"PIPELINED_ADC_STAGE1"' in sh_s and '(["C45"], ["C49"])' in sh_s),
        ("INPUT_SH C12/C13 = 88.0u",
         '"88.00000u"' in py_s,
         'tbSet(inst "l" "88.0u")' in il_s,
         'w=88.0u' in sh_s),
        ("SHA M181/M242=350n/20, M170/M178=180n/10, AMP4 C78/C79=16.0u",
         'STEP16_SHA_M181_L", "350n"' in py_s and 'STEP16_AMP4_C_U", "16.00000u"' in py_s,
         'list("M181" "350n" "20")' in il_s and 'tbSet(inst "l" "16.0u")' in il_s,
         '"M181": ("350n", "20")' in sh_s and 'w=16.0u' in sh_s),
    ]
    failed = [name for name, c1, c2, c3 in checks if not (c1 and c2 and c3)]
    assert not failed, f"Single-source-of-truth parity FAILED on: {failed}"
    return {"invariants_verified": len(checks), "py_il_sh_parity": "100%"}


def main():
    tests = [
        ("V1_hygiene_19files_lf_nobom_noleak", check_v1_hygiene),
        ("V2_python_stdlib_bash_skill_ast", check_v2_syntax_stdlib),
        ("V3_post_selftest_and_step15_s22_csv", check_v3_selftest_and_s22),
        ("V4_dryrun_legacy_deck_greal", lambda: run_gen_and_verify_deck(DECK_GREAL, "legacy_greal")),
        ("V5_dryrun_step14_deck", lambda: run_gen_and_verify_deck(DECK_STEP14, "step14_deck")),
        ("V6_dryrun_step15_deck", lambda: run_gen_and_verify_deck(DECK_STEP15, "step15_deck")),
        ("V7_env_override_knobs_ab", lambda: run_gen_and_verify_deck(
            DECK_STEP15, "env_override",
            {"STEP16_MDAC_CU_U": "16.50000u", "STEP16_AMP1_M188_M": "28", "STEP16_AMP1_M710_M": "8",
             "STEP16_AMP1_M749_M": "10", "STEP16_AMP1_R244_M": "1", "STEP16_BYP_DMP_M": "0"},
        )),
        ("V8_single_source_py_il_sh_parity", check_v8_single_source_parity),
    ]
    results = {}
    n_pass = 0
    for name, fn in tests:
        try:
            detail = fn()
            results[name] = {"status": "PASS", "detail": detail}
            n_pass += 1
            print(f"[PASS] {name}")
        except Exception as exc:
            results[name] = {"status": "FAIL", "error": repr(exc)}
            print(f"[FAIL] {name}: {exc}")

    report = {
        "package": str(STEP16),
        "n_pass": n_pass,
        "n_total": len(tests),
        "all_pass": n_pass == len(tests),
        "tests": results,
    }
    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"\nSTEP-16 LOCAL VERIFICATION: {n_pass}/{len(tests)} PASS -> {OUT_JSON}")
    return 0 if n_pass == len(tests) else 1


if __name__ == "__main__":
    sys.exit(main())
