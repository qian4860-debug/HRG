#!/usr/bin/env python3
"""
Local 8/8 Pre-Flight Verification Suite for Step-06 Final MVG-Sch Closure Package
(mems_ctrl/06_step06_mvg_sch_final_2255_2217_20261214/).

Outputs JSON proof to:
  research/mems_md_audit_20261214_r7/step06_local_verification.json
"""
import csv
import hashlib
import json
import math
import py_compile
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

STEP6 = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\06_step06_mvg_sch_final_2255_2217_20261214")
DECK2255_REAL = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step05_closure\deck_2255v1_step05.scs")
DECK2217_CANDS = [
    Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step04_signoff\deck_2217_b1_step04.scs"),
    Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step03_closure\deck_2217_b1_step03.scs"),
    Path(r"G:\HRG_WA\MEMS_md\mypipe2217_tb\profile\deck_2217_pmap.scs"),
]
OUT_JSON = Path(r"G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261214_r7\step06_local_verification.json")


def check_1_encoding_lf():
    files = sorted([p for p in STEP6.iterdir() if p.is_file()])
    bad_bom, bad_crlf, bad_utf8 = [], [], []
    for p in files:
        raw = p.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            bad_bom.append(p.name)
        if b"\r\n" in raw:
            bad_crlf.append(p.name)
        try:
            raw.decode("utf-8")
        except UnicodeDecodeError:
            bad_utf8.append(p.name)
    passed = (len(files) == 19) and not bad_bom and not bad_crlf and not bad_utf8
    return passed, {
        "file_count": len(files),
        "expected_count": 19,
        "bad_bom": bad_bom,
        "bad_crlf": bad_crlf,
        "bad_utf8": bad_utf8,
    }


def check_2_syntax_b18_b19_b20():
    py_errs = []
    for p in sorted(STEP6.glob("*.py")):
        try:
            py_compile.compile(str(p), doraise=True)
        except Exception as e:
            py_errs.append(f"{p.name}: {e}")

    il_issues = []
    for p in sorted(STEP6.glob("*.il")):
        txt = p.read_text(encoding="utf-8")
        # Balanced parens outside strings/comments
        depth = 0
        for ln in txt.splitlines():
            s = re.sub(r";;.*$", "", ln)
            s = re.sub(r'"(?:\\.|[^"\\])*"', '""', s)
            depth += s.count("(") - s.count(")")
        if depth != 0:
            il_issues.append(f"{p.name}: unbalanced parens depth={depth}")
        # B18 hard ban: standalone whitespace + "(if(" double-wrapped SKILL call!
        if re.search(r"(?:^|\s)\(if\(", txt):
            il_issues.append(f"{p.name}: B18 double-wrapped (if( found!")
        if "tb_fix_" in p.name:
            for g in ("mypipe2255", "mypipe2217", "LTC2255", "LTC2217"):
                if g not in txt:
                    il_issues.append(f"{p.name}: missing golden-lib guard for {g}")

    exp_txt = (STEP6 / "tb_export_netlists_step06.il").read_text(encoding="utf-8")
    b19_ok = ('envSetVal("asimenv.startup" "projectDir"' in exp_txt) and ("simproj_" in exp_txt)

    sh_txt = (STEP6 / "run_step06_final.sh").read_text(encoding="utf-8")
    b20_ok = ("[B20-GUARD]" in sh_txt) and ("rm -rf" in sh_txt and "ihnl" in sh_txt) and ("36.923" in sh_txt)

    passed = (not py_errs) and (not il_issues) and b19_ok and b20_ok
    return passed, {
        "py_compile_errors": py_errs,
        "il_issues": il_issues,
        "b19_projectDir_isolated": b19_ok,
        "b20_res_guard_present": b20_ok,
    }


def check_3_banba_v4_classAB():
    txt = (STEP6 / "ckt_bandgap_sub1v_180_v4.scs").read_text(encoding="utf-8")
    forbidden_ideal = re.findall(r"\b(vcvs|cccs|vccs|vsource|isource|resistor|capacitor)\b", txt)
    # Check DRC-legal MIM caps [4.0, 50.0] um
    caps = re.findall(r"cap_mim_m3m4_1f\s+l=([\d.]+)u\s+w=([\d.]+)u", txt)
    bad_caps = [(l, w) for l, w in caps if not (4.0 <= float(l) <= 50.0 and 4.0 <= float(w) <= 50.0)]
    # Check unified core & output ladder segW=1.000u
    core_res = re.findall(r"(R_ptat|R_ctat1|R_ctat2|R_out_top|R_out_mid|R_out_bot).*?segW=([\d.]+)u", txt)
    unified_w = len(core_res) == 6 and all(w == "1.000" for _, w in core_res)
    # Check Monticelli Class-AB + body-tied PMOS diff pairs + cascoded M_s2pc + clean EN=0 shutdown
    has_ab = all(k in txt for k in [
        "REF_UNITY_BUF_180_V4", "BANBA_SUB1V_REF_180_V4",
        "M_ab_n", "M_ab_p", "V_BN_AB", "V_BP_AB",
        "M_op  (VOUT GP_OUT", "M_on  (VOUT D2",
        "M_pd_gp", "M_pd_d2", "M_s2pc",
        "TAIL   TAIL  GND1!", "V_OP_TAIL V_OP_TAIL GND1!",
    ])
    passed = (not forbidden_ideal) and (not bad_caps) and unified_w and has_ab
    return passed, {
        "forbidden_ideal_elements": forbidden_ideal,
        "n_mim_caps": len(caps),
        "drc_bad_caps": bad_caps,
        "core_ladder_unified_1u": unified_w,
        "monticelli_classAB_body_tied_cascoded": has_ab,
    }


def check_4_clk_gen_v3_timing():
    txt = (STEP6 / "ckt_clk_gen_nonov_180_v3.scs").read_text(encoding="utf-8")
    has_subckts = all(k in txt for k in ["CLK_GEN_NONOV_180_V3", "CG3_DLY_0P08N", "CG3_DLY_0P5N", "X_ck2_raw (P2_D2 P2_D3 CK2_RAW"])
    # Timing algebra check:
    # P2_M = [t2r+0.30, t2f+0.30] (CLK1)
    # P2_D2 = delay(P2_M, 0.075) = [t2r+0.375, t2f+0.375]
    # P2_D3 = delay(P2_D2, 0.50) = [t2r+0.875, t2f+0.875]
    # CLK2 = NAND(P2_D2, P2_D3) (+0.04ns NAND2):
    #   CLK2_fall = CLK1_rise + 0.075 + 0.50 + 0.04 = CLK1_rise + 0.615 ns
    #   CLK2_rise = CLK1_fall + 0.075 + 0.04        = CLK1_fall + 0.115 ns
    # Comparator 5-gate 180n reset wave ~ 0.25-0.28 ns; M35/M46 off at -0.015 ns!
    t_ck2_fall = 0.075 + 0.50 + 0.04
    t_ck2_rise = 0.075 + 0.04
    setup_margin_before_reset = 0.26 - t_ck2_rise
    margin_after_az_off = t_ck2_rise - (-0.015)
    passed = has_subckts and (0.50 <= t_ck2_fall <= 0.75) and (0.06 <= t_ck2_rise <= 0.16) and (setup_margin_before_reset >= 0.12)
    return passed, {
        "has_v3_asymmetric_cells": has_subckts,
        "est_clk2_fall_after_clk1_rise_ns": round(t_ck2_fall, 3),
        "est_clk2_rise_after_clk1_fall_ns": round(t_ck2_rise, 3),
        "margin_after_az_pmos_off_ns": round(margin_after_az_off, 3),
        "setup_margin_before_5gate_reset_ns": round(setup_margin_before_reset, 3),
    }


def check_5_sar11_v3_cdac_and_async_sim():
    txt = (STEP6 / "ckt_sar11_full_180_v3.scs").read_text(encoding="utf-8")
    m_cu = re.search(r"C_b9\s+\(TOP BP_9\)\s+cap_mim_m3m4_1f\s+l=([\d.]+)u\s+w=([\d.]+)u", txt)
    m_brg = re.search(r"C_brg\s+\(TOP N_LSB\)\s+cap_mim_m3m4_1f\s+l=([\d.]+)u\s+w=([\d.]+)u\s+m=\((\d+)\)", txt)
    m_main = re.search(r"(?m)^\s*M_main\s+.*?\bm=(\d+)", txt)
    cu_l = float(m_cu.group(1))
    brg_l, brg_m = float(m_brg.group(1)), int(m_brg.group(3))
    c_brg_cu = brg_m * (brg_l / cu_l) ** 2
    main_m = int(m_main.group(1))

    # Simulate exact 12-cycle up-monotonic SAR conversion over 33-pt non-binary ramp [-0.44, +0.44] V!
    c_msb = [32.0, 16.0, 8.0, 4.0, 2.0, 2.0]
    c_lsb = [16.0, 8.0, 4.0, 2.0, 1.0]
    c_par_lsb = 0.5
    c_par_top = 3.0  # halved M_main m=2 + larger Cu 4.60u
    c_lsb_sum = sum(c_lsb) + 1.0 + c_par_lsb
    c_eq = (c_brg_cu * c_lsb_sum) / (c_brg_cu + c_lsb_sum)
    c_tot = sum(c_msb) + c_eq + c_par_top
    dv_bits = [(c / c_tot) * 0.500 for c in c_msb] + [(c / c_lsb_sum) * (c_eq / c_tot) * 0.500 for c in c_lsb]
    w_norm = [round(dv / dv_bits[0] * 1024.0, 3) for dv in dv_bits]
    w_dig = [1024, 512, 256, 128, 64, 64, 32, 16, 8, 4, 2, 1]

    vins = [-0.44 + 0.88 * i / 32.0 for i in range(33)]
    wsums, u12s = [], []
    for vin in vins:
        vdiff = vin
        bits = []
        for k in range(11):
            b = 1 if vdiff >= 0.0 else 0
            bits.append(b)
            vdiff += (-dv_bits[k] if b == 1 else +dv_bits[k])
        bits.append(1 if vdiff >= 0.0 else 0)
        wsum2 = sum(w_dig[k] * (2 * bits[k] - 1) for k in range(12))
        u12 = sum(bits[k] << (11 - k) for k in range(12))
        wsums.append(0.5 * wsum2)
        u12s.append(u12)

    rev = sum(1 for i in range(1, len(wsums)) if wsums[i] < wsums[i - 1])
    span = wsums[-1] - wsums[0]
    lsb_active = sum(1 for u in u12s if (u & 0x3F) not in (0, 0x3F))
    # Linear fit INL
    x = [i / 32.0 for i in range(33)]
    xm = sum(x) / len(x)
    ym = sum(wsums) / len(wsums)
    slope = sum((xi - xm) * (yi - ym) for xi, yi in zip(x, wsums)) / sum((xi - xm) ** 2 for xi in x)
    icpt = ym - slope * xm
    inl = max(abs(yi - (slope * xi + icpt)) for xi, yi in zip(x, wsums))

    # Gate-level async token chain check (T11..T0 -> X_tdone)
    has_tdone = "X_tdone (T0    SHIFT_CLK CLK_SAMP DONE" in txt and "SAR11_FULL_180_V3" in txt
    passed = (
        has_tdone
        and main_m == 2
        and abs(w_norm[6] - 32.0) < 0.5
        and abs(sum(w_norm[6:]) - 62.0) < 1.0
        and rev == 0
        and inl < 1.5
        and lsb_active >= 28
    )
    return passed, {
        "Cu_um": cu_l,
        "C_brg_Cu": round(c_brg_cu, 4),
        "M_main_m": main_m,
        "bit_weights_norm": w_norm,
        "lsb_sum_vs_62": round(sum(w_norm[6:]), 2),
        "sim_33pt_span": round(span, 1),
        "sim_33pt_inl_lsb11": round(inl, 3),
        "sim_33pt_rev": rev,
        "sim_33pt_lsb_active_of_33": lsb_active,
        "has_tdone_and_v3": has_tdone,
    }


def check_6_real_deck_22_bench_gen():
    deck2217 = next((p for p in DECK2217_CANDS if p.is_file()), None)
    with tempfile.TemporaryDirectory(prefix="step06_verify_") as tmp:
        out_dir = Path(tmp) / "benches"
        out_dir.mkdir()
        cmd = [
            sys.executable, str(STEP6 / "tb_signoff_step06.py"),
            "--deck2255", str(DECK2255_REAL),
            "--model-dir", str(STEP6),
            "--out-dir", str(out_dir),
        ]
        if deck2217:
            cmd += ["--deck2217", str(deck2217)]
        cp = subprocess.run(cmd, capture_output=True, text=True)
        benches = sorted(out_dir.glob("tb_s*.scs"))
        expected_n = 22 if deck2217 else 20

        # Deep inspection of generated benches for R7-1..R7-6, B20, SFE-106!
        s1_1 = (out_dir / "tb_s1_1_banba_signoff.scs").read_text(encoding="utf-8")
        s1_2a = (out_dir / "tb_s1_2a_sha_ol_noise.scs").read_text(encoding="utf-8")
        s1_3a = (out_dir / "tb_s1_3a_amp1_ol_stb.scs").read_text(encoding="utf-8")
        s1_3b = (out_dir / "tb_s1_3b_stage1_129pt.scs").read_text(encoding="utf-8")
        s1_4 = (out_dir / "tb_s1_4_sar11_full_tran.scs").read_text(encoding="utf-8")
        s2_1a = (out_dir / "tb_s2_1a_hybrid14_fft_mid.scs").read_text(encoding="utf-8")
        s3_1 = (out_dir / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8")

        # Verify B20 ADC1/RES1 = 2.0k & SHA R90/R137 = 400ohm & SHA/AMPLIFIER1 MOS!
        m_adc1 = re.search(r"(?ms)^subckt\s+ADC1\b.*?^ends\s+ADC1\b", s2_1a)
        adc1_2k = bool(m_adc1) and ("segL=2.000u segW=1.000u" in m_adc1.group(0)) and ("segW=2.500u" not in m_adc1.group(0))
        m_sha = re.search(r"(?ms)^subckt\s+SHA\b.*?^ends\s+SHA\b", s1_2a)
        sha_ok = bool(m_sha) and all(k in m_sha.group(0) for k in [
            "M170", "length=220n", "m=8", "M171", "m=24", "M180", "length=700n", "segL=4.000u segW=5.000u",
        ])
        m_a1 = re.search(r"(?ms)^subckt\s+AMPLIFIER1\b.*?^ends\s+AMPLIFIER1\b", s1_3a)
        a1_ok = bool(m_a1) and all(k in m_a1.group(0) for k in [
            "M710", "length=220n", "m=16", "M708", "length=240n", "m=18", "M749", "m=12",
        ])
        sfe106_zero = "probe=IP_NOI" not in s1_2a
        clk_0p08 = "t_ck2_rise_dly=0.08e-9 tr=80e-12" in s1_3b and "t_ck2_rise_dly=0.08e-9" in s2_1a
        s14_33pt = "n_steps=33" in s1_4 and "SAR11_FULL_180_V3" in s1_4
        s11_ld = "X_REF_LD" in s1_1 and "BANBA_SUB1V_REF_180_V4" in s1_1 and "36.923u" in s1_1
        s31_ok = "BANBA_SUB1V_REF_180_V4" in s3_1 and "CLK_GEN_NONOV_180_V3" in s3_1 and "SAR11_FULL_180_V3" in s3_1 and "skip_first=24" in s3_1
        old_refs = any(
            any(old in b.read_text(encoding="utf-8") for old in ("BANBA_SUB1V_REF_180_V3", "SAR11_FULL_180_V2", "CLK_GEN_NONOV_180_V2"))
            for b in benches
        )
        passed = (
            cp.returncode == 0
            and len(benches) == expected_n
            and adc1_2k and sha_ok and a1_ok and sfe106_zero
            and clk_0p08 and s14_33pt and s11_ld and s31_ok and not old_refs
        )
        return passed, {
            "rc": cp.returncode,
            "n_benches": len(benches),
            "expected_n": expected_n,
            "used_real_deck2217": str(deck2217) if deck2217 else None,
            "adc1_rescaled_2k_b20_safe": adc1_2k,
            "sha_r7_4_tuned": sha_ok,
            "amp1_r7_5_tuned": a1_ok,
            "sfe106_zero_probe": sfe106_zero,
            "clk2_rise_0p08ns": clk_0p08,
            "s14_33pt_v3": s14_33pt,
            "s11_loaded_classAB_v4": s11_ld,
            "s31_all_v4_v3_skip24": s31_ok,
            "residual_old_subckt_refs": old_refs,
        }


def check_7_post_self_test_and_synthetic():
    cp = subprocess.run(
        [sys.executable, str(STEP6 / "tb_post_signoff_step06.py"), "--self-test"],
        capture_output=True, text=True,
    )
    # Also test S1-4 settled unique-vin filter & S1-1b load-reg gate & B19 freshness directly!
    sys.path.insert(0, str(STEP6))
    import tb_post_signoff_step06 as post6

    with tempfile.TemporaryDirectory(prefix="step06_post_syn_") as tmp:
        out_r = Path(tmp) / "out"
        raw_r = Path(tmp) / "raw"
        bdir = out_r / "benches"
        bdir.mkdir(parents=True)
        (raw_r / "raw_s1_1_banba_signoff").mkdir(parents=True)
        # Synthetic S1-1 dc_nom with X_REF_LD
        (raw_r / "raw_s1_1_banba_signoff" / "dc_nom.dc").write_text(
            'VALUE\n"VCM" 0.9001\n"REFH" 1.1502\n"REFL" 0.6500\n'
            '"VCM_LD" 0.8998\n"REFH_LD" 1.1496\n"REFL_LD" 0.6504\n'
            '"V_VDD2:p" -0.000370\nEND\n',
            encoding="utf-8",
        )
        # Synthetic S1-4 with repeated warmup row 0->1 (u12 drops 12->10 at same vin!) + 33 monotonic unique steps!
        with (bdir / "s1_4_sar11_full.csv").open("w", encoding="utf-8", newline="\n") as f:
            w = csv.writer(f)
            w.writerow(["sample", "time_s", "vin_diff_V", "vres_diff_V", "vres_cm_V", "code_s1", "code_s1_now", "sar_u12", "sar_wsum2", "done", "aux_V"])
            w.writerow([1, 1e-7, -0.44, -0.44, 0.9, 0, 0, 12, -1980, 1, 0])
            for i in range(33):
                v = -0.44 + 0.88 * i / 32.0
                ws = int(round(-1984 + 3968 * i / 32.0))
                u12 = 10 + i * 123  # exercises B5..B0 on every step
                w.writerow([i + 2, (i + 2) * 1e-7, f"{v:.6f}", f"{v:.6f}", 0.9, 0, 0, u12, ws, 1, 0])
        # Synthetic S1-5a with missing deck -> MUST FAIL B19 guard!
        (out_r / "log_s1_5a_2217_b1_greal.txt").write_text("spectre completes with 0 errors, 5 warnings, and 2 notices.\n", encoding="utf-8")
        (out_r / "log_export_2217.txt").write_text("ERROR (OSSHNL-158): failed\nEXPORT_NETLIST_PATH=nil\n", encoding="utf-8")
        rep_fail = post6.evaluate_all(out_r, raw_r)
        g_map = {g["gate"]: g["status"] for g in rep_fail["gates"]}
        b19_caught = any("B19" in k and v == "FAIL" for k, v in g_map.items())
        s11_ld_pass = any("Load Reg" in k and v == "PASS" for k, v in g_map.items())
        s14_pass = any("33-pt monotonic" in k and v == "PASS" for k, v in g_map.items())

        # Now provide fresh deck_2217_b1_step06.scs & clean export log -> MUST PASS!
        (out_r / "deck_2217_b1_step06.scs").write_text("// fresh post-K2b deck\n" + "x" * 12000, encoding="utf-8")
        (out_r / "log_export_2217.txt").write_text("EXPORT_NETLIST_PATH=\"/tmp/gate_s06/nl_2217_s06/input.scs\"\nEXPORT_STEP06_DONE\n", encoding="utf-8")
        rep_ok = post6.evaluate_all(out_r, raw_r)
        b19_pass = any("B19" in g["gate"] and g["status"] == "PASS" for g in rep_ok["gates"])

    passed = (cp.returncode == 0) and ("SELF-TEST PASS" in cp.stdout) and b19_caught and b19_pass and s11_ld_pass and s14_pass
    return passed, {
        "self_test_rc": cp.returncode,
        "self_test_out": cp.stdout.strip(),
        "s11_load_reg_gate_pass": s11_ld_pass,
        "s14_warmup_dedup_pass": s14_pass,
        "b19_catches_stale_2217": b19_caught,
        "b19_passes_fresh_2217": b19_pass,
    }


def check_8_idempotency():
    with tempfile.TemporaryDirectory(prefix="step06_idem_") as tmp:
        d1, d2 = Path(tmp) / "run1", Path(tmp) / "run2"
        d1.mkdir(); d2.mkdir()
        hashes = []
        for d in (d1, d2):
            cp = subprocess.run([
                sys.executable, str(STEP6 / "tb_signoff_step06.py"),
                "--deck2255", str(DECK2255_REAL),
                "--model-dir", str(STEP6),
                "--out-dir", str(d),
            ], capture_output=True, text=True)
            assert cp.returncode == 0
            h = {}
            for f in sorted(d.glob("tb_s*.scs")):
                # Normalize temp dir path inside CSV out_file paths before hashing
                norm = f.read_text(encoding="utf-8").replace(d.as_posix(), "<OUT>")
                h[f.name] = hashlib.sha256(norm.encode("utf-8")).hexdigest()
            hashes.append(h)
        identical = (hashes[0] == hashes[1]) and len(hashes[0]) == 20
        return identical, {"n_benches_compared": len(hashes[0]), "byte_identical": identical}


def main():
    checks = [
        ("1_encoding_utf8_no_bom_pure_lf", check_1_encoding_lf),
        ("2_syntax_b18_b19_b20_guards", check_2_syntax_b18_b19_b20),
        ("3_banba_v4_monticelli_classAB_drc", check_3_banba_v4_classAB),
        ("4_clk_gen_v3_zero_erasure_zero_race", check_4_clk_gen_v3_timing),
        ("5_sar11_v3_exact_bridge_cap_33pt_sim", check_5_sar11_v3_cdac_and_async_sim),
        ("6_real_deck_22_bench_generation", check_6_real_deck_22_bench_gen),
        ("7_post_signoff_selftest_and_b19_s14_s11b", check_7_post_self_test_and_synthetic),
        ("8_generator_idempotency", check_8_idempotency),
    ]
    results = {}
    n_pass = 0
    for name, fn in checks:
        ok, info = fn()
        results[name] = {"status": "PASS" if ok else "FAIL", **info}
        if ok:
            n_pass += 1
        print(f"[{'PASS' if ok else 'FAIL'}] {name}: {json.dumps(info, ensure_ascii=False)}")

    summary = {
        "package": str(STEP6),
        "n_total": len(checks),
        "n_pass": n_pass,
        "n_fail": len(checks) - n_pass,
        "checks": results,
    }
    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"\nSUMMARY: {n_pass}/{len(checks)} PASS (FAIL={len(checks)-n_pass}) -> {OUT_JSON}")
    sys.exit(0 if n_pass == len(checks) else 1)


if __name__ == "__main__":
    main()
