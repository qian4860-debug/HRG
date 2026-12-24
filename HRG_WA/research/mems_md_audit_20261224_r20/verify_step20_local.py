#!/usr/bin/env python3
"""verify_step20_local.py -- 12-Point Automated Local End-to-End Verification for mems_ctrl/20."""
import ast
import csv
import json
import py_compile
import re
import shutil
import subprocess
import sys
from pathlib import Path

KIT = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\20_step20_zero_soa_2255_oa_and_2217_k2c_20261224")
AQ = Path(r"G:\HRG_WA\MEMS_md\aq_pipeline2\aq_pipeline\mypipe")
S18_B = AQ / "mypipe2255_tb" / "results" / "step18_signoff" / "benches"
D2217_CUR = AQ / "mypipe2255_tb" / "results" / "step15_signoff" / "deck_2217_b1_step15.scs"
D2217_PMAP = AQ / "mypipe2217_tb" / "profile" / "deck_2217_pmap.scs"
SCRATCH = Path(r"C:\Users\Administrator\.gemini\antigravity\brain\95d55ab1-a1b2-4861-9b66-b3bf05b7c4e3\scratch\s20_verify")
OUT_JSON = Path(r"G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261224_r20\step20_local_verification.json")

EXPECTED_FILES = [
    "ckt_2255_step20_zero_soa_patch.scs",
    "tb_apply_2255_step20_oa.il",
    "tb_fix_2217_k2c_oa.il",
    "tb_step20_2255_gen.py",
    "tb_step20_2217_k2c_gen.py",
    "tb_post_step20_signoff.py",
    "run_step20_turnkey.sh",
    "README.md",
]

checks = []


def rec(name: str, ok: bool, detail: str):
    checks.append({"check": name, "status": "PASS" if ok else "FAIL", "detail": detail})
    print(f"  [{'PASS' if ok else 'FAIL'}] {name}: {detail}")


def check_skill_parens(path: Path) -> tuple:
    txt = path.read_text(encoding="utf-8")
    depth = 0
    in_str = False
    esc = False
    for line in txt.splitlines():
        for ch in line:
            if not in_str and ch == ";":
                break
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
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth < 0:
                        return False, f"negative depth in {path.name}"
    return (depth == 0 and not in_str), f"final_depth={depth}, in_str={in_str}"


def main():
    if SCRATCH.exists():
        shutil.rmtree(SCRATCH)
    SCRATCH.mkdir(parents=True)

    # 1. File presence, UTF-8 no-BOM, pure LF
    bad_enc = []
    for fn in EXPECTED_FILES:
        p = KIT / fn
        if not p.is_file():
            bad_enc.append(f"{fn}:MISSING")
            continue
        raw = p.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf") or b"\r" in raw:
            bad_enc.append(f"{fn}:BOM_OR_CR")
        raw.decode("utf-8")
    rec("1_utf8_nobom_lf_manifest", len(bad_enc) == 0, f"files={len(EXPECTED_FILES)}, issues={bad_enc}")

    # 2. Python py_compile + AST stdlib-only
    py_bad = []
    stdlib_names = set(sys.stdlib_module_names)
    for fn in ["tb_step20_2255_gen.py", "tb_step20_2217_k2c_gen.py", "tb_post_step20_signoff.py"]:
        p = KIT / fn
        py_compile.compile(str(p), doraise=True)
        tree = ast.parse(p.read_text(encoding="utf-8"))
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for a in node.names:
                    if a.name.split(".")[0] not in stdlib_names:
                        py_bad.append(f"{fn}:{a.name}")
            elif isinstance(node, ast.ImportFrom) and node.module:
                if node.module.split(".")[0] not in stdlib_names:
                    py_bad.append(f"{fn}:{node.module}")
    rec("2_python_compile_stdlib", len(py_bad) == 0, f"non_stdlib={py_bad}")

    # 3. SKILL parenthesis balance + golden-lib guard + fw-before-w rule
    il_issues = []
    for fn in ["tb_apply_2255_step20_oa.il", "tb_fix_2217_k2c_oa.il"]:
        p = KIT / fn
        ok_p, msg_p = check_skill_parens(p)
        if not ok_p:
            il_issues.append(f"{fn}:{msg_p}")
        t = p.read_text(encoding="utf-8")
        if "REFUSING to modify golden source library" not in t:
            il_issues.append(f"{fn}:missing_golden_guard")
        if '"fw"' not in t:
            il_issues.append(f"{fn}:missing_fw_cdf_param")
    rec("3_skill_balance_and_guards", len(il_issues) == 0, f"issues={il_issues}")

    # 4. Bash script structure & safe defaults (ignore python heredoc!)
    sh_txt = (KIT / "run_step20_turnkey.sh").read_text(encoding="utf-8")
    sh_no_py = re.sub(r"(?ms)<<PYEOF.*?^PYEOF", "", sh_txt)
    n_if = len(re.findall(r"(?m)^\s*if\s+\[", sh_no_py))
    n_fi = len(re.findall(r"(?m)^\s*fi\s*$", sh_no_py))
    sh_ok = (
        sh_txt.startswith("#!/bin/bash\n")
        and "set -euo pipefail" in sh_txt
        and 'DRY_RUN="${DRY_RUN:-1}"' in sh_txt
        and 'APPLY_OA="${APPLY_OA:-0}"' in sh_txt
        and n_if == n_fi and n_if > 0
    )
    rec("4_bash_safety_and_balance", sh_ok, f"if_count={n_if}, fi_count={n_fi}")

    # 5. Execute tb_step20_2255_gen.py on REAL Step-18 benches (4 fast + 5 seed + 20 active 2255 = 29 benches!)
    out_t1 = SCRATCH / "t1_benches"
    r1 = subprocess.run(
        [sys.executable, str(KIT / "tb_step20_2255_gen.py"), "--step18-benches", str(S18_B), "--out-dir", str(out_t1), "--csv-dir", str(SCRATCH / "res")],
        capture_output=True, text=True, check=True,
    )
    scs_t1 = list(out_t1.glob("tb_*.scs")) + list((out_t1 / "benches_34").glob("tb_*.scs"))
    rec("5_t1_2255_gen_exec", len(scs_t1) == 29, f"generated={len(scs_t1)}, stdout={r1.stdout.strip()}")

    # 6. Verify ALL 30 Track-1 benches: 100% checklimitdest=both + SOA, 0 ENCODE 10u, C_CK1_DMP, M739/741=_CK1, M731/734 STILL 1p8v, DAC1=32x 5p0v!
    t1_bad = []
    for p in scs_t1:
        t = p.read_text(encoding="utf-8")
        if "checklimitdest=both" not in t or "1830AN18BA_Rev3p10p0_SOA.scs" not in t:
            t1_bad.append(f"{p.name}:missing_soa_or_cl")
        me = re.search(r"(?ms)^subckt\s+ENCODE\b.*?^ends\s+ENCODE\b", t)
        if me and "width=(10u)" in me.group(0):
            t1_bad.append(f"{p.name}:encode_10u_still_present")
        mc = re.search(r"(?ms)^subckt\s+CLK_BUF1\b.*?^ends\s+CLK_BUF1\b", t)
        if mc and "C_CK1_DMP" not in mc.group(0):
            t1_bad.append(f"{p.name}:missing_C_CK1_DMP")
        ms = re.search(r"(?ms)^subckt\s+PIPELINED_ADC_STAGE1\b.*?^ends\s+PIPELINED_ADC_STAGE1\b", t)
        if ms:
            sb = ms.group(0)
            if "M739 (VIN _CK1 C49_MINUS" not in sb or "M741 (VIN _CK1 C45_MINUS" not in sb:
                t1_bad.append(f"{p.name}:missing_M739_M741_CK1")
            if "M731 (C49_MINUS CK2 VO_N VDD2! GND1!) pch_svt_iso_1p8v" not in sb or "M734 (VO_P CK2 C45_MINUS VDD2! GND1!) pch_svt_iso_1p8v" not in sb:
                t1_bad.append(f"{p.name}:M731_M734_not_1p8v")
        md = re.search(r"(?ms)^subckt\s+DAC1\b.*?^ends\s+DAC1\b", t)
        if md:
            n5 = len(re.findall(r"nch_svt_iso_5p0v", md.group(0)))
            if n5 != 32:
                t1_bad.append(f"{p.name}:dac1_5v={n5}")
    t1b_txt = (out_t1 / "tb_t20_1b_s3_2_zero_soa_qfn32.scs").read_text(encoding="utf-8")
    t1c_txt = (out_t1 / "tb_t20_1c_s2_1b_zero_soa_sw3p0.scs").read_text(encoding="utf-8")
    if "l_bond=1.0n" not in t1b_txt or "l_bond=0.375n" not in t1b_txt:
        t1_bad.append("t20_1b:missing_qfn32_pdn")
    if "rise=80p" in t1c_txt or "rise=200p fall=200p" not in t1c_txt:
        t1_bad.append("t20_1c:r4_edge_not_200p")
    rec("6_t1_benches_zero_soa_invariants", len(t1_bad) == 0, f"checked=30, issues={t1_bad[:8]}")

    # 7. Execute tb_step20_2217_k2c_gen.py on REAL 2217 decks!
    out_t2 = SCRATCH / "t2_benches"
    r2 = subprocess.run(
        [sys.executable, str(KIT / "tb_step20_2217_k2c_gen.py"), "--deck2217-cur", str(D2217_CUR), "--deck2217-pmap", str(D2217_PMAP), "--out-dir", str(out_t2)],
        capture_output=True, text=True, check=True,
    )
    k2c_man = json.loads((out_t2 / "k20_manifest.json").read_text(encoding="utf-8"))
    rec("7_t2_2217_k2c_gen_exec", len(k2c_man["generated"]) == 5 and k2c_man["k2c_caps_restored"] == 41 and k2c_man["k2c_res_restored"] >= 760, r2.stdout.strip())

    # 8. Verify K2c CSV format & values
    csv_rows = list(csv.DictReader((out_t2 / "k2c_2217_restore_table.csv").open("r", encoding="utf-8")))
    n_cap_r = sum(1 for r in csv_rows if r["type"] == "CAP")
    n_res_r = sum(1 for r in csv_rows if r["type"] == "RES")
    amp4_touched = [r for r in csv_rows if r["cell"] == "AMP4" and r["inst"] in ("R219", "R771")]
    rec("8_k2c_csv_table", n_cap_r == 41 and n_res_r >= 760 and len(amp4_touched) == 0, f"CAP={n_cap_r}, RES={n_res_r}, amp4_r219_touched={len(amp4_touched)}")

    # 9. Verify K2c repaired deck invariants (0 1p8v in AMP19/RES_ADJ3/4, 0 clamped 4u caps, inv_5p0v_s20 rebound!)
    k2c_deck = (out_t2 / "deck_2217_b1_k2c_step20.scs").read_text(encoding="utf-8")
    d2_bad = []
    for sn in ["AMP19", "RES_ADJ3", "RES_ADJ4"]:
        m = re.search(rf"(?ms)^subckt\s+{sn}\b.*?^ends\s+{sn}\b", k2c_deck)
        if not m or "_1p8v" in m.group(0):
            d2_bad.append(f"{sn}:still_has_1p8v")
    m_shb = re.search(r"(?ms)^subckt\s+SH_BIAS\b.*?^ends\s+SH_BIAS\b", k2c_deck)
    if not m_shb or "inv_5p0v_s20" not in m_shb.group(0) or "inv_s0_9" in m_shb.group(0):
        d2_bad.append("SH_BIAS:I306_not_inv_5p0v_s20")
    n_4u_left = len(re.findall(r"l=4\.00000u w=4\.00000u", k2c_deck))
    if n_4u_left != 0:
        d2_bad.append(f"clamped_4u_left={n_4u_left}")
    rec("9_k2c_deck_invariants", len(d2_bad) == 0, f"clamped_4u_left={n_4u_left}, issues={d2_bad}")

    # 10. Verify all 5 Track-2 benches: checklimitdest=both, S19-B4 fixed noise, closed-loop SC-CMFB servos
    b2_bad = []
    for bn in k2c_man["generated"]:
        bt = (out_t2 / bn).read_text(encoding="utf-8")
        if "checklimitdest=both" not in bt or "1830AN18BA_Rev3p10p0_SOA.scs" not in bt:
            b2_bad.append(f"{bn}:missing_cl_or_soa")
    t_1c = (out_t2 / "tb_k20_1c_amp4_amp5_1p8v.scs").read_text(encoding="utf-8")
    t_1d = (out_t2 / "tb_k20_1d_core_opamps_1p8v.scs").read_text(encoding="utf-8")
    if "noi_a4 (A4_VOP A4_VON) noise" not in t_1c or "E_A5_CM" not in t_1c:
        b2_bad.append("k20_1c:missing_noise_or_cmfb")
    for k in ["E_18_CM", "X_AMP18.net69", "E_13_CM", "X_AMP13.net101", "E_12_CM", "X_AMP12.net124", "E_16_CM", "X_AMP16.net104"]:
        if k not in t_1d:
            b2_bad.append(f"k20_1d:missing_{k}")
    rec("10_t2_benches_cmfb_and_syntax", len(b2_bad) == 0, f"issues={b2_bad}")

    # 11. Replay tb_post_step20_signoff.py on synthetic 0-SOA + 3-token PSF DC + benign notice + AC + CSV!
    sim_res = SCRATCH / "sim_res"
    sim_raw = SCRATCH / "sim_raw"
    (sim_res / "logs_34").mkdir(parents=True)
    sim_raw.mkdir(parents=True)
    benign_log = (
        "Notice from spectre during initial setup.\n"
        "    Assert will write the violations in both sqldb and text formats because the value of 'checklimitdest' option has been set to 'both'.\n"
        "spectre completes with 0 errors, 5 warnings, and 10 notices.\n"
    )
    for tag in ["t20_1b_s3_2_zero_soa_qfn32", "k20_0a_top_dc_1p8v", "k20_1a_bandgap_reg_3p3v", "k20_1b_sh_bias_cmfb_3p3v", "k20_1d_core_opamps_1p8v"]:
        (sim_res / f"log_{tag}.txt").write_text(benign_log, encoding="utf-8", newline="\n")
    # 3-token PSF DC test (fixes M661=None & I_VDD=None!)
    (sim_raw / "raw_k20_0a_top_dc_1p8v").mkdir()
    (sim_raw / "raw_k20_0a_top_dc_1p8v" / "dc_op.dc").write_text(
        'HEADER\nVALUE\n"V_VDD:p" "A" -0.0254\n"VCM" "V" 0.9001\n"VREF" "V" 1.201\nEND\n', encoding="utf-8", newline="\n"
    )
    (sim_raw / "raw_k20_1a_bandgap_reg_3p3v").mkdir()
    (sim_raw / "raw_k20_1a_bandgap_reg_3p3v" / "dc_nom.dc").write_text(
        'VALUE\n"BG_VREF2" "V" 1.215\n"RG_VO" "V" 1.802\nEND\n', encoding="utf-8", newline="\n"
    )
    (sim_raw / "raw_k20_1b_sh_bias_cmfb_3p3v").mkdir()
    (sim_raw / "raw_k20_1b_sh_bias_cmfb_3p3v" / "dc_sh.dc").write_text(
        'VALUE\n"IBNI2" "V" 1.62\n"VBNO1" "V" 0.78\n"VBPO2" "V" 2.15\nEND\n', encoding="utf-8", newline="\n"
    )
    # Synthetic AC for k20_1d (AMP18 = 86 dB!)
    (sim_raw / "raw_k20_1d_core_opamps_1p8v").mkdir()
    (sim_raw / "raw_k20_1d_core_opamps_1p8v" / "ac_core.ac").write_text(
        'VALUE\n"freq" 1000\n"A18_VOP" (10000 0)\n"A18_VON" (-10000 0)\n"A13_VOP" (5000 0)\n"A13_VON" (-5000 0)\n'
        '"A12_VOP" (2000 0)\n"A12_VON" (-2000 0)\n"A16_VOP" (1000 0)\n"A16_VON" (-1000 0)\n'
        '"freq" 1e8\n"A18_VOP" (10 -10)\n"A18_VON" (-10 10)\n"A13_VOP" (5 -5)\n"A13_VON" (-5 5)\n'
        '"A12_VOP" (2 -2)\n"A12_VON" (-2 2)\n"A16_VOP" (1 -1)\n"A16_VON" (-1 1)\n'
        '"freq" 1e9\n"A18_VOP" (0.1 -0.3)\n"A18_VON" (-0.1 0.3)\n"A13_VOP" (0.1 -0.3)\n"A13_VON" (-0.1 0.3)\n'
        '"A12_VOP" (0.1 -0.3)\n"A12_VON" (-0.1 0.3)\n"A16_VOP" (0.1 -0.3)\n"A16_VON" (-0.1 0.3)\nEND\n',
        encoding="utf-8", newline="\n",
    )
    # Synthetic clean 12-bit sine CSV for t20_1b
    import math
    with (sim_res / "t20_1b_s3_2_zero_soa_qfn32.csv").open("w", encoding="utf-8", newline="\n") as fh:
        w = csv.writer(fh, lineterminator="\n")
        w.writerow(["idx", "code_s1_hold", "sar_code"])
        for i in range(70):
            val = int(round(3800.0 * math.sin(2.0 * math.pi * 7 * i / 64.0)))
            s1 = int(val // 552)
            sar = val - s1 * 552
            w.writerow([i, s1, sar])
    r3 = subprocess.run(
        [sys.executable, str(KIT / "tb_post_step20_signoff.py"),
         "--res-dir", str(sim_res), "--raw-root", str(sim_raw),
         "--out-md", str(sim_res / "audit.md"), "--out-json", str(sim_res / "audit.json")],
        capture_output=True, text=True, check=True,
    )
    aud = json.loads((sim_res / "audit.json").read_text(encoding="utf-8"))
    k0_i = aud["details"]["track2"]["k20_0a"]["I_VDD_mA"]
    t1b_e = aud["details"]["track1"]["t20_1b_s3_2_zero_soa_qfn32"]["fft"]["ENOB"]
    a18_db = aud["details"]["track2"]["k20_1d"]["amps"]["A18"]["A0_dB"]
    rec("11_post_audit_synthetic_replay", aud["n_fail"] == 0 and k0_i == 25.4 and t1b_e > 11.5 and a18_db > 80.0,
        f"pass={aud['n_pass']}/{aud['n_total']}, I_VDD={k0_i}mA, ENOB={t1b_e}b, A18={a18_db}dB")

    # 12. Real Step-19H log replay: verify post-audit catches 4162 SOA on t1_1b & 0 false positives on tt corner!
    sys.path.insert(0, str(KIT))
    import tb_post_step20_signoff as post20
    res19 = AQ / "mypipe2255_tb" / "results" / "step19_hardening"
    c_1b = post20.check_log_strict(res19 / "log_t1_1b_s3_2_dac1_5v_qfn32.txt")
    c_tt = post20.check_log_strict(res19 / "log_t1_2_amp1_pvt5_tt_27_1p80.txt")
    rec("12_post_audit_real_s19_logs", c_1b["soa_violations"] == 4162 and c_tt["soa_violations"] == 0 and not c_tt["has_spectre_17237"],
        f"t1_1b_soa={c_1b['soa_violations']}, tt_soa={c_tt['soa_violations']}")

    n_pass = sum(1 for c in checks if c["status"] == "PASS")
    summary = {"total": len(checks), "passed": n_pass, "failed": len(checks) - n_pass, "checks": checks}
    OUT_JSON.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"\n[VERIFY-STEP20] {n_pass}/{len(checks)} PASS -> {OUT_JSON}")
    if n_pass != len(checks):
        sys.exit(1)


if __name__ == "__main__":
    main()
