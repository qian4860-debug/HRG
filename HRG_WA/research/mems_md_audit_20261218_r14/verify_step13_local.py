#!/usr/bin/env python3
"""Local Verification Suite for Step-13 Final 34/34 MVG-Sch Package (V1-V12)."""
import json
import os
import py_compile
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

S13_DIR = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\13_step13_mvg_sch_final_2255_2217_20261218")
MEMS_2255 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb")
S12_RES = MEMS_2255 / "results" / "step12_signoff"
S11_RES = MEMS_2255 / "results" / "step11_signoff"
S10_RES = MEMS_2255 / "results" / "step10_signoff"
OUT_JSON = Path(__file__).resolve().parent / "step13_local_verification.json"

EXPECTED_19 = sorted([
    "README.md",
    "ckt_bandgap_sub1v_180_v8.scs",
    "ckt_clk_gen_nonov_180_v3.scs",
    "ckt_sar11_full_180_v6.scs",
    "run_step13_signoff.sh",
    "step13_cdsenv.sh",
    "step13_env.sh",
    "step13_helpers.scs",
    "tb_export_netlists_step13.il",
    "tb_fix_2217_k2b_res_dlib.il",
    "tb_fix_2255_step13_oa.il",
    "tb_post_signoff_step13.py",
    "tb_signoff_step13.py",
    "va_adc_capture_v3.va",
    "va_clk_stim_v4.va",
    "va_cmfb_ideal_v4.va",
    "va_hrg_piezo_afe_src_v3.va",
    "va_sar11_backend_v3.va",
    "va_xtor_bus_capture_v2.va",
])


def check(results, vid, title, ok, detail):
    results.append({"id": vid, "title": title, "pass": bool(ok), "detail": detail})
    print(f"  [{'PASS' if ok else 'FAIL'}] {vid}: {title} -> {detail}")


def get_subckt(txt: str, name: str) -> str:
    m = re.search(rf"(?ms)^subckt\s+{re.escape(name)}\b.*?^ends\s+{re.escape(name)}\b", txt)
    return m.group(0) if m else ""


def check_skill_parens(txt: str):
    depth = 0
    min_d = 0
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
            if in_str:
                continue
            if ch == ";":
                break
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                min_d = min(min_d, depth)
    return depth == 0 and min_d == 0 and not in_str, (depth, min_d, in_str)


def main():
    results = []

    # V1: 19-file manifest, UTF-8 no-BOM, pure LF, no __pycache__, no stale refs
    entries = sorted(p.name for p in S13_DIR.iterdir())
    files = sorted(p.name for p in S13_DIR.iterdir() if p.is_file())
    dirs = [p.name for p in S13_DIR.iterdir() if p.is_dir()]
    bom_bad, cr_bad, stale = [], [], []
    for fn in files:
        raw = (S13_DIR / fn).read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            bom_bad.append(fn)
        if b"\r" in raw:
            cr_bad.append(fn)
        txt = raw.decode("utf-8")
        if fn != "README.md":
            for bad in ("step12", "STEP12", "SAR11_FULL_180_V5", "SL5_", "CB11_", "ST12_"):
                if bad in txt:
                    stale.append(f"{fn}:{bad}")
            if not fn.startswith(("ckt_", "va_")) and "Step-12" in txt:
                stale.append(f"{fn}:Step-12")
            if fn.endswith(".py") and "DAC1_SW_DRV" in txt:
                stale.append(f"{fn}:DAC1_SW_DRV")
    check(
        results, "V1", "19-file manifest, UTF-8 no-BOM, pure LF, 0 dirs, 0 stale refs",
        files == EXPECTED_19 and not dirs and not bom_bad and not cr_bad and not stale,
        f"n={len(files)}, dirs={dirs}, bom={bom_bad}, cr={cr_bad}, stale={stale[:8]}",
    )

    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)

        # V2: py_compile (into temp cfile -> no __pycache__!) + --self-test
        py_ok, py_err = True, ""
        try:
            py_compile.compile(str(S13_DIR / "tb_signoff_step13.py"), cfile=str(td_p / "ts.pyc"), doraise=True)
            py_compile.compile(str(S13_DIR / "tb_post_signoff_step13.py"), cfile=str(td_p / "tp.pyc"), doraise=True)
        except Exception as e:
            py_ok, py_err = False, str(e)
        st = subprocess.run([sys.executable, "-B", str(S13_DIR / "tb_post_signoff_step13.py"), "--self-test"], capture_output=True, text=True)
        check(
            results, "V2", "py_compile + pure-stdlib --self-test (incl. R14-2 24/27.47)",
            py_ok and st.returncode == 0 and "SELF-TEST PASS" in st.stdout,
            f"compile={py_ok} {py_err} | rc={st.returncode} | {st.stdout.strip() or st.stderr.strip()}",
        )

        # V3: SKILL paren balance + bash -n (or structural check)
        il_bad = []
        for fn in ("tb_export_netlists_step13.il", "tb_fix_2217_k2b_res_dlib.il", "tb_fix_2255_step13_oa.il"):
            ok_p, info = check_skill_parens((S13_DIR / fn).read_text(encoding="utf-8"))
            if not ok_p:
                il_bad.append(f"{fn}:{info}")
        bash_bin = shutil.which("bash")
        if not bash_bin or "system32" in bash_bin.lower():
            for cand in (r"C:\Program Files\Git\bin\bash.exe", r"C:\Program Files\Git\usr\bin\bash.exe"):
                if os.path.isfile(cand):
                    bash_bin = cand
                    break
        bash_ok, bash_info = True, "structural"
        if bash_bin and "system32" not in bash_bin.lower():
            for fn in ("run_step13_signoff.sh", "step13_env.sh", "step13_cdsenv.sh"):
                bp = subprocess.run([bash_bin, "-n", str(S13_DIR / fn)], capture_output=True, text=True)
                if bp.returncode != 0:
                    bash_ok = False
                    bash_info = f"{fn}: {bp.stderr.strip()}"
            bash_info = f"bash -n OK ({bash_bin})" if bash_ok else bash_info
        else:
            # Structural check for if/fi, for/done, while/done, case/esac
            sh_txt = (S13_DIR / "run_step13_signoff.sh").read_text(encoding="utf-8")
            n_if = len(re.findall(r"(?m)^\s*(?:if|elif\b.*$)", sh_txt))
            n_if_only = len(re.findall(r"\bif\s+\[|\bif\s+has_stage|\bif\s+!", sh_txt))
            n_fi = len(re.findall(r"\bfi\b", sh_txt))
            n_do = len(re.findall(r"\bdo\b", sh_txt))
            n_done = len(re.findall(r"\bdone\b", sh_txt))
            bash_ok = (n_do == n_done) and (n_fi >= n_if_only)
            bash_info = f"structural do/done={n_do}/{n_done}, if/fi={n_if_only}/{n_fi}"
        check(
            results, "V3", "SKILL 3x .il paren depth=0 + shell syntax",
            not il_bad and bash_ok,
            f"il_bad={il_bad} | {bash_info}",
        )

        # V4: Real 22-bench + 13-probe = 35-bench generation on extracted Step-11 (5p0v M113/M450 intact) + 2217 deck
        s3_src = (S11_RES / "benches" / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8")
        idx_b = s3_src.index("ends BYPASS")
        deck2255 = td_p / "deck_2255.scs"
        # Strip ahdl_include / ckt_* lines from extracted header so generator adds Step-13 ones cleanly
        hdr_lines = [
            ln for ln in s3_src[: idx_b + len("ends BYPASS")].splitlines()
            if not ln.startswith("ahdl_include ") and "ckt_" not in ln
        ]
        deck2255.write_text("\n".join(hdr_lines) + "\n", encoding="utf-8", newline="\n")

        s15_cand = S12_RES / "benches" / "tb_s1_5a_2217_b1_greal.scs"
        if not s15_cand.is_file():
            s15_cand = S10_RES / "benches" / "tb_s1_5a_2217_b1_greal.scs"
        deck2217 = td_p / "deck_2217.scs"
        s15_src = s15_cand.read_text(encoding="utf-8")
        # Slice strictly up to end of the last subckt definition (before top-level sources/analyses)
        ends_matches = list(re.finditer(r"(?m)^ends\s+\S+.*$", s15_src))
        assert ends_matches, f"No subckt ends in {s15_cand}"
        d2217_txt = s15_src[: ends_matches[-1].end()] + "\n"
        deck2217.write_text(d2217_txt, encoding="utf-8", newline="\n")

        out_b = td_p / "benches"
        gp = subprocess.run([
            sys.executable, "-B", str(S13_DIR / "tb_signoff_step13.py"),
            "--deck2255", str(deck2255),
            "--deck2217", str(deck2217),
            "--model-dir", str(S13_DIR),
            "--out-dir", str(out_b),
            "--gen-probes",
        ], capture_output=True, text=True)
        main_scs = sorted(p.name for p in out_b.glob("tb_*.scs")) if out_b.is_dir() else []
        probe_scs = sorted(p.name for p in (out_b / "probes").glob("tb_probe_*.scs")) if (out_b / "probes").is_dir() else []
        check(
            results, "V4", "Real 22 main benches + 13 probe benches generation",
            gp.returncode == 0 and len(main_scs) == 22 and len(probe_scs) == 13,
            f"rc={gp.returncode}, main={len(main_scs)}, probes={len(probe_scs)}, err={gp.stderr.strip()[:160]}",
        )

        # Preload known subckts/modules from package .scs and .va
        pkg_defs = set()
        for p in S13_DIR.glob("*.scs"):
            pkg_defs.update(re.findall(r"(?m)^subckt\s+(\S+)", p.read_text(encoding="utf-8")))
        for p in S13_DIR.glob("*.va"):
            pkg_defs.update(re.findall(r"(?m)^module\s+([A-Za-z_]\w*)", p.read_text(encoding="utf-8")))
        # Builtin Spectre primitives / PDK models
        prims = {
            "resistor", "capacitor", "inductor", "vsource", "isource", "vcvs", "iprobe",
            "nch_svt_iso_1p8v", "pch_svt_iso_1p8v", "nch_svt_iso_5p0v", "pch_svt_iso_5p0v",
            "cap_mim_m3m4_1f", "res_pp1_hsr_1k", "res_pp1_hsr_1k_pcell_0", "diode",
            "nch_lvt_iso_1p8v", "pch_lvt_iso_1p8v", "nch_hvt_iso_1p8v", "pch_hvt_iso_1p8v",
            "res_rnpoly", "res_rppoly", "rppolywo", "rnpolywo", "balun", "xfmr", "port",
        }

        # V5: Zero duplicate subckts & balanced subckt/ends & 0 unresolved X* instances across all 35 benches
        dup_bad, bal_bad, xref_bad = [], [], []
        all_scs = list(out_b.glob("tb_*.scs")) + list((out_b / "probes").glob("tb_probe_*.scs"))
        for scs in all_scs:
            t = scs.read_text(encoding="utf-8")
            defs = re.findall(r"(?m)^subckt\s+(\S+)", t)
            ends = re.findall(r"(?m)^ends\s+(\S+)", t)
            if len(defs) != len(set(defs)):
                seen = set()
                dups = [d for d in defs if d in seen or seen.add(d)]
                dup_bad.append(f"{scs.name}:{dups}")
            if defs != ends:
                bal_bad.append(f"{scs.name}:{len(defs)}/{len(ends)}")
            known = set(defs) | pkg_defs | prims
            for ln in t.splitlines():
                s = ln.strip()
                if s.startswith("X") and ")" in s:
                    after = s.split(")", 1)[1].strip().split()
                    if after and after[0] not in known:
                        xref_bad.append(f"{scs.name}:{s.split()[0]}->{after[0]}")
        check(
            results, "V5", "0 duplicate subckts, balanced subckt/ends, 0 unresolved X* (35 benches)",
            not dup_bad and not bal_bad and not xref_bad and len(all_scs) == 35,
            f"checked={len(all_scs)}, dup={dup_bad[:4]}, bal={bal_bad[:4]}, xref={xref_bad[:6]}",
        )

        # V6: R14-1 permanent revert of R13-1a
        s21a = (out_b / "tb_s2_1a_hybrid14_fft_mid.scs").read_text(encoding="utf-8")
        s21b = (out_b / "tb_s2_1b_hybrid14_fft_nyq.scs").read_text(encoding="utf-8")
        s13b = (out_b / "tb_s1_3b_stage1_129pt.scs").read_text(encoding="utf-8")
        s31 = (out_b / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8")
        st1 = get_subckt(s21a, "PIPELINED_ADC_STAGE1")
        dac1 = get_subckt(s21a, "DAC1")
        r14_1_ok = (
            "BOOTSTRAP1" in dac1
            and "DAC1_SW_DRV" not in s21a
            and "M732 (VCM CLK V_P" in st1
            and "M729 (VCM CLK V_N" in st1
            and "M730 (V_P CLK V_N" in st1
            and "M732P" not in s21a and "CLK_TP" not in s21a
            and "DAC1_SW_DRV" not in s13b and "M732P" not in s31
        )
        check(
            results, "V6", "R14-1 permanent revert of R13-1a (BOOTSTRAP1 & NMOS M732 intact)",
            r14_1_ok,
            f"BS1_in_DAC1={'BOOTSTRAP1' in dac1}, M732_CLK={'M732 (VCM CLK V_P' in st1}, no_M732P={'M732P' not in s21a}",
        )

        # V7: Locked R13-1b + R13-2 + R13-3 + BANBA_V8 + Fig.9
        ish = get_subckt(s21a, "INPUT_SH")
        cmfb = get_subckt(s21a, "CMFB")
        v7_ok = (
            "nch_svt_iso_1p8v length=180n width=(10.0u) multi=1 m=20" in ish
            and "M113P (_AIN CLK1  C13_MINUS VDD2! GND1!) pch_svt_iso_1p8v length=180n width=(20.0u) multi=1 m=24" in ish
            and "M169P" in ish and "M422P" in ish
            and "U2 (" not in ish
            and "_CLK_BP _CLK1 _CLK2 _EN) CMFB" in ish
            and "CM12_TG" in s21a and "CB12_DLY_0P45N" in s21a
            and "BANBA_SUB1V_REF_180_V8" in s21a and "L_F9_RD1" in s21a
            and "SAR11_FULL_180_V6" in s31
            and "SAR11_FULL_180_V5" not in s31
        )
        check(
            results, "V7", "Locked R13-1b/R13-2/R13-3/BANBA_V8+Fig.9",
            v7_ok,
            f"M113_m20={'m=20' in ish}, CMFB_BP={'_CLK_BP _CLK1 _CLK2 _EN) CMFB' in ish}, SAR11_V6={'SAR11_FULL_180_V6' in s31}",
        )

        # V8: R14-3 V_CLK_PRE 1.500 ns lead + X_CAP_PRE + X_CAP + reltol=1e-4 + X_CAP_SH
        s41 = (out_b / "tb_s4_1_hrg_tdm_fullchain.scs").read_text(encoding="utf-8")
        p7 = (out_b / "probes" / "tb_probe_p7_dly_0p70.scs").read_text(encoding="utf-8")
        def check_pre_lead(txt, td12):
            m = re.search(r"V_CLK_PRE.*?width=([0-9.eE+-]+)\s+period=([0-9.eE+-]+)", txt)
            if not m:
                return False, None
            w = float(m.group(1)); per = float(m.group(2))
            t_pre_fall_50 = 0.60e-9 + 80e-12 + w + 40e-12
            t_clk_fall_50 = 0.5 * per - td12 + 40e-12
            lead_ns = (t_clk_fall_50 - t_pre_fall_50) * 1e9
            return abs(lead_ns - 1.500) < 1e-3, round(lead_ns, 6)
        ok_l0, l0 = check_pre_lead(s41, 0.50e-9)
        ok_l7, l7 = check_pre_lead(p7, 0.75e-9)
        v8_ok = (
            ok_l0 and ok_l7
            and "X_CAP_PRE (CLK_PRE" in s41
            and "X_CAP (CLK AIN" in s41
            and "reltol=1e-4 vabstol=1e-7" in s41
            and "X_CAP_SH (CLK_PRE" in s21a and "va_adc_capture_v3.va" in s21a
            and "X_CAP_SH (CLK_PRE" in s21b and "va_adc_capture_v3.va" in s21b
            and "X_CAP_SH" not in (out_b / "tb_s5_2_trannoise_fft.scs").read_text(encoding="utf-8")
        )
        check(
            results, "V8", "R14-3/R14-4 V_CLK_PRE 1.500ns lead, X_CAP_PRE+X_CAP, S4 reltol=1e-4, X_CAP_SH",
            v8_ok,
            f"lead_0p50={l0}ns, lead_0p75={l7}ns, S4_rtol={'reltol=1e-4 vabstol=1e-7' in s41}",
        )

        # V9: All 13 probe deltas + ideal_ref blocked without --allow-diag-mode
        pr = lambda tag: (out_b / "probes" / f"tb_probe_{tag}.scs").read_text(encoding="utf-8")
        p1, p2, p3, p4, p5, p6, p8, p9, p10 = [pr(x) for x in (
            "p1_tg_half", "p2_tg_sym", "p3_m117_2x", "p4_sha_2x", "p5_st1_2x",
            "p6_bs_5p0v", "p8_dly_0p25", "p9_tight_tol", "p10_ideal_ref"
        )]
        v9_checks = {
            "p1": "m=10" in get_subckt(p1, "INPUT_SH") and "M113P" in p1 and "m=12" in get_subckt(p1, "INPUT_SH"),
            "p2": "width=(10.0u) multi=1 m=10" in get_subckt(p2, "INPUT_SH") and "M113P" in p2 and "M113P (_AIN CLK1  C13_MINUS VDD2! GND1!) pch_svt_iso_1p8v length=180n width=(10.0u) multi=1 m=10" in p2,
            "p3": "M117 (VO_P CLK2 C13_MINUS GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(10.1u) multi=1 m=28" in p3,
            "p4": "iref_sha=24.000u" in p4 and "iref_st1=15.000u" in p4,
            "p5": "iref_sha=12.000u" in p5 and "iref_st1=30.000u" in p5,
            "p6": "nch_svt_iso_5p0v" in get_subckt(p6, "INPUT_SH") and "U2 (" in get_subckt(p6, "INPUT_SH") and "M113P" not in get_subckt(p6, "INPUT_SH") and "C3_MINUS C3_MINUS" in get_subckt(p6, "BOOTSTRAP"),
            "p7": "l=5.60u w=5.60u" in p7 and "t_dead_12=7.50e-10" in p7,
            "p8": "l=2.80u w=2.80u" in p8,
            "p9": "reltol=1e-4 vabstol=1e-7" in p9,
            "p10": "V_ID_VCM" in p10 and "X_REF (" not in p10 and "L_F9_RD1" not in p10,
            "p11": "X_CAP_PRE" in pr("p11_s4_base") and "M113P" in get_subckt(pr("p11_s4_base"), "INPUT_SH"),
            "p12": "X_CAP_PRE" in pr("p12_s4_bs") and "M113P" not in get_subckt(pr("p12_s4_bs"), "INPUT_SH") and "U2 (" in get_subckt(pr("p12_s4_bs"), "INPUT_SH"),
        }
        blk = subprocess.run([
            sys.executable, "-B", str(S13_DIR / "tb_signoff_step13.py"),
            "--deck2255", str(deck2255), "--model-dir", str(S13_DIR),
            "--out-dir", str(td_p / "blk"), "--r14-mode", "ideal_ref",
        ], capture_output=True, text=True)
        v9_checks["ideal_blocked"] = blk.returncode != 0
        check(
            results, "V9", "All 13 probe deltas verified + ideal_ref blocked on main signoff",
            all(v9_checks.values()),
            f"failed={[k for k, v in v9_checks.items() if not v]}",
        )

        # V10: Read-only regression on real Step-12 S12_no1a CSVs -> S2-3 MUST become 0.945 LSB14 PASS!
        reg_out = td_p / "reg_s12"
        reg_b = reg_out / "benches"
        reg_b.mkdir(parents=True)
        for fn in ("s2_1a_hybrid14_fft_mid.csv", "s2_1b_hybrid14_fft_nyq.csv", "s2_3_hybrid14_inl_dnl.csv", "s4_1_hrg_tdm_fullchain.csv", "s4_1_hrg_tdm_codes.csv"):
            shutil.copyfile(S12_RES / "benches" / fn, reg_b / fn)
        ep = subprocess.run([
            sys.executable, "-B", str(S13_DIR / "tb_post_signoff_step13.py"),
            "--out-root", str(reg_out), "--raw-root", str(td_p / "empty_raw"),
        ], capture_output=True, text=True)
        rep = json.loads((reg_out / "signoff_report_step13.json").read_text(encoding="utf-8"))
        gmap = {g["level"]: g for g in rep["gates"]}
        s23_raw = rep["details"]["S2-3"]["raw"]
        s23_cont = rep["details"]["S2-3"]["cont_on_active"]
        v10_ok = (
            ep.returncode == 0
            and gmap["S2-1a"]["status"] == "PASS"
            and gmap["S2-1b"]["status"] == "FAIL"
            and gmap["S2-3"]["status"] == "PASS"
            and abs(s23_raw["inl_max_lsb"] - 0.945) < 0.01
            and s23_raw["trimmed_head"] == 2 and s23_raw["trimmed_tail"] == 5
            and abs(s23_cont["inl_max_lsb"] - 0.726) < 0.01
        )
        check(
            results, "V10", "Real S12_no1a CSV regression -> S2-3 0.945 LSB14 PASS (trim=(2,5))",
            v10_ok,
            f"S2-1a={gmap['S2-1a']['status']}, S2-1b={gmap['S2-1b']['status']}, S2-3={gmap['S2-3']['status']} ({gmap['S2-3']['detail'][:75]}), cont={s23_cont['inl_max_lsb']}",
        )

        # V11: End-to-end --eval-probes test (ensure p10_ideal_ref=12.4b is NOT picked as winner!)
        pr_out = td_p / "pr_eval"
        pr_dir = pr_out / "benches" / "probes"
        pr_dir.mkdir(parents=True)
        shutil.copyfile(S12_RES / "benches" / "s2_1b_hybrid14_fft_nyq.csv", pr_dir / "probe_p0_base.csv")
        shutil.copyfile(MEMS_2255 / "results" / "vK_s2_1b.csv", pr_dir / "probe_p1_tg_half.csv")
        shutil.copyfile(S12_RES / "benches" / "s2_1a_hybrid14_fft_mid.csv", pr_dir / "probe_p10_ideal_ref.csv")
        shutil.copyfile(S12_RES / "as_delivered" / "s4_1_hrg_tdm_fullchain.csv", pr_dir / "probe_p11_s4_base_pre.csv")
        shutil.copyfile(S12_RES / "benches" / "s4_1_hrg_tdm_fullchain.csv", pr_dir / "probe_p11_s4_base_fullchain.csv")
        pp = subprocess.run([
            sys.executable, "-B", str(S13_DIR / "tb_post_signoff_step13.py"),
            "--out-root", str(pr_out), "--eval-probes",
        ], capture_output=True, text=True)
        prep = json.loads((pr_out / "probe_report_step13.json").read_text(encoding="utf-8"))
        wenv = (pr_out / "probe_winner.env").read_text(encoding="utf-8")
        v11_ok = (
            pp.returncode == 0
            and prep["winner"]["probe"] == "p0_base"
            and prep["winner"]["mode"] == "base"
            and "WINNER_MODE=base" in wenv
            and "WINNER_PASS=0" in wenv
            and abs(prep["s4_probes"][0]["sh_vcm_pre_V"] - 0.896) < 0.001
            and abs(prep["s4_probes"][0]["sh_vcm_clk_V"] - 0.8266) < 0.001
        )
        check(
            results, "V11", "--eval-probes ranks correctly & rejects DIAG_ONLY p10_ideal_ref",
            v11_ok,
            f"winner={prep['winner']['probe'] if prep['winner'] else None}, s4_pre={prep['s4_probes'][0].get('sh_vcm_pre_V')}, s4_clk={prep['s4_probes'][0].get('sh_vcm_clk_V')}",
        )

        # V12: Combo mode tg_half_sha_2x propagation across S1-2a/S2/S3/S5-1 + safe defaults in run_step13_signoff.sh
        cb_out = td_p / "combo"
        cp = subprocess.run([
            sys.executable, "-B", str(S13_DIR / "tb_signoff_step13.py"),
            "--deck2255", str(deck2255), "--deck2217", str(deck2217),
            "--model-dir", str(S13_DIR), "--out-dir", str(cb_out),
            "--r14-mode", "tg_half_sha_2x",
        ], capture_output=True, text=True)
        sh_txt = (S13_DIR / "run_step13_signoff.sh").read_text(encoding="utf-8")
        v12_ok = (
            cp.returncode == 0
            and "iref_sha=24.000u" in (cb_out / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8")
            and "dc=24.000u" in (cb_out / "tb_s5_1_pvt_ff_m40_1p98.scs").read_text(encoding="utf-8")
            and "m=10" in get_subckt((cb_out / "tb_s5_1_pvt_ff_m40_1p98.scs").read_text(encoding="utf-8"), "INPUT_SH")
            and 'DRY_RUN="${DRY_RUN:-1}"' in sh_txt
            and 'APPLY_OA="${APPLY_OA:-0}"' in sh_txt
            and 'EXPORT_NL="${EXPORT_NL:-0}"' in sh_txt
            and 'RAW_ROOT="${RAW_ROOT:-/tmp/gate_s13}"' in sh_txt
        )
        check(
            results, "V12", "Combo mode tg_half_sha_2x propagates to S1/S2/S3/S5 + zero-OA shell defaults",
            v12_ok,
            f"rc={cp.returncode}",
        )

    n_pass = sum(1 for r in results if r["pass"])
    n_tot = len(results)
    summary = {"n_pass": n_pass, "n_fail": n_tot - n_pass, "n_total": n_tot, "checks": results}
    OUT_JSON.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"\nSTEP-13 LOCAL VERIFICATION: {n_pass}/{n_tot} PASS -> {OUT_JSON}")
    return 0 if n_pass == n_tot else 1


if __name__ == "__main__":
    sys.exit(main())
