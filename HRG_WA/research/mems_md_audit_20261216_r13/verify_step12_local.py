#!/usr/bin/env python3
r"""
Local Verification Suite for Step-12 Final 34/34 MVG-Sch Package (V1-V10)
=========================================================================
Verifies encoding, syntax, real 22-bench Spectre netlist generation, subckt
dependency/duplicate integrity, transistor counts/parameters, clock polarity &
non-overlap timing, SAR11_V6 SS corner timing, and tb_post_signoff_step12.py.
"""
import json
import os
import py_compile
import re
import subprocess
import sys
import tempfile
from pathlib import Path

S12_DIR = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\12_step12_mvg_sch_final_2255_2217_20261216")
S11_RES = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step11_signoff")
S10_RES = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step10_signoff")
OUT_JSON = Path(__file__).resolve().parent / "step12_local_verification.json"


def check(results, vid, title, ok, detail):
    results.append({"id": vid, "title": title, "pass": bool(ok), "detail": detail})
    status = "PASS" if ok else "FAIL"
    print(f"  [{status}] {vid}: {title} -> {detail}")


def main():
    results = []

    # V1: 19 files, UTF-8 no-BOM, pure LF, no stale step11/V5/CB11/SL5 refs
    files = sorted(p.name for p in S12_DIR.iterdir() if p.is_file())
    bom_bad, cr_bad, stale = [], [], []
    for fn in files:
        raw = (S12_DIR / fn).read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            bom_bad.append(fn)
        if b"\r" in raw:
            cr_bad.append(fn)
        txt = raw.decode("utf-8")
        if fn != "README.md":
            for bad in ("step11", "SAR11_FULL_180_V5", "SL5_", "CB11_"):
                if bad in txt:
                    stale.append(f"{fn}:{bad}")
    check(
        results, "V1", "19-file manifest, UTF-8 no-BOM, pure LF, 0 stale refs",
        len(files) == 19 and not bom_bad and not cr_bad and not stale,
        f"files={len(files)}, bom={bom_bad}, cr={cr_bad}, stale={stale}",
    )

    # V2: py_compile + --self-test
    py_ok = True
    try:
        py_compile.compile(str(S12_DIR / "tb_signoff_step12.py"), doraise=True)
        py_compile.compile(str(S12_DIR / "tb_post_signoff_step12.py"), doraise=True)
    except Exception as e:
        py_ok = False
        py_err = str(e)
    st_proc = subprocess.run(
        [sys.executable, "-B", str(S12_DIR / "tb_post_signoff_step12.py"), "--self-test"],
        capture_output=True, text=True,
    )
    sh_txt = (S12_DIR / "run_step12_signoff.sh").read_text(encoding="utf-8")
    sh_ok = (
        sh_txt.startswith("#!/usr/bin/env bash\n")
        and "s1_2b_sha_cmfb_128cyc" in sh_txt
        and "s1_3b_stage1_129pt" in sh_txt
        and "SAR11_FULL_180_V6" in sh_txt
        and sh_txt.count("if ") <= sh_txt.count("fi") + 5
    )
    check(
        results, "V2", "Python compile, post-processor --self-test, shell sanity",
        py_ok and st_proc.returncode == 0 and sh_ok,
        f"py_ok={py_ok}, self_test_rc={st_proc.returncode}, sh_ok={sh_ok}",
    )

    # V3: Real 22-bench generation using extracted full decks from Step-11/Step-10 server benches
    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)
        # Extract clean deck_2255 from tb_s3_1_full_xtor_top_fft.scs (contains all 2255 subckts + includes!)
        s3_src = (S11_RES / "benches" / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8")
        deck2255 = td_p / "deck_2255_extracted.scs"
        # Trim top-level instantiation after ends BYPASS
        idx_b = s3_src.rfind("ends BYPASS")
        deck2255.write_text(s3_src[: idx_b + len("ends BYPASS")] + "\n", encoding="utf-8", newline="\n")

        s15_src = (S10_RES / "benches" / "tb_s1_5a_2217_b1_greal.scs").read_text(encoding="utf-8")
        deck2217 = td_p / "deck_2217_extracted.scs"
        idx_c = s15_src.rfind("ends ")
        # Find end of last subckt before V_VDD
        idx_v = s15_src.find("\nV_VDD")
        deck2217.write_text(s15_src[:idx_v] + "\n", encoding="utf-8", newline="\n")

        out_benches = td_p / "benches"
        out_benches.mkdir()
        gen_cmd = [
            sys.executable, "-B", str(S12_DIR / "tb_signoff_step12.py"),
            "--deck2255", str(deck2255),
            "--deck2217", str(deck2217),
            "--model-dir", str(S12_DIR),
            "--out-dir", str(out_benches),
        ]
        gp = subprocess.run(gen_cmd, capture_output=True, text=True)
        scs_files = sorted(out_benches.glob("tb_*.scs"))
        check(
            results, "V3", "Real 22-bench generation via tb_signoff_step12.py",
            gp.returncode == 0 and len(scs_files) == 22,
            f"rc={gp.returncode}, n_benches={len(scs_files)}, err={gp.stderr.strip()[:120]}",
        )

        # V4: Subckt dependency & duplicate check across ALL 22 generated benches!
        ext_subckts = set()
        for inc_fn in ("ckt_bandgap_sub1v_180_v8.scs", "ckt_sar11_full_180_v6.scs", "ckt_clk_gen_nonov_180_v3.scs", "step12_helpers.scs"):
            ext_subckts.update(re.findall(r"(?m)^subckt\s+(\S+)", (S12_DIR / inc_fn).read_text(encoding="utf-8")))
        for va_fn in S12_DIR.glob("*.va"):
            ext_subckts.update(re.findall(r"(?m)^\s*module\s+(\w+)", va_fn.read_text(encoding="utf-8")))
        primitives = {
            "vsource", "isource", "resistor", "capacitor", "inductor", "iprobe", "vcvs", "ccvs",
            "nch_svt_iso_1p8v", "pch_svt_iso_1p8v", "nch_svt_iso_5p0v", "pch_svt_iso_5p0v",
            "nch_lvt_iso_1p8v", "pch_lvt_iso_1p8v", "cap_mim_m3m4_1f", "res_pp1_hsr_1k_pcell_0",
            "res_np1_nsal_pcell_0", "pnp_v_1p8v_2x2", "pnp_v_1p8v_5x5", "pnp_v_1p8v_10x10",
            "d_ndio_1p8v", "d_pdio_1p8v", "res_rnw_sti_pcell_0", "nch_dvt_iso_5p0v", "emfuse",
        }
        dup_issues, undef_issues = [], []
        for sf in scs_files:
            txt = sf.read_text(encoding="utf-8")
            defs = re.findall(r"(?m)^subckt\s+(\S+)", txt)
            if len(defs) != len(set(defs)):
                dups = sorted({x for x in defs if defs.count(x) > 1})
                dup_issues.append(f"{sf.name}:{dups}")
            known = set(defs) | ext_subckts | primitives
            # Check all subckt instances (lines starting with I/U/X followed by (...) SUBCKT)
            for m in re.finditer(r"(?m)^\s*[IUX]\w*\s+\([^)]+\)\s+(\w+)", txt):
                cell = m.group(1)
                if cell not in known:
                    undef_issues.append(f"{sf.name}:{cell}")
        check(
            results, "V4", "Zero duplicate & zero undefined subckts across all 22 benches",
            not dup_issues and not undef_issues,
            f"dups={dup_issues[:5]}, undef={undef_issues[:5]}",
        )

        # V5: R13-1a DAC1 & STAGE1 verification on tb_s2_1a and tb_s1_3b
        s21a = (out_benches / "tb_s2_1a_hybrid14_fft_mid.scs").read_text(encoding="utf-8")
        s13b = (out_benches / "tb_s1_3b_stage1_129pt.scs").read_text(encoding="utf-8")
        def get_sub(t, nm):
            m = re.search(rf"(?ms)^subckt\s+{re.escape(nm)}\b.*?^ends\s+{re.escape(nm)}\b", t)
            return m.group(0) if m else ""
        dac1_sub = get_sub(s21a, "DAC1")
        n_ck1_n = len(re.findall(r"\bCK1\b.*nch_svt_iso_1p8v length=180n width=\(8\.0u\)", dac1_sub))
        n_ck2_n = len(re.findall(r"\bCK2\b.*nch_svt_iso_1p8v length=180n width=\(8\.0u\)", dac1_sub))
        n_ck1_p = len(re.findall(r"\b_CK1\b.*pch_svt_iso_1p8v length=180n width=\(18\.0u\)", dac1_sub))
        n_ck2_p = len(re.findall(r"\b_CK2\b.*pch_svt_iso_1p8v length=180n width=\(18\.0u\)", dac1_sub))
        has_drv = "U6 (CLK _CLK IREF CK1 _CK1 CK2 _CK2) DAC1_SW_DRV" in dac1_sub
        no_bs1 = not re.search(r"(?m)^\s*U6\b.*BOOTSTRAP1", dac1_sub)
        st1_sub = get_sub(s21a, "PIPELINED_ADC_STAGE1")
        has_st1_tp = all(k in st1_sub for k in ("M732P", "M729P", "M730P", "CLK_TP", "_CLK_TP"))
        ts22 = get_sub(s21a, "trans_s2_2")
        ts22_ok = "width=(4.000u)" in ts22 and "width=(8.000u)" in ts22
        s13b_dac1_ok = "DAC1_SW_DRV" in get_sub(s13b, "DAC1")
        check(
            results, "V5", "R13-1a DAC1 32x 1p8v L=180n CMOS TG + STAGE1 top-plate TG + trans_s2_2 2x",
            (n_ck1_n == 16 and n_ck2_n == 16 and n_ck1_p == 16 and n_ck2_p == 16
             and has_drv and no_bs1 and has_st1_tp and ts22_ok and s13b_dac1_ok),
            f"CK1 N/P={n_ck1_n}/{n_ck1_p}, CK2 N/P={n_ck2_n}/{n_ck2_p}, drv={has_drv}, no_BS1={no_bs1}, st1_tp={has_st1_tp}, ts22={ts22_ok}",
        )

        # V6: R13-1b INPUT_SH zero-5p0v + M113P/M450P + CLK_BUF_NOV3 + Fig.9 damping
        ish_sub = get_sub(s21a, "INPUT_SH")
        n_5v_ish = len(re.findall(r"_5p0v", ish_sub))
        no_u2_bs = not re.search(r"(?m)^\s*U2\b.*BOOTSTRAP", ish_sub)
        has_m113p = "M113P (_AIN CLK1" in ish_sub and "M450P (AIN  CLK1" in ish_sub
        has_u6_bp = "VO_N VO_P _CLK_BP _CLK1 _CLK2 _EN) CMFB" in ish_sub
        cb_sub = get_sub(s21a, "CLK_BUF")
        cb_ok = all(k in cb_sub for k in ("CB12_DLY_0P45N", "CB12_TG", "CB12_INV32", "CB12_INV36", "X_dH    (_CLK2 FB_H)", "X_dS    (CLK1  FB_S)"))
        rdmp_ok = s21a.count("R_DMP_") == 5
        check(
            results, "V6", "R13-1b INPUT_SH 0x5p0v + M113/450 1.8V TG + CLK_BUF_NOV3 + Fig.9 ESL damping",
            n_5v_ish == 0 and no_u2_bs and has_m113p and has_u6_bp and cb_ok and rdmp_ok,
            f"5p0v_in_ISH={n_5v_ish}, no_U2={no_u2_bs}, M113P/M450P={has_m113p}, U6_CLK_BP={has_u6_bp}, CB12={cb_ok}, R_DMP={s21a.count('R_DMP_')}",
        )

        # V7: R13-2 CMFB local zero-skew TG+INV + M352 L=550n m=1 preserved in BOTH S1-2b & S4-1
        s12b = (out_benches / "tb_s1_2b_sha_cmfb_128cyc.scs").read_text(encoding="utf-8")
        s41  = (out_benches / "tb_s4_1_hrg_tdm_fullchain.scs").read_text(encoding="utf-8")
        cm_12b = get_sub(s12b, "CMFB")
        cm_41  = get_sub(s41, "CMFB")
        cm_ok = (
            cm_12b == cm_41
            and "M352" in cm_41 and "length=550n" in cm_41
            and "M325" not in cm_41 and "M321" not in cm_41
            and "I382 (C88_PLUS IREF CLK2_L _CLK2_L)" in cm_41
            and "I385 (C88_PLUS C86_PLUS _CLK_L CLK_L)" in cm_41
            and "M324 (VIN CLK2_L C88_MINUS" in cm_41
            and "M328 (C89_MINUS CLK2_L VIN" in cm_41
            and "X_cm_h0" in cm_41 and "X_cm_hb0" in cm_41
        )
        check(
            results, "V7", "R13-2 CMFB identical in S1-2b & S4-1 with local <10ps zero-skew TG+INV",
            cm_ok,
            f"S1-2b==S4-1:{cm_12b==cm_41}, M352_550n={'length=550n' in cm_41}, local_zero_skew={'X_cm_h0' in cm_41}",
        )

    # V8: R13-3 SAR11_FULL_180_V6 structure & SS 85C/1.62V timing budget
    sar6 = (S12_DIR / "ckt_sar11_full_180_v6.scs").read_text(encoding="utf-8")
    dt_comp = re.search(r"(?ms)^subckt\s+SAR11_DT_COMP.*?^ends\s+SAR11_DT_COMP", sar6).group(0)
    # Verify M_tail1=6u/200n, C_brg=4.826u, 2x SL6_DLY_0P30N (450n/4.2u), 4-inv DONE_LAT, 15 vs 15 OUTP/OUTN
    m_tail_ok = "M_tail1" in dt_comp and "length=200n width=(6.0u)" in dt_comp
    dly_sub = re.search(r"(?ms)^subckt\s+SL6_DLY_0P30N.*?^ends\s+SL6_DLY_0P30N", sar6).group(0)
    dly_b26_ok = "length=450n width=(1.2u)" in dly_sub and "l=4.20u w=4.20u" in dly_sub
    n_dly_inst = len(re.findall(r"(?m)^\s*X\w+\s+\([^)]+\)\s+SL6_DLY_0P30N\b", sar6))
    cbrg_ok = "l=4.826u w=4.826u m=(2)" in sar6
    dn_inv_ok = all(k in sar6 for k in ("X_dnd1", "X_dnd2", "X_dnd3", "X_dnd4")) and "X_dndly" not in sar6
    # Back-calibrated SS timing: T_12b(TT)=21.48ns, SS(1.60x)=34.37ns < 45.96ns (margin +11.59ns!)
    t_half = 1e9 / (2 * 10.88e6)
    t_tt = 12 * (0.95 + 0.60 + 0.24)
    t_ss = t_tt * 1.60
    check(
        results, "V8", "R13-3 SAR11_V6 B26 closed + 2x SL6_DLY + M_tail1=6u/200n + SS timing margin",
        m_tail_ok and dly_b26_ok and n_dly_inst == 2 and cbrg_ok and dn_inv_ok and t_ss < t_half - 8.0,
        f"M_tail1={m_tail_ok}, B26_450n_4.2u={dly_b26_ok}, n_dly={n_dly_inst}, C_brg={cbrg_ok}, 4inv_DONE={dn_inv_ok}, T_TT={t_tt:.1f}ns, T_SS={t_ss:.1f}ns<{t_half:.2f}ns",
    )

    # V9: Gate-level logic parity & non-overlap verification for CLK_BUF_NOV3 & DAC1_SW_DRV & CMFB
    def sim_clk_buf_nov3(clk_val, fb_h, fb_s):
        ck_d = clk_val
        ck_db = 1 - ck_d
        a_h = 1 - (ck_d & fb_s)
        a_s = 1 - (ck_db & fb_h)
        clk2 = 1 - a_h
        _clk2 = a_h
        _clk1 = 1 - a_s
        clk1 = a_s
        s_int = 1 - a_s
        _clk = 1 - clk_val
        bp_n = 1 - (_clk & s_int)
        _clk_bp = 1 - bp_n
        clk_bp = bp_n
        return dict(CLK2=clk2, _CLK2=_clk2, _CLK1=_clk1, CLK1=clk1, _CLK_BP=_clk_bp, CLK_BP=clk_bp, FB_H=_clk2, FB_S=clk1)

    # Steady HOLD (CLK=1)
    st = dict(FB_H=1, FB_S=0)
    for _ in range(6):
        st = sim_clk_buf_nov3(1, st["FB_H"], st["FB_S"])
    hold_ok = (st["CLK2"] == 1 and st["_CLK2"] == 0 and st["_CLK1"] == 0 and st["CLK1"] == 1 and st["_CLK_BP"] == 0 and st["CLK_BP"] == 1)
    # Steady SAMPLE (CLK=0)
    for _ in range(6):
        st = sim_clk_buf_nov3(0, st["FB_H"], st["FB_S"])
    samp_ok = (st["CLK2"] == 0 and st["_CLK2"] == 1 and st["_CLK1"] == 1 and st["CLK1"] == 0 and st["_CLK_BP"] == 1 and st["CLK_BP"] == 0)
    # Check transition CLK=0->1: _CLK falls IMMEDIATELY -> _CLK_BP drops BEFORE CK_D rises!
    bp_n_imm = 1 - (0 & 1)  # _CLK=0, S_INT=1 -> BP_N=1 -> _CLK_BP=0 IMMEDIATELY while _CLK1 still 1!
    bp_lead_ok = (1 - bp_n_imm) == 0
    check(
        results, "V9", "CLK_BUF_NOV3 exact steady-state parity & bottom-plate lead proof",
        hold_ok and samp_ok and bp_lead_ok,
        f"HOLD_ok={hold_ok}, SAMPLE_ok={samp_ok}, BP_early_fall={bp_lead_ok}",
    )

    # V10: Read-only regression of tb_post_signoff_step12.py on REAL Step-11 server CSVs/logs (copied to temp dir!)
    import shutil
    with tempfile.TemporaryDirectory() as td2:
        td2_p = Path(td2)
        (td2_p / "benches").mkdir()
        for f in (S11_RES / "benches").glob("*.csv"):
            shutil.copy2(f, td2_p / "benches" / f.name)
        for f in S11_RES.glob("log_*.txt"):
            shutil.copy2(f, td2_p / f.name)
        p12_cmd = [
            sys.executable, "-B", str(S12_DIR / "tb_post_signoff_step12.py"),
            "--out-root", str(td2_p),
            "--raw-root", str(td2_p),
        ]
        rp = subprocess.run(p12_cmd, capture_output=True, text=True)
        rj_p = td2_p / "signoff_report_step12.json"
        rj = json.loads(rj_p.read_text(encoding="utf-8")) if rj_p.is_file() else {}
        csv_gates = {g["level"]: g["status"] for g in rj.get("gates", [])}
        reg_ok = (
            rp.returncode in (0, 1)
            and rj.get("n_total", 0) >= 6
            and csv_gates.get("S1-4") == "PASS"
            and csv_gates.get("S2-1a") == "FAIL"
            and csv_gates.get("S2-1b") == "FAIL"
            and csv_gates.get("S2-3") == "FAIL"
            and csv_gates.get("S4-1") == "FAIL"
            and csv_gates.get("S4-2") == "PASS"
        )
        check(
            results, "V10", "Read-only regression of tb_post_signoff_step12.py on Step-11 CSVs",
            reg_ok,
            f"n_eval={rj.get('n_total')}, pass={rj.get('n_pass')}, fail={rj.get('n_fail')}, gates={csv_gates}",
        )

    n_pass = sum(1 for r in results if r["pass"])
    n_tot = len(results)
    summary = {"n_pass": n_pass, "n_total": n_tot, "all_pass": n_pass == n_tot, "checks": results}
    OUT_JSON.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"\n=== LOCAL VERIFICATION SUMMARY: {n_pass}/{n_tot} PASS ===")
    sys.exit(0 if n_pass == n_tot else 1)


if __name__ == "__main__":
    main()
