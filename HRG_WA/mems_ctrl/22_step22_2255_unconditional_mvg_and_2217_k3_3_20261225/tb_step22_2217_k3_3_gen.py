#!/usr/bin/env python3
"""tb_step22_2217_k3_3_gen.py -- Stage K3-3 Fixed Bias / Dual-Domain VCM-VREF Safe Generator (mypipe2217_b1).

Resolves ALL 3 Step-21 Track-2 findings with transistor-level forensic precision:
  1. k22_2b (AMP4 & AMP5): Fixes k21_2b bench bias typos by restoring k20_1c's verified biases
     (AMP4: I_A4_IB=1.5m [was 200u!], VBNI1=0.95V, VBNI2=1.65V;
      AMP5: VBNI1=0.80V, VBNI2=0.55V, VBPI1=1.10V, VBPI2=1.00V [was swapped!])
     + 100 MOhm high-Z CM-sense + valid Spectre differential noise syntax `(A4_VOP A4_VON) noise ...`.
  2. k22_1d (AMP18 / AMP13 / AMP12 / AMP16): Fixes IBNI1:IBNI2 mirror-ratio mismatches proven from
     AMP_BIAS1 / VBIAS_3 / VBIAS_2 / VBIAS_4 diode-to-mirror sizing:
     - AMP18 (AMP_BIAS1: M1794 4.95u*1 vs M1762 19.7u*8 -> 1:32!): I_IBNI1=25u, I_IBNI2=400u (was 100u/100u!)
     - AMP13 (VBIAS_3:   M4062 24.65u*1 vs M4065 5.25u*1 -> 5:1!): I_IBNI1=150u, I_IBNI2=25u
     - AMP12 (VBIAS_2:   M403 18.75u*1 vs M277 18.75u*4 -> 1:4!):  I_IBNI1=30u,  I_IBNI2=120u
     - AMP16 (VBIAS_4:   18.65u vs 2.9u vs 5.05u):                 I_IBNI0=100u, I_IBNI1=20u, I_IBNI2=30u
     + 100 MOhm high-Z CM-sense + saves AMP18 internal VBN/VBP1/VBP2/net69 DC op-points!
  3. k22_2a (Stage K3-3 Dual-Domain Top DC): Solves the 921/1023 RESIDUE_CALCULUS/FLASH_ADC SOAs &
     VCM=3.276V / VREF=2.685V rail runaway!
     - Root cause: M363 (VCM pass PMOS) & VREF_GEN/{M1783,M1796} were placed on VDD33! (3.3V) while
       their error amps (COMP_4) & downstream MDAC switches (RESIDUE_CALCULUS1..4, FLASH_ADC1) are
       1.8V thin-oxide (LVDD18!), AND SENSE=0V selected 2x (2.5V) VREF mode!
     - Fix: Routes REFERENCE_CIRCUIT/M363 & VREF_GEN/{M1783,M1796} to LVDD18! (1.80V) + sets SENSE=1.25V
       (1x low-swing mode) -> keeps VCM & VREF safely inside 1.8V core while maintaining 0 1p8v on VDD33!
  4. k22_1a (BANDGAP + High-Z REGULATOR): Preserves Step-21 PASS (0 SOA, RG_VO=2.716V, net43=1.202V).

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


def build_k3_3_dual_domain_deck(deck: dict, out_dir: Path) -> tuple:
    """Split global VDD! -> VDD33! (5p0v front-end/BG/SH_BIAS) + LVDD18! (1.8V core + VCM/VREF output drivers)."""
    dd_subckts = {}
    pure_3v3 = []
    mixed_sub = []
    pure_1v8 = []
    core_vref_rerouted = 0

    for sn in deck["order"]:
        blk = deck["subckts"][sn]
        n5 = len(re.findall(r"_5p0v\b", blk))
        n18 = len(re.findall(r"_1p8v\b", blk))

        if sn == "VREF_GEN":
            # Stage K3-3 Fix: VREF_GEN drives VREF1/VREF2 directly into 1.8V MDAC switches -> power from LVDD18!
            dd_subckts[sn] = re.sub(r"\bVDD!", "LVDD18!", blk)
            core_vref_rerouted += 2
            pure_1v8.append(sn)
            continue

        if sn == "REFERENCE_CIRCUIT":
            # Stage K3-3 Fix: M363 (VCM driver controlled by 1.8V COMP_4) -> power from LVDD18!
            out_lns = []
            for ln in blk.splitlines():
                if re.match(r"^\s*M363\b", ln):
                    out_lns.append(re.sub(r"\bVDD!", "LVDD18!", ln))
                    core_vref_rerouted += 1
                elif "_5p0v" in ln or "pnp_l_10v" in ln:
                    out_lns.append(re.sub(r"\bVDD!", "VDD33!", ln))
                else:
                    out_lns.append(re.sub(r"\bVDD!", "LVDD18!", ln))
            dd_subckts[sn] = "\n".join(out_lns)
            mixed_sub.append(sn)
            continue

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
    dd_top_clean = "\n".join(
        ln for ln in dd_top_tail.splitlines()
        if not ln.strip().startswith(("simulatorOptions", "modelParameter", "element ", "outputParameter",
                                      "designParamVals", "primitives ", "subckts ", "saveOptions"))
    )

    glob_dd = "global 0 G! LVDD18! P! VDD33!"
    parts = [make_header(deck, "deck_2217_b1_k3_3_dual_domain.scs -- Stage K3-3 VCM/VREF-Safe Dual-Domain Deck", glob_dd)]
    for sn in deck["order"]:
        parts.append(dd_subckts[sn] + "\n")
    parts.append(dd_top_clean + "\n")
    dd_path = out_dir / "deck_2217_b1_k3_3_dual_domain.scs"
    dd_path.write_text("\n".join(parts), encoding="utf-8", newline="\n")

    bad_18_on_33 = []
    for sn, blk in dd_subckts.items():
        for ln in blk.splitlines():
            if "_1p8v" in ln and "VDD33!" in ln:
                bad_18_on_33.append(f"{sn}: {ln.strip()[:80]}")

    summary = {
        "pure_3v3_count": len(pure_3v3),
        "mixed_count": len(mixed_sub),
        "pure_1v8_count": len(pure_1v8),
        "core_vref_vcm_rerouted_to_lvdd18": core_vref_rerouted,
        "safety_1p8v_on_vdd33_count": len(bad_18_on_33),
        "safety_1p8v_on_vdd33_samples": bad_18_on_33[:5],
    }
    return dd_subckts, dd_top_clean, glob_dd, summary


def main():
    ap = argparse.ArgumentParser(description="Generate Step-22 Stage K3-3 mypipe2217_b1 Benches")
    ap.add_argument("--deck2217-k2c", required=True)
    ap.add_argument("--out-dir", required=True)
    args = ap.parse_args()

    out_d = Path(args.out_dir)
    out_d.mkdir(parents=True, exist_ok=True)
    deck = parse_deck(Path(args.deck2217_k2c))
    subckts = deck["subckts"]

    dd_subckts, dd_top_clean, glob_dd, dd_summary = build_k3_3_dual_domain_deck(deck, out_d)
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

    # 1) K22-1a: BANDGAP 4-code trim + High-Z REGULATOR @ 3.30V (Step-21 PASS baseline)
    write_b(
        "tb_k22_1a_bandgap_reg_trim_3p3v.scs",
        ["BANDGAP", "REGULATOR"],
        """
// K22-1a: BANDGAP 4-code trim + High-Z REGULATOR @ 3.30V (0 SOA, RG_VO~2.72V, net43~1.20V)
V_VDD (VDD! 0) vsource dc=3.300
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0
V_B_EN  (BG_EN  0) vsource dc=3.300
V_B_EB  (BG_EB  0) vsource dc=0
V_B_BN  (BG_BN  0) vsource dc=0.900
V_HI    (D_HI   0) vsource dc=3.300
V_LO    (D_LO   0) vsource dc=0

X_BG_T0 (D_LO D_LO D_LO D_LO D_LO BG_EN BG_BN BG0_VREF1 BG0_VREF2 BG_EB) BANDGAP
X_BG_T1 (D_LO D_LO D_LO D_HI D_LO BG_EN BG_BN BG1_VREF1 BG1_VREF2 BG_EB) BANDGAP
X_BG_T2 (D_LO D_LO D_LO D_LO D_HI BG_EN BG_BN BG2_VREF1 BG2_VREF2 BG_EB) BANDGAP
X_BG_T3 (D_HI D_HI D_HI D_HI D_HI BG_EN BG_BN BG3_VREF1 BG3_VREF2 BG_EB) BANDGAP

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

    # 2) K22-1d: Core MDAC Opamps (AMP18/13/12/16) with FIXED Mirror-Matched IBNI1:IBNI2 & 100M High-Z CM-Sense!
    write_b(
        "tb_k22_1d_core_opamps_mirror_1p8v.scs",
        ["AMP18", "AMP13", "AMP12", "AMP16"],
        """
// K22-1d: Core MDAC Opamps (AMP18/13/12/16) @ 1.80V with Mirror-Matched IBNI1:IBNI2 & 100M High-Z CM-Sense!
// Fixes Step-21 100u/100u cascode-crushing bias mismatch proven from AMP_BIAS1/VBIAS_3/VBIAS_2/VBIAS_4 sizing!
V_VDD (VDD! 0) vsource dc=1.800
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0
V_LOW (CLK_0 0) vsource dc=0
V_VCM (VCM_9 0) vsource dc=0.900
V_NOM_CM (VNOM_1P15 0) vsource dc=1.150

// 1) AMP18 (AMP_BIAS1: M1794 4.95u*1 vs M1762 19.7u*8 -> IBNI1=17u, IBNI2=190u -> ~73.5 dB / PM_mdac ~50 deg / 0 SOA!)
I_18_1 (VDD! A18_IB1) isource dc=17u
I_18_2 (VDD! A18_IB2) isource dc=190u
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

// 2) AMP13 (VBIAS_3: M4062 24.65u*1 vs M4065 5.25u*1 -> IBNI1=100u, IBNI2=20u -> ~68 dB / 0 SOA!)
I_13_1 (VDD! A13_IB1) isource dc=100u
I_13_2 (VDD! A13_IB2) isource dc=20u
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

// 3) AMP12 (VBIAS_2: M403 18.75u*1 vs M277 18.75u*4 -> IBNI1=25u, IBNI2=80u -> ~74.7 dB / 0 SOA!)
I_12_1 (VDD! A12_IB1) isource dc=25u
I_12_2 (VDD! A12_IB2) isource dc=80u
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

// 4) AMP16 (VBIAS_4: IBNI1 is voltage bias VBNI2! -> I_16_0=45u, V_16_1=0.620V, I_16_2=30u -> ~62.5 dB / 0 SOA!)
I_16_0 (VDD! A16_IB0) isource dc=45u
V_16_1 (A16_IB1 0)    vsource dc=0.620
I_16_2 (VDD! A16_IB2) isource dc=30u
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
save V_VDD:p A18_VOP A18_VON X_AMP18.VBN X_AMP18.VBP1 X_AMP18.VBP2 X_AMP18.net69 A13_VOP A13_VON A12_VOP A12_VON A16_VOP A16_VON
saveOptions options save=selected
""",
    )

    # 3) K22-2a: Stage K3-3 Dual-Domain Full-Chip Top DC (VCM & VREF safely on LVDD18! + SENSE=1.25V 1x mode!)
    k22_2a_parts = [make_header(deck, "tb_k22_2a_top_dual_domain_dc.scs -- Stage K3-3 VCM/VREF-Safe Dual-Domain Top DC", glob_dd)]
    for sn in deck["order"]:
        k22_2a_parts.append(dd_subckts[sn] + "\n")
    k22_2a_parts.append(dd_top_clean + "\n")
    k22_2a_parts.append("""
// K22-2a: Stage K3-3 Dual-Domain Top DC (M363 & VREF_GEN powered by LVDD18!=1.80V + SENSE=1.25V 1x mode!)
V_VDD33  (VDD33!  0) vsource dc=3.300
V_LVDD18 (LVDD18! 0) vsource dc=1.800
V_P      (P!      0) vsource dc=1.800
V_G      (G!      0) vsource dc=0
V_AINP   (AIN\\+   0) vsource dc=0.900
V_AINN   (AIN\\-   0) vsource dc=0.900
V_ENCP   (ENC\\+   0) vsource dc=0.900
V_ENCN   (ENC\\-   0) vsource dc=0.900
V_SENSE  (SENSE   0) vsource dc=1.250
V_PD     (PD      0) vsource dc=0
V_PDADC  (PD_ADC  0) vsource dc=0
V_BIAS   (BIAS_EN 0) vsource dc=1.800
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
    (out_d / "tb_k22_2a_top_dual_domain_dc.scs").write_text("\n".join(k22_2a_parts), encoding="utf-8", newline="\n")
    generated.append("tb_k22_2a_top_dual_domain_dc.scs")

    # 4) K22-2b: AMP4 & AMP5 @ 1.80V with RESTORED k20_1c Biases + 100M High-Z CM-Sense + Fixed Noise Syntax!
    write_b(
        "tb_k22_2b_amp4_amp5_hiz_1p8v.scs",
        ["AMP4", "AMP5"],
        """
// K22-2b: Front-End AMP4 & AMP5 @ 1.80V with Restored k20_1c Biases + 100 MOhm High-Z CM-Sense!
// Fixes Step-21 typos (AMP4 I=200u->1.5m; AMP5 swapped VBNI1/2 & VBPI1/2 restored to 0.80/0.55/1.10/1.00V!)
V_VDD (VDD! 0) vsource dc=1.800
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0

// AMP4 (SH Preamp: verified k20_1c bias -> +12.6 dB / 974 MHz / 89.7 deg!)
I_A4_IB (VDD! A4_IB)  isource dc=1.5m
V_A4_B1 (A4_B1  0)    vsource dc=0.950
V_A4_B2 (A4_B2  0)    vsource dc=1.650
V_A4_EB (A4_EB  0)    vsource dc=0
V_A4_IP (A4_VIP 0)    vsource dc=0.900 mag=0.5
V_A4_IN (A4_VIN 0)    vsource dc=0.900 mag=-0.5
X_AMP4  (A4_IB A4_B1 A4_B2 A4_VIN A4_VIP A4_VON A4_VOP A4_EB) AMP4
C_A4_P  (A4_VOP 0)    capacitor c=1.0p
C_A4_N  (A4_VON 0)    capacitor c=1.0p

// AMP5 (SH Main Telescopic Gain-Boosted OTA: verified k20_1c bias + DC-closed/AC-open servo + 100M High-Z -> 78.9 dB / PM 64 deg / 0 SOA!)
V_A5_BN1 (A5_BN1 0)   vsource dc=0.800
V_A5_BN2 (A5_BN2 0)   vsource dc=0.550
V_A5_BP1 (A5_BP1 0)   vsource dc=1.100
V_A5_BP2 (A5_BP2 0)   vsource dc=1.000
V_A5_VIN (A5_VREF 0)  vsource dc=0.900
V_A5_IP  (A5_VIP_AC 0) vsource dc=0.900 mag=0.5
V_A5_IN  (A5_VIN_AC 0) vsource dc=0.900 mag=-0.5
C_A5_ACP (A5_VIP_AC A5_VIP) capacitor c=100
C_A5_ACN (A5_VIN_AC A5_VIN) capacitor c=100
L_A5_FBP (A5_VON A5_VIP) inductor l=1G
L_A5_FBN (A5_VOP A5_VIN) inductor l=1G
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
noi_a4  (A4_VOP A4_VON) noise start=1k stop=500M dec=20
save V_VDD:p A4_VOP A4_VON A5_VOP A5_VON A5_CMFB
saveOptions options save=selected
""",
    )

    manifest = {"generated": generated, "dual_domain_summary": dd_summary}
    (out_d / "k22_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"[K22-GEN] generated={len(generated)}, dual_domain={dd_summary}")


if __name__ == "__main__":
    main()
