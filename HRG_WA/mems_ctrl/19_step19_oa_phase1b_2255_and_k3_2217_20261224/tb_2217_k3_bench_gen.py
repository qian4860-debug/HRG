#!/usr/bin/env python3
"""tb_2217_k3_bench_gen.py -- Track 2 Stage K3-0 & K3-1 Launch Bench Generator for mypipe2217_b1 (16-bit).

Directly addresses the 3 fatal mypipe2217_b1 findings from the 2026-12-24 audit:
  - F5: Replaces unpowered 0V `S1-5a` with REAL powered Top DC benches (`K3-0a` @ 1.8V unified-safe & `K3-0b` @ 3.3V SOA audit).
  - F8: Tests the 3.3V (`VDD!`) vs 1.8V (`1p8v` core) supply-domain collision explicitly with `checklimitdest=both`.
  - F9: Audits the 762/906 clobbered 2u/2u (1kohm) resistors & 41 clamped-4u MIM caps (`k2c_2217_static_audit.json`),
        and launches Stage K3-1 standalone benches for BANDGAP/REGULATOR, SH_BIAS/SH_CMFB, AMP4/AMP5, and AMP18/13/12/16!

Pure Python 3 stdlib, LF line endings, zero OA mutation.
"""
import argparse
import json
import re
from pathlib import Path

PDK_SOA_LINE = 'include "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs"'


def parse_deck_subckts(txt: str) -> tuple:
    """Split deck into (header, dict_of_subckts, top_section)."""
    first_sc = re.search(r"^subckt\s+", txt, re.M)
    last_ends = list(re.finditer(r"^ends\s+\S+", txt, re.M))
    if not first_sc or not last_ends:
        raise RuntimeError("Invalid Spectre deck: missing subckt/ends blocks!")
    header = txt[: first_sc.start()]
    top_sec = txt[last_ends[-1].end() :]
    subckts = {}
    for m in re.finditer(r"(?ms)^subckt\s+(\S+)\s+([^\n]*)\n(.*?)^ends\s+\1\b", txt):
        subckts[m.group(1)] = {"ports": m.group(2).strip(), "full": m.group(0), "body": m.group(3)}
    return header, subckts, top_sec


def collect_deps(subckts: dict, roots: list) -> list:
    """Topological dependency collector for a list of root subcircuit names."""
    visited = set()
    order = []

    def dfs(name: str):
        if name in visited or name not in subckts:
            return
        visited.add(name)
        joined = re.sub(r"\\\n\s*", " ", subckts[name]["body"])
        for ln in joined.splitlines():
            m = re.match(r"^\s*\S+\s+\([^)]*\)\s+(\S+)", ln)
            if m and m.group(1) in subckts and m.group(1) != name:
                dfs(m.group(1))
        order.append(name)

    for r in roots:
        dfs(r)
    return order


def ensure_soa_header(header: str) -> str:
    if "1830AN18BA_Rev3p10p0_SOA.scs" not in header:
        lines = header.splitlines()
        ins = 0
        for i, ln in enumerate(lines):
            if "1830AN18BA_Rev3p10p0.scs" in ln:
                ins = i + 1
        lines.insert(ins, PDK_SOA_LINE)
        header = "\n".join(lines) + "\n"
    return header


def static_audit_2217(txt: str, subckts: dict, out_json: Path) -> dict:
    """Machine-audit deck_2217_b1_step15.scs for F8 (1p8v on VDD!) and F9 (clobbered 2u/2u res & 4u MIM)."""
    clamped_caps = []
    clobbered_res = {}
    vdd_1p8v_cells = {}
    total_res = 0
    total_res_2u = 0
    total_caps = 0

    for name, info in sorted(subckts.items()):
        body = info["body"]
        n18 = len(re.findall(r"\b[np]ch_\S*_1p8v\b", body))
        n50 = len(re.findall(r"\b[np]ch_\S*_5p0v\b", body))
        if n18 > 0 and "VDD!" in body:
            vdd_1p8v_cells[name] = {"mos_1p8v": n18, "mos_5p0v": n50}
        for cm in re.finditer(r"^\s*(\S+)\s+\([^)]*\)\s+cap_mim_m3m4_1f\s+l=([0-9.]+)u\s+w=([0-9.]+)u", body, re.M):
            total_caps += 1
            if abs(float(cm.group(2)) - 4.0) < 0.05 or abs(float(cm.group(3)) - 4.0) < 0.05:
                clamped_caps.append({"subckt": name, "inst": cm.group(1), "l_u": cm.group(2), "w_u": cm.group(3)})
        r_all = re.findall(r"^\s*(\S+)\s+\([^)]*\)\s+(res_\S+)\s+(.*)$", body, re.M)
        r_2u = sum(1 for _, _, p in r_all if "segL=2.000u segW=2.000u" in p)
        total_res += len(r_all)
        total_res_2u += r_2u
        if r_2u > 0:
            clobbered_res[name] = {"total_res": len(r_all), "clobbered_2u_1k": r_2u}

    audit = {
        "total_subckts": len(subckts),
        "total_1p8v_mos": len(re.findall(r"\b[np]ch_\S*_1p8v\b", txt)),
        "total_5p0v_mos": len(re.findall(r"\b[np]ch_\S*_5p0v\b", txt)),
        "total_caps": total_caps,
        "clamped_4u_caps_count": len(clamped_caps),
        "clamped_4u_caps": clamped_caps,
        "total_resistors": total_res,
        "clobbered_2u_1k_resistors": total_res_2u,
        "clobbered_res_pct": round(100.0 * total_res_2u / max(total_res, 1), 1),
        "clobbered_res_by_subckt_top20": sorted(clobbered_res.items(), key=lambda kv: -kv[1]["clobbered_2u_1k"])[:20],
        "subckts_with_1p8v_on_VDD_count": len(vdd_1p8v_cells),
        "subckts_with_1p8v_on_VDD_top20": sorted(vdd_1p8v_cells.items(), key=lambda kv: -kv[1]["mos_1p8v"])[:20],
    }
    out_json.write_text(json.dumps(audit, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    return audit


def build_k3_0_top_dc(full_deck_txt: str, vdd_val: float, tag: str) -> str:
    """Build REAL POWERED full-chip mypipe2217_b1 Top DC + SOA audit bench (closes F5 & exposes F8!)."""
    txt = ensure_soa_header(full_deck_txt)
    # Strip trailing dc/simulatorOptions/saveOptions so we append cleanly
    cut = txt.find("simulatorOptions options")
    if cut < 0:
        raise RuntimeError("Missing simulatorOptions in deck_2217_b1!")
    base = txt[:cut]

    vcm = round(vdd_val * 0.477, 3)  # 1.575V @ 3.3V, 0.859V @ 1.8V
    v_enc = round(vdd_val * 0.485, 3)
    stim = f"""
// K3-0 ({tag}): REAL POWERED Full-Chip mypipe2217_b1 Top DC + Dual-Domain SOA Audit
// Supplies: VDD!={vdd_val:.3f}V, P!=1.800V, G!=0V (LTC2217.pdf: VDD=3.3V, VCM=1.575V, SENSE=VDD)
V_VDD   (VDD!   0) vsource dc={vdd_val:.3f}
V_P     (P!     0) vsource dc=1.800
V_G     (G!     0) vsource dc=0

// Normal active mode control pins (LTC2217.pdf p.14: SHDN=0, SENSE=VDD internal ref, AIN=VCM, ENC=1.6V)
V_AINP  (AIN\\+  0) vsource dc={vcm:.3f}
V_AINN  (AIN\\-  0) vsource dc={vcm:.3f}
V_ENCP  (ENC\\+  0) vsource dc={v_enc:.3f}
V_ENCN  (ENC\\-  0) vsource dc={v_enc:.3f}
V_SENSE (SENSE  0) vsource dc={vdd_val:.3f}
V_PD    (PD     0) vsource dc=0
V_PDADC (PD_ADC 0) vsource dc=0
V_BIAS  (BIAS_EN 0) vsource dc={vdd_val:.3f}
V_CLKEN (CLK_EN 0) vsource dc={vdd_val:.3f}
V_CLKSL (CLK_SEL 0) vsource dc=0
V_EN1b  (_EN1   0) vsource dc=0
V_EN11  (EN11   0) vsource dc={vdd_val:.3f}
V_EN12  (EN12   0) vsource dc={vdd_val:.3f}
V_EN14  (EN14   0) vsource dc={vdd_val:.3f}
V_EN16  (EN16   0) vsource dc={vdd_val:.3f}
V_EN13b (_EN13  0) vsource dc=0
V_EN15b (_EN15  0) vsource dc=0
V_SEL   (SEL    0) vsource dc=0
C_VCM   (VCM    0) capacitor c=2.2u

simulatorOptions options psfversion="1.1.0" reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 rforce=1 maxnotes=5 maxwarns=5 checklimitdest=both
dc_op dc homotopy=all
save V_VDD:p V_P:p V_G:p VCM VREF VREF1 VREF2 VREF3 LVDD1 LVDD2 LVDD3 LVDD4
saveOptions options save=selected
"""
    return base + stim


def build_k3_1a_bandgap_reg(header: str, subckts: dict) -> str:
    """Standalone BANDGAP + REGULATOR DC, Tempco (-40..85C), Line Reg (3.135..3.465V) at VDD!=3.3V (5p0v domain)."""
    deps = collect_deps(subckts, ["BANDGAP", "REGULATOR"])
    defs = "\n\n".join(subckts[d]["full"] for d in deps)
    body = """
// K3-1a: mypipe2217_b1 BANDGAP + REGULATOR Standalone DC / Tempco / Line Reg (VDD!=3.3V, 5p0v domain)
// Benchmarks against LTC2217.pdf: internal 2.5V bandgap, VDD=3.135..3.465V, -40..85C
parameters vdd_bg=3.300
V_VDD (VDD! 0) vsource dc=vdd_bg
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0

// 1) BANDGAP: subckt BANDGAP ADJ0 ADJ1 ADJ2 ADJ3 ADJ4 EN VBNI VREF1 VREF2 _EN
V_BG_A0 (BG_A0 0) vsource dc=0
V_BG_A1 (BG_A1 0) vsource dc=0
V_BG_A2 (BG_A2 0) vsource dc=0
V_BG_A3 (BG_A3 0) vsource dc=0
V_BG_A4 (BG_A4 0) vsource dc=0
V_BG_EN (BG_EN 0) vsource dc=vdd_bg
V_BG_EB (BG_EB 0) vsource dc=0
V_BG_VB (BG_VB 0) vsource dc=1.200
X_BG (BG_A0 BG_A1 BG_A2 BG_A3 BG_A4 BG_EN BG_VB BG_VREF1 BG_VREF2 BG_EB) BANDGAP
R_BG_L1 (BG_VREF1 0) resistor r=100k
R_BG_L2 (BG_VREF2 0) resistor r=100k

// 2) REGULATOR: subckt REGULATOR ADJ0 ADJ1 ADJ2 ADJ3 ADJ4 ADJ5 ADJ6 VBNI VBPI VI VO VO_SEL _PU
V_RG_A0 (RG_A0 0) vsource dc=0
V_RG_A1 (RG_A1 0) vsource dc=0
V_RG_A2 (RG_A2 0) vsource dc=0
V_RG_A3 (RG_A3 0) vsource dc=0
V_RG_A4 (RG_A4 0) vsource dc=0
V_RG_A5 (RG_A5 0) vsource dc=0
V_RG_A6 (RG_A6 0) vsource dc=0
V_RG_BN (RG_BN 0) vsource dc=1.100
V_RG_BP (RG_BP 0) vsource dc=2.200
V_RG_VI (RG_VI 0) vsource dc=1.250
V_RG_SL (RG_SL 0) vsource dc=0
V_RG_PU (RG_PU 0) vsource dc=0
X_REG (RG_A0 RG_A1 RG_A2 RG_A3 RG_A4 RG_A5 RG_A6 RG_BN RG_BP RG_VI RG_VO RG_SL RG_PU) REGULATOR
R_RG_LD (RG_VO 0) resistor r=1k

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 checklimitdest=both
dc_nom  dc homotopy=all
dc_temp dc param=temp start=-40 stop=85 step=5
dc_line dc param=vdd_bg start=3.135 stop=3.465 step=0.033
save V_VDD:p BG_VREF1 BG_VREF2 RG_VO
saveOptions options save=selected
"""
    return ensure_soa_header(header) + "\n" + defs + "\n" + body


def build_k3_1b_sh_bias_cmfb(header: str, subckts: dict) -> str:
    """Standalone SH_BIAS + SH_CMFB operating-point & bias-generation bench (VDD!=3.3V, 5p0v domain)."""
    deps = collect_deps(subckts, ["SH_BIAS", "SH_CMFB"])
    defs = "\n\n".join(subckts[d]["full"] for d in deps)
    body = """
// K3-1b: mypipe2217_b1 SH_BIAS + SH_CMFB Front-End 3.3V (5p0v) Bias & CMFB Audit
V_VDD (VDD! 0) vsource dc=3.300
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0

// SH_BIAS: BIAS_EN IBNI1 IBNI2 VBNO1 VBNO2 VBPO1 VBPO2 V_OUT _EN
V_BEN (BIAS_EN 0) vsource dc=3.300
V_EB  (_EN     0) vsource dc=0
I_IB1 (VDD! IBNI1) isource dc=100u
I_IB2 (VDD! IBNI2) isource dc=100u
X_SHB (BIAS_EN IBNI1 IBNI2 VBNO1 VBNO2 VBPO1 VBPO2 SHB_VOUT _EN) SH_BIAS

// SH_CMFB: DUMMY_IN VBNI1 VBNI4 VCM VCMFB _EN
V_DUM (DUMMY_IN 0) vsource dc=1.575
V_VCM (VCM_REF  0) vsource dc=1.575
X_SHC (DUMMY_IN IBNI1 VBNO1 VCM_REF VCMFB_OUT _EN) SH_CMFB

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 checklimitdest=both
dc_sh dc homotopy=all
save V_VDD:p VBNO1 VBNO2 VBPO1 VBPO2 SHB_VOUT VCMFB_OUT IBNI1 IBNI2
saveOptions options save=selected
"""
    return ensure_soa_header(header) + "\n" + defs + "\n" + body


def build_k3_1c_amp4_amp5_1p8v(header: str, subckts: dict) -> str:
    """Standalone AMP4 + AMP5 (AMP2+AMP3) AC/OL/Noise at SOA-safe VDD!=1.80V (1p8v devices!)."""
    deps = collect_deps(subckts, ["AMP4", "AMP5"])
    defs = "\n\n".join(subckts[d]["full"] for d in deps)
    body = """
// K3-1c: mypipe2217_b1 AMP4 & AMP5 (1p8v core) SOA-Safe VDD!=1.80V AC / OL / RTI Noise Audit
// Contrasts with S1-5b which violated 1p8v SOA by applying VDD!=3.3V onto AMP4!
V_VDD (VDD! 0) vsource dc=1.800
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0

// 1) AMP4: IBNI VBNI1 VBNI2 VI_N VI_P VO_N VO_P _EN
V_A4_EB  (A4_EB  0) vsource dc=0
V_A4_BN1 (A4_BN1 0) vsource dc=0.950
V_A4_BN2 (A4_BN2 0) vsource dc=1.650
I_A4_IB  (VDD! A4_IBNI) isource dc=1.5m
V_A4_IP  (A4_VIP 0) vsource dc=0.900 mag=0.5
V_A4_IN  (A4_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP4   (A4_IBNI A4_BN1 A4_BN2 A4_VIN A4_VIP A4_VON A4_VOP A4_EB) AMP4
C_A4_LP  (A4_VOP 0) capacitor c=1.0p
C_A4_LN  (A4_VON 0) capacitor c=1.0p

// 2) AMP5 (Main SHA Gain-Boosted Core: AMP2+AMP3): VBNI1 VBNI2 VBPI1 VBPI2 VCMFB VI_N VI_P VO_N VO_P V_IN
V_A5_BN1 (A5_BN1 0) vsource dc=0.750
V_A5_BN2 (A5_BN2 0) vsource dc=0.550
V_A5_BP1 (A5_BP1 0) vsource dc=1.150
V_A5_BP2 (A5_BP2 0) vsource dc=1.000
V_A5_VIN (A5_VCM 0) vsource dc=0.900
// Static DC bias for AMP5 VCMFB (0.65V nominal NMOS tail bias, decoupled with 10uF for clean open-loop AC)
V_A5_CF0 (A5_CF0 0) vsource dc=0.650
R_A5_CF1 (A5_CF0 A5_VCMFB) resistor r=1k
C_A5_CF1 (A5_VCMFB 0) capacitor c=10u
V_A5_IP  (A5_VIP 0) vsource dc=0.900 mag=0.5
V_A5_IN  (A5_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP5   (A5_BN1 A5_BN2 A5_BP1 A5_BP2 A5_VCMFB A5_VIN A5_VIP A5_VON A5_VOP A5_VCM) AMP5
C_A5_LP  (A5_VOP 0) capacitor c=4.0p
C_A5_LN  (A5_VON 0) capacitor c=4.0p

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 checklimitdest=both
dc_op  dc homotopy=all
ac_fe  ac start=1k stop=5G dec=20
noi_a4 noise (A4_VOP A4_VON) V_A4_IP start=1k stop=500M dec=20
save V_VDD:p A4_VOP A4_VON A5_VOP A5_VON
saveOptions options save=selected
"""
    return ensure_soa_header(header) + "\n" + defs + "\n" + body


def build_k3_1d_core_opamps_1p8v(header: str, subckts: dict) -> str:
    """Standalone AMP18 (Stage 1), AMP13 (Stage 2), AMP12 (Stage 3), AMP16 (Stage 4) AC/OL bench @ 1.8V."""
    deps = collect_deps(subckts, ["AMP18", "AMP13", "AMP12", "AMP16"])
    defs = "\n\n".join(subckts[d]["full"] for d in deps)
    body = """
// K3-1d: mypipe2217_b1 Core Residue Opamps (AMP18=St1, AMP13=St2, AMP12=St3, AMP16=St4) @ VDD!=1.80V (SOA-safe)
// Benchmarks for 16-bit Stage1..4 DC gain (St1 target >=95-105dB, fu>=300MHz, PM>=60deg)
V_VDD (VDD! 0) vsource dc=1.800
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0
V_CLK (CLK_H 0) vsource dc=1.800
V_CLB (CLK_L 0) vsource dc=0
V_VCM (VCM_9 0) vsource dc=0.900

// 1) AMP18 (Stage 1 MDAC Opamp): CLK IBNI1 IBNI2 VI_N VI_P VO_N VO_P V_CM _CLK _EN1 _EN2
I_18_1 (VDD! A18_IB1) isource dc=100u
I_18_2 (VDD! A18_IB2) isource dc=100u
V_18_P (A18_VIP 0) vsource dc=0.900 mag=0.5
V_18_N (A18_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP18 (CLK_H A18_IB1 A18_IB2 A18_VIN A18_VIP A18_VON A18_VOP VCM_9 CLK_L CLK_L CLK_L) AMP18
C_18_P (A18_VOP 0) capacitor c=5.0p
C_18_N (A18_VON 0) capacitor c=5.0p

// 2) AMP13 (Stage 2 MDAC Opamp): CLK IBNI1 IBNI2 VI_N VI_P VO_N VO_P V_CM _CLK _EN
I_13_1 (VDD! A13_IB1) isource dc=50u
I_13_2 (VDD! A13_IB2) isource dc=50u
V_13_P (A13_VIP 0) vsource dc=0.900 mag=0.5
V_13_N (A13_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP13 (CLK_H A13_IB1 A13_IB2 A13_VIN A13_VIP A13_VON A13_VOP VCM_9 CLK_L CLK_L) AMP13
C_13_P (A13_VOP 0) capacitor c=2.5p
C_13_N (A13_VON 0) capacitor c=2.5p

// 3) AMP12 (Stage 3 MDAC Opamp): CLK1 IBNI1 IBNI2 IIN VCM VI_N VI_P VO_N VO_P _CLK1
I_12_1 (VDD! A12_IB1) isource dc=50u
I_12_2 (VDD! A12_IB2) isource dc=50u
V_12_I (A12_IIN 0) vsource dc=0
V_12_P (A12_VIP 0) vsource dc=0.900 mag=0.5
V_12_N (A12_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP12 (CLK_H A12_IB1 A12_IB2 A12_IIN VCM_9 A12_VIN A12_VIP A12_VON A12_VOP CLK_L) AMP12
C_12_P (A12_VOP 0) capacitor c=1.5p
C_12_N (A12_VON 0) capacitor c=1.5p

// 4) AMP16 (Stage 4 MDAC Opamp): CLK IBNI0 IBNI1 IBNI2 VI_N VI_P VO_N VO_P V_CM _CLK
I_16_0 (VDD! A16_IB0) isource dc=40u
I_16_1 (VDD! A16_IB1) isource dc=40u
I_16_2 (VDD! A16_IB2) isource dc=40u
V_16_P (A16_VIP 0) vsource dc=0.900 mag=0.5
V_16_N (A16_VIN 0) vsource dc=0.900 mag=-0.5
X_AMP16 (CLK_H A16_IB0 A16_IB1 A16_IB2 A16_VIN A16_VIP A16_VON A16_VOP VCM_9 CLK_L) AMP16
C_16_P (A16_VOP 0) capacitor c=1.0p
C_16_N (A16_VON 0) capacitor c=1.0p

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 checklimitdest=both
dc_op   dc homotopy=all
ac_core ac start=1k stop=5G dec=20
save V_VDD:p A18_VOP A18_VON A13_VOP A13_VON A12_VOP A12_VON A16_VOP A16_VON
saveOptions options save=selected
"""
    return ensure_soa_header(header) + "\n" + defs + "\n" + body


def main():
    ap = argparse.ArgumentParser(description="Generate Track 2 Stage K3-0 & K3-1 Benches for mypipe2217_b1")
    ap.add_argument("--deck2217", required=True, help="Path to deck_2217_b1_step15.scs")
    ap.add_argument("--out-dir", required=True, help="Output directory for generated K3 benches")
    args = ap.parse_args()

    deck_p = Path(args.deck2217)
    out_d = Path(args.out_dir)
    out_d.mkdir(parents=True, exist_ok=True)

    full_txt = deck_p.read_text(encoding="utf-8", errors="replace")
    header, subckts, _ = parse_deck_subckts(full_txt)

    # K3-0 static audit JSON
    audit = static_audit_2217(full_txt, subckts, out_d / "k2c_2217_static_audit.json")

    benches = {
        "tb_k3_0a_2217_top_dc_1p8v_safe.scs": build_k3_0_top_dc(full_txt, 1.800, "K3-0a_1p8V_Unified"),
        "tb_k3_0b_2217_top_dc_3p3v_audit.scs": build_k3_0_top_dc(full_txt, 3.300, "K3-0b_3p3V_SOA_Audit"),
        "tb_k3_1a_2217_bandgap_reg.scs": build_k3_1a_bandgap_reg(header, subckts),
        "tb_k3_1b_2217_sh_bias_cmfb.scs": build_k3_1b_sh_bias_cmfb(header, subckts),
        "tb_k3_1c_2217_amp4_amp5_1p8v.scs": build_k3_1c_amp4_amp5_1p8v(header, subckts),
        "tb_k3_1d_2217_core_opamps_1p8v.scs": build_k3_1d_core_opamps_1p8v(header, subckts),
    }
    for fn, content in benches.items():
        (out_d / fn).write_text(content, encoding="utf-8", newline="\n")

    manifest = {
        "source_deck": str(deck_p),
        "generated": sorted(benches.keys()),
        "static_audit_summary": {
            "total_subckts": audit["total_subckts"],
            "total_1p8v_mos": audit["total_1p8v_mos"],
            "total_5p0v_mos": audit["total_5p0v_mos"],
            "clamped_4u_caps": audit["clamped_4u_caps_count"],
            "clobbered_2u_1k_res": audit["clobbered_2u_1k_resistors"],
            "subckts_1p8v_on_VDD": audit["subckts_with_1p8v_on_VDD_count"],
        },
    }
    (out_d / "k3_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"[K3-GEN] Generated {len(benches)} Stage K3 benches for mypipe2217_b1 in {out_d}")


if __name__ == "__main__":
    main()
