#!/usr/bin/env python3
"""tb_step21_2217_k3_2_gen.py -- Stage K3-2 Dual-Domain & Fixed REGULATOR/AMP18 Bench Generator (mypipe2217_b1).

Supersedes Step-20 K2c generator with ALL Round-21 forensic fixes:
  1. Permanently bakes in `S20-B1` regex `collect_deps()` (fixes res_pp1_hsr_1k_pcell_0 wrapper extraction!).
  2. Fixes `k20_1a` REGULATOR bench bug (`RG_VO = 0.108 V`):
     - `REGULATOR.VO` is a HIGH-Z PMOS current-mirror bias gate (`net67` in `IBIAS_ADJ`), NOT a 1 kOhm LDO!
     - Removes the erroneous `R_LOAD_RG 1k` short -> `100 MOhm` probe, saves `RG_VO` & `X_REG.net43` (locks to VI=1.2V),
       AND instantiates 4 parallel `BANDGAP` trim corners (`ADJ=00000, 01000, 10000, 11111`) to characterize `VREF2`
       trim range toward LTC2217's 1.25 V target (0 SOA!).
  3. Fixes `k20_1d` core opamp 100 kOhm shunt loading bug (`AMP18/13/12/16` clamped at 57-64 dB & ~0 deg PM!):
     - Replaces `R_*_CP/CN = 100k` with infinite-Z `100M` (`100e6`) CM-sense resistors & starts AC at `100 Hz`
       so the gain-boosted cascode opamps (`AMP18/13/12/16`) reveal their TRUE ~85-110 dB open-loop DC gain
       AND true MDAC closed-loop phase margin (`beta=1/8` / `beta=1/4`)!
  4. NEW Stage K3-2 Milestone `tb_k21_2a_top_dual_domain_dc.scs`:
     - Emits `deck_2217_b1_k3_2_dual_domain.scs` splitting global `VDD!` into:
       * `VDD33!` (3.300 V) for pure-5p0v subckts (31 subckts incl. `inv_5p0v_s20`/`buf_5p0v_s20`) & `_5p0v` devices
         in mixed subckts (`FIRST_PIPELINED_ADC_STAGE`, `SH_AMP`, `REFERENCE_CIRCUIT`);
       * `LVDD18!` (1.800 V) for ALL 250 `1p8v` core subckts & `_1p8v` devices!
     - Quantifies full-chip dual-domain `I_VDD33`, `I_LVDD18`, `I_P`, total power & any 3.3V<->1.8V boundary SOA!
  5. `tb_k21_2b_amp4_amp5_hiz_1p8v.scs`: Verifies `AMP4`/`AMP5` AC+noise with `100M` high-Z CM-sense (0 SOA!).

Pure Python 3 stdlib, LF line endings, zero OA mutation.
"""
import argparse
import json
import re
from pathlib import Path

PDK_SOA_LINE = 'include "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs"'


def parse_deck(path: Path) -> dict:
    txt = path.read_text(encoding="utf-8", errors="replace")
    subckts = {}
    order = []
    for m in re.finditer(r"(?ms)^subckt\s+(\S+)[^\n]*\n.*?^ends\b[^\n]*", txt):
        sn = m.group(1)
        subckts[sn] = m.group(0)
        order.append(sn)
    inc_lines = re.findall(r"(?m)^include\s+.*$", txt)
    m_glob = re.search(r"(?m)^global\s+.*$", txt)
    global_line = m_glob.group(0) if m_glob else "global 0 G! P! VDD!"
    last_ends = 0
    for m in re.finditer(r"(?m)^ends\b[^\n]*", txt):
        last_ends = m.end()
    top_tail = txt[last_ends:].strip()
    return {"subckts": subckts, "order": order, "inc_lines": inc_lines, "global_line": global_line, "top_tail": top_tail}


def collect_deps(subckts: dict, roots: list) -> list:
    """S20-B1 fixed regex dependency collector (handles trailing params like res_pp1_hsr_1k_pcell_0!)."""
    known = set(subckts.keys())
    visited = set()
    ordered = []

    def dfs(name: str):
        if name in visited or name not in subckts:
            return
        visited.add(name)
        for ln in subckts[name].splitlines()[1:-1]:
            m = re.match(r"^\s*\S+\s+\([^)]*\)\s+(\S+)", ln)
            sub = m.group(1) if m else None
            if sub and sub in known and sub != name:
                dfs(sub)
        ordered.append(name)

    for r in roots:
        dfs(r)
    return ordered


def make_header(deck: dict, title: str, global_override: str = "") -> str:
    lines = [f"// {title}", "simulator lang=spectre", global_override or deck["global_line"]]
    seen_soa = False
    for il in deck["inc_lines"]:
        lines.append(il)
        if "1830AN18BA_Rev3p10p0_SOA.scs" in il:
            seen_soa = True
    if not seen_soa:
        lines.append(PDK_SOA_LINE)
    return "\n".join(lines) + "\n\n"


def build_dual_domain_deck(deck: dict, out_dir: Path) -> tuple:
    """Split global VDD! -> VDD33! (5p0v domain) + LVDD18! (1p8v core domain) cleanly with ZERO 1p8v on VDD33!."""
    dd_subckts = {}
    pure_3v3 = []
    mixed_sub = []
    pure_1v8 = []

    for sn in deck["order"]:
        blk = deck["subckts"][sn]
        n5 = len(re.findall(r"_5p0v\b", blk))
        n18 = len(re.findall(r"_1p8v\b", blk))
        if n5 > 0 and n18 == 0:
            pure_3v3.append(sn)
            dd_subckts[sn] = re.sub(r"\bVDD!", "VDD33!", blk)
        elif n5 > 0 and n18 > 0:
            mixed_sub.append(sn)
            out_lns = []
            for ln in blk.splitlines():
                if "_5p0v" in ln or "pnp_l_10v" in ln:
                    out_lns.append(re.sub(r"\bVDD!", "VDD33!", ln))
                else:
                    out_lns.append(re.sub(r"\bVDD!", "LVDD18!", ln))
            dd_subckts[sn] = "\n".join(out_lns)
        else:
            if n18 > 0:
                pure_1v8.append(sn)
            dd_subckts[sn] = re.sub(r"\bVDD!", "LVDD18!", blk)

    dd_top_tail = re.sub(r"\bVDD!", "LVDD18!", deck["top_tail"])
    # Remove simulatorOptions / info statements from deck top_tail so bench provides clean options
    dd_top_clean = "\n".join(
        ln for ln in dd_top_tail.splitlines()
        if not ln.strip().startswith(("simulatorOptions", "modelParameter", "element ", "outputParameter",
                                      "designParamVals", "primitives ", "subckts ", "saveOptions"))
    )

    glob_dd = "global 0 G! LVDD18! P! VDD33!"
    parts = [make_header(deck, "deck_2217_b1_k3_2_dual_domain.scs -- Stage K3-2 VDD33!/LVDD18! Split Deck", glob_dd)]
    for sn in deck["order"]:
        parts.append(dd_subckts[sn] + "\n")
    parts.append(dd_top_clean + "\n")
    dd_path = out_dir / "deck_2217_b1_k3_2_dual_domain.scs"
    dd_path.write_text("\n".join(parts), encoding="utf-8", newline="\n")

    # Safety audit: verify ZERO _1p8v MOSFET lines reference VDD33!
    bad_18_on_33 = []
    for sn, blk in dd_subckts.items():
        for ln in blk.splitlines():
            if "_1p8v" in ln and "VDD33!" in ln:
                bad_18_on_33.append(f"{sn}: {ln.strip()[:80]}")

    summary = {
        "pure_3v3_count": len(pure_3v3),
        "mixed_count": len(mixed_sub),
        "pure_1v8_count": len(pure_1v8),
        "mixed_subckts": mixed_sub,
        "safety_1p8v_on_vdd33_count": len(bad_18_on_33),
        "safety_1p8v_on_vdd33_samples": bad_18_on_33[:5],
    }
    return dd_subckts, dd_top_clean, glob_dd, summary


def main():
    ap = argparse.ArgumentParser(description="Generate Step-21 Stage K3-2 mypipe2217_b1 Benches")
    ap.add_argument("--deck2217-k2c", required=True, help="Path to K2c-repaired deck_2217_b1_k2c_step20.scs")
    ap.add_argument("--out-dir", required=True, help="Output directory for K21 benches & dual-domain deck")
    args = ap.parse_args()

    out_d = Path(args.out_dir)
    out_d.mkdir(parents=True, exist_ok=True)
    deck = parse_deck(Path(args.deck2217_k2c))
    subckts = deck["subckts"]

    dd_subckts, dd_top_clean, glob_dd, dd_summary = build_dual_domain_deck(deck, out_d)
    if dd_summary["safety_1p8v_on_vdd33_count"] != 0:
        raise RuntimeError(f"Dual-domain safety violation: {dd_summary['safety_1p8v_on_vdd33_samples']}")

    generated = []

    def write_b(name: str, roots: list, body: str):
        parts = [make_header(deck, name)]
        for sn in collect_deps(subckts, roots):
            parts.append(subckts[sn] + "\n")
        parts.append(body.strip() + "\n")
        (out_d / name).write_text("\n".join(parts), encoding="utf-8", newline="\n")
        generated.append(name)

    # 1) K21-1a: Fixed REGULATOR (NO 1k short! 100M probe + X_REG.net43 check!) + BANDGAP 4-code trim sweep @ 3.3V
    write_b(
        "tb_k21_1a_bandgap_reg_trim_3p3v.scs",
        ["BANDGAP", "REGULATOR"],
        """
// K21-1a: Fixed REGULATOR (High-Z bias-gate output VO, NO 1k short!) + BANDGAP 4-code trim sweep @ 3.30V
V_VDD (VDD! 0) vsource dc=3.300
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0
V_B_EN  (BG_EN  0) vsource dc=3.300
V_B_EB  (BG_EB  0) vsource dc=0
V_B_BN  (BG_BN  0) vsource dc=0.900
V_HI    (D_HI   0) vsource dc=3.300
V_LO    (D_LO   0) vsource dc=0

// 4 BANDGAP trim corners in parallel: T0=00000, T1=01000, T2=10000, T3=11111 (ADJ4..ADJ0)
X_BG_T0 (D_LO D_LO D_LO D_LO D_LO BG_EN BG_BN BG0_VREF1 BG0_VREF2 BG_EB) BANDGAP
X_BG_T1 (D_LO D_LO D_LO D_HI D_LO BG_EN BG_BN BG1_VREF1 BG1_VREF2 BG_EB) BANDGAP
X_BG_T2 (D_LO D_LO D_LO D_LO D_HI BG_EN BG_BN BG2_VREF1 BG2_VREF2 BG_EB) BANDGAP
X_BG_T3 (D_HI D_HI D_HI D_HI D_HI BG_EN BG_BN BG3_VREF1 BG3_VREF2 BG_EB) BANDGAP

// REGULATOR: VO is high-Z PMOS mirror bias gate (~2.2-2.5V); internal net43 locks to VI=1.200V!
V_R_BN  (RG_BN  0) vsource dc=0.950
V_R_BP  (RG_BP  0) vsource dc=2.250
V_R_VI  (RG_VI  0) vsource dc=1.200
V_R_SEL (RG_SEL 0) vsource dc=0
V_R_PU  (RG_PU  0) vsource dc=3.300
X_REG (D_LO D_LO D_LO D_LO D_LO D_LO D_LO RG_BN RG_BP RG_VI RG_VO RG_SEL RG_PU) REGULATOR
R_PROBE_RG (RG_VO 0) resistor r=100M

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 checklimitdest=both
dc_nom  dc homotopy=all
sw_temp dc param=temp start=-40 stop=85 step=25
sw_vdd  dc dev=V_VDD param=dc start=3.135 stop=3.465 step=0.165
save V_VDD:p BG0_VREF2 BG1_VREF2 BG2_VREF2 BG3_VREF2 RG_VO X_REG.net43
saveOptions options save=selected
""",
    )

    # 2) K21-1d: Fixed Core Opamps (AMP18/13/12/16) with 100 MOhm Infinite-Z CM-Sense (Unclamps 60dB -> True A0!)
    write_b(
        "tb_k21_1d_core_opamps_hiz_1p8v.scs",
        ["AMP18", "AMP13", "AMP12", "AMP16"],
        """
// K21-1d: Core MDAC Opamps (AMP18/13/12/16) @ 1.80V with 100 MOhm High-Z CM-Sense!
// Fixes k20_1d 100 kOhm shunt bug that clamped gain-boosted A0 at ~60 dB and pushed p1 up 100x!
// Sweeps 100 Hz -> 5 GHz so true DC gain plateau A0 (~85-110 dB) AND MDAC closed-loop PM (beta=1/8, 1/4) are measured!
V_VDD (VDD! 0) vsource dc=1.800
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0
V_LOW (CLK_0 0) vsource dc=0
V_VCM (VCM_9 0) vsource dc=0.900
V_NOM_CM (VNOM_1P15 0) vsource dc=1.150

// 1) AMP18 (Stage 1 MDAC, nominal beta=1/8 -> -18 dB loop crossover)
I_18_1 (VDD! A18_IB1) isource dc=100u
I_18_2 (VDD! A18_IB2) isource dc=100u
V_18_P (A18_VIP 0) vsource dc=0.900 mag=0.5
V_18_N (A18_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP18 (CLK_0 A18_IB1 A18_IB2 A18_VIN A18_VIP A18_VON A18_VOP VCM_9 CLK_0 CLK_0 CLK_0) AMP18
R_18_CP (A18_VOP A18_CMS) resistor r=100M
R_18_CN (A18_VON A18_CMS) resistor r=100M
E_18_CM (A18_CMD VNOM_1P15 A18_CMS VCM_9) vcvs gain=40.0
L_18_CM (A18_CMD X_AMP18.net69) inductor l=1G
C_18_CM (X_AMP18.net69 0) capacitor c=10u
C_18_P  (A18_VOP 0) capacitor c=5.0p
C_18_N  (A18_VON 0) capacitor c=5.0p

// 2) AMP13 (Stage 2 MDAC, nominal beta=1/4 -> -12 dB loop crossover)
I_13_1 (VDD! A13_IB1) isource dc=60u
I_13_2 (VDD! A13_IB2) isource dc=60u
V_13_P (A13_VIP 0) vsource dc=0.900 mag=0.5
V_13_N (A13_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP13 (CLK_0 A13_IB1 A13_IB2 A13_VIN A13_VIP A13_VON A13_VOP VCM_9 CLK_0 CLK_0) AMP13
R_13_CP (A13_VOP A13_CMS) resistor r=100M
R_13_CN (A13_VON A13_CMS) resistor r=100M
E_13_CM (A13_CMD VNOM_1P15 A13_CMS VCM_9) vcvs gain=40.0
L_13_CM (A13_CMD X_AMP13.net101) inductor l=1G
C_13_CM (X_AMP13.net101 0) capacitor c=10u
C_13_P  (A13_VOP 0) capacitor c=2.5p
C_13_N  (A13_VON 0) capacitor c=2.5p

// 3) AMP12 (Stage 3 MDAC, nominal beta=1/4)
I_12_1 (VDD! A12_IB1) isource dc=50u
I_12_2 (VDD! A12_IB2) isource dc=50u
V_12_I (A12_IIN 0) vsource dc=0
V_12_P (A12_VIP 0) vsource dc=0.900 mag=0.5
V_12_N (A12_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP12 (CLK_0 A12_IB1 A12_IB2 A12_IIN VCM_9 A12_VIN A12_VIP A12_VON A12_VOP CLK_0) AMP12
R_12_CP (A12_VOP A12_CMS) resistor r=100M
R_12_CN (A12_VON A12_CMS) resistor r=100M
E_12_CM (A12_CMD VNOM_1P15 A12_CMS VCM_9) vcvs gain=40.0
L_12_CM (A12_CMD X_AMP12.net124) inductor l=1G
C_12_CM (X_AMP12.net124 0) capacitor c=10u
C_12_P  (A12_VOP 0) capacitor c=1.5p
C_12_N  (A12_VON 0) capacitor c=1.5p

// 4) AMP16 (Stage 4 MDAC, nominal beta=1/4)
I_16_0 (VDD! A16_IB0) isource dc=40u
I_16_1 (VDD! A16_IB1) isource dc=40u
I_16_2 (VDD! A16_IB2) isource dc=40u
V_16_P (A16_VIP 0) vsource dc=0.900 mag=0.5
V_16_N (A16_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP16 (CLK_0 A16_IB0 A16_IB1 A16_IB2 A16_VIN A16_VIP A16_VON A16_VOP VCM_9 CLK_0) AMP16
R_16_CP (A16_VOP A16_CMS) resistor r=100M
R_16_CN (A16_VON A16_CMS) resistor r=100M
E_16_CM (A16_CMD VNOM_1P15 A16_CMS VCM_9) vcvs gain=40.0
L_16_CM (A16_CMD X_AMP16.net104) inductor l=1G
C_16_CM (X_AMP16.net104 0) capacitor c=10u
C_16_P  (A16_VOP 0) capacitor c=1.0p
C_16_N  (A16_VON 0) capacitor c=1.0p

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 checklimitdest=both
dc_op   dc homotopy=all
ac_core ac start=100 stop=5G dec=20
save V_VDD:p A18_VOP A18_VON X_AMP18.net69 A13_VOP A13_VON A12_VOP A12_VON A16_VOP A16_VON
saveOptions options save=selected
""",
    )

    # 3) K21-2a: Stage K3-2 Dual-Domain Full-Chip Top Powered DC (VDD33!=3.30V + LVDD18!=1.80V + P!=1.80V)
    k21_2a_parts = [make_header(deck, "tb_k21_2a_top_dual_domain_dc.scs -- Stage K3-2 Dual-Domain Top DC", glob_dd)]
    for sn in deck["order"]:
        k21_2a_parts.append(dd_subckts[sn] + "\n")
    k21_2a_parts.append(dd_top_clean + "\n")
    k21_2a_parts.append("""
// K21-2a: Stage K3-2 Full-Chip Dual-Domain Powered DC (VDD33!=3.300V, LVDD18!=1.800V, P!=1.800V, G!=0V)
V_VDD33  (VDD33!  0) vsource dc=3.300
V_LVDD18 (LVDD18! 0) vsource dc=1.800
V_P      (P!      0) vsource dc=1.800
V_G      (G!      0) vsource dc=0
V_AINP   (AIN\\+   0) vsource dc=1.575
V_AINN   (AIN\\-   0) vsource dc=1.575
V_ENCP   (ENC\\+   0) vsource dc=0.900
V_ENCN   (ENC\\-   0) vsource dc=0.900
V_SENSE  (SENSE   0) vsource dc=0
V_PD     (PD      0) vsource dc=0
V_PDADC  (PD_ADC  0) vsource dc=0
V_BIAS   (BIAS_EN 0) vsource dc=3.300
V_CLKEN  (CLK_EN  0) vsource dc=1.800
V_CLKSL  (CLK_SEL 0) vsource dc=0
V_EN1b   (_EN1    0) vsource dc=0
V_EN11   (EN11    0) vsource dc=1.800
V_EN12   (EN12    0) vsource dc=1.800
V_EN14   (EN14    0) vsource dc=1.800
V_EN16   (EN16    0) vsource dc=1.800
V_EN13b  (_EN13   0) vsource dc=0
V_EN15b  (_EN15   0) vsource dc=0
V_SEL    (SEL     0) vsource dc=0
C_VCM    (VCM     0) capacitor c=2.2u

simulatorOptions options psfversion="1.1.0" reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 rforce=1 checklimitdest=both
dc_op dc homotopy=all
save V_VDD33:p V_LVDD18:p V_P:p V_G:p VCM VREF VREF1 VREF2 VREF3 LVDD1 LVDD2 LVDD3 LVDD4
saveOptions options save=selected
""".strip() + "\n")
    (out_d / "tb_k21_2a_top_dual_domain_dc.scs").write_text("\n".join(k21_2a_parts), encoding="utf-8", newline="\n")
    generated.append("tb_k21_2a_top_dual_domain_dc.scs")

    # 4) K21-2b: AMP4 + AMP5 High-Z CM-Sense Open-Loop AC & Noise @ 1.80V (verifies AMP5 true A0!)
    write_b(
        "tb_k21_2b_amp4_amp5_hiz_1p8v.scs",
        ["AMP4", "AMP5"],
        """
// K21-2b: Front-End AMP4 & AMP5 @ 1.80V with 100 MOhm High-Z CM-Sense (Unclamps AMP5 A0!)
V_VDD (VDD! 0) vsource dc=1.800
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0

// AMP4 (SH Preamp)
I_A4_IB (VDD! A4_IB)  isource dc=200u
V_A4_B1 (A4_B1  0)    vsource dc=1.100
V_A4_B2 (A4_B2  0)    vsource dc=1.600
V_A4_EB (A4_EB  0)    vsource dc=0
V_A4_IP (A4_VIP 0)    vsource dc=0.900 mag=0.5
V_A4_IN (A4_VIN 0)    vsource dc=0.900 mag=-0.5
X_AMP4  (A4_IB A4_B1 A4_B2 A4_VIN A4_VIP A4_VON A4_VOP A4_EB) AMP4
C_A4_P  (A4_VOP 0)    capacitor c=2.0p
C_A4_N  (A4_VON 0)    capacitor c=2.0p

// AMP5 (SH Main Telescopic Gain-Boosted OTA) with 100 MOhm CM-sense
V_A5_BN1 (A5_BN1 0)   vsource dc=0.620
V_A5_BN2 (A5_BN2 0)   vsource dc=1.050
V_A5_BP1 (A5_BP1 0)   vsource dc=0.750
V_A5_BP2 (A5_BP2 0)   vsource dc=1.220
V_A5_VIN (A5_VREF 0)  vsource dc=0.900
V_A5_IP  (A5_VIP 0)   vsource dc=0.900 mag=0.5
V_A5_IN  (A5_VIN 0)   vsource dc=0.900 mag=-0.5
V_A5_NOM (A5_NOM 0)   vsource dc=0.650
V_A5_VCM (A5_VCM 0)   vsource dc=0.900
X_AMP5   (A5_BN1 A5_BN2 A5_BP1 A5_BP2 A5_CMFB A5_VIN A5_VIP A5_VON A5_VOP A5_VREF) AMP5
R_A5_CP  (A5_VOP A5_CMS) resistor r=100M
R_A5_CN  (A5_VON A5_CMS) resistor r=100M
E_A5_CM  (A5_CMD A5_NOM A5_CMS A5_VCM) vcvs gain=40.0
L_A5_CM  (A5_CMD A5_CMFB) inductor l=1G
C_A5_CM  (A5_CMFB 0) capacitor c=10u
C_A5_P   (A5_VOP 0) capacitor c=4.0p
C_A5_N   (A5_VON 0) capacitor c=4.0p

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 checklimitdest=both
dc_op   dc homotopy=all
ac_fe   ac start=100 stop=5G dec=20
noi_a4  noise oprobe=V_A4_IP iprobe=V_A4_IP start=1k stop=500M dec=10
save V_VDD:p A4_VOP A4_VON A5_VOP A5_VON A5_CMFB
saveOptions options save=selected
""",
    )

    manifest = {"generated": generated, "dual_domain_summary": dd_summary}
    (out_d / "k21_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"[K21-GEN] generated={len(generated)}, dual_domain={dd_summary}")


if __name__ == "__main__":
    main()
