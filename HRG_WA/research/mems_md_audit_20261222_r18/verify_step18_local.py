#!/usr/bin/env python3
"""
Local 8/8 Verification Suite for mems_ctrl/18_step18_mvg_sch_final_34of34_2255_2217_20261222.
Writes step18_local_verification.json in the same directory.
"""
from __future__ import annotations

import csv
import importlib.util
import json
import os
import py_compile
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

KIT = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\18_step18_mvg_sch_final_34of34_2255_2217_20261222")
AQ2 = Path(r"G:\HRG_WA\MEMS_md\aq_pipeline2\aq_pipeline")
DECK_S15 = AQ2 / "mypipe" / "mypipe2255_tb" / "results" / "step15_signoff" / "deck_2255v1_step15.scs"
DECK_2217 = AQ2 / "mypipe" / "mypipe2255_tb" / "results" / "step15_signoff" / "deck_2217_b1_step15.scs"
OUT_JSON = Path(__file__).resolve().parent / "step18_local_verification.json"

EXPECTED_FILES = [
    "README.md",
    "ckt_bandgap_sub1v_180_v9.scs",
    "ckt_clk_gen_nonov_180_v4.scs",
    "ckt_sar11_full_180_v7.scs",
    "fix_cds_lib_combine_order.sh",
    "run_step18_signoff.sh",
    "step18_cdsenv.sh",
    "step18_env.sh",
    "step18_helpers.scs",
    "tb_export_netlists_step18.il",
    "tb_fix_2217_k2b_res_dlib.il",
    "tb_fix_2255_step18_oa.il",
    "tb_post_signoff_step18.py",
    "tb_signoff_step18.py",
    "va_adc_capture_v3.va",
    "va_clk_stim_v4.va",
    "va_cmfb_ideal_v4.va",
    "va_hrg_piezo_afe_src_v3.va",
    "va_sar11_backend_v3.va",
    "va_xtor_bus_capture_v2.va",
]


def check_skill_parens(path: Path) -> int:
    txt = path.read_text(encoding="utf-8")
    depth = 0
    in_str = False
    esc = False
    for line in txt.splitlines():
        i = 0
        while i < len(line):
            ch = line[i]
            if not in_str and ch == ";" and i + 1 < len(line) and line[i + 1] == ";":
                break
            if in_str:
                if esc:
                    esc = False
                elif ch == "\\":
                    esc = True
                elif ch == '"':
                    in_str = False
            else:
                if ch == '"':
                    in_str = True
                elif ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
            i += 1
    return depth


def main() -> int:
    checks = []

    def record(name: str, ok: bool, detail: str):
        checks.append({"check": name, "status": "PASS" if ok else "FAIL", "detail": detail})
        print(f"  [{'PASS' if ok else 'FAIL'}] {name}: {detail}")

    # 1. File inventory, UTF-8 no-BOM, pure LF, Python compile, SKILL paren balance
    actual = sorted(p.name for p in KIT.iterdir() if p.is_file())
    missing = sorted(set(EXPECTED_FILES) - set(actual))
    extra = sorted(set(actual) - set(EXPECTED_FILES))
    bom_files = []
    crlf_files = []
    for fn in actual:
        b = (KIT / fn).read_bytes()
        if b.startswith(b"\xef\xbb\xbf"):
            bom_files.append(fn)
        if b"\r" in b:
            crlf_files.append(fn)
    py_ok = True
    py_err = ""
    for fn in ("tb_signoff_step18.py", "tb_post_signoff_step18.py"):
        try:
            py_compile.compile(str(KIT / fn), doraise=True)
        except Exception as e:
            py_ok = False
            py_err = str(e)
    il_depths = {fn: check_skill_parens(KIT / fn) for fn in ("tb_fix_2255_step18_oa.il", "tb_export_netlists_step18.il", "tb_fix_2217_k2b_res_dlib.il")}
    c1_ok = not missing and not extra and not bom_files and not crlf_files and py_ok and all(d == 0 for d in il_depths.values())
    record(
        "C1_inventory_encoding_syntax_skill",
        c1_ok,
        f"files={len(actual)}/20, missing={missing}, extra={extra}, bom={bom_files}, crlf={crlf_files}, py_ok={py_ok}({py_err}), il_depths={il_depths}",
    )

    # 2. tb_post_signoff_step18.py --self-test (9/9 unit tests)
    r_st = subprocess.run([sys.executable, str(KIT / "tb_post_signoff_step18.py"), "--self-test"], capture_output=True, text=True)
    c2_ok = r_st.returncode == 0 and "SELF-TEST PASS" in r_st.stdout
    record("C2_post_selftest_9of9", c2_ok, r_st.stdout.strip() or r_st.stderr.strip())

    # 3. Real deck bench generation (22 signoff benches + 13 probes) & R18-1/R18-2/R18-3 invariants
    with tempfile.TemporaryDirectory() as td:
        out_dir = Path(td) / "benches"
        cmd = [
            sys.executable, str(KIT / "tb_signoff_step18.py"),
            "--deck2255", str(DECK_S15),
            "--deck2217", str(DECK_2217),
            "--model-dir", str(KIT),
            "--out-dir", str(out_dir),
            "--gen-probes",
        ]
        r_gen = subprocess.run(cmd, capture_output=True, text=True)
        benches = sorted(p.name for p in out_dir.glob("tb_*.scs"))
        probes = sorted(p.name for p in (out_dir / "probes").glob("tb_probe_*.scs"))
        s32 = (out_dir / "tb_s3_2_full_xtor_pkg_pwr.scs").read_text(encoding="utf-8")
        s13a = (out_dir / "tb_s1_3a_amp1_ol_stb.scs").read_text(encoding="utf-8")

        # Verify R18-1 6/6 isolated-well B=S ties in AMPLIFIER1 & BIAS2
        m_a1 = re.search(r"subckt AMPLIFIER1\b.*?^ends AMPLIFIER1\b", s32, re.S | re.M).group(0)
        m_b2 = re.search(r"subckt BIAS2\b.*?^ends BIAS2\b", s32, re.S | re.M).group(0)
        bs_checks = {
            "M188": "(VDD2! VB1 M188_S M188_S VDD2! GND1!)" in m_a1,
            "M192": "(VDD2! VB1 M192_S M192_S VDD2! GND1!)" in m_a1,
            "M710": "(M708_S M733_D M661_D M661_D VDD2! GND1!)" in m_a1,
            "M700": "(M679_S M733_S M661_D M661_D VDD2! GND1!)" in m_a1,
            "M454": "(VDD2! VBP M454_S M454_S VDD2! GND1!)" in m_b2,
            "M451": "(VBN_2 VBN_2 M209_D M209_D VDD2! GND1!)" in m_b2,
        }
        # Verify R18-2 8x damped MIM bank + m=64 R + unchanged 2.0/2.0/1.5nH package
        m_byp = re.search(r"subckt BYPASS\b.*?^ends BYPASS\b", s32, re.S | re.M).group(0)
        n_cdmp_a = len(re.findall(r"\bC_DMP_A\d+\b", m_byp))
        n_cdmp_d = len(re.findall(r"\bC_DMP_D\d+\b", m_byp))
        has_r64 = "R_DMP_A  (VDD2! BYP_DMP_A) res_pp1_hsr_1k_pcell_0 m=64" in m_byp
        pkg_unchanged = (
            "X_PKG_A (VDD2_EXT VDD2! 0) PKG_RAIL_180 l_bond=2.0n r_bond=0.20 c_pad=1.0p" in s32
            and "X_PKG_D (VDD1_EXT VDD1! 0) PKG_RAIL_180 l_bond=2.0n r_bond=0.20 c_pad=1.0p" in s32
            and "X_PKG_G (GND1_EXT GND1! 0) PKG_RAIL_180 l_bond=1.5n r_bond=0.15 c_pad=1.0p" in s32
        )
        # Verify R18-3 unified sizing & extended saves
        has_c12_100 = "C12 (VI_P C12_MINUS) cap_mim_m3m4_1f l=100.00000u w=100.00000u" in s32
        has_c49_175 = "C49 (V_P C49_MINUS) cap_mim_m3m4_1f l=17.50000u w=17.50000u" in s32
        has_iref32 = "iref_st1=32.000u" in s32 and "iref_a1=32.000u" in s13a
        has_s13a_saves = "X_AMP1.M708_S X_AMP1.VB1 X_AMP1.M188_S" in s13a
        has_s32_saves = "X_S1.U8.M661_D X_S1.U8.M733_D" in s32
        c3_ok = (
            r_gen.returncode == 0
            and len(benches) == 22
            and len(probes) == 13
            and all(bs_checks.values())
            and n_cdmp_a == 8
            and n_cdmp_d == 8
            and has_r64
            and pkg_unchanged
            and has_c12_100
            and has_c49_175
            and has_iref32
            and has_s13a_saves
            and has_s32_saves
        )
        record(
            "C3_real_deck_gen_22benches_R18_1_2_3",
            c3_ok,
            f"benches={len(benches)}/22, probes={len(probes)}/13, bs_ties={sum(bs_checks.values())}/6, C_DMP={n_cdmp_a}/{n_cdmp_d}, R64={has_r64}, pkg_ok={pkg_unchanged}, C12=100u={has_c12_100}, MDAC=17.5u={has_c49_175}, iref32={has_iref32}",
        )

    # 4. Env override tests (BS_TIE=0, M626_W=6.0u, BYP_DMP_N=12, BYP_R_M=80, DAC1_CREF_M=400, MDAC=18.0u) + double-patch idempotency
    with tempfile.TemporaryDirectory() as td:
        out_dir = Path(td) / "benches_ovr"
        env = dict(os.environ)
        env.update({
            "STEP18_AMP1_BS_TIE": "0",
            "STEP18_BIAS2_M626_W": "6.0u",
            "STEP18_BYP_DMP_N": "12",
            "STEP18_BYP_R_M": "80",
            "STEP18_DAC1_CREF_M": "400",
            "STEP18_MDAC_CU_U": "18.00000u",
        })
        r_ovr = subprocess.run(
            [sys.executable, str(KIT / "tb_signoff_step18.py"), "--deck2255", str(DECK_S15), "--model-dir", str(KIT), "--out-dir", str(out_dir)],
            capture_output=True, text=True, env=env,
        )
        s32o = (out_dir / "tb_s3_2_full_xtor_pkg_pwr.scs").read_text(encoding="utf-8")
        m_a1o = re.search(r"subckt AMPLIFIER1\b.*?^ends AMPLIFIER1\b", s32o, re.S | re.M).group(0)
        m_b2o = re.search(r"subckt BIAS2\b.*?^ends BIAS2\b", s32o, re.S | re.M).group(0)
        m_bypo = re.search(r"subckt BYPASS\b.*?^ends BYPASS\b", s32o, re.S | re.M).group(0)
        m_d1o = re.search(r"subckt DAC1\b.*?^ends DAC1\b", s32o, re.S | re.M).group(0)
        c4_ok = (
            r_ovr.returncode == 0
            and "(VDD2! VB1 M188_S GND1! VDD2! GND1!)" in m_a1o
            and "M626 (GND1! VBN VBP VDD2! GND1!) pch_svt_iso_1p8v length=350.00n width=(6.0u)" in m_b2o
            and len(re.findall(r"\bC_DMP_A\d+\b", m_bypo)) == 12
            and "R_DMP_A  (VDD2! BYP_DMP_A) res_pp1_hsr_1k_pcell_0 m=80" in m_bypo
            and "C27 (REFH GND1!) cap_mim_m3m4_1f l=14.86292u w=14.86292u m=(400)*(1)*(1)" in m_d1o
            and "C49 (V_P C49_MINUS) cap_mim_m3m4_1f l=18.00000u w=18.00000u" in s32o
        )
        # Also test idempotency: patch already-patched tb_s3_2 deck again -> exact 8x C_DMP_A (not 16x!)
        out_dir2 = Path(td) / "benches_idem"
        r_id = subprocess.run(
            [sys.executable, str(KIT / "tb_signoff_step18.py"), "--deck2255", str(out_dir / "tb_s3_2_full_xtor_pkg_pwr.scs"), "--model-dir", str(KIT), "--out-dir", str(out_dir2)],
            capture_output=True, text=True,
        )
        s32i = (out_dir2 / "tb_s3_2_full_xtor_pkg_pwr.scs").read_text(encoding="utf-8")
        m_bypi = re.search(r"subckt BYPASS\b.*?^ends BYPASS\b", s32i, re.S | re.M).group(0)
        idem_ok = r_id.returncode == 0 and len(re.findall(r"\bC_DMP_A\d+\b", m_bypi)) == 8
        record("C4_env_overrides_and_idempotency", c4_ok and idem_ok, f"ovr_ok={c4_ok}, double_patch_idem_8x={idem_ok}")

    # 5. Single-source-of-truth parity (.py === .il === .sh Hard Guard)
    py_txt = (KIT / "tb_signoff_step18.py").read_text(encoding="utf-8")
    il_txt = (KIT / "tb_fix_2255_step18_oa.il").read_text(encoding="utf-8")
    sh_txt = (KIT / "run_step18_signoff.sh").read_text(encoding="utf-8")
    parity = {
        "py_C12_100u": 'STEP18_ISH_C12_U", "100.00000u"' in py_txt,
        "il_C12_100u": 'tbSet(inst "l" "100.0u")' in il_txt,
        "sh_C12_100u": 'w=100.0u' in sh_txt and 'STEP18_ISH_C12_U:-100.00000u' in sh_txt,
        "py_MDAC_175u": 'STEP18_MDAC_CU_U", os.environ.get("STEP18_DAC1_CU_U", "17.50000u")' in py_txt,
        "il_MDAC_175u": 'tbSet(inst "l" "17.5u")' in il_txt,
        "sh_MDAC_175u": 'l=17.5u' in sh_txt and 'STEP18_MDAC_CU_U:-17.50000u' in sh_txt,
        "il_R18_1_6ties": all(x in il_txt for x in ['"M188" "M188_S"', '"M192" "M192_S"', '"M710" "M661_D"', '"M700" "M661_D"', '"M454" "M454_S"', '"M451" "M209_D"']),
        "sh_guard_R18_1": all(x in sh_txt for x in ['"M188": "M188_S"', '"M710": "M661_D"', '"M454": "M454_S"', '"M451": "M209_D"']),
        "sh_iref_st1_32": 'IREF_ST1_UA="${IREF_ST1_UA:-32}"' in sh_txt,
        "sh_no_pycache": "export PYTHONDONTWRITEBYTECODE=1" in sh_txt,
        "sh_safe_defaults": 'DRY_RUN="${DRY_RUN:-1}"' in sh_txt and 'APPLY_OA="${APPLY_OA:-0}"' in sh_txt and 'EXPORT_NL="${EXPORT_NL:-0}"' in sh_txt,
    }
    record("C5_single_source_of_truth_parity", all(parity.values()), json.dumps(parity))

    # 6. Verify fix_cds_lib_combine_order.sh logic directly on copies of BOTH real aq_pipeline2 cds.lib files!
    with tempfile.TemporaryDirectory() as td:
        fake_aq = Path(td) / "aq_pipeline"
        (fake_aq / "mypipe").mkdir(parents=True)
        shutil.copy2(AQ2 / "cds.lib", fake_aq / "cds.lib")
        shutil.copy2(AQ2 / "mypipe" / "cds.lib", fake_aq / "mypipe" / "cds.lib")
        # Extract inline python from fix_cds_lib_combine_order.sh and execute dry_run=1 then dry_run=0
        fix_sh = (KIT / "fix_cds_lib_combine_order.sh").read_text(encoding="utf-8")
        m_py = re.search(r"<<'PYFIXCDS'\n(.*?)\nPYFIXCDS", fix_sh, re.S)
        assert m_py, "PYFIXCDS heredoc missing"
        py_code = m_py.group(1)
        r_dry = subprocess.run([sys.executable, "-c", py_code, str(fake_aq), "1", "20261222_test", str(fake_aq / "archive")], capture_output=True, text=True)
        r_app = subprocess.run([sys.executable, "-c", py_code, str(fake_aq), "0", "20261222_test", str(fake_aq / "archive")], capture_output=True, text=True)
        # Verify DEFINE lines preserved 1:1 and backups created
        old_defs = sorted(ln.strip() for ln in (AQ2 / "cds.lib").read_text(encoding="utf-8").splitlines() if ln.strip().startswith("DEFINE "))
        new_defs = sorted(ln.strip() for ln in (fake_aq / "cds.lib").read_text(encoding="utf-8").splitlines() if ln.strip().startswith("DEFINE "))
        baks = sorted(p.name for p in (fake_aq / "archive").glob("cds.lib.*.bak.*"))
        c6_ok = (
            r_dry.returncode == 0
            and r_app.returncode == 0
            and "18 -> 0" in r_app.stdout
            and "CDS_LIB_COMBINE_ORDER_FIX: PASS (0 warnings)" in r_app.stdout
            and old_defs == new_defs
            and len(baks) == 2
        )
        record("C6_cds_lib_combine_order_fix_on_real_aq2", c6_ok, f"baks={baks}, defs_preserved={len(new_defs)}, out={r_app.stdout.strip().splitlines()[-1]}")

    # 7. Real aq_pipeline2 S3-1 & S3-2 CSV replay through tb_post_signoff_step18.py decompose_s3_stage1_vs_sar
    spec = importlib.util.spec_from_file_location("tb_post_step18", KIT / "tb_post_signoff_step18.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    bdir = AQ2 / "mypipe" / "mypipe2255_tb" / "results" / "step16_signoff" / "benches"
    r31 = list(csv.DictReader((bdir / "s3_1_full_xtor_top.csv").open(encoding="utf-8")))
    r32 = list(csv.DictReader((bdir / "s3_2_full_xtor_pkg.csv").open(encoding="utf-8")))
    d31 = mod.decompose_s3_stage1_vs_sar(r31, 64, 7)
    d32 = mod.decompose_s3_stage1_vs_sar(r32, 64, 7)
    c7_ok = (
        d31 is not None and d32 is not None
        and abs(d31["s1_ana_ENOB"] - 12.32) < 0.05
        and abs(d31["s1_ana_H3_dBc"] - (-77.26)) < 0.2
        and abs(d32["s1_ana_ENOB"] - 11.53) < 0.05
        and abs(d32["s1_ana_H3_dBc"] - (-72.15)) < 0.2
    )
    record("C7_real_aq2_s3_forensic_replay", c7_ok, f"S3-1={d31} | S3-2={d32}")

    # 8. Zero gate-threshold relaxation check (compare all gate definitions & threshold literals against Step-16!)
    p16 = (KIT.parent / "16_step16_mvg_sch_final_2255_2217_20261221" / "tb_post_signoff_step16.py").read_text(encoding="utf-8")
    p18 = (KIT / "tb_post_signoff_step18.py").read_text(encoding="utf-8")
    g16 = re.findall(r'add_gate\(gates,\s*[^,]+,\s*f?"([^"]+)"', p16)
    g18 = re.findall(r'add_gate\(gates,\s*[^,]+,\s*f?"([^"]+)"', p18)
    c8_ok = g16 == g18 and len(g18) >= 30
    record("C8_zero_gate_threshold_relaxation", c8_ok, f"gate_defs_step16={len(g16)}, step18={len(g18)}, exact_match={g16 == g18}")

    n_pass = sum(1 for c in checks if c["status"] == "PASS")
    n_fail = len(checks) - n_pass
    res = {"kit": str(KIT), "n_pass": n_pass, "n_fail": n_fail, "n_total": len(checks), "checks": checks}
    OUT_JSON.write_text(json.dumps(res, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"\nSTEP18_LOCAL_VERIFY: {n_pass}/{len(checks)} PASS -> {OUT_JSON}")
    return 0 if n_fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
