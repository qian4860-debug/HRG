#!/usr/bin/env python3
"""tb_step20_2255_gen.py -- Track 1 Zero-SOA & Full 34-Gate Hardened Bench Generator (mypipe2255_v1).

Applies ALL 4 forensic root-cause fixes discovered in Step-19H (R1..R4) + F1/F2/F3/F6/F7:
  - R1: ENCODE/{M5,M6,M7,M8} width=(10u) CDF bug -> width=(800.0n), ad/as=3.84e-13, pd/ps=2.56e-06
        (eliminates 99.64% of t1_1b & 97.10% of t1_1c SOA + restores fast ~5-8 min Batch 2 runtime!)
  - R2: CLK_BUF1 passive 150fF MIM C_CK1_DMP (_CK1 GND1!) l=12.25u w=12.25u m=1
        (eliminates M239 V(d,iso)=-1.9875V undershoot; RC=22.5ps, 0 DC, 0 SOA!)
  - R3: PIPELINED_ADC_STAGE1 M739 & M741 gates GND1! -> _CK1 (VCM sample-phase precharge;
        eliminates M731/M734 startup cycles 1-3 kick while keeping M731/M734/M738/M742 strictly 1p8v!)
  - R4: S2-1b V_CLK_PRE rise=80p fall=80p -> rise=200p fall=200p (eliminates X_ISH.U6 t=2.115ns glitch!)
  - F1: Enforces `checklimitdest=both` + PDK SOA include on 100% of generated benches!
  - F2: DAC1 32x BOOTSTRAP1-driven switches (CK1/CK2) -> nch_svt_iso_5p0v (500n/10.3u m=2)!
  - F3: LTC2255 QFN-32 pin-accurate PDN (VDD2: 1.0nH, VDD1: 2.0nH, GND1 EP: 0.375nH) + P_avg probes!
  - S19-B1..B3 PDK fixes permanently baked in (safe section check, typ_res/typ_cap, 19-pin INPUT_SH).

Generates:
  1) Fast Decisive 0-SOA Gate (Batch 1, 4 benches):
     - tb_t20_1b_s3_2_zero_soa_qfn32.scs
     - tb_t20_1c_s2_1b_zero_soa_sw3p0.scs
     - tb_t20_1d_s3_1_zero_soa_pwr.scs
     - tb_t20_4_mc200_sha_amp1_diag.scs
  2) 5-Seed Tran-Noise + Full 20-Bench (32 Active 2255 Gates) 0-SOA Regression (Batch 2):
     - tb_t20_3_trannoise_seed1..5.scs
     - benches_34/tb_s1_1..tb_s5_3 (ALL active 2255 Step-18 benches hardened with R1..R4 + F1..F3!)

Pure Python 3 stdlib, LF line endings, zero OA mutation.
"""
import argparse
import json
import re
from pathlib import Path

PDK_SOA_LINE = 'include "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs"'
TRANNOISE_SEEDS = [20261213, 20261214, 20261215, 20261216, 20261217]

# Active 2255 Step-18 benches (excludes obsolete 2217 S1-5a/5b which moved to Track 2 K2c/K3!)
ACTIVE_2255_STEP18_BENCHES = [
    "tb_s1_1_banba_v9_full.scs",
    "tb_s1_2a_sha_ol_stb.scs",
    "tb_s1_2b_sha_cmfb_tran.scs",
    "tb_s1_3a_amp1_ol_stb.scs",
    "tb_s1_3b_stage1_mdac_ramp.scs",
    "tb_s1_4a_clk_gen_v4.scs",
    "tb_s1_4b_sar11_v7_ramp.scs",
    "tb_s2_1a_hybrid14_fft_mid.scs",
    "tb_s2_1b_hybrid14_fft_nyq.scs",
    "tb_s2_2_hybrid14_twotone_imd3.scs",
    "tb_s2_3_hybrid14_ramp_inldnl.scs",
    "tb_s3_1_full_xtor_top_fft.scs",
    "tb_s3_2_full_xtor_pkg_pwr.scs",
    "tb_s4_1_hrg_iq_carrier_2255.scs",
    "tb_s4_2_hrg_wa_2x2_crosstalk.scs",
    "tb_s5_1_pvt5_ff_m40_1p98.scs",
    "tb_s5_1_pvt5_ss_85_1p62.scs",
    "tb_s5_1_pvt5_fs_27_1p80.scs",
    "tb_s5_1_pvt5_sf_27_1p80.scs",
    "tb_s5_2_trannoise_fft.scs",
    "tb_s5_3_mc200_mismatch.scs",
]


def enforce_checklimit_and_soa(txt: str) -> str:
    """Guarantee PDK SOA include AND checklimitdest=both on every bench (F1)."""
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


def fix_r1_encode_width(txt: str) -> tuple:
    """R1: Fix Stage D OA CDF bug in ENCODE (M5..M8 width=10u -> 800.0n, ad/as=3.84e-13, pd/ps=2.56e-06)."""
    m = re.search(r"(?ms)^subckt\s+ENCODE\b.*?^ends\s+ENCODE\b", txt)
    if not m:
        return txt, 0
    count = 0
    out = []
    for ln in m.group(0).splitlines():
        if re.match(r"^\s*M[5678]\s+\(", ln) and "pch_svt_iso_1p8v" in ln:
            ln2 = re.sub(r"\bwidth=\([^)]*\)", "width=(800.0n)", ln)
            ln2 = re.sub(r"\bad=\S+", "ad=3.84e-13", ln2)
            ln2 = re.sub(r"\bas=\S+", "as=3.84e-13", ln2)
            ln2 = re.sub(r"\bpd=\S+", "pd=2.56e-06", ln2)
            ln2 = re.sub(r"\bps=\S+", "ps=2.56e-06", ln2)
            out.append(ln2)
            count += 1
        else:
            out.append(ln)
    return txt[: m.start()] + "\n".join(out) + txt[m.end() :], count


def fix_r2_clk_buf1_dmp(txt: str) -> tuple:
    """R2: Add passive 150fF MIM C_CK1_DMP (_CK1 GND1!) inside CLK_BUF1 to eliminate M239 -1.9875V kick."""
    m = re.search(r"(?ms)^subckt\s+CLK_BUF1\b.*?^ends\s+CLK_BUF1\b", txt)
    if not m:
        return txt, 0
    blk = m.group(0)
    if "C_CK1_DMP" in blk:
        return txt, 1
    cap_line = "    C_CK1_DMP (_CK1 GND1!) cap_mim_m3m4_1f l=12.25000u w=12.25000u m=(1)*(1)*(1) trise=0"
    new_blk = re.sub(r"(?m)^ends\s+CLK_BUF1\b", cap_line + "\nends CLK_BUF1", blk)
    return txt[: m.start()] + new_blk + txt[m.end() :], 1


def fix_r3_stage1_vcm_precharge(txt: str) -> tuple:
    """R3: Reconnect PIPELINED_ADC_STAGE1 M739 & M741 gates GND1! -> _CK1 (keeps M731/M734/M738/M742 1p8v!)."""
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
    """R4: Replace unphysical rise=80p fall=80p on V_CLK_PRE with physical rise=200p fall=200p."""
    txt2, n = re.subn(r"(V_CLK_PRE\b[^\n]*?\brise=)80p(\s+fall=)80p\b", r"\g<1>200p\g<2>200p", txt)
    return txt2, n


def upgrade_dac1_switches_to_5p0v(txt: str, w_5v: str = "10.3u", l_5v: str = "500n") -> tuple:
    """F2: Upgrade 32x BOOTSTRAP1-driven DAC1 switches (CK1/CK2) from 1p8v -> 5p0v (preserves W/L=20.6)."""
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
    """F3: LTC2255.pdf QFN-32 pin-accurate PDN (VDD2: 1.0nH, VDD1: 2.0nH, GND1 EP: 0.375nH)."""
    txt = re.sub(
        r"^X_PKG_A\s+.*",
        "X_PKG_A (VDD2_EXT VDD2! 0) PKG_RAIL_180 l_bond=1.0n r_bond=0.10 c_pad=2.0p",
        txt,
        flags=re.M,
    )
    txt = re.sub(
        r"^X_PKG_D\s+.*",
        "X_PKG_D (VDD1_EXT VDD1! 0) PKG_RAIL_180 l_bond=2.0n r_bond=0.20 c_pad=1.0p",
        txt,
        flags=re.M,
    )
    txt = re.sub(
        r"^X_PKG_G\s+.*",
        "X_PKG_G (GND1_EXT GND1! 0) PKG_RAIL_180 l_bond=0.375n r_bond=0.0375 c_pad=4.0p",
        txt,
        flags=re.M,
    )
    return txt


def patch_csv_path(txt: str, new_csv: str) -> str:
    norm = new_csv.replace("\\", "/")
    return re.sub(r'out_file="[^"]*"', lambda _: f'out_file="{norm}"', txt)


def add_save_signals(txt: str, extra_sigs: list) -> str:
    def _rep(m):
        cur = m.group(0)
        add = [s for s in extra_sigs if s not in cur]
        return cur + (" " + " ".join(add) if add else "")
    return re.sub(r"^save\s+[^\n]+", _rep, txt, count=1, flags=re.M)


def apply_all_zero_soa_fixes(txt: str) -> tuple:
    """Apply F1 + R1 + R2 + R3 + R4 + F2 + F3 cleanly and return (patched_text, stats_dict)."""
    txt = enforce_checklimit_and_soa(txt)
    txt, n_r1 = fix_r1_encode_width(txt)
    txt, n_r2 = fix_r2_clk_buf1_dmp(txt)
    txt, n_r3 = fix_r3_stage1_vcm_precharge(txt)
    txt, n_r4 = fix_r4_clk_edge(txt)
    txt, n_f2 = upgrade_dac1_switches_to_5p0v(txt)
    txt = patch_pkg_qfn32(txt)
    return txt, {"r1_encode": n_r1, "r2_clkbuf1": n_r2, "r3_stage1": n_r3, "r4_edge": n_r4, "f2_dac1_5v": n_f2}


def build_t20_4_mc_diag(tb_s5_3_txt: str) -> str:
    """Build F7 mismatch diagnostic MC200 bench for SHA + AMPLIFIER1 + BANBA_V9 (variations=mismatch)."""
    txt, _ = apply_all_zero_soa_fixes(tb_s5_3_txt)
    amp1_probe = """
// Step-20 F7 Diagnostic: AMPLIFIER1 unity-gain offset mismatch alongside SHA & BANBA_V9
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
X_CMFB_A1MC (A1_VOP A1_VON X_AMP1_MC.U2_VCMFB 0) va_cmfb_ideal_v4 vcm_ref=0.900 v_nom=0.58 v_span=0.45 a_cm=3.0 f_pole=10e6 pol=1.0
X_AMP1_MC (A1_A10 A1_A11 A1_A12 A1_A13 A1_A14 A1_A15 A1_A16 A1_A17 A1_CLK A1_EN A1_EN1 A1_IREF A1_VCM A1_VIN A1_VIP A1_VON A1_VOP) AMPLIFIER1
"""
    txt = txt.replace("simulatorOptions options", amp1_probe + "\nsimulatorOptions options")
    txt = txt.replace("variations=all", "variations=mismatch")
    txt = add_save_signals(txt, ["A1_VOP", "A1_VON"])
    return txt


def main():
    ap = argparse.ArgumentParser(description="Generate Step-20 Zero-SOA & Full 34-Gate 2255 Benches")
    ap.add_argument("--step18-benches", required=True, help="Step-18 verified benches dir (results/step18_signoff/benches)")
    ap.add_argument("--out-dir", required=True, help="Output dir for Step-20 Track 1 benches")
    ap.add_argument("--csv-dir", default="", help="Runtime CSV output dir (defaults to out-dir)")
    args = ap.parse_args()

    s18_b = Path(args.step18_benches)
    out_d = Path(args.out_dir)
    out_34 = out_d / "benches_34"
    out_d.mkdir(parents=True, exist_ok=True)
    out_34.mkdir(parents=True, exist_ok=True)
    csv_d = args.csv_dir if args.csv_dir else str(out_d)
    csv_34 = f"{csv_d}/csv_34"

    manifest = {"fast_benches": [], "seed_benches": [], "full34_benches": [], "patch_stats": {}}

    def emit(dest: Path, name: str, text: str, stats: dict, bucket: str):
        (dest / name).write_text(text, encoding="utf-8", newline="\n")
        manifest[bucket].append(name)
        manifest["patch_stats"][name] = stats

    # ---- Batch 1: Fast Decisive 0-SOA Gate (4 benches) ----
    s32 = (s18_b / "tb_s3_2_full_xtor_pkg_pwr.scs").read_text(encoding="utf-8", errors="replace")
    t20_1b, st_1b = apply_all_zero_soa_fixes(s32)
    t20_1b = patch_csv_path(t20_1b, f"{csv_d}/t20_1b_s3_2_zero_soa_qfn32.csv")
    t20_1b = add_save_signals(t20_1b, ["V_VDD2_EXT:p", "V_VDD1_EXT:p", "V_GND1_EXT:p"])
    emit(out_d, "tb_t20_1b_s3_2_zero_soa_qfn32.scs", t20_1b, st_1b, "fast_benches")

    s21b = (s18_b / "tb_s2_1b_hybrid14_fft_nyq.scs").read_text(encoding="utf-8", errors="replace")
    t20_1c, st_1c = apply_all_zero_soa_fixes(s21b)
    t20_1c = patch_input_sh_sw_scale(t20_1c, nm=60, pm=72)
    t20_1c = patch_csv_path(t20_1c, f"{csv_d}/t20_1c_s2_1b_zero_soa_sw3p0.csv")
    emit(out_d, "tb_t20_1c_s2_1b_zero_soa_sw3p0.scs", t20_1c, st_1c, "fast_benches")

    s31 = (s18_b / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8", errors="replace")
    t20_1d, st_1d = apply_all_zero_soa_fixes(s31)
    t20_1d = patch_csv_path(t20_1d, f"{csv_d}/t20_1d_s3_1_zero_soa_pwr.csv")
    t20_1d = add_save_signals(t20_1d, ["V_VDD2:p", "V_VDD1:p"])
    emit(out_d, "tb_t20_1d_s3_1_zero_soa_pwr.scs", t20_1d, st_1d, "fast_benches")

    s53 = (s18_b / "tb_s5_3_mc200_mismatch.scs").read_text(encoding="utf-8", errors="replace")
    t20_4 = build_t20_4_mc_diag(s53)
    emit(out_d, "tb_t20_4_mc200_sha_amp1_diag.scs", t20_4, {"variations": "mismatch"}, "fast_benches")

    # ---- Batch 2a: 5-Seed Tran-Noise S5-2 (0 SOA) ----
    s52 = (s18_b / "tb_s5_2_trannoise_fft.scs").read_text(encoding="utf-8", errors="replace")
    s52_base, st_52 = apply_all_zero_soa_fixes(s52)
    for idx, seed in enumerate(TRANNOISE_SEEDS, 1):
        tb_sd = re.sub(r"\bnoiseseed=\d+", f"noiseseed={seed}", s52_base)
        tb_sd = patch_csv_path(tb_sd, f"{csv_d}/t20_3_trannoise_seed{idx}.csv")
        emit(out_d, f"tb_t20_3_trannoise_seed{idx}.scs", tb_sd, st_52, "seed_benches")

    # ---- Batch 2b: ALL Active 2255 Step-18 Benches (dynamically discovered, excluding obsolete 2217 S1-5a/5b!) ----
    for src_p in sorted(s18_b.glob("tb_*.scs")):
        bname = src_p.name
        if "2217" in bname:
            continue
        raw = src_p.read_text(encoding="utf-8", errors="replace")
        patched, st = apply_all_zero_soa_fixes(raw)
        # Preserve EVERY out_file CSV basename uniquely inside csv_34 (handles multi-CSV benches like S2-1a/S2-1b/S4-1!)
        patched = re.sub(
            r'out_file="([^"]+)"',
            lambda m: f'out_file="{csv_34.replace(chr(92), "/")}/{Path(m.group(1)).name}"',
            patched,
        )
        if bname == "tb_s3_2_full_xtor_pkg_pwr.scs":
            patched = add_save_signals(patched, ["V_VDD2_EXT:p", "V_VDD1_EXT:p", "V_GND1_EXT:p"])
        elif bname == "tb_s3_1_full_xtor_top_fft.scs":
            patched = add_save_signals(patched, ["V_VDD2:p", "V_VDD1:p"])
        emit(out_34, bname, patched, st, "full34_benches")

    (out_d / "t20_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(
        f"[T20-2255-GEN] fast={len(manifest['fast_benches'])}, seeds={len(manifest['seed_benches'])}, "
        f"full34={len(manifest['full34_benches'])} -> {out_d}"
    )


if __name__ == "__main__":
    main()
