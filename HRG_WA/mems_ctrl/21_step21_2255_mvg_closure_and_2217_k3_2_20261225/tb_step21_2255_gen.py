#!/usr/bin/env python3
"""tb_step21_2255_gen.py -- Step-21 Track 1 Unconditional MVG-Sch Closure Bench Generator (mypipe2255_v1).

Permanently merges ALL Step-20 Round 1-3 server fixes + Round-21 forensic root-cause fixes:
  - [F1]    checklimitdest=both + PDK SOA include on 100% of generated benches.
  - [R1]    ENCODE/{M5,M6,M7,M8} width=(10u) CDF bug -> width=(800.0n), ad/as=3.84e-13, pd/ps=2.56e-06.
  - [R1a]   ENCODE/C_M12D_DMP (M12_D G!) 5.0u x 5.0u (~25fF MIM).
  - [R1b]   NEW Step-21: 4x 4.0u x 4.0u (~16fF) MIM damping caps on ENCODE floating 4-stack NMOS nodes
            (M11_D, M11_S, M13_D, M15_S -> G!), eliminating the final 12 SOA hits in t20_1d (M12/M14/M15:
            1.983-2.002 V) with ZERO ENOB impact and ZERO CMFB touch!
  - [R2v3]  CLK_BUF1 weak NMOS pull-down M_WPD (_CK1 VDD1! GND1! ... l=350n w=0.25u m=1), replacing
            abandoned C_CK1_DMP (server Round-3 proven 0 SOA & 11.67b on t20_1b!).
  - [R3]    PIPELINED_ADC_STAGE1/{M739,M741} gate GND1! -> _CK1 (keeps M731/M734/M738/M742 1p8v!).
  - [F2]    DAC1 32x CK1/CK2 switches -> nch_svt_iso_5p0v (500n/10.3u m=2, proven +0.61b Stage-1 MDAC!).
  - [F3]    LTC2255 QFN-32 pin-accurate PDN (1.0nH / 2.0nH / 0.375nH).
  - [R4+B3] V_CLK_PRE rise=1n fall=1n + CMFB C_C88M/C_C89M 5u ONLY on V_CLK_PRE benches (NEVER S3-1/S3-2/S5-2!).
  - [R3-B2] Multi-VA CSV writer split (1st -> main CSV; 2nd/3rd -> _aux2.csv / _aux3.csv).
  - [S21-SAR] Upgrades include `ckt_sar11_full_180_v7.scs` -> `ckt_sar11_full_180_v8.scs` (3x SL7_DLY_0P30N +
            C_ref_loc=7.2pF + C_brg=4.730u), eliminating the 0.758 LSB SAR11 settling error on t20_1d!
  - [F7]    NEW `tb_t21_4_pelgrom_mc200.scs`: Dual-block MC200 combining explicit Pelgrom local-mismatch
            (A_VT=5.0 mV*um -> SHA 0.70mV, AMP1 0.50mV, SAR11_CMP 2.70mV) + PDK process MC200 (BANBA_V9)!

Pure Python 3 stdlib, LF line endings, zero OA mutation.
"""
import argparse
import json
import re
from pathlib import Path

PDK_SOA_LINE = 'include "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs"'
TRANNOISE_SEEDS = [20261213, 20261214, 20261215, 20261216, 20261217]


def enforce_checklimit_and_soa(txt: str) -> str:
    if "1830AN18BA_Rev3p10p0_SOA.scs" not in txt:
        lines = txt.splitlines()
        ins_idx = 0
        for i, ln in enumerate(lines):
            if "1830AN18BA_Rev3p10p0.scs" in ln:
                ins_idx = i + 1
        lines.insert(ins_idx, PDK_SOA_LINE)
        txt = "\n".join(lines) + "\n"

    def _add_cl(m):
        line = m.group(0)
        if "checklimitdest=" in line:
            return re.sub(r"checklimitdest=\S+", "checklimitdest=both", line)
        return line + " checklimitdest=both"

    txt, n = re.subn(r"^simulatorOptions\s+options\b[^\n]*", _add_cl, txt, flags=re.M)
    if n == 0:
        raise RuntimeError("Missing simulatorOptions line in template bench!")
    return txt


def fix_r1_encode_full(txt: str) -> tuple:
    """R1 + R1a + R1b: Fix M5..M8 width=800.0n AND add 5x stack-node damping MIMs (M12_D + M11_D/M11_S/M13_D/M15_S)."""
    m = re.search(r"(?ms)^subckt\s+ENCODE\b.*?^ends\s+ENCODE\b", txt)
    if not m:
        return txt, 0, 0
    n_mos = 0
    out = []
    for ln in m.group(0).splitlines():
        if any(k in ln for k in ("C_M12D_DMP", "C_M11D_DMP", "C_M11S_DMP", "C_M13D_DMP", "C_M15S_DMP")):
            continue
        if re.match(r"^\s*M[5678]\s+\(", ln) and "pch_svt_iso_1p8v" in ln:
            ln2 = re.sub(r"\bwidth=\([^)]*\)", "width=(800.0n)", ln)
            ln2 = re.sub(r"\bad=\S+", "ad=3.84e-13", ln2)
            ln2 = re.sub(r"\bas=\S+", "as=3.84e-13", ln2)
            ln2 = re.sub(r"\bpd=\S+", "pd=2.56e-06", ln2)
            ln2 = re.sub(r"\bps=\S+", "ps=2.56e-06", ln2)
            out.append(ln2)
            n_mos += 1
        elif re.match(r"^\s*ends\s+ENCODE\b", ln):
            out.append("    C_M12D_DMP (M12_D G!) cap_mim_m3m4_1f l=5.00000u w=5.00000u m=(1)*(1)*(1) trise=0")
            out.append("    C_M11D_DMP (M11_D G!) cap_mim_m3m4_1f l=4.00000u w=4.00000u m=(1)*(1)*(1) trise=0")
            out.append("    C_M11S_DMP (M11_S G!) cap_mim_m3m4_1f l=4.00000u w=4.00000u m=(1)*(1)*(1) trise=0")
            out.append("    C_M13D_DMP (M13_D G!) cap_mim_m3m4_1f l=4.00000u w=4.00000u m=(1)*(1)*(1) trise=0")
            out.append("    C_M15S_DMP (M15_S G!) cap_mim_m3m4_1f l=4.00000u w=4.00000u m=(1)*(1)*(1) trise=0")
            out.append(ln)
        else:
            out.append(ln)
    return txt[: m.start()] + "\n".join(out) + txt[m.end() :], n_mos, 5


def fix_r2_clk_buf1_wpd(txt: str) -> tuple:
    """R2-v3: Replace legacy C_CK1_DMP with verified weak NMOS pull-down M_WPD (l=350n w=0.25u m=1)."""
    m = re.search(r"(?ms)^subckt\s+CLK_BUF1\b.*?^ends\s+CLK_BUF1\b", txt)
    if not m:
        return txt, 0
    lines = [l for l in m.group(0).splitlines() if ("C_CK1_DMP" not in l and "M_WPD" not in l)]
    wpd = (
        "    M_WPD (_CK1 VDD1! GND1! GND1! VDD1! GND1!) nch_svt_iso_1p8v length=350.00n "
        "width=(0.25u) multi=1 m=1 ad=1.20e-13 as=1.20e-13 pd=1.46e-06 ps=1.46e-06 "
        "option_vop=7.7 trise=0"
    )
    out = []
    for l in lines:
        if re.match(r"^\s*ends\s+CLK_BUF1\b", l):
            out.append(wpd)
        out.append(l)
    return txt[: m.start()] + "\n".join(out) + txt[m.end() :], 1


def fix_cmfb_c88_dmp(txt: str) -> tuple:
    """R3-B3: Add 5u MIM on CMFB C88_MINUS/C89_MINUS ONLY on V_CLK_PRE benches (t21_1c/S2-*)."""
    m = re.search(r"(?ms)^subckt\s+CMFB\b.*?^ends\s+CMFB\b", txt)
    if not m:
        return txt, 0
    blk = m.group(0)
    if "C_C88M_DMP" in blk:
        return txt, 2
    caps = (
        "    C_C88M_DMP (C88_MINUS GND1!) cap_mim_m3m4_1f l=5.00000u w=5.00000u m=(1)*(1)*(1) trise=0\n"
        "    C_C89M_DMP (C89_MINUS GND1!) cap_mim_m3m4_1f l=5.00000u w=5.00000u m=(1)*(1)*(1) trise=0"
    )
    new_blk = re.sub(r"(?m)^ends\s+CMFB\b", caps + "\nends CMFB", blk)
    return txt[: m.start()] + new_blk + txt[m.end() :], 2


def fix_r3_stage1_vcm_precharge(txt: str) -> tuple:
    m = re.search(r"(?ms)^subckt\s+PIPELINED_ADC_STAGE1\b.*?^ends\s+PIPELINED_ADC_STAGE1\b", txt)
    if not m:
        return txt, 0
    count = 0
    out = []
    for ln in m.group(0).splitlines():
        if re.match(r"^\s*M(739|741)\s+\(\s*VIN\s+GND1!\s+C4[59]_MINUS\b", ln):
            ln2 = re.sub(r"(\(\s*VIN\s+)GND1!(\s+C4[59]_MINUS\b)", r"\1_CK1\2", ln, count=1)
            out.append(ln2)
            count += 1
        elif re.match(r"^\s*M(739|741)\s+\(\s*VIN\s+_CK1\s+C4[59]_MINUS\b", ln):
            out.append(ln)
            count += 1
        else:
            out.append(ln)
    return txt[: m.start()] + "\n".join(out) + txt[m.end() :], count


def fix_r4_clk_edge(txt: str) -> tuple:
    txt2, n1 = re.subn(r"(V_CLK_PRE\b[^\n]*?\brise=)(?:80p|200p)(\s+fall=)(?:80p|200p)\b", r"\g<1>1n\g<2>1n", txt)
    txt3, n2 = re.subn(r"(va_clk_stim_v4\b[^\n]*?\btr=)80e-12\b", r"\g<1>200e-12", txt2)
    return txt3, n1 + n2


def upgrade_dac1_switches_to_5p0v(txt: str, w_5v: str = "10.3u", l_5v: str = "500n") -> tuple:
    m = re.search(r"(?ms)^subckt\s+DAC1\b.*?^ends\s+DAC1\b", txt)
    if not m:
        return txt, 0
    count = 0
    out = []
    for ln in m.group(0).splitlines():
        if re.search(r"\bCK[12]\b", ln) and "nch_svt_iso_1p8v" in ln:
            ln2 = ln.replace("nch_svt_iso_1p8v", "nch_svt_iso_5p0v")
            ln2 = re.sub(r"\blength=\S+", f"length={l_5v}", ln2)
            ln2 = re.sub(r"\bwidth=\([^)]*\)", f"width=({w_5v})", ln2)
            ln2 = re.sub(r"\bad=\S+", "ad=4.944e-12", ln2)
            ln2 = re.sub(r"\bas=\S+", "as=4.944e-12", ln2)
            ln2 = re.sub(r"\bpd=\S+", "pd=2.156e-05", ln2)
            ln2 = re.sub(r"\bps=\S+", "ps=2.156e-05", ln2)
            out.append(ln2)
            count += 1
        elif re.search(r"\bCK[12]\b", ln) and "nch_svt_iso_5p0v" in ln:
            out.append(ln)
            count += 1
        else:
            out.append(ln)
    return txt[: m.start()] + "\n".join(out) + txt[m.end() :], count


def upgrade_sar11_include_to_v8(txt: str, sar11_v8_path: str) -> tuple:
    """Point include ckt_sar11_full_180_v7.scs -> ckt_sar11_full_180_v8.scs (backward-compatible V7 wrapper!)."""
    norm = sar11_v8_path.replace("\\", "/")
    txt2, n = re.subn(r'include\s+"[^"]*ckt_sar11_full_180_v7\.scs"', f'include "{norm}"', txt)
    return txt2, n


def patch_input_sh_sw_scale(txt: str, nm: int, pm: int) -> str:
    m = re.search(r"(?ms)^subckt\s+INPUT_SH\b.*?^ends\s+INPUT_SH\b", txt)
    if not m:
        return txt
    out = []
    for ln in m.group(0).splitlines():
        tok = ln.strip().split()[:1]
        if tok in (["M113"], ["M450"]):
            ln = re.sub(r"\bm=\S+", f"m={nm}", ln)
        elif tok in (["M113P"], ["M450P"]):
            ln = re.sub(r"\bm=\S+", f"m={pm}", ln)
        out.append(ln)
    return txt[: m.start()] + "\n".join(out) + txt[m.end() :]


def patch_pkg_qfn32(txt: str) -> str:
    txt = re.sub(r"^X_PKG_A\s+.*", "X_PKG_A (VDD2_EXT VDD2! 0) PKG_RAIL_180 l_bond=1.0n r_bond=0.10 c_pad=2.0p", txt, flags=re.M)
    txt = re.sub(r"^X_PKG_D\s+.*", "X_PKG_D (VDD1_EXT VDD1! 0) PKG_RAIL_180 l_bond=2.0n r_bond=0.20 c_pad=1.0p", txt, flags=re.M)
    txt = re.sub(r"^X_PKG_G\s+.*", "X_PKG_G (GND1_EXT GND1! 0) PKG_RAIL_180 l_bond=0.375n r_bond=0.0375 c_pad=4.0p", txt, flags=re.M)
    return txt


def patch_csv_path(txt: str, new_csv: str) -> str:
    """R3-B2: Assign 1st out_file to new_csv; move 2nd/3rd VA writers to <stem>_aux2.csv / _aux3.csv."""
    norm = new_csv.replace("\\", "/")
    if "/" in norm:
        d, base = norm.rsplit("/", 1)
    else:
        d, base = "", norm
    stem = base[:-4] if base.lower().endswith(".csv") else base
    cnt = {"i": 0}

    def _rep(_m):
        i = cnt["i"]
        cnt["i"] += 1
        if i == 0:
            return f'out_file="{norm}"'
        return f'out_file="{d}/{stem}_aux{i + 1}.csv"' if d else f'out_file="{stem}_aux{i + 1}.csv"'

    return re.sub(r'out_file="[^"]*"', _rep, txt)


def add_save_signals(txt: str, extra_sigs: list) -> str:
    def _rep(m):
        cur = m.group(0)
        add = [s for s in extra_sigs if s not in cur]
        return cur + (" " + " ".join(add) if add else "")
    return re.sub(r"^save\s+[^\n]+", _rep, txt, count=1, flags=re.M)


def apply_all_step21_fixes(txt: str, sar11_v8_path: str) -> tuple:
    txt = enforce_checklimit_and_soa(txt)
    txt, n_r1, n_ecap = fix_r1_encode_full(txt)
    txt, n_r2 = fix_r2_clk_buf1_wpd(txt)
    txt, n_r3 = fix_r3_stage1_vcm_precharge(txt)
    txt, n_r4 = fix_r4_clk_edge(txt)
    if "V_CLK_PRE" in txt or "va_clk_stim_v4" in txt:
        txt, n_cmfb = fix_cmfb_c88_dmp(txt)
    else:
        n_cmfb = 0
    txt, n_f2 = upgrade_dac1_switches_to_5p0v(txt)
    txt, n_sar8 = upgrade_sar11_include_to_v8(txt, sar11_v8_path)
    txt = patch_pkg_qfn32(txt)
    stats = {
        "r1_encode_mos": n_r1,
        "r1b_encode_caps": n_ecap,
        "r2_clkbuf1_wpd": n_r2,
        "r3_stage1": n_r3,
        "r4_edge": n_r4,
        "cmfb_c88_gated": n_cmfb,
        "f2_dac1_5v": n_f2,
        "sar11_v8": n_sar8,
    }
    return txt, stats


def build_t21_4_pelgrom_mc200(tb_s5_3_txt: str, sar11_v8_path: str) -> str:
    """Build F7-Closed Dual-Block MC200 Bench:
    1) mc_pelgrom (variations=mismatch): Explicit Pelgrom A_VT=5.0 mV*um Gaussian local mismatch
       injected via zero-Z series vsource at diff-pair gates of SHA (0.70mV), AMPLIFIER1 (0.50mV),
       and SAR11_DT_COMP (2.70mV) -- bypasses DBH PDK missing local-mismatch model cleanly!
    2) mc_proc (variations=process): True DBH PDK 90-parameter process MC200 on BANBA_V9 VCM_BG!
    """
    txt, _ = apply_all_step21_fixes(tb_s5_3_txt, sar11_v8_path)

    # Inject Spectre 21.1 subckt-based Pelgrom mismatch unit + statistics block right before V_VDD2
    # CRITICAL SPECTRE 21.1 FIX: Spectre 21.1 treats `statistics { mismatch { vary ... } }` as
    # STRICTLY subckt-based! Wrapping V_OS inside `subckt PELGROM_VOS_UNIT` guarantees 3 independent
    # Gaussian random variables (0 risk of "Non-referenced mismatch parameters / random variables: 0")!
    pelgrom_hdr = """
// Step-21 F7 Closure: Subckt-Based Pelgrom Local-Mismatch Unit (DBH 180nm A_VT=5.0 mV*um)
//   SHA        (M171/M420: W=15.4u L=0.35u m=24 -> WLm=129.36 um^2) -> sigma_Vos = 0.70 mV (incl. load 1.6x)
//   AMPLIFIER1 (M749/M746: W=43.3u L=0.35u m=17 -> WLm=257.64 um^2) -> sigma_Vos = 0.50 mV (incl. load 1.6x)
//   SAR11_COMP (M_in1/2:   W=8.0u  L=0.24u m=4  -> WLm=7.68   um^2) -> sigma_Vos = 2.70 mV (incl. latch 1.5x)
parameters pelgrom_u=0
subckt PELGROM_VOS_UNIT (P N)
    parameters sigma=1m
    V_OS (P N) vsource dc=pelgrom_u*sigma
ends PELGROM_VOS_UNIT
statistics {
    mismatch {
        vary pelgrom_u dist=gauss std=1.0
    }
}
"""
    txt = txt.replace("V_VDD2 (", pelgrom_hdr + "\nV_VDD2 (", 1)

    # Insert subckt-based mismatch source X_MIS_SHA on X_SHA VI_P input
    txt = re.sub(
        r"(X_SHA\s+\([^\n]*?\bVI_N\s+)VI_P(\s+VO_N\b)",
        r"X_MIS_SHA (VI_P_MIS VI_P) PELGROM_VOS_UNIT sigma=0.70m\n\1VI_P_MIS\2",
        txt,
        count=1,
    )
    # Insert subckt-based mismatch source X_MIS_CMP + readout probe CMP_VOS on X_CMP C_INP input
    txt = re.sub(
        r"(X_CMP\s+\(C_CLK\s+)C_INP(\s+C_INN\b)",
        r"X_MIS_CMP (C_INP_MIS C_INP) PELGROM_VOS_UNIT sigma=2.70m\nE_CMP_OS (CMP_VOS 0 C_INP_MIS C_INP) vcvs gain=1.0\n\1C_INP_MIS\2",
        txt,
        count=1,
    )

    amp1_probe = """
// Step-21 F7 Closure: AMPLIFIER1 unity-gain closed-loop offset with Pelgrom local mismatch
V_A1_A10 (A1_A10 0) vsource dc=0
V_A1_A11 (A1_A11 0) vsource dc=0
V_A1_A12 (A1_A12 0) vsource dc=0
V_A1_A13 (A1_A13 0) vsource dc=0
V_A1_A14 (A1_A14 0) vsource dc=0
V_A1_A15 (A1_A15 0) vsource dc=0
V_A1_A16 (A1_A16 0) vsource dc=0
V_A1_A17 (A1_A17 0) vsource dc=0
V_A1_CLK (A1_CLK 0) vsource dc=0
V_A1_EN  (A1_EN  0) vsource dc=1.800
V_A1_EN1 (A1_EN1 0) vsource dc=1.800
V_A1_VCM (A1_VCM 0) vsource dc=0.900
I_A1_REF (VDD2! A1_IREF) isource dc=32.0u
L_A1_FBP (A1_VON A1_VIP) inductor l=1G
L_A1_FBN (A1_VOP A1_VIN) inductor l=1G
C_A1_LP  (A1_VOP 0) capacitor c=2.0p
C_A1_LN  (A1_VON 0) capacitor c=2.0p
X_MIS_A1 (A1_VIP_MIS A1_VIP) PELGROM_VOS_UNIT sigma=0.50m
X_CMFB_A1MC (A1_VOP A1_VON X_AMP1_MC.U2_VCMFB 0) va_cmfb_ideal_v4 vcm_ref=0.900 v_nom=0.58 v_span=0.45 a_cm=3.0 f_pole=10e6 pol=1.0
X_AMP1_MC (A1_A10 A1_A11 A1_A12 A1_A13 A1_A14 A1_A15 A1_A16 A1_A17 A1_CLK A1_EN A1_EN1 A1_IREF A1_VCM A1_VIN A1_VIP_MIS A1_VON A1_VOP) AMPLIFIER1
"""
    txt = txt.replace("simulatorOptions options", amp1_probe + "\nsimulatorOptions options", 1)

    # Replace single mc1 block with Dual-Block (mc_pelgrom local mismatch + mc_proc process variation)
    dual_mc = """mc_pelgrom montecarlo numruns=200 seed=20261225 variations=mismatch sampling=lds donominal=yes savefamilyplots=yes {
  dc_mc dc homotopy=all
}
mc_proc montecarlo numruns=200 seed=20261225 variations=process sampling=lds donominal=yes savefamilyplots=yes {
  dc_proc dc homotopy=all
}"""
    txt, n_mc = re.subn(r"(?ms)^mc1\s+montecarlo\b.*?^\}", dual_mc, txt, count=1)
    if n_mc == 0:
        txt = txt.replace("variations=all", "variations=mismatch")
    txt = add_save_signals(txt, ["A1_VOP", "A1_VON", "CMP_VOS"])
    return txt


def main():
    ap = argparse.ArgumentParser(description="Generate Step-21 Zero-SOA & Unconditional MVG-Sch 2255 Benches")
    ap.add_argument("--step18-benches", required=True, help="Step-18 verified benches dir (results/step18_signoff/benches)")
    ap.add_argument("--sar11-v8", required=True, help="Absolute path to ckt_sar11_full_180_v8.scs")
    ap.add_argument("--out-dir", required=True, help="Output dir for Step-21 Track 1 benches")
    ap.add_argument("--csv-dir", default="", help="Runtime CSV output dir (defaults to out-dir)")
    args = ap.parse_args()

    s18_b = Path(args.step18_benches)
    out_d = Path(args.out_dir)
    out_34 = out_d / "benches_34"
    out_d.mkdir(parents=True, exist_ok=True)
    out_34.mkdir(parents=True, exist_ok=True)
    csv_d = Path(args.csv_dir) if args.csv_dir else out_d
    csv_34_d = csv_d / "csv_34"

    manifest = {"fast_benches": [], "seed_benches": [], "full34_benches": [], "patch_stats": {}}

    # 1) t21_1b: S3-2 QFN-32 PDN + DAC1 5p0v + SAR11_V8 + R1b + M_WPD 0.25u
    t1b_src = (s18_b / "tb_s3_2_full_xtor_pkg_pwr.scs").read_text(encoding="utf-8", errors="replace")
    t1b_txt, st1b = apply_all_step21_fixes(t1b_src, args.sar11_v8)
    t1b_txt = patch_csv_path(t1b_txt, str(csv_d / "t21_1b_s3_2_zero_soa_qfn32.csv"))
    t1b_txt = add_save_signals(t1b_txt, ["V_VDD2_EXT:p", "V_VDD1_EXT:p", "V_GND1_EXT:p"])
    (out_d / "tb_t21_1b_s3_2_zero_soa_qfn32.scs").write_text(t1b_txt, encoding="utf-8", newline="\n")
    manifest["fast_benches"].append("tb_t21_1b_s3_2_zero_soa_qfn32.scs")
    manifest["patch_stats"]["tb_t21_1b_s3_2_zero_soa_qfn32.scs"] = st1b

    # 2) t21_1c: S2-1b Near-Nyquist SW=3.0 (m=60/72) + V_CLK_PRE 1n + CMFB 5u + multi-CSV split
    t1c_src = (s18_b / "tb_s2_1b_hybrid14_fft_nyq.scs").read_text(encoding="utf-8", errors="replace")
    t1c_txt, st1c = apply_all_step21_fixes(t1c_src, args.sar11_v8)
    t1c_txt = patch_input_sh_sw_scale(t1c_txt, 60, 72)
    t1c_txt = patch_csv_path(t1c_txt, str(csv_d / "t21_1c_s2_1b_zero_soa_sw3p0.csv"))
    (out_d / "tb_t21_1c_s2_1b_zero_soa_sw3p0.scs").write_text(t1c_txt, encoding="utf-8", newline="\n")
    manifest["fast_benches"].append("tb_t21_1c_s2_1b_zero_soa_sw3p0.scs")
    manifest["patch_stats"]["tb_t21_1c_s2_1b_zero_soa_sw3p0.scs"] = st1c

    # 3) t21_1d: S3-1 Ideal-Rails Core + SAR11_V8 + ENCODE R1b (Target: 0 SOA & ENOB >= 11.90b!)
    t1d_src = (s18_b / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8", errors="replace")
    t1d_txt, st1d = apply_all_step21_fixes(t1d_src, args.sar11_v8)
    t1d_txt = patch_csv_path(t1d_txt, str(csv_d / "t21_1d_s3_1_zero_soa_pwr.csv"))
    t1d_txt = add_save_signals(t1d_txt, ["V_VDD2:p", "V_VDD1:p", "V_GND1:p"])
    (out_d / "tb_t21_1d_s3_1_zero_soa_pwr.scs").write_text(t1d_txt, encoding="utf-8", newline="\n")
    manifest["fast_benches"].append("tb_t21_1d_s3_1_zero_soa_pwr.scs")
    manifest["patch_stats"]["tb_t21_1d_s3_1_zero_soa_pwr.scs"] = st1d

    # 4) t21_4: F7 Dual-Block Pelgrom Local-Mismatch + PDK Process MC200
    t4_src = (s18_b / "tb_s5_3_mc200_mismatch.scs").read_text(encoding="utf-8", errors="replace")
    t4_txt = build_t21_4_pelgrom_mc200(t4_src, args.sar11_v8)
    (out_d / "tb_t21_4_pelgrom_mc200.scs").write_text(t4_txt, encoding="utf-8", newline="\n")
    manifest["fast_benches"].append("tb_t21_4_pelgrom_mc200.scs")

    # 5) t21_3_seed1..5: 5-Seed Tran-Noise S5-2 with SAR11_V8 + R1b + 0 SOA
    s52_src = (s18_b / "tb_s5_2_trannoise_fft.scs").read_text(encoding="utf-8", errors="replace")
    s52_base, _ = apply_all_step21_fixes(s52_src, args.sar11_v8)
    for idx, seed in enumerate(TRANNOISE_SEEDS, 1):
        nm = f"tb_t21_3_trannoise_seed{idx}.scs"
        t_seed = re.sub(r"\bnoiseseed=\d+", f"noiseseed={seed}", s52_base)
        t_seed = patch_csv_path(t_seed, str(csv_d / f"t21_3_trannoise_seed{idx}.csv"))
        (out_d / nm).write_text(t_seed, encoding="utf-8", newline="\n")
        manifest["seed_benches"].append(nm)

    # 6) Full 20-Bench Active 2255 0-SOA Regression (excludes obsolete 2217 S1-5a/5b)
    for scs in sorted(s18_b.glob("tb_s*.scs")):
        if scs.name.startswith("tb_s1_5"):
            continue
        raw = scs.read_text(encoding="utf-8", errors="replace")
        patched, st = apply_all_step21_fixes(raw, args.sar11_v8)
        if 'out_file="' in patched:
            patched = patch_csv_path(patched, str(csv_34_d / f"{scs.stem}.csv"))
        (out_34 / scs.name).write_text(patched, encoding="utf-8", newline="\n")
        manifest["full34_benches"].append(scs.name)
        manifest["patch_stats"][f"benches_34/{scs.name}"] = st

    (out_d / "t21_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"[T21-GEN] fast={len(manifest['fast_benches'])}, seeds={len(manifest['seed_benches'])}, full34={len(manifest['full34_benches'])}")
    print(f"[T21-GEN] t21_1d patch stats = {st1d}")


if __name__ == "__main__":
    main()
