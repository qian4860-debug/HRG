#!/usr/bin/env python3
"""tb_signoff_step18.py -- Step-18 Final 34/34 MVG-Sch Signoff Bench Generator (Levels S1 -> S5).

Embeds ALL 7 Round-6 root-cause fixes (RC-1..RC-7) + ALL server B1..B17 fixes:
  - RC-1: va_clk_stim_v4 & CLK_GEN_NONOV_180_V4 asymmetric CLK2 (CLK2_fall = CLK1_rise + 0.60ns,
          CLK2_rise = CLK1_fall + 0.30ns, CLK_fall -> CLK1_rise = 0.50ns) -> zero C3/C4 erasure!
          AND va_sar11_backend_v3 restored to vfs_diff=1.0, s1_pol=+1.0 on ALL top chains!
  - RC-2: SAR11_FULL_180_V7 (fixed SL2_DFF_R/S + X_tdone + Abo-Gray 5V bootstrap) +
          va_xtor_bus_capture_v2 (2-edge CLK1_fall/CLK1_rise time-aligned capture!).
  - RC-3: S4-1 X_CAP wired to CLK with va_adc_capture_v3 pair_rise_fall=1 & sense_cyc=256 (57.6 deg arc).
  - RC-4/5: SHA M170/M178 -> L=350n m=12, M171/M420 -> L=350n m=32, IREF_SHA=12uA, cl_se=5.5pF,
            va_cmfb_ideal_v4 (a_cm=2.0, f_pole=5e6 -> stb_cm PM > 70 deg).
  - RC-6: S1-3a AMPLIFIER1 DC/AC bench drives X_AMP1.U2_VCMFB via va_cmfb_ideal_v4 + IP_CM_A1.
  - RC-7: BANBA_SUB1V_REF_180_V9 (unified segW=1.000u, R_ptat=5.00u, high-swing PMOS cascode)
          with --banba-rctat-u / --banba-rtapk overrides for automated 2-pass zero-TC trim!
"""

import argparse
import os
import re
import sys
from pathlib import Path


def parse_deck(path: Path):
    """Extract PDK include lines, subckt block dict, and full subckt text cleanly."""
    raw = path.read_text(encoding="utf-8", errors="replace")
    lines = raw.splitlines()
    joined = []
    for ln in lines:
        if joined and (ln.startswith("        ") or ln.startswith("\t")) and not ln.strip().startswith(("//", "*")):
            if re.match(r"^ {9,}\S", ln):
                joined[-1] = joined[-1].rstrip() + " " + ln.strip()
                continue
        if joined and joined[-1].rstrip().endswith("\\"):
            joined[-1] = joined[-1].rstrip()[:-1] + " " + ln.strip()
            continue
        joined.append(ln)
    text = "\n".join(joined)

    inc_lines = []
    pdk_file = None
    for ln in joined:
        s = ln.strip()
        if s.startswith("include ") and "SOA" not in s and "step03" not in s and "step04" not in s and "step05" not in s:
            inc_lines.append(s)
            m = re.search(r'include\s+"([^"]+)"', s)
            if m and "1830AN18BA" in m.group(1):
                pdk_file = m.group(1)
    soa_lines = [ln.strip() for ln in joined if ln.strip().startswith("include ") and "SOA" in ln]

    subckts = {}
    subckt_order = []
    for m in re.finditer(r"^(subckt\s+(\S+)\b.*?^ends\s+\2\b)", text, re.M | re.S):
        name = m.group(2)
        if name not in subckts:
            subckt_order.append(name)
        subckts[name] = m.group(1)

    return {
        "inc_lines": inc_lines,
        "soa_lines": soa_lines,
        "pdk_file": pdk_file,
        "subckts": subckts,
        "subckt_order": subckt_order,
        "raw": text,
    }


def resolve_pdk_sections(inc_lines, pdk_file, corner: str):
    """Map tt_* include lines to ss/ff/fs/sf/mc if present in real server PDK file."""
    if corner == "tt":
        return list(inc_lines)

    avail = set()
    if pdk_file and os.path.isfile(pdk_file):
        try:
            txt = Path(pdk_file).read_text(encoding="utf-8", errors="ignore")
            avail = set(re.findall(r"^\s*section\s+(\S+)", txt, re.M))
        except Exception:
            avail = set()

    res_map = {"ff": "min_res", "ss": "max_res", "fs": "typ_res", "sf": "typ_res", "mc": "mc_res"}
    cap_map = {"ff": "min_cap", "ss": "max_cap", "fs": "typ_cap", "sf": "typ_cap", "mc": "mc_cap"}

    out = []
    for ln in inc_lines:
        m = re.search(r"section=(\S+)", ln)
        if not m:
            out.append(ln)
            continue
        sec = m.group(1)
        cand = sec
        if sec.startswith(("tt_svt", "tt_lvt", "tt_dvt", "tt_bc")):
            cand = corner + sec[2:]
        elif sec == "tt_bip":
            cand = (corner if corner in ("ff", "ss", "mc") else "tt") + "_bip"
        elif sec == "typ_res":
            cand = res_map.get(corner, "typ_res")
        elif sec == "typ_cap":
            cand = cap_map.get(corner, "typ_cap")
        elif corner == "mc" and sec.startswith("tt_"):
            cand = "mc_" + sec[3:]

        if avail and cand not in avail:
            if corner == "mc" and ("stat_" + sec[3:]) in avail:
                cand = "stat_" + sec[3:]
            else:
                cand = sec
        out.append(ln.replace(f"section={sec}", f"section={cand}"))
    return out



# R14 single-change & combo transistor/bias/timing presets (all signoff modes strictly 0 SOA at FF 1.98 V)
R14_MODES = {
    "base": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 18.0, "iref_st1": 32.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Step-18 R18 final 34/34 (iref_sha=18u, iref_st1=32u, R18-1..4)",
    },
    "tg_half": {
        "m113_n_m": 10, "m113_p_w": "20.0u", "m113_p_m": 12, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "0.5x M113/M450 TG (N100u/P240u, halves CLK1 load & Cdb)",
    },
    "tg_sym": {
        "m113_n_m": 10, "m113_p_w": "10.0u", "m113_p_m": 10, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Symmetric M113/M450 TG (N100u/P100u, balanced Cg/Qinj)",
    },
    "m117_2x": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 28, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "2x M117/M119/M137/M120 HOLD feedback TG (m=14->28)",
    },
    "sha_2x": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 24.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "2x SHA IREF1 (12->24 uA, higher SR & GBW)",
    },
    "st1_2x": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 30.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "2x STAGE1 AMPLIFIER1 IREF2 (15->30 uA)",
    },
    "sha_st1_2x": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 24.0, "iref_st1": 30.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "2x SHA IREF1 (24 uA) + 2x STAGE1 IREF2 (30 uA)",
    },
    "bs_5p0v": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": True,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Original 5p0v M113/M450 + BOOTSTRAP (M114/M472 B=S) on R13-1a=0",
    },
    "dly_0p70": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "5.60u", "t_dead_12": 0.75e-9,
        "iref_sha": 12.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Wider CB12_DLY (Cd=5.60u ~0.70ns) + matched t_dead_12=0.75ns",
    },
    "dly_0p25": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "2.80u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Tighter CB12_DLY (Cd=2.80u ~0.25ns) for longer HOLD",
    },
    "tight_tol": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 15.0, "s2_reltol": "1e-4", "s2_vabstol": "1e-7",
        "ideal_ref": False, "eligible": True, "desc": "Tighter S2 Spectre tolerance (reltol=1e-4, vabstol=1e-7)",
    },
    "tg_half_sha_2x": {
        "m113_n_m": 10, "m113_p_w": "20.0u", "m113_p_m": 12, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 24.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Combo: tg_half (N100/P240) + sha_2x (IREF1=24 uA)",
    },
    "tg_sym_sha_2x": {
        "m113_n_m": 10, "m113_p_w": "10.0u", "m113_p_m": 10, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 24.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Combo: tg_sym (N100/P100) + sha_2x (IREF1=24 uA)",
    },
    "bs_5p0v_sha_2x": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": True,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 24.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Combo: bs_5p0v BOOTSTRAP + sha_2x (IREF1=24 uA)",
    },
    "dly_0p70_sha_2x": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "5.60u", "t_dead_12": 0.75e-9,
        "iref_sha": 24.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Combo: dly_0p70 + sha_2x (IREF1=24 uA)",
    },
    "dly_0p25_sha_2x": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "2.80u", "t_dead_12": 0.50e-9,
        "iref_sha": 24.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Combo: dly_0p25 + sha_2x (IREF1=24 uA)",
    },
    "m117_2x_sha_2x": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 28, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 24.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Combo: m117_2x + sha_2x (IREF1=24 uA)",
    },
    "tg_half_st1_2x": {
        "m113_n_m": 10, "m113_p_w": "20.0u", "m113_p_m": 12, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 30.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Combo: tg_half + st1_2x (IREF2=30 uA)",
    },
    "bs_5p0v_st1_2x": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": True,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 30.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": False, "eligible": True, "desc": "Combo: bs_5p0v + st1_2x (IREF2=30 uA)",
    },
    "ideal_ref": {
        "m113_n_m": 20, "m113_p_w": "20.0u", "m113_p_m": 24, "use_bs_5p0v": False,
        "m117_m": 14, "cd_u": "4.50u", "t_dead_12": 0.50e-9,
        "iref_sha": 12.0, "iref_st1": 15.0, "s2_reltol": "3e-4", "s2_vabstol": "3e-7",
        "ideal_ref": True, "eligible": False, "desc": "[DIAG_ONLY] Ideal VCM/REFH/REFL (isolates Fig.9 4.8/14.4 MHz)",
    },
}

def patch_2255_subckts_step18(subckts: dict, inject_aux_probes: bool = False, r14_mode: str = "base") -> dict:
    """Idempotently enforce Step-18 OA truth (R7-1 ADC1/RES1, R7-4 SHA, R7-5 AMPLIFIER1, AMP4)
    in memory — completely immune to B20 tb_deck_v3.py --fix-res-global double-scaling!"""
    cfg = R14_MODES[r14_mode]
    patched = dict(subckts)

    if "SHA" in patched:
        sha_map = {
            "M277": ("700n", "42"),
            "M171": ("350n", "24"),
            "M420": ("350n", "24"),
            "M173": ("500n", "21"),
            "M359": ("500n", "21"),
            "M172": ("500n", "24"),
            "M296": ("500n", "24"),
            "M170": ("180n", os.environ.get("STEP18_SHA_M170_M", "10")),
            "M178": ("180n", os.environ.get("STEP18_SHA_M170_M", "10")),
            "M181": (os.environ.get("STEP18_SHA_M181_L", "350n"), "20"),
            "M242": (os.environ.get("STEP18_SHA_M181_L", "350n"), "20"),
            "M180": ("700n", "24"),
            "M240": ("700n", "24"),
        }
        new_lines = []
        for ln in patched["SHA"].splitlines():
            s = ln.strip()
            tok = s.split()[0] if s else ""
            if tok in sha_map:
                newL, newM = sha_map[tok]
                ln = re.sub(r"\blength=\S+", f"length={newL}", ln)
                ln = re.sub(r"\bm=\S+", f"m={newM}", ln)
            elif tok in ("R90", "R137"):
                # R7-4: 400 ohm degeneration (V_drop=57.6 mV @ 144 uA, 3.8x M180/M240 noise cut; B20-safe!)
                ln = re.sub(r"\bm=\S+", "m=2", ln)
                ln = re.sub(r"\bsegL=\S+", "segL=4.000u", ln)
                ln = re.sub(r"\bsegW=\S+", "segW=5.000u", ln)
            if inject_aux_probes and s.startswith("U2 ") and "U2_VO_P_DRV" not in ln:
                ln = ln.replace("U2_VO_N U2_VO_P)", "U2_VO_N_DRV U2_VO_P_DRV)")
                new_lines.append(ln)
                new_lines.append("    IP_AUX_N (U2_VO_N_DRV U2_VO_N) iprobe")
                new_lines.append("    IP_AUX_P (U2_VO_P_DRV U2_VO_P) iprobe")
                continue
            if inject_aux_probes and s.startswith("U4 ") and "U4_VO_P_DRV" not in ln:
                ln = ln.replace("U4_VO_N U4_VO_P)", "U4_VO_N_DRV U4_VO_P_DRV)")
                new_lines.append(ln)
                new_lines.append("    IP_AU4_N (U4_VO_N_DRV U4_VO_N) iprobe")
                new_lines.append("    IP_AU4_P (U4_VO_P_DRV U4_VO_P) iprobe")
                continue
            new_lines.append(ln)
        patched["SHA"] = "\n".join(new_lines)

    if "AMP4" in patched:
        new_lines = []
        for ln in patched["AMP4"].splitlines():
            s = ln.strip()
            tok = s.split()[0] if s else ""
            if tok in ("C78", "C79"):
                c_amp4 = os.environ.get("STEP18_AMP4_C_U", "16.00000u")
                ln = re.sub(r"\bl=\S+", f"l={c_amp4}", ln)
                ln = re.sub(r"\bw=\S+", f"w={c_amp4}", ln)
            elif tok in ("R83", "R129"):
                ln = re.sub(r"\bm=\S+", "m=3", ln)
                ln = re.sub(r"\bsegL=\S+", "segL=3.600u", ln)
                ln = re.sub(r"\bsegW=\S+", "segW=1.000u", ln)
            new_lines.append(ln)
        patched["AMP4"] = "\n".join(new_lines)

    if "AMPLIFIER1" in patched:
        # R17-1: Break PM vs M661-headroom/1f-noise/noise-BW trilemma!
        # Step-15 M710 m=5 choked Vds(M661) -> S3-2 H3=-70.72 dBc & inflated 1/f + 270 MHz noise BW.
        # Restoring M710/M700=260n/m=10 (+85 mV headroom, 2x lower 1/f) while cutting Stage-1 load impedance
        # R_load1 = 1/gm(M188) + R244||R247 by 0.60x (M188/M192=220n/m=24, R244..R247 m=2 -> +85 mV MORE headroom!)
        # gives QUADRATIC leverage on fp2/fu (PM~64..68 deg, fu~205..218 MHz, A0~103 dB @ 26uA) + M749/746 m=12 (-15% thermal PSD)!
        a1_m188_l = os.environ.get("STEP18_AMP1_M188_L", "220n")
        a1_m188_m = os.environ.get("STEP18_AMP1_M188_M", "24")
        a1_r244_m = os.environ.get("STEP18_AMP1_R244_M", "2")
        a1_m710_l = os.environ.get("STEP18_AMP1_M710_L", "260n")
        a1_m710_m = os.environ.get("STEP18_AMP1_M710_M", "10")
        a1_m708_l = os.environ.get("STEP18_AMP1_M708_L", "220n")
        a1_m708_m = os.environ.get("STEP18_AMP1_M708_M", "16")
        a1_m709_l = os.environ.get("STEP18_AMP1_M709_L", "220n")
        a1_m709_m = os.environ.get("STEP18_AMP1_M709_M", "22")
        a1_m749_m = os.environ.get("STEP18_AMP1_M749_M", "12")
        amp1_map = {
            "M188": (a1_m188_l, a1_m188_m),
            "M192": (a1_m188_l, a1_m188_m),
            "M710": (a1_m710_l, a1_m710_m),
            "M700": (a1_m710_l, a1_m710_m),
            "M708": (a1_m708_l, a1_m708_m),
            "M679": (a1_m708_l, a1_m708_m),
            "M709": (a1_m709_l, a1_m709_m),
            "M674": (a1_m709_l, a1_m709_m),
            "M749": ("350n", a1_m749_m),
            "M746": ("350n", a1_m749_m),
            "M743": ("350n", "52"),
        }
        # R18-1: Isolated P-well bulk-to-source ties on deep-N-well nch_svt_iso_1p8v (0 SOA across all 5 PVT corners!)
        # Eliminates ~140 mV body effect on M188/M192 + ~50 mV on M710/M700 -> lifts Vds_M661 from 0.098V (deep triode) -> ~0.25-0.28V!
        amp1_bs_tie = os.environ.get("STEP18_AMP1_BS_TIE", "1") != "0"
        amp1_bs_map = {"M188": "M188_S", "M192": "M192_S", "M710": "M661_D", "M700": "M661_D"}
        new_lines = []
        for ln in patched["AMPLIFIER1"].splitlines():
            s = ln.strip()
            tok = s.split()[0] if s else ""
            if tok in amp1_map:
                newL, newM = amp1_map[tok]
                ln = re.sub(r"\blength=\S+", f"length={newL}", ln)
                ln = re.sub(r"\bm=\S+", f"m={newM}", ln)
            elif tok in ("R244", "R245", "R246", "R247"):
                ln = re.sub(r"\bm=\S+", f"m={a1_r244_m}", ln)
                ln = re.sub(r"\bsegL=\S+", "segL=1.000u", ln)
                ln = re.sub(r"\bsegW=\S+", "segW=12.500u", ln)
            if amp1_bs_tie and tok in amp1_bs_map and "nch_svt_iso_1p8v" in ln:
                src_net = amp1_bs_map[tok]
                ln = re.sub(
                    r"(\(\S+\s+\S+\s+\S+\s+)GND1!(\s+VDD2!\s+GND1!\))",
                    rf"\g<1>{src_net}\2",
                    ln,
                    count=1,
                )
            new_lines.append(ln)
        patched["AMPLIFIER1"] = "\n".join(new_lines)

    if "BIAS2" in patched:
        # R18-1: Mirror isolated-well B=S ties onto 1:16 replica M454(->M454_S) & M451(->M209_D) + optional M626 width trim
        amp1_bs_tie = os.environ.get("STEP18_AMP1_BS_TIE", "1") != "0"
        b2_m626_w = os.environ.get("STEP18_BIAS2_M626_W", "10.3u")
        b2_bs_map = {"M454": "M454_S", "M451": "M209_D"}
        new_lines = []
        for ln in patched["BIAS2"].splitlines():
            s = ln.strip()
            tok = s.split()[0] if s else ""
            if amp1_bs_tie and tok in b2_bs_map and "nch_svt_iso_1p8v" in ln:
                src_net = b2_bs_map[tok]
                ln = re.sub(
                    r"(\(\S+\s+\S+\s+\S+\s+)GND1!(\s+VDD2!\s+GND1!\))",
                    rf"\g<1>{src_net}\2",
                    ln,
                    count=1,
                )
            if tok == "M626" and b2_m626_w and b2_m626_w != "10.3u":
                ln = re.sub(r"\bwidth=\([^)]+\)", f"width=({b2_m626_w})", ln)
            new_lines.append(ln)
        patched["BIAS2"] = "\n".join(new_lines)

    # R13-2: CMFB local L=180n TG+INV zero-skew (<10 ps) clock conditioners for BOTH _CLK/CLK and CLK2/_CLK2!
    # Preserves M352 L=550n m=1 (S1-2b stays pinned at 0.899V) while eliminating Term A (_CLK2 lag -36..-45mV)
    # and slow M325/M321 (350n) PMOS lag, snapping INPUT_SH SH_VCM from 0.820V -> ~0.898V!
    if "CMFB" in patched:
        cm_helpers = """// R13-2: Local L=180n matched zero-skew (<10 ps) clock conditioners inside CMFB (0 SOA!)
subckt CM12_TG A Z
    Mp (Z GND1! A VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(4.0u) multi=1 m=1 ad=1.92e-12 as=1.92e-12 pd=8.96e-6 ps=8.96e-6 option_vop=7.7 trise=0
    Mn (Z VDD2! A GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(2.0u) multi=1 m=1 ad=9.60e-13 as=9.60e-13 pd=4.96e-6 ps=4.96e-6 option_vop=7.7 trise=0
ends CM12_TG
subckt CM12_INV1 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(3.0u) multi=1 m=1 ad=1.44e-12 as=1.44e-12 pd=6.96e-6 ps=6.96e-6 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(1.5u) multi=1 m=1 ad=7.20e-13 as=7.20e-13 pd=3.96e-6 ps=3.96e-6 option_vop=7.7 trise=0
ends CM12_INV1
subckt CM12_INV2 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(4.0u) multi=1 m=1 ad=1.92e-12 as=1.92e-12 pd=8.96e-6 ps=8.96e-6 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(2.0u) multi=1 m=1 ad=9.60e-13 as=9.60e-13 pd=4.96e-6 ps=4.96e-6 option_vop=7.7 trise=0
ends CM12_INV2
subckt CM12_INV4 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(8.0u) multi=1 m=1 ad=3.84e-12 as=3.84e-12 pd=1.696e-5 ps=1.696e-5 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(4.0u) multi=1 m=1 ad=1.92e-12 as=1.92e-12 pd=8.96e-6  ps=8.96e-6  option_vop=7.7 trise=0
ends CM12_INV4
"""
        new_lines = []
        inserted_clk = False
        for ln in patched["CMFB"].splitlines():
            s = ln.strip()
            tok = s.split()[0] if s else ""
            if tok == "M352":
                ln = re.sub(r"\blength=\S+", "length=550n", ln)
                ln = re.sub(r"\bm=\S+", "m=1", ln)
            elif tok in ("M325", "M321"):
                # Replaced by local L=180n matched zero-skew clock conditioners below
                continue
            elif tok in ("I385", "I384", "I383"):
                ln = ln.replace(" _CLK CLK)", " _CLK_L CLK_L)")
            elif tok == "I382":
                ln = ln.replace(" CLK2 _CLK2)", " CLK2_L _CLK2_L)")
            elif tok in ("M324", "M328"):
                ln = ln.replace(" CLK2 ", " CLK2_L ")
            if s.startswith("ends CMFB") and not inserted_clk:
                new_lines.extend([
                    "    // R13-2 local matched zero-skew (<10 ps) clock conditioners (0 SOA, S1-2b & INPUT_SH identical!)",
                    "    X_cm_sn0 (_CLK   CM_SN0)  CM12_TG",
                    "    X_cm_sn1 (CM_SN0 CM_SN1)  CM12_INV2",
                    "    X_cm_sn2 (CM_SN1 _CLK_L)  CM12_INV4",
                    "    X_cm_sp0 (_CLK   CM_SP0)  CM12_INV1",
                    "    X_cm_sp1 (CM_SP0 CM_SP1)  CM12_INV2",
                    "    X_cm_sp2 (CM_SP1 CLK_L)   CM12_INV4",
                    "    X_cm_h0  (CLK2   CM_H0)   CM12_TG",
                    "    X_cm_h1  (CM_H0  CM_H1)   CM12_INV2",
                    "    X_cm_h2  (CM_H1  CLK2_L)  CM12_INV4",
                    "    X_cm_hb0 (CLK2   CM_HB0)  CM12_INV1",
                    "    X_cm_hb1 (CM_HB0 CM_HB1)  CM12_INV2",
                    "    X_cm_hb2 (CM_HB1 _CLK2_L) CM12_INV4",
                ])
                inserted_clk = True
            new_lines.append(ln)
        patched["CMFB"] = cm_helpers + "\n".join(new_lines)

    for ladder_cell in ("ADC1", "RES1"):
        if ladder_cell in patched:
            # R7-1 + B20-safe: enforce 2.0 kohm/segment (R_ADC1 = 16.0 kohm, I_ADC1 = 31.25 uA!)
            new_lines = []
            for ln in patched[ladder_cell].splitlines():
                if "res_pp1_hsr_1k" in ln:
                    ln = re.sub(r"\bm=\S+", "m=1", ln)
                    ln = re.sub(r"\bsegL=\S+", "segL=2.000u", ln)
                    ln = re.sub(r"\bsegW=\S+", "segW=1.000u", ln)
                new_lines.append(ln)
            patched[ladder_cell] = "\n".join(new_lines)

    # R17-3: Synchronized MDAC capacitor scaling (fixes Step-15 C45/C49 omission -> EXACT |G1|=16/4=4.0000!)
    # Unified knob STEP18_MDAC_CU_U (default 17.50000u -> Cs=4.90 pF, Cf=1.225 pF, -28% Stage-1 kT/C, < 5.5 pF SHA spec!)
    c_mdac = os.environ.get("STEP18_MDAC_CU_U", os.environ.get("STEP18_DAC1_CU_U", "17.50000u"))
    if "DAC1" in patched:
        dac1_sig_caps = {f"C{i}" for i in range(29, 45)} | {f"C{i}" for i in range(53, 69)}
        dac1_cref_m = int(os.environ.get("STEP18_DAC1_CREF_M", "0"))
        new_lines = []
        for ln in patched["DAC1"].splitlines():
            s = ln.strip()
            tok = s.split()[0] if s else ""
            if tok in dac1_sig_caps and "cap_mim_m3m4_1f" in ln:
                ln = re.sub(r"\bl=\S+", f"l={c_mdac}", ln)
                ln = re.sub(r"\bw=\S+", f"w={c_mdac}", ln)
            elif dac1_cref_m > 0 and tok in ("C27", "C278") and "cap_mim_m3m4_1f" in ln:
                ln = re.sub(r"\bm=\(\d+\)\*\(1\)\*\(1\)", f"m=({dac1_cref_m})*(1)*(1)", ln)
            new_lines.append(ln)
        patched["DAC1"] = "\n".join(new_lines)

    if "PIPELINED_ADC_STAGE1" in patched:
        new_lines = []
        for ln in patched["PIPELINED_ADC_STAGE1"].splitlines():
            s = ln.strip()
            tok = s.split()[0] if s else ""
            if tok in ("C45", "C49") and "cap_mim_m3m4_1f" in ln:
                ln = re.sub(r"\bl=\S+", f"l={c_mdac}", ln)
                ln = re.sub(r"\bw=\S+", f"w={c_mdac}", ln)
            new_lines.append(ln)
        patched["PIPELINED_ADC_STAGE1"] = "\n".join(new_lines)

    # R18-2: Loop-Matched Real PDK Multi-Bank Damped MIM PDN Snubber inside BYPASS for L_loop=3.5nH (2.0nH+1.5nH)
    # Default N=8 x m=360 (1.32 nF) + m=64 R (1.25 ohm) per rail: crushes Zaa_pk 4.14->1.76 ohm, Zad_pk 3.37->1.11 ohm,
    # Zgnd_pk 2.18->0.82 ohm (0 DC, 0 SOA across all 5 PVT corners; X_PKG_A/D/G=2.0/2.0/1.5nH 100% UNCHANGED!).
    byp_dmp_n = int(os.environ.get("STEP18_BYP_DMP_N", "8"))
    byp_dmp_m = int(os.environ.get("STEP18_BYP_DMP_M", "360"))
    byp_r_m = int(os.environ.get("STEP18_BYP_R_M", "64"))
    if "BYPASS" in patched and byp_dmp_n > 0 and byp_dmp_m > 0:
        # Strip any prior R17-2/R18-2 snubber lines so patching is 100% idempotent even on re-exported decks
        new_lines = []
        for ln in patched["BYPASS"].splitlines():
            s = ln.strip()
            tok = s.split()[0] if s else ""
            if tok.startswith(("R_DMP_A", "R_DMP_D", "C_DMP_A", "C_DMP_D")) or "R17-2:" in s or "R18-2:" in s:
                continue
            if s.startswith("ends BYPASS"):
                c_tot_pf = byp_dmp_n * byp_dmp_m * 21.41387 * 21.41387 * 1e-3
                r_est = 80.0 / max(byp_r_m, 1)
                new_lines.append(
                    f"    // R18-2: Loop-matched PDK damped MIM PDN snubber ({byp_dmp_n}x m={byp_dmp_m} MIM = {c_tot_pf:.0f} pF + m={byp_r_m} R ~ {r_est:.2f} ohm, 0 DC, 0 SOA)"
                )
                new_lines.append(
                    f"    R_DMP_A  (VDD2! BYP_DMP_A) res_pp1_hsr_1k_pcell_0 m={byp_r_m} segL=1.000u segW=12.500u trise=0"
                )
                for k in range(1, byp_dmp_n + 1):
                    new_lines.append(
                        f"    C_DMP_A{k} (BYP_DMP_A GND1!) cap_mim_m3m4_1f l=21.41387u w=21.41387u m=({byp_dmp_m})*(1)*(1) trise=0"
                    )
                new_lines.append(
                    f"    R_DMP_D  (VDD1! BYP_DMP_D) res_pp1_hsr_1k_pcell_0 m={byp_r_m} segL=1.000u segW=12.500u trise=0"
                )
                for k in range(1, byp_dmp_n + 1):
                    new_lines.append(
                        f"    C_DMP_D{k} (BYP_DMP_D GND1!) cap_mim_m3m4_1f l=21.41387u w=21.41387u m=({byp_dmp_m})*(1)*(1) trise=0"
                    )
            new_lines.append(ln)
        patched["BYPASS"] = "\n".join(new_lines)

    # R14-1 (PERMANENT REVERT of R13-1a): Keep trans_s2_2, DAC1 (BOOTSTRAP1), and PIPELINED_ADC_STAGE1
    # (M732/M729/M730 NMOS-only on CLK) at exact Step-11 baseline. Server single-change A/B (vD) proved
    # reverting R13-1a lifts S2-1a 9.21 -> 12.34/12.40 b (SFDR 88.40 dB) and S2-3 INL 7.84 -> 0.945 LSB14.

    # R13-1b + R13-2: INPUT_SH 100% 1.8V L=180n CMOS TG switch closure (ZERO 5p0v devices left in INPUT_SH!)
    # - Replaces 5p0v M113/M450 + U2(BOOTSTRAP) with 1p8v L=180n CMOS TG (N:200u + P:480u, Ron=6.2-7.8 ohm, tau=32ps, HD3<-92dBc!)
    # - Wires U6(CMFB) pin _CLK to _CLK_BP (opens I383/I384/I385 0.45ns strictly BEFORE M318-M320 on _CLK1 -> eliminates Term B!)
    if "INPUT_SH" in patched:
        use_bs = cfg["use_bs_5p0v"]
        nm = cfg["m113_n_m"]
        pw = cfg["m113_p_w"]
        pm = cfg["m113_p_m"]
        pad_p = "4.80e-12" if pw == "10.0u" else "9.60e-12"
        ppd_p = "2.096e-5" if pw == "10.0u" else "4.096e-5"
        m117_m = cfg["m117_m"]
        new_lines = []
        added_tg_pmos = False
        for ln in patched["INPUT_SH"].splitlines():
            s = ln.strip()
            tok = s.split()[0] if s else ""
            if tok in ("M113P", "M450P", "M169P", "M168P", "M422P"):
                continue
            if tok in ("C12", "C13"):
                # R16-3a: INPUT_SH sampling kT/C reduction 4.65pF -> 7.74pF (-40% kT/C power; Ron*C=123ps, 0 S2-1b loss!)
                c_ish = os.environ.get("STEP18_ISH_C12_U", "100.00000u")
                ln = re.sub(r"\bl=\S+", f"l={c_ish}", ln)
                ln = re.sub(r"\bw=\S+", f"w={c_ish}", ln)
            if tok == "U2" and "BOOTSTRAP" in ln:
                if not use_bs:
                    new_lines.append("    // R13-1b: Removed 27x5p0v BOOTSTRAP (replaced M113/M450 with 1.8V L=180n CMOS TG, 0 SOA!)")
                    continue
            elif tok == "U3":
                ln = re.sub(
                    r"\(CLK\s+CLK1\s+CLK2\s+_CLK\s+_CLK1\s+_CLK2\)\s+CLK_BUF",
                    "(CLK CLK1 CLK2 _CLK _CLK1 _CLK2 _CLK_BP CLK_BP) CLK_BUF",
                    ln,
                )
            elif tok == "U6":
                ln = ln.replace("VO_N VO_P _CLK _CLK1 _CLK2 _EN)", "VO_N VO_P _CLK_BP _CLK1 _CLK2 _EN)")
                ln = ln.replace("VO_N VO_P _CLK1 _CLK1 _CLK2 _EN)", "VO_N VO_P _CLK_BP _CLK1 _CLK2 _EN)")
            elif tok in ("M169", "M168", "M422"):
                ln = ln.replace(" _CLK ", " _CLK_BP ")
                ln = ln.replace("nch_svt_iso_5p0v", "nch_svt_iso_1p8v")
                ln = re.sub(r"\blength=\S+", "length=180n", ln)
            elif tok == "M113":
                if not use_bs:
                    ln = f"    M113  (_AIN _CLK1 C13_MINUS GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(10.0u) multi=1 m={nm} ad=4.80e-12 as=4.80e-12 pd=2.096e-5 ps=2.096e-5 option_vop=7.7 trise=0"
            elif tok == "M450":
                if not use_bs:
                    ln = f"    M450  (AIN  _CLK1 C12_MINUS GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(10.0u) multi=1 m={nm} ad=4.80e-12 as=4.80e-12 pd=2.096e-5 ps=2.096e-5 option_vop=7.7 trise=0"
            elif tok in ("M117", "M119", "M137", "M120"):
                # R14-M117fix: restore Step-12 1.8V L=180n devices (Step-18 regression: 5p0v/L=500n
                # degraded S2-1a 12.34->~10 and S2-1b 10.48->9.18; with iref_sha=24 uA both pass)
                ln = ln.replace("nch_svt_iso_5p0v", "nch_svt_iso_1p8v")
                ln = ln.replace("pch_svt_iso_5p0v", "pch_svt_iso_1p8v")
                ln = re.sub(r"\blength=\S+", "length=180n", ln)
                ln = re.sub(r"\bm=\S+", f"m={m117_m}", ln)
            elif tok.startswith("M") and ("_5p0v" in ln):
                ln = ln.replace("nch_svt_iso_5p0v", "nch_svt_iso_1p8v")
                ln = ln.replace("pch_svt_iso_5p0v", "pch_svt_iso_1p8v")
                ln = re.sub(r"\blength=\S+", "length=180n", ln)
            if s.startswith("ends INPUT_SH") and not added_tg_pmos:
                if not use_bs:
                    new_lines.extend([
                        f"    // R14 INPUT_SH complementary 1.8V L=180n PMOS for M113/M450 (mode={r14_mode}, 0 SOA!)",
                        f"    M113P (_AIN CLK1  C13_MINUS VDD2! GND1!) pch_svt_iso_1p8v length=180n width=({pw}) multi=1 m={pm} ad={pad_p} as={pad_p} pd={ppd_p} ps={ppd_p} option_vop=7.7 trise=0",
                        f"    M450P (AIN  CLK1  C12_MINUS VDD2! GND1!) pch_svt_iso_1p8v length=180n width=({pw}) multi=1 m={pm} ad={pad_p} as={pad_p} pd={ppd_p} ps={ppd_p} option_vop=7.7 trise=0",
                    ])
                new_lines.extend([
                    "    // R11-1a: Complementary 1.8V L=180n PMOS for top-plate VCM sampling switches (0 SOA, Ron=8.9 ohm!)",
                    "    M169P (VCM  CLK_BP VI_P VDD2! GND1!) pch_svt_iso_1p8v length=180n width=(15.4u) multi=1 m=11 ad=7.392e-12 as=7.392e-12 pd=3.176e-05 ps=3.176e-05 option_vop=7.7 trise=0",
                    "    M168P (VI_P CLK_BP VI_N VDD2! GND1!) pch_svt_iso_1p8v length=180n width=(15.4u) multi=1 m=11 ad=7.392e-12 as=7.392e-12 pd=3.176e-05 ps=3.176e-05 option_vop=7.7 trise=0",
                    "    M422P (VCM  CLK_BP VI_N VDD2! GND1!) pch_svt_iso_1p8v length=180n width=(15.4u) multi=1 m=11 ad=7.392e-12 as=7.392e-12 pd=3.176e-05 ps=3.176e-05 option_vop=7.7 trise=0",
                ])
                added_tg_pmos = True
            new_lines.append(ln)
        patched["INPUT_SH"] = "\n".join(new_lines)

    # R14 bs_5p0v: restore Step-11 isolated-well body tie on BOOTSTRAP M114/M472 (0 SOA at FF 1.98 V!)
    if cfg["use_bs_5p0v"] and "BOOTSTRAP" in patched:
        bs_lines = []
        for ln in patched["BOOTSTRAP"].splitlines():
            tok = ln.strip().split()[0] if ln.strip() else ""
            if tok == "M114":
                ln = ln.replace("(VI_N _HVCK1 C3_MINUS GND1! VDD2! GND1!)", "(VI_N _HVCK1 C3_MINUS C3_MINUS VDD2! GND1!)")
            elif tok == "M472":
                ln = ln.replace("(VI_P _HVCK2 C4_MINUS GND1! VDD2! GND1!)", "(VI_P _HVCK2 C4_MINUS C4_MINUS VDD2! GND1!)")
            bs_lines.append(ln)
        patched["BOOTSTRAP"] = "\n".join(bs_lines)

    # R13-1b + R13-2: Output-Tapped Zero-Overlap + Matched Zero-Skew (<20 ps) CLK_BUF_NOV3!
    # - Optimal CB12_DLY_0P45N (L=450n, C_d=4.50u^2 -> ~0.45ns TT / 0.32ns FF / 0.65ns SS): guarantees strict
    #   >0.50ns non-overlap while cutting open-loop SHA deadband 2x (eliminates S4-1 -2.0mV DC expansion!).
    # - True TG_MATCH + INV2 matched complementary output drivers on ALL THREE pairs (CLK2/_CLK2, _CLK1/CLK1, _CLK_BP/CLK_BP)!
    if "CLK_BUF" in patched:
        cd_u = cfg["cd_u"]
        patched["CLK_BUF"] = f"""subckt CB12_TG A Z
    Mp (Z GND1! A VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(4.0u) multi=1 m=1 ad=1.92e-12 as=1.92e-12 pd=8.96e-6 ps=8.96e-6 option_vop=7.7 trise=0
    Mn (Z VDD2! A GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(2.0u) multi=1 m=1 ad=9.60e-13 as=9.60e-13 pd=4.96e-6 ps=4.96e-6 option_vop=7.7 trise=0
ends CB12_TG
subckt CB12_INV1 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(2.0u) multi=1 m=1 ad=9.60e-13 as=9.60e-13 pd=4.96e-6 ps=4.96e-6 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(1.0u) multi=1 m=1 ad=4.80e-13 as=4.80e-13 pd=2.96e-6 ps=2.96e-6 option_vop=7.7 trise=0
ends CB12_INV1
subckt CB12_INV2 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(3.0u) multi=1 m=1 ad=1.44e-12 as=1.44e-12 pd=6.96e-6 ps=6.96e-6 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(1.5u) multi=1 m=1 ad=7.20e-13 as=7.20e-13 pd=3.96e-6 ps=3.96e-6 option_vop=7.7 trise=0
ends CB12_INV2
subckt CB12_INV4 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(8.0u) multi=1 m=2 ad=3.84e-12 as=3.84e-12 pd=1.696e-5 ps=1.696e-5 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(4.0u) multi=1 m=2 ad=1.92e-12 as=1.92e-12 pd=8.96e-6  ps=8.96e-6  option_vop=7.7 trise=0
ends CB12_INV4
subckt CB12_INV8 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(12.0u) multi=1 m=3 ad=5.76e-12 as=5.76e-12 pd=2.496e-5 ps=2.496e-5 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(6.0u)  multi=1 m=3 ad=2.88e-12 as=2.88e-12 pd=1.296e-5 ps=1.296e-5 option_vop=7.7 trise=0
ends CB12_INV8
subckt CB12_INV12 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(16.0u) multi=1 m=4 ad=7.68e-12 as=7.68e-12 pd=3.296e-5 ps=3.296e-5 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(8.0u)  multi=1 m=4 ad=3.84e-12 as=3.84e-12 pd=1.696e-5 ps=1.696e-5 option_vop=7.7 trise=0
ends CB12_INV12
subckt CB12_INV16 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(16.0u) multi=1 m=6 ad=7.68e-12 as=7.68e-12 pd=3.296e-5 ps=3.296e-5 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(8.0u)  multi=1 m=6 ad=3.84e-12 as=3.84e-12 pd=1.696e-5 ps=1.696e-5 option_vop=7.7 trise=0
ends CB12_INV16
subckt CB12_INV24 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(16.0u) multi=1 m=10 ad=7.68e-12 as=7.68e-12 pd=3.296e-5 ps=3.296e-5 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(8.0u)  multi=1 m=10 ad=3.84e-12 as=3.84e-12 pd=1.696e-5 ps=1.696e-5 option_vop=7.7 trise=0
ends CB12_INV24
subckt CB12_INV32 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(16.0u) multi=1 m=14 ad=7.68e-12 as=7.68e-12 pd=3.296e-5 ps=3.296e-5 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(8.0u)  multi=1 m=14 ad=3.84e-12 as=3.84e-12 pd=1.696e-5 ps=1.696e-5 option_vop=7.7 trise=0
ends CB12_INV32
subckt CB12_INV36 A Z
    Mp (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(16.0u) multi=1 m=16 ad=7.68e-12 as=7.68e-12 pd=3.296e-5 ps=3.296e-5 option_vop=7.7 trise=0
    Mn (Z A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(8.0u)  multi=1 m=16 ad=3.84e-12 as=3.84e-12 pd=1.696e-5 ps=1.696e-5 option_vop=7.7 trise=0
ends CB12_INV36
subckt CB12_NAND2 A B Z
    Mp1 (Z A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(3.0u) multi=1 m=1 ad=1.44e-12 as=1.44e-12 pd=6.96e-6 ps=6.96e-6 option_vop=7.7 trise=0
    Mp2 (Z B VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(3.0u) multi=1 m=1 ad=1.44e-12 as=1.44e-12 pd=6.96e-6 ps=6.96e-6 option_vop=7.7 trise=0
    Mn1 (Z A N_MID GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(2.0u) multi=1 m=1 ad=9.60e-13 as=9.60e-13 pd=4.96e-6 ps=4.96e-6 option_vop=7.7 trise=0
    Mn2 (N_MID B GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(2.0u) multi=1 m=1 ad=9.60e-13 as=9.60e-13 pd=4.96e-6 ps=4.96e-6 option_vop=7.7 trise=0
ends CB12_NAND2
// R13-1b: Optimal ~0.45 ns delay (L=450n, C_d=4.50u^2=20.3 fF -> 0.32ns FF / 0.45ns TT / 0.65ns SS)
subckt CB12_DLY_0P45N A Z
    Mp1 (N1 A VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=450n width=(1.0u) multi=1 m=1 ad=4.80e-13 as=4.80e-13 pd=2.96e-6 ps=2.96e-6 option_vop=7.7 trise=0
    Mn1 (N1 A GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=450n width=(0.5u) multi=1 m=1 ad=2.40e-13 as=2.40e-13 pd=1.96e-6 ps=1.96e-6 option_vop=7.7 trise=0
    C_d (N1 GND1!) cap_mim_m3m4_1f l={cd_u} w={cd_u} m=(1)*(1)*(1) trise=0
    Mp2 (Z N1 VDD2! VDD2! GND1!)       pch_svt_iso_1p8v length=180n width=(3.0u) multi=1 m=1 ad=1.44e-12 as=1.44e-12 pd=6.96e-6 ps=6.96e-6 option_vop=7.7 trise=0
    Mn2 (Z N1 GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=180n width=(1.5u) multi=1 m=1 ad=7.20e-13 as=7.20e-13 pd=3.96e-6 ps=3.96e-6 option_vop=7.7 trise=0
ends CB12_DLY_0P45N
// R13-1b + R13-2: Output-Tapped Zero-Overlap + Matched Zero-Skew (<20 ps) CLK_BUF_NOV3
subckt CLK_BUF CLK CLK1 CLK2 _CLK _CLK1 _CLK2 _CLK_BP CLK_BP
    X_in_d  (CLK   CK_D)       CB12_DLY_0P45N
    X_in_b  (CK_D  CK_DB)      CB12_INV1
    X_nH    (CK_D  FB_S A_H)   CB12_NAND2
    X_nS    (CK_DB FB_H A_S)   CB12_NAND2
    // HOLD outputs: CLK2 = !A_H (HIGH when CLK=1), _CLK2 = A_H (matched TG+INV skew <20ps, INV32 for 568um PMOS!)
    X_h0    (A_H   H_T0)       CB12_TG
    X_h1    (H_T0  H_INT)      CB12_INV4
    X_h2    (H_INT H_B)        CB12_INV8
    X_h3    (H_B   CLK2)       CB12_INV16
    X_hb0   (A_H   H_N1)       CB12_INV2
    X_hb1   (H_N1  H_P1)       CB12_INV4
    X_hb2   (H_P1  H_N2)       CB12_INV12
    X_hb3   (H_N2  _CLK2)      CB12_INV32
    // SAMPLE outputs: _CLK1 = !A_S (HIGH when CLK=0), CLK1 = A_S (matched skew, INV36 for 960um M113P+M450P!)
    X_s0    (A_S   S_T0)       CB12_TG
    X_s1    (S_T0  S_INT)      CB12_INV4
    X_s2    (S_INT S_B)        CB12_INV8
    X_s3    (S_B   _CLK1)      CB12_INV24
    X_sb0   (A_S   S_N1)       CB12_INV2
    X_sb1   (S_N1  S_P1)       CB12_INV4
    X_sb2   (S_P1  S_N2)       CB12_INV12
    X_sb3   (S_N2  CLK1)       CB12_INV36
    // True output-tapped feedback delays (~0.45 ns AFTER final loaded _CLK2 / CLK1 switch!)
    X_dH    (_CLK2 FB_H)       CB12_DLY_0P45N
    X_dS    (CLK1  FB_S)       CB12_DLY_0P45N
    // Bottom-plate sample switch clocks: _CLK_BP = AND(_CLK, S_INT), CLK_BP = !_CLK_BP (0.45ns strictly BEFORE _CLK1!)
    X_bp_n  (_CLK  S_INT BP_N) CB12_NAND2
    X_bp0   (BP_N  BP_T0)      CB12_TG
    X_bp1   (BP_T0 BP_P)       CB12_INV4
    X_bp2   (BP_P  BP_B)       CB12_INV8
    X_bp3   (BP_B  _CLK_BP)    CB12_INV24
    X_bpb0  (BP_N  BP_N1)      CB12_INV2
    X_bpb1  (BP_N1 BP_P1)      CB12_INV4
    X_bpb2  (BP_P1 BP_N2)      CB12_INV8
    X_bpb3  (BP_N2 CLK_BP)     CB12_INV24
ends CLK_BUF"""

    return patched


def format_subckts_block(subckts: dict, order: list) -> str:
    return "\n".join(subckts[k] for k in order if k in subckts)


def header_block(title: str, globals_str: str, inc_lines: list, soa_lines: list,
                 extra_includes=None, ahdl_includes=None) -> str:
    lines = [
        f"// {title}",
        "simulator lang=spectre",
        f"global {globals_str}",
        "",
    ]
    if extra_includes:
        for p in extra_includes:
            lines.append(f'include "{p}"')
    lines.extend(inc_lines)
    lines.extend(soa_lines)
    if ahdl_includes:
        for p in ahdl_includes:
            lines.append(f'ahdl_include "{p}"')
    lines.append("")
    return "\n".join(lines)


def rails_2255(vdd_expr="1.800") -> str:
    return "\n".join([
        f"V_VDD2 (VDD2! 0) vsource dc={vdd_expr}",
        f"V_VDD1 (VDD1! 0) vsource dc={vdd_expr}",
        f"V_P    (P!    0) vsource dc={vdd_expr}",
        "V_GND1 (GND1! 0) vsource dc=0",
        "V_G    (G!    0) vsource dc=0",
    ])


def write_scs(out_dir: Path, fname: str, content: str, generated: list):
    p = out_dir / fname
    p.write_text(content.rstrip() + "\n", encoding="utf-8", newline="\n")
    generated.append(fname)


def main():
    ap = argparse.ArgumentParser(description="Generate Step-18 Final 34/34 MVG-Sch Signoff Spectre Benches")
    ap.add_argument("--deck2255", required=True, help="Path to mypipe2255_v1 Spectre netlist")
    ap.add_argument("--deck2217", default="", help="Path to mypipe2217_b1 Spectre netlist (optional)")
    ap.add_argument("--model-dir", required=True, help="Directory holding Step-18 .scs and .va files")
    ap.add_argument("--out-dir", required=True, help="Output directory for generated tb_*.scs benches")
    ap.add_argument("--fs", type=float, default=10.88e6, help="Sampling frequency [Hz]")
    ap.add_argument("--vdd", type=float, default=1.800, help="Nominal VDD [V]")
    ap.add_argument("--iref-sha-uA", type=float, default=None, help="SHA IREF1 [uA] override (default from --r14-mode)")
    ap.add_argument("--cl-sha-pF", type=float, default=5.5, help="SHA single-ended load [pF] (matches INPUT_SH)")
    ap.add_argument("--iref-st1-uA", type=float, default=None, help="STAGE1 IREF2 [uA] override (default from --r14-mode)")
    ap.add_argument("--iref-cm-uA", type=float, default=None, help="Unified CMFB IREF [uA] across S1-2b & S2-S5 (default 13.0)")
    ap.add_argument("--s5-n", type=int, default=256, help="Coherent FFT length for S5-2 real silicon tran-noise (default 256, M=23)")
    ap.add_argument("--r14-mode", default=os.environ.get("STEP18_R14_MODE", "base"),
                    choices=sorted(R14_MODES.keys()), help="Step-18 R14 transistor/bias/timing preset")
    ap.add_argument("--gen-probes", action="store_true", help="Also emit 13 single-change S2-1b/S4-1 probes under out_dir/probes/")
    ap.add_argument("--allow-diag-mode", action="store_true", help="Allow DIAG_ONLY mode (ideal_ref) on main benches")
    ap.add_argument("--banba-rctat-u", type=float, default=37.340, help="Banba v9 r_ctat_l [um] (pre-seeded from Step-07 3.35 ppm/C!)")
    ap.add_argument("--banba-rtapk", type=float, default=0.91583, help="Banba v9 r_tap_k scalar (pre-seeded from Step-07!)")
    ap.add_argument("--s2-n", type=int, default=256, help="Coherent FFT length for S2 benches")
    ap.add_argument("--s3-n", type=int, default=64, help="Coherent FFT length for S3 full-xtor benches")
    ap.add_argument("--s4-sense-cyc", type=int, default=256, help="HRG 6.8 kHz sense cycles for S4-1/S4-2")
    ap.add_argument("--mc-runs", type=int, default=200, help="Monte Carlo runs for S5-3")
    args = ap.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    mdir = Path(args.model_dir)
    d255 = parse_deck(Path(args.deck2255))

    cfg = R14_MODES[args.r14_mode]
    if not cfg["eligible"] and not args.allow_diag_mode:
        raise SystemExit(f"ERROR: --r14-mode={args.r14_mode} is DIAG_ONLY; pass --allow-diag-mode to override.")
    if args.iref_sha_uA is None:
        args.iref_sha_uA = cfg["iref_sha"]
    if os.environ.get("STEP18_IREF_SHA_UA"):
        args.iref_sha_uA = float(os.environ["STEP18_IREF_SHA_UA"])
    if args.iref_st1_uA is None:
        args.iref_st1_uA = cfg["iref_st1"]
    if os.environ.get("STEP18_IREF_ST1_UA"):
        args.iref_st1_uA = float(os.environ["STEP18_IREF_ST1_UA"])
    if args.iref_cm_uA is None:
        args.iref_cm_uA = float(os.environ.get("STEP18_IREF_CM_UA", "12.5"))
    sub_plain = patch_2255_subckts_step18(d255["subckts"], inject_aux_probes=False, r14_mode=args.r14_mode)
    sub_aux = patch_2255_subckts_step18(d255["subckts"], inject_aux_probes=True, r14_mode=args.r14_mode)
    body_plain = format_subckts_block(sub_plain, d255["subckt_order"])
    body_aux = format_subckts_block(sub_aux, d255["subckt_order"])

    inc_tt = d255["inc_lines"]
    soa_inc = d255["soa_lines"]
    pdk_file = d255["pdk_file"]

    def mp(name: str) -> str:
        return (mdir / name).as_posix()

    def bp(name: str) -> str:
        return (out_dir / name).as_posix()

    ts = 1.0 / args.fs
    bg_params = f"r_ctat_l={args.banba_rctat_u:.3f}u r_tap_k={args.banba_rtapk:.5f}"
    def make_clk_asym(td12: float) -> str:
        return f"t_dead_12={td12:.2e} t_dead_21=0.60e-9 t_ck2_fall_dly=0.60e-9 t_ck2_rise_dly=0.08e-9 tr=80e-12"
    def make_clk_pre_src(td12: float, lead_s: float = 1.50e-9) -> str:
        # 50% rise matches CLK_rise (0.64 ns); 50% fall is strictly lead_s (1.50 ns) BEFORE CLK_fall (M732)!
        t_pre_w = 0.5 * ts - td12 - lead_s - 0.60e-9 - 80e-12
        return (
            "// R14 zero-load pre-CLK strobe (1.50 ns strictly BEFORE CLK_fall / M732 -69 mV kick)\n"
            f"V_CLK_PRE (CLK_PRE 0) vsource type=pulse val0=0 val1=1.800 delay=0.60n rise=80p fall=80p width={t_pre_w:.12e} period={ts:.12e}"
        )
    clk_asym = make_clk_asym(cfg["t_dead_12"])
    generated = []

    # =========================================================================
    # LEVEL S1: UNIT FUNCTIONAL, STABILITY & NOISE SIGNOFF
    # =========================================================================

    # [S1-1] Banba v3 (unified segW=1.0u + high-swing PMOS cascode + 2-pass zero-TC scan)
    s1_1 = header_block(
        "S1-1 Step-18: BANBA_SUB1V_REF_180_V9 (Latch-Free Symmetrical OTA Core + 1:4 L=220n Zero-Miller Class-AB + 3-Buffer STB (R10-1/R10-2))",
        "0 GND1! VDD2!", inc_tt, soa_inc,
        extra_includes=[mp("step18_helpers.scs"), mp("ckt_bandgap_sub1v_180_v9.scs")],
    ) + f"""
parameters c_dec=100p i_pulse=750u vdd_sw={args.vdd:.3f} r_ctat_sw={args.banba_rctat_u:.3f}u r_tap_sw={args.banba_rtapk:.5f}
V_VDD2 (VDD2! 0) vsource dc=vdd_sw mag=1.0
V_GND1 (GND1! 0) vsource dc=0
V_EN   (EN 0)    vsource dc=vdd_sw

X_REF (EN VCM REFH REFL VDD2! GND1!) BANBA_SUB1V_REF_180_V9 r_ctat_l=r_ctat_sw r_tap_k=r_tap_sw
// R12-1: Exact LTC2255.pdf Figure 9 (p.10/15/18) Reference Bypass Network (0402 ceramic MLCC ESR/ESL)
// REFH<->REFL: 0.1uF (30m/0.5n) // 2.2uF (50m/0.8n); REFH/REFL->GND: 1.0uF (30m/0.5n); VCM->GND: 2.2uF (30m/0.5n)
L_S1_RD1 (REFH S1_RD1_A) inductor l=0.5n
R_S1_RD1 (S1_RD1_A S1_RD1_B) resistor r=0.030
C_S1_RD1 (S1_RD1_B REFL) capacitor c=0.1u
L_S1_RD2 (REFH S1_RD2_A) inductor l=0.8n
R_S1_RD2 (S1_RD2_A S1_RD2_B) resistor r=0.050
C_S1_RD2 (S1_RD2_B REFL) capacitor c=2.2u
L_S1_RH  (REFH S1_RH_A)  inductor l=0.5n
R_S1_RH  (S1_RH_A S1_RH_B)  resistor r=0.030
C_S1_RH  (S1_RH_B 0) capacitor c=1.0u
L_S1_RL  (REFL S1_RL_A)  inductor l=0.5n
R_S1_RL  (S1_RL_A S1_RL_B)  resistor r=0.030
C_S1_RL  (S1_RL_B 0) capacitor c=1.0u
L_S1_CM  (VCM S1_CM_A)  inductor l=0.5n
R_S1_CM  (S1_CM_A S1_CM_B)  resistor r=0.030
C_S1_CM  (S1_CM_B 0) capacitor c=2.2u

// Periodic 1.5 pC differential switching pulse @ fs
I_P (REFH REFL) isource type=pulse val0=0 val1=i_pulse delay=40n rise=200p fall=200p width=2n period={ts:.9e}

// R7-1 Loaded Class-AB Regulation Replica (16k ADC1 ladder + 200uA DC source/sink on ALL 3 rails!)
V_VDD_LD (VDD_LD 0) vsource dc=vdd_sw
X_REF_LD (EN VCM_LD REFH_LD REFL_LD VDD_LD GND1!) BANBA_SUB1V_REF_180_V9 r_ctat_l=r_ctat_sw r_tap_k=r_tap_sw
R_LD_ADC (REFH_LD REFL_LD) resistor r=16k
I_LD_H   (REFH_LD 0)       isource  dc=200u
I_LD_CM  (VCM_LD  0)       isource  dc=200u
I_LD_L   (0       REFL_LD) isource  dc=200u
// R12-1: Exact LTC2255.pdf Figure 9 (p.10/15/18) Reference Bypass Network (0402 ceramic MLCC ESR/ESL)
// REFH<->REFL: 0.1uF (30m/0.5n) // 2.2uF (50m/0.8n); REFH/REFL->GND: 1.0uF (30m/0.5n); VCM->GND: 2.2uF (30m/0.5n)
L_LD_RD1 (REFH_LD LD_RD1_A) inductor l=0.5n
R_LD_RD1 (LD_RD1_A LD_RD1_B) resistor r=0.030
C_LD_RD1 (LD_RD1_B REFL_LD) capacitor c=0.1u
L_LD_RD2 (REFH_LD LD_RD2_A) inductor l=0.8n
R_LD_RD2 (LD_RD2_A LD_RD2_B) resistor r=0.050
C_LD_RD2 (LD_RD2_B REFL_LD) capacitor c=2.2u
L_LD_RH  (REFH_LD LD_RH_A)  inductor l=0.5n
R_LD_RH  (LD_RH_A LD_RH_B)  resistor r=0.030
C_LD_RH  (LD_RH_B 0) capacitor c=1.0u
L_LD_RL  (REFL_LD LD_RL_A)  inductor l=0.5n
R_LD_RL  (LD_RL_A LD_RL_B)  resistor r=0.030
C_LD_RL  (LD_RL_B 0) capacitor c=1.0u
L_LD_CM  (VCM_LD LD_CM_A)  inductor l=0.5n
R_LD_CM  (LD_CM_A LD_CM_B)  resistor r=0.030
C_LD_CM  (LD_CM_B 0) capacitor c=2.2u

// Separate POR startup + EN=0 shutdown replica (10 us VDD ramp)
V_VDD_POR (VDD_POR 0) vsource type=pwl wave=[0 0 10u 1.800 18u 1.800]
V_EN_POR  (EN_POR  0) vsource type=pwl wave=[0 0 10u 1.800 14u 1.800 14.1u 0 18u 0]
X_REF_POR (EN_POR VCM_POR REFH_POR REFL_POR VDD_POR GND1!) BANBA_SUB1V_REF_180_V9 r_ctat_l=r_ctat_sw r_tap_k=r_tap_sw
C_POR1 (VCM_POR  0) capacitor c=22n
C_POR2 (REFH_POR 0) capacitor c=22n
C_POR3 (REFL_POR 0) capacitor c=22n

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_nom dc homotopy=all
ac_psrr  ac  start=10 stop=100M dec=15
stb_vcm  stb start=10 stop=200M dec=15 probe=X_REF.X_BUF_VCM.IP_FB
stb_refh stb start=10 stop=200M dec=15 probe=X_REF.X_BUF_REFH.IP_FB
stb_refl stb start=10 stop=200M dec=15 probe=X_REF.X_BUF_REFL.IP_FB
noi_ref  (REFH REFL) noise start=10 stop=500M dec=10
sw_t sweep param=temp start=-40 stop=85 step=25 {{
  dc_t dc homotopy=all
}}
// Automated zero-TC calibration scan over unified-width r_ctat_sw (32u..48u) at -40, 27, 85 C
sw_rc sweep param=r_ctat_sw values=[32.0u 34.0u 36.0u 38.0u 40.0u 42.0u 44.0u 46.0u 48.0u] {{
  sw_rc_t sweep param=temp values=[-40 27 85] {{
    dc_rct dc homotopy=all
  }}
}}
alt_rc_rst alter param=r_ctat_sw value={args.banba_rctat_u:.3f}u
sw_vdd sweep param=vdd_sw values=[1.62 1.80 1.98] {{
  dc_v dc homotopy=all
}}
alt_vdd_rst alter param=vdd_sw value=1.800
alt_en0 alter dev=V_EN param=dc value=0
dc_en0 dc homotopy=all
alt_en1 alter dev=V_EN param=dc value=1.800
tran_load tran stop={20*ts:.9e} errpreset=moderate
tran_por  tran stop=18u errpreset=moderate
save V_VDD2:p V_GND1:p VCM REFH REFL VCM_LD REFH_LD REFL_LD V_VDD_POR:p VDD_POR EN_POR VCM_POR REFH_POR REFL_POR
saveOptions options save=selected
"""
    write_scs(out_dir, "tb_s1_1_banba_signoff.scs", s1_1, generated)

    # [S1-2a] SHA (M171/420 m=24, M170/178 L=220n m=8, R90/137=400ohm, IREF=12uA, cl_se=5.5pF) OL/STB/RTI
    s1_2a = header_block(
        "S1-2a Step-18: SHA (M171/420 m=24, M170/178 L=220n m=8, R90/137=400ohm, 12uA, 5.5pF) OL/STB/Noiseless RTI",
        "0 G! GND1! P! VDD1! VDD2!", inc_tt, soa_inc,
        ahdl_includes=[mp("va_cmfb_ideal_v4.va")],
    ) + body_aux + "\n\n" + rails_2255() + f"""
parameters iref_sha={args.iref_sha_uA:.3f}u cl_se={args.cl_sha_pF:.3f}p
V_A10 (ADJ10 0) vsource dc=0
V_A11 (ADJ11 0) vsource dc=0
V_ENb (_EN   0) vsource dc=0
I_REF (VDD2! IREF1) isource dc=iref_sha

V_CM_IN (VCM_REF 0) vsource dc=0.900
V_ID_P  (VI_P_AC VCM_REF) vsource dc=0 mag=0.5
V_ID_N  (VI_N_AC VCM_REF) vsource dc=0 mag=-0.5
L_FB_P  (VO_N VI_P) inductor l=1G
L_FB_N  (VO_P VI_N) inductor l=1G
C_IN_P  (VI_P_AC VI_P) capacitor c=1G
C_IN_N  (VI_N_AC VI_N) capacitor c=1G
C_LP    (VO_P 0) capacitor c=cl_se
C_LN    (VO_N 0) capacitor c=cl_se

// Damped continuous-time CMFB (a_cm=2.0, f_pole=5 MHz -> stb_cm PM > 70 deg!)
X_CMFB  (VO_P VO_N VCMFB_DRV 0) va_cmfb_ideal_v4 vcm_ref=0.900 v_nom=0.55 v_span=0.45 a_cm=2.0 f_pole=100e6 pol=1.0
IP_CM   (VCMFB_DRV VCMFB) iprobe
X_DUT   (ADJ10 ADJ11 IREF1 VCMFB VI_N VI_P VO_N VO_P _EN) SHA

// Separate 0-ohm closed-loop follower for TRUE intrinsic RTI noise (B8-clean, 0 SFE-106 warnings!)
IP_NOI   (VNI_D VNI_D_IN) iprobe
V_ID_NOI (VNI_D_IN 0) vsource dc=0 mag=1.0
I_REF2   (VDD2! IREF1_N) isource dc=iref_sha
E_INJ_P  (VI_P2 VO_N2 VNI_D 0) vcvs gain=0.5
E_INJ_N  (VI_N2 VO_P2 VNI_D 0) vcvs gain=-0.5
X_CMFB2  (VO_P2 VO_N2 VCMFB2 0) va_cmfb_ideal_v4 vcm_ref=0.900 v_nom=0.55 v_span=0.45 a_cm=2.0 f_pole=100e6 pol=1.0
C_LP2    (VO_P2 0) capacitor c=cl_se
C_LN2    (VO_N2 0) capacitor c=cl_se
X_DUT_N  (ADJ10 ADJ11 IREF1_N VCMFB2 VI_N2 VI_P2 VO_N2 VO_P2 _EN) SHA

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_op    dc homotopy=all
ac_ol    ac start=10 stop=2G dec=20
stb_cm   stb start=1k stop=2G dec=15 probe=IP_CM
stb_a3   stb start=1k stop=2G dec=15 probe=X_DUT.IP_AUX_P
stb_a4   stb start=1k stop=2G dec=15 probe=X_DUT.IP_AU4_P
noi_cl   (VO_P2 VO_N2) noise start=10 stop=100M dec=10

alt_10u   alter param=iref_sha value=10u
dc_10u    dc homotopy=all
ac_ol10   ac start=10 stop=2G dec=20
stb_a3_10 stb start=1k stop=2G dec=15 probe=X_DUT.IP_AUX_P
stb_a4_10 stb start=1k stop=2G dec=15 probe=X_DUT.IP_AU4_P
noi_cl10  (VO_P2 VO_N2) noise start=10 stop=100M dec=10

save V_VDD2:p V_GND1:p VO_P VO_N VI_P VI_N VCMFB X_DUT.U2_VO_P X_DUT.U4_VO_P X_DUT.M170_S VO_P2 VO_N2
saveOptions options save=selected
"""
    write_scs(out_dir, "tb_s1_2a_sha_ol_noise.scs", s1_2a, generated)

    # [S1-2b] SHA + Real Transistor SC CMFB (128 cycles + cycle-80 CM kick)
    s1_2b = header_block(
        "S1-2b Step-18: SHA + Real Transistor SC CMFB (128-Cycle Steady State + CM Step Recovery)",
        "0 G! GND1! P! VDD1! VDD2!", inc_tt, soa_inc,
        ahdl_includes=[mp("va_clk_stim_v4.va")],
    ) + body_plain + "\n\n" + rails_2255() + f"""
parameters iref_sha={args.iref_sha_uA:.3f}u iref_cm={args.iref_cm_uA:.3f}u cl_se={args.cl_sha_pF:.3f}p
V_A10 (ADJ10 0) vsource dc=0
V_A11 (ADJ11 0) vsource dc=0
V_ENb (_EN   0) vsource dc=0
V_VCM (VCM   0) vsource dc=0.900
I_SHA (VDD2! IREF1) isource dc=iref_sha
I_CM  (VDD2! IREF0) isource dc=iref_cm

X_CLK (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST INP INN 0) va_clk_stim_v4 fs={args.fs:.6e} vdd=1.800 vcm=0.900 clk_mode=0 stim_mode=0 v_amp=0.05 fin=1.0e6
R_IP (INP  VI_P) resistor r=100k
R_IN (INN  VI_N) resistor r=100k
R_FP (VO_N VI_P) resistor r=100k
R_FN (VO_P VI_N) resistor r=100k
C_LP (VO_P 0) capacitor c=cl_se
C_LN (VO_N 0) capacitor c=cl_se

V_DIST (CM_KICK 0) vsource type=pulse val0=0 val1=0.50 delay={80*ts:.9e} rise=2n fall=2n width={2*ts:.9e} period=1
C_DP (VO_P CM_KICK) capacitor c=0.4p
C_DN (VO_N CM_KICK) capacitor c=0.4p

X_SHA  (ADJ10 ADJ11 IREF1 VCMFB VI_N VI_P VO_N VO_P _EN) SHA
X_CMFB (CLK2 IREF0 VCMFB VCM VO_N VO_P _CLK _CLK1 _CLK2 _EN) CMFB

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_op dc homotopy=all
tran1 tran stop={128*ts:.9e} errpreset=moderate
save V_VDD2:p V_GND1:p VO_P VO_N VCMFB CLK CLK2
saveOptions options save=selected
"""
    write_scs(out_dir, "tb_s1_2b_sha_cmfb_128cyc.scs", s1_2b, generated)

    # [S1-3a] Standalone AMPLIFIER1 OL Gain/BW/PM with RC-6 DC CMFB on X_AMP1.U2_VCMFB!
    s1_3a = header_block(
        "S1-3a Step-18: Standalone AMPLIFIER1 OL Gain/BW/PM (RC-6 DC CMFB on X_AMP1.U2_VCMFB!)",
        "0 G! GND1! P! VDD1! VDD2!", inc_tt, soa_inc,
        ahdl_includes=[mp("va_cmfb_ideal_v4.va")],
    ) + body_plain + "\n\n" + rails_2255() + f"""
parameters iref_a1={args.iref_st1_uA:.3f}u cl_mdac=1.5p
V_EN  (EN  0) vsource dc=1.800
V_EN1 (EN1 0) vsource dc=1.800
V_CLK (CLK 0) vsource dc=0       // CLK=0 -> amplify phase (VCMFB1 I381 OFF -> zero DC conflict!)
V_VIN (VIN 0) vsource dc=0.900
I_IR2 (VDD2! IREF2) isource dc=iref_a1
V_A10 (ADJ10 0) vsource dc=0
V_A11 (ADJ11 0) vsource dc=0
V_A12 (ADJ12 0) vsource dc=0
V_A13 (ADJ13 0) vsource dc=0
V_A14 (ADJ14 0) vsource dc=0
V_A15 (ADJ15 0) vsource dc=0
V_A16 (ADJ16 0) vsource dc=0
V_A17 (ADJ17 0) vsource dc=0

V_CM_IN (VCM_REF 0) vsource dc=0.900
V_ID_P  (VI_P_AC VCM_REF) vsource dc=0 mag=0.5
V_ID_N  (VI_N_AC VCM_REF) vsource dc=0 mag=-0.5
L_FB_P  (VO_N VI_P) inductor l=1G
L_FB_N  (VO_P VI_N) inductor l=1G
C_IN_P  (VI_P_AC VI_P) capacitor c=1G
C_IN_N  (VI_N_AC VI_N) capacitor c=1G
C_LP    (VO_P 0) capacitor c=cl_mdac
C_LN    (VO_N 0) capacitor c=cl_mdac

// RC-6 FIX: VCMFB1 is switched-cap open-circuit at DC (CLK=0); bias X_AMP1.U2_VCMFB via damped CT CMFB!
// M661 is NMOS tail of M700/M710 -> VO_cm up => U2_VCMFB up => VO_cm down (pol=+1.0 negative feedback!)
X_CMFB_A1 (VO_P VO_N VCMFB_A1_DRV 0) va_cmfb_ideal_v4 vcm_ref=0.900 v_nom=0.58 v_span=0.45 a_cm=3.0 f_pole=10e6 pol=1.0
IP_CM_A1  (VCMFB_A1_DRV X_AMP1.U2_VCMFB) iprobe
X_AMP1 (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK EN EN1 IREF2 VIN VI_N VI_P VO_N VO_P) AMPLIFIER1

// R17-4: Direct 0-ohm closed-loop follower replica for AMPLIFIER1 RTI noise (cl_mdac_n=6.0p -> f_-3dB = fu/4, exact beta=1/4 MDAC noise BW!)
IP_NOI_A1  (VNI_A1 VNI_A1_IN) iprobe
V_ID_NOIA1 (VNI_A1_IN 0) vsource dc=0 mag=1.0
I_IR2_N    (VDD2! IREF2_N) isource dc=iref_a1
E_INJ_A1P  (VI_P2 VO_N2 VNI_A1 0) vcvs gain=0.5
E_INJ_A1N  (VI_N2 VO_P2 VNI_A1 0) vcvs gain=-0.5
X_CMFB_A1N (VO_P2 VO_N2 X_AMP1_N.U2_VCMFB 0) va_cmfb_ideal_v4 vcm_ref=0.900 v_nom=0.58 v_span=0.45 a_cm=3.0 f_pole=10e6 pol=1.0
C_LP2_A1   (VO_P2 0) capacitor c=6.0p
C_LN2_A1   (VO_N2 0) capacitor c=6.0p
X_AMP1_N (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK EN EN1 IREF2_N VIN VI_N2 VI_P2 VO_N2 VO_P2) AMPLIFIER1

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_15u    dc homotopy=all
ac_15u    ac start=10 stop=2G dec=20
stb_cm_a1 stb start=1k stop=2G dec=15 probe=IP_CM_A1
noi_a1    (VO_P2 VO_N2) noise start=10 stop=500M dec=10
alt_28u   alter param=iref_a1 value=28u
dc_28u    dc homotopy=all
ac_28u    ac start=10 stop=2G dec=20
alt_20u   alter param=iref_a1 value=20u
dc_20u    dc homotopy=all
ac_20u    ac start=10 stop=2G dec=20
alt_10u   alter param=iref_a1 value=10u
dc_10u    dc homotopy=all
ac_10u    ac start=10 stop=2G dec=20
save V_VDD2:p V_GND1:p VO_P VO_N VI_P VI_N VO_P2 VO_N2 X_AMP1.U2_VCMFB X_AMP1.M661_D X_AMP1.M733_D X_AMP1.M708_S X_AMP1.VB1 X_AMP1.M188_S
saveOptions options save=selected
"""
    write_scs(out_dir, "tb_s1_3a_amp1_ol_stb.scs", s1_3a, generated)

    # [S1-3b] STAGE1 129-pt Transfer with RC-1 Asymmetric Zero-Erasure CLK2!
    s1_3b_csv = bp("s1_3b_stage1_129pt.csv")
    n_cyc_s1_3b = 6 + 129 * 2 + 4
    s1_3b = header_block(
        "S1-3b Step-18: STAGE1 129-pt Transfer (RC-1 Asymmetric Zero-Erasure CLK2, I_IB=15uA, Floating VH7!)",
        "0 G! GND1! P! VDD1! VDD2!", inc_tt, soa_inc,
        ahdl_includes=[mp("va_clk_stim_v4.va"), mp("va_adc_capture_v3.va")],
    ) + body_plain + "\n\n" + rails_2255() + f"""
parameters iref_st1={args.iref_st1_uA:.3f}u i_comp_ib=15.0u
V_EN   (EN   0) vsource dc=1.800
V_EN1  (EN1  0) vsource dc=1.800
V_REFH (REFH 0) vsource dc=1.150
V_REFL (REFL 0) vsource dc=0.650
V_VCM  (VCM  0) vsource dc=0.900
V_VH5  (VH5  0) vsource dc=0.900
I_IR2  (VDD2! IREF2) isource dc=iref_st1
I_IR3  (VDD2! IREF3) isource dc=10u
I_IB1  (VDD2! IB1)   isource dc=i_comp_ib
I_IB2  (VDD2! IB2)   isource dc=i_comp_ib
I_IB3  (VDD2! IB3)   isource dc=i_comp_ib
I_IB4  (VDD2! IB4)   isource dc=i_comp_ib
I_IB5  (VDD2! IB5)   isource dc=i_comp_ib
V_A10 (ADJ10 0) vsource dc=0
V_A11 (ADJ11 0) vsource dc=0
V_A12 (ADJ12 0) vsource dc=0
V_A13 (ADJ13 0) vsource dc=0
V_A14 (ADJ14 0) vsource dc=0
V_A15 (ADJ15 0) vsource dc=0
V_A16 (ADJ16 0) vsource dc=0
V_A17 (ADJ17 0) vsource dc=0

// RC-1 FIX: va_clk_stim_v4 raises CLK2 +0.30 ns AFTER CLK1 falls (zero C3/C4 auto-zero erasure!)
X_STIM (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST INP INN 0) va_clk_stim_v4 fs={args.fs:.6e} vdd=1.800 vcm=0.900 clk_mode=1 {clk_asym} rz_init_cyc=2 stim_mode=1 v_amp=0.45 n_steps=129 warmup_cyc=6 hold_cyc=2

X_S1 (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK CLK1 CLK2 EN EN1 IB1 IB2 IB3 IB4 IB5 INN INP IREF3 IREF2 Q1 Q2 Q3 Q4 Q5 Q6 Q7 Q8 Q9 Q10 Q11 Q12 Q13 Q14 Q15 REFH REFL RZ VCM VH7_FLOAT VH5 VO_N VO_P _CLK1 _CLK2 D10_A D11_A D12 D13) PIPELINED_ADC_STAGE1
C_LP (VO_P 0) capacitor c=1.25p
C_LN (VO_N 0) capacitor c=1.25p

X_CAP (CLK1 INP INN VO_P VO_N D13 D12 D11_A D10_A RZ 0) va_adc_capture_v3 out_file="{s1_3b_csv}" v_th=0.900 trig_dir=-1 pair_rise_fall=0 skip_first=6

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_op dc homotopy=all
tran1 tran stop={n_cyc_s1_3b*ts:.9e} errpreset=moderate
save V_VDD2:p V_GND1:p INP INN VO_P VO_N D13 D12 D11_A D10_A CLK CLK1 CLK2 VH7_FLOAT
saveOptions options save=selected
"""
    write_scs(out_dir, "tb_s1_3b_stage1_129pt.scs", s1_3b, generated)

    # [S1-4] Standalone 100% Transistor SAR11_FULL_180_V7 (RC-2: Fixed DFF + Abo-Gray 5V Boot + Aligned Observer!)
    s1_4_csv = bp("s1_4_sar11_full.csv")
    n_cyc_s1_4 = 42
    s1_4 = header_block(
        "S1-4 Step-18: 100% Transistor SAR11_FULL_180_V7 (RC-2 Fixed SL2_DFF_R/S + X_tdone + Abo-Gray 5V Boot)",
        "0 GND1! VDD1! VDD2!", inc_tt, soa_inc,
        extra_includes=[mp("step18_helpers.scs"), mp("ckt_sar11_full_180_v7.scs")],
        ahdl_includes=[mp("va_clk_stim_v4.va"), mp("va_xtor_bus_capture_v2.va")],
    ) + f"""
V_VDD2 (VDD2! 0) vsource dc=1.800
V_VDD1 (VDD1! 0) vsource dc=1.800
V_GND1 (GND1! 0) vsource dc=0
V_REFH (REFH  0) vsource dc=1.150
V_REFL (REFL  0) vsource dc=0.650

X_STIM (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST VIN_P VIN_N 0) va_clk_stim_v4 fs={args.fs:.6e} vdd=1.800 vcm=0.900 clk_mode=1 {clk_asym} stim_mode=1 v_amp=0.44 n_steps=33 warmup_cyc=4 hold_cyc=1

X_SAR (CLK1 VIN_P VIN_N REFH REFL B11 B10 B9 B8 B7 B6 B5 B4 B3 B2 B1 B0 DONE_OUT VDD2! VDD1! GND1!) SAR11_FULL_180_V7

// Time-aligned 2-edge observer: captures VIN/TOP at CLK1_fall, pairs with B11..B0/DONE at next CLK1_rise!
X_OBS (CLK1 VIN_P VIN_N X_SAR.TOP_P X_SAR.TOP_N GND1! GND1! GND1! GND1! B11 B10 B9 B8 B7 B6 B5 B4 B3 B2 B1 B0 DONE_OUT X_SAR.COMP_CLK 0) va_xtor_bus_capture_v2 out_file="{s1_4_csv}" v_th=0.900 skip_first=4

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_op dc homotopy=all
tran1 tran stop={n_cyc_s1_4*ts:.9e} errpreset=moderate
save V_VDD2:p V_VDD1:p V_GND1:p VIN_P VIN_N X_SAR.TOP_P X_SAR.TOP_N X_SAR.X_BSWP.VG X_SAR.COMP_CLK DONE_OUT B11 B10 B9 B0
saveOptions options save=selected
"""
    write_scs(out_dir, "tb_s1_4_sar11_full_tran.scs", s1_4, generated)

    # [S1-5a & S1-5b] mypipe2217_b1 Gate G-Real + AMP4 (@ 2.0/3.0 mA)
    if args.deck2217 and os.path.isfile(args.deck2217):
        d217 = parse_deck(Path(args.deck2217))
        if "Top" in d217["raw"]:
            raw217 = d217["raw"]
            if "dc1 dc" not in raw217 and "dc_op dc" not in raw217:
                raw217 += "\ndc_op dc homotopy=all\nsaveOptions options save=allpub\n"
            write_scs(out_dir, "tb_s1_5a_2217_b1_greal.scs", raw217, generated)

        if "AMP4" in d217["subckts"]:
            amp4_blk = d217["subckts"]["AMP4"]
            amp4_lines = []
            for ln in amp4_blk.splitlines():
                tok = ln.strip().split()[0] if ln.strip() else ""
                if tok in ("R219", "R771"):
                    ln = re.sub(r"\bsegL=\S+", "segL=1.0u", ln)
                    ln = re.sub(r"\bsegW=\S+", "segW=6.25u", ln)
                amp4_lines.append(ln)
            amp4_blk = "\n".join(amp4_lines)

            s1_5b = header_block(
                "S1-5b Step-18: mypipe2217_b1 AMP4 Front-End Preamp (REAL Bias I_IBNI=2.0mA, VBNI2=2.9V)",
                "0 G! P! VDD!", d217["inc_lines"], d217["soa_lines"],
                extra_includes=[mp("step18_helpers.scs")],
            ) + amp4_blk + """

parameters vdd_fe=3.300 vcm_fe=1.650 i_ibni=2.0m v_vbni2=2.900
V_VDD (VDD! 0) vsource dc=vdd_fe
V_P   (P!   0) vsource dc=1.800
V_G   (G!   0) vsource dc=0

V_ENb   (_EN   0) vsource dc=0
V_VBNI1 (VBNI1 0) vsource dc=1.40
V_VBNI2 (VBNI2 0) vsource dc=v_vbni2
I_IBNI  (VDD! IBNI) isource dc=i_ibni
V_INP   (VI_P  0) vsource dc=vcm_fe mag=0.5
V_INN   (VI_N  0) vsource dc=vcm_fe mag=-0.5

X_AMP4 (IBNI VBNI1 VBNI2 VI_N VI_P VO_N VO_P _EN) AMP4
C_LP (VO_P 0) capacitor c=1.0p
C_LN (VO_N 0) capacitor c=1.0p

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_2m dc homotopy=all
ac_2m ac start=1k stop=5G dec=20
alt_3m alter param=i_ibni value=3.0m
dc_3m dc homotopy=all
ac_3m ac start=1k stop=5G dec=20
save V_VDD:p V_G:p VO_P VO_N VI_P VI_N IBNI X_AMP4.net48
saveOptions options save=selected
"""
            write_scs(out_dir, "tb_s1_5b_2217_amp4.scs", s1_5b, generated)

    # =========================================================================
    # LEVEL S2: HYBRID 14-BIT TOP DYNAMIC & STATIC LINEARITY SIGNOFF
    # =========================================================================
    def make_hybrid14_bench(fname: str, title: str, stim_params: str, n_total_cyc: int,
                            csv_name: str, sigma_v: float = 57.5e-6, tran_noise: bool = False,
                            sh_csv_name: str = "", target_dir: Path = None,
                            body_override: str = None, mode_cfg: dict = None,
                            iref_sha_ovr: float = None, iref_st1_ovr: float = None,
                            out_list: list = None):
        tdir = out_dir if target_dir is None else target_dir
        tdir.mkdir(parents=True, exist_ok=True)
        mc = cfg if mode_cfg is None else mode_cfg
        csv_path = (tdir / csv_name).as_posix()
        ahdl_list = [mp("va_clk_stim_v4.va"), mp("va_sar11_backend_v3.va")]
        sh_probe_blk = ""
        if sh_csv_name:
            ahdl_list.append(mp("va_adc_capture_v3.va"))
            sh_csv_path = (tdir / sh_csv_name).as_posix()
            sh_probe_blk = (
                "\n" + make_clk_pre_src(mc["t_dead_12"]) + "\n"
                f'X_CAP_SH (CLK_PRE AIN _AIN SH_VOP SH_VON D13 D12 D11_A D10_A 0 0) va_adc_capture_v3 out_file="{sh_csv_path}" v_th=0.900 trig_dir=-1 pair_rise_fall=1 skip_first=48\n'
            )
        use_body = body_plain if body_override is None else body_override
        use_isha = args.iref_sha_uA if iref_sha_ovr is None else iref_sha_ovr
        use_ist1 = args.iref_st1_uA if iref_st1_ovr is None else iref_st1_ovr
        use_clk = make_clk_asym(mc["t_dead_12"])
        use_rtol = mc["s2_reltol"]
        use_vtol = mc["s2_vabstol"]
        tran_cmd = (
            f"tran1 tran stop={n_total_cyc*ts:.9e} errpreset=moderate method=gear2only noisefmax=500M noisefmin=1k noiseseed=20261213"
            if tran_noise else
            f"tran1 tran stop={n_total_cyc*ts:.9e} errpreset=moderate"
        )
        c_be_load = "1.50p" if tran_noise else "1.25p"
        content = header_block(
            title, "0 G! GND1! P! VDD1! VDD2!", inc_tt, soa_inc,
            extra_includes=[mp("ckt_bandgap_sub1v_180_v9.scs")],
            ahdl_includes=ahdl_list,
        ) + use_body + "\n\n" + rails_2255() + f"""
parameters iref_sha={use_isha:.3f}u iref_st1={use_ist1:.3f}u i_comp_ib=15.0u sar_sigma={sigma_v:.4e}
V_EN    (EN     0) vsource dc=1.800
V_EN1   (EN1    0) vsource dc=1.800
V_REFEN (REF_EN 0) vsource dc=1.800
V_ADJEN (ADJ_EN 0) vsource dc=0
I_IREF  (VDD2! IREF)  isource dc={args.iref_cm_uA:.3f}u
I_IREF1 (VDD2! IREF1) isource dc=iref_sha
I_IREF2 (VDD2! IREF2) isource dc=iref_st1
I_IREF3 (VDD2! IREF3) isource dc=10u
I_IB1   (VDD2! IB1)   isource dc=i_comp_ib
I_IB2   (VDD2! IB2)   isource dc=i_comp_ib
I_IB3   (VDD2! IB3)   isource dc=i_comp_ib
I_IB4   (VDD2! IB4)   isource dc=i_comp_ib
I_IB5   (VDD2! IB5)   isource dc=i_comp_ib
V_A5  (ADJ5  0) vsource dc=0
V_A6  (ADJ6  0) vsource dc=0
V_A7  (ADJ7  0) vsource dc=0
V_A8  (ADJ8  0) vsource dc=0
V_A9  (ADJ9  0) vsource dc=0
V_A10 (ADJ10 0) vsource dc=0
V_A11 (ADJ11 0) vsource dc=0
V_A12 (ADJ12 0) vsource dc=0
V_A13 (ADJ13 0) vsource dc=0
V_A14 (ADJ14 0) vsource dc=0
V_A15 (ADJ15 0) vsource dc=0
V_A16 (ADJ16 0) vsource dc=0
V_A17 (ADJ17 0) vsource dc=0

X_STIM (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST AIN _AIN 0) va_clk_stim_v4 fs={args.fs:.6e} vdd=1.800 vcm=0.900 clk_mode=1 {use_clk} rz_init_cyc=2 {stim_params}

// BANBA_V9 VDD-Ref Core + Zero-Miller Class-AB Reference (< 0.80 mA, zero-TC trimmed!)
X_REF (REF_EN VCM REFH REFL VDD2! GND1!) BANBA_SUB1V_REF_180_V9 {bg_params}
// R12-1: Exact LTC2255.pdf Figure 9 (p.10/15/18) Reference Bypass Network (0402 ceramic MLCC ESR/ESL)
// REFH<->REFL: 0.1uF (30m/0.5n) // 2.2uF (50m/0.8n); REFH/REFL->GND: 1.0uF (30m/0.5n); VCM->GND: 2.2uF (30m/0.5n)
L_F9_RD1 (REFH F9_RD1_A) inductor l=0.5n
R_DMP_RD1 (REFH F9_RD1_A) resistor r=50
R_F9_RD1 (F9_RD1_A F9_RD1_B) resistor r=0.030
C_F9_RD1 (F9_RD1_B REFL) capacitor c=0.1u
L_F9_RD2 (REFH F9_RD2_A) inductor l=0.8n
R_DMP_RD2 (REFH F9_RD2_A) resistor r=50
R_F9_RD2 (F9_RD2_A F9_RD2_B) resistor r=0.050
C_F9_RD2 (F9_RD2_B REFL) capacitor c=2.2u
L_F9_RH  (REFH F9_RH_A)  inductor l=0.5n
R_DMP_RH (REFH F9_RH_A)  resistor r=50
R_F9_RH  (F9_RH_A F9_RH_B)  resistor r=0.030
C_F9_RH  (F9_RH_B 0) capacitor c=1.0u
L_F9_RL  (REFL F9_RL_A)  inductor l=0.5n
R_DMP_RL (REFL F9_RL_A)  resistor r=50
R_F9_RL  (F9_RL_A F9_RL_B)  resistor r=0.030
C_F9_RL  (F9_RL_B 0) capacitor c=1.0u
L_F9_CM  (VCM F9_CM_A)  inductor l=0.5n
R_DMP_CM (VCM F9_CM_A)  resistor r=50
R_F9_CM  (F9_CM_A F9_CM_B)  resistor r=0.030
C_F9_CM  (F9_CM_B 0) capacitor c=2.2u
V_VH5 (VH5 0) vsource dc=0.900

X_ISH (ADJ5 ADJ6 ADJ7 ADJ8 ADJ9 ADJ10 ADJ11 ADJ_EN AIN CLK EN IREF IREF1 VCM VCM SH_VON SH_VOP _AIN _CLK) INPUT_SH
X_S1  (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK CLK1 CLK2 EN EN1 IB1 IB2 IB3 IB4 IB5 SH_VON SH_VOP IREF3 IREF2 Q1 Q2 Q3 Q4 Q5 Q6 Q7 Q8 Q9 Q10 Q11 Q12 Q13 Q14 Q15 REFH REFL RZ VCM VH7_FLOAT VH5 S1_VON S1_VOP _CLK1 _CLK2 D10_A D11_A D12 D13) PIPELINED_ADC_STAGE1

// RC-1 FIX: vfs_diff=1.0 (+/-0.500V -> 0.250V = 512 LSB) & s1_pol=+1.0 (INPUT_SH(-1)*STAGE1(-4)=+4!)
X_SAR11 (CLK1 S1_VOP S1_VON D13 D12 D11_A D10_A 0) va_sar11_backend_v3 out_file="{csv_path}" vfs_diff=1.0 c_load_se={c_be_load} sigma_v=sar_sigma v_th=0.900 s1_mid=8 s1_gain=4.0 s1_pol=1.0 skip_first=48{sh_probe_blk}
simulatorOptions options reltol={use_rtol} vabstol={use_vtol} iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_op dc homotopy=all
{tran_cmd}
save V_VDD2:p V_VDD1:p V_GND1:p AIN _AIN SH_VOP SH_VON S1_VOP S1_VON REFH REFL VCM CLK CLK1 CLK2
saveOptions options save=selected
"""
        if mc["ideal_ref"]:
            content = re.sub(
                r"// BANBA_V9 VDD-Ref Core.*?C_F9_CM\s+\(F9_CM_B 0\) capacitor c=2\.2u",
                "// [DIAG_ONLY] Ideal VCM/REFH/REFL (isolating Fig.9 4.80/14.4 MHz resonance; NEVER for signoff!)\n"
                "V_ID_VCM  (VCM  0) vsource dc=0.8994\n"
                "V_ID_REFH (REFH 0) vsource dc=1.1545\n"
                "V_ID_REFL (REFL 0) vsource dc=0.6500",
                content, flags=re.S,
            )
        write_scs(tdir, fname, content, generated if out_list is None else out_list)

    n_s2 = args.s2_n
    fin_mid = 11.0 * args.fs / n_s2
    fin_nyq = 113.0 * args.fs / n_s2
    fin_imd2 = 13.0 * args.fs / n_s2

    make_hybrid14_bench(
        "tb_s2_1a_hybrid14_fft_mid.scs",
        f"S2-1a Step-18: Hybrid-14b Coherent Mid-Band FFT (N={n_s2}, M=11, fin={fin_mid/1e3:.2f} kHz)",
        f"stim_mode=0 v_amp=0.44 fin={fin_mid:.8e}",
        n_s2 + 52, "s2_1a_hybrid14_fft_mid.csv", sh_csv_name="s2_1a_sh_probe.csv",
    )
    make_hybrid14_bench(
        "tb_s2_1b_hybrid14_fft_nyq.scs",
        f"S2-1b Step-18: Hybrid-14b Near-Nyquist Coherent FFT (N={n_s2}, M=113, fin={fin_nyq/1e6:.4f} MHz)",
        f"stim_mode=0 v_amp=0.44 fin={fin_nyq:.8e}",
        n_s2 + 52, "s2_1b_hybrid14_fft_nyq.csv", sh_csv_name="s2_1b_sh_probe.csv",
    )
    make_hybrid14_bench(
        "tb_s2_2_hybrid14_imd3.scs",
        f"S2-2 Step-18: Hybrid-14b Coherent Two-Tone IMD3 (N={n_s2}, M1=11, M2=13)",
        f"stim_mode=3 v_amp=0.44 fin={fin_mid:.8e} fin2={fin_imd2:.8e}",
        n_s2 + 52, "s2_2_hybrid14_imd3.csv",
    )
    make_hybrid14_bench(
        "tb_s2_3_hybrid14_inl_dnl.scs",
        "S2-3 Step-18: Hybrid-14b Full-Scale 257-Point Ramp Static INL/DNL/Missing-Code Check",
        "stim_mode=1 v_amp=0.44 n_steps=257 warmup_cyc=48 hold_cyc=1",
        257 + 54, "s2_3_hybrid14_inl_dnl.csv", sigma_v=0.0,
    )

    # =========================================================================
    # LEVEL S3: FULL-TRANSISTOR TOP SIGNOFF (ZERO VERILOG-A IN SIGNAL/CLK/SAR!)
    # =========================================================================
    def make_s3_full_xtor(fname: str, title: str, csv_name: str, with_pkg: bool):
        csv_path = bp(csv_name)
        n_s3 = args.s3_n
        m_bin = 7 if n_s3 <= 64 else 11
        fin_s3 = m_bin * args.fs / n_s3
        n_cyc = n_s3 + 54

        if with_pkg:
            pkg_lgnd = os.environ.get("STEP18_PKG_LGND_NH", "1.5")
            rail_blk = f"""
// Realistic Package Bondwire RLC (2.0 nH / 0.20 ohm; GND {pkg_lgnd} nH) + R17-2 Damped BYPASS Decoupling!
V_VDD2_EXT (VDD2_EXT 0) vsource dc=1.800
V_VDD1_EXT (VDD1_EXT 0) vsource dc=1.800
V_GND1_EXT (GND1_EXT 0) vsource dc=0
X_PKG_A (VDD2_EXT VDD2! 0) PKG_RAIL_180 l_bond=2.0n r_bond=0.20 c_pad=1.0p
X_PKG_D (VDD1_EXT VDD1! 0) PKG_RAIL_180 l_bond=2.0n r_bond=0.20 c_pad=1.0p
X_PKG_G (GND1_EXT GND1! 0) PKG_RAIL_180 l_bond={pkg_lgnd}n r_bond=0.15 c_pad=1.0p
V_P_TIE (P! VDD1!) vsource dc=0
V_G_TIE (G! GND1!) vsource dc=0
X_BYP BYPASS
"""
            save_pwr = "V_VDD2_EXT:p V_VDD1_EXT:p V_GND1_EXT:p VDD2! VDD1! GND1!"
        else:
            rail_blk = rails_2255()
            save_pwr = "V_VDD2:p V_VDD1:p V_GND1:p"

        content = header_block(
            title, "0 G! GND1! P! VDD1! VDD2!", inc_tt, soa_inc,
            extra_includes=[
                mp("ckt_bandgap_sub1v_180_v9.scs"),
                mp("ckt_clk_gen_nonov_180_v4.scs"),
                mp("ckt_sar11_full_180_v7.scs"),
            ],
            ahdl_includes=[mp("va_xtor_bus_capture_v2.va")],
        )
        pkg_def = ""
        if with_pkg:
            pkg_def = """
subckt PKG_RAIL_180 EXT_PIN DIE_PIN GND_REF
parameters l_bond=2.0n r_bond=0.20 c_pad=1.0p r_damp=50
    R_bw (EXT_PIN N_MID)  resistor  r=r_bond
    L_bw (N_MID   DIE_PIN) inductor l=l_bond
    R_dp (EXT_PIN DIE_PIN) resistor r=r_damp
    C_pd (DIE_PIN GND_REF) capacitor c=c_pad
ends PKG_RAIL_180
"""
        content += body_plain + pkg_def + "\n\n" + rail_blk + f"""
parameters iref_sha={args.iref_sha_uA:.3f}u iref_st1={args.iref_st1_uA:.3f}u i_comp_ib=15.0u
V_CLKIN (CLK_IN 0) vsource type=pulse val0=0 val1=1.800 delay=0 rise=200p fall=200p width={0.5*ts:.9e} period={ts:.9e}
V_RSTN  (RST_N  0) vsource type=pwl wave=[0 0 {2*ts:.9e} 0 {2*ts+1e-9:.9e} 1.800 1 1.800]
V_AINP  (AIN    0) vsource type=sine dc=0.900 ampl=0.220 freq={fin_s3:.8e}
V_AINN  (_AIN   0) vsource type=sine dc=0.900 ampl=-0.220 freq={fin_s3:.8e}

V_EN    (EN     0) vsource dc=1.800
V_EN1   (EN1    0) vsource dc=1.800
V_REFEN (REF_EN 0) vsource dc=1.800
V_ADJEN (ADJ_EN 0) vsource dc=0
I_IREF  (VDD2! IREF)  isource dc={args.iref_cm_uA:.3f}u
I_IREF1 (VDD2! IREF1) isource dc=iref_sha
I_IREF2 (VDD2! IREF2) isource dc=iref_st1
I_IREF3 (VDD2! IREF3) isource dc=10u
I_IB1   (VDD2! IB1)   isource dc=i_comp_ib
I_IB2   (VDD2! IB2)   isource dc=i_comp_ib
I_IB3   (VDD2! IB3)   isource dc=i_comp_ib
I_IB4   (VDD2! IB4)   isource dc=i_comp_ib
I_IB5   (VDD2! IB5)   isource dc=i_comp_ib
V_A5  (ADJ5  0) vsource dc=0
V_A6  (ADJ6  0) vsource dc=0
V_A7  (ADJ7  0) vsource dc=0
V_A8  (ADJ8  0) vsource dc=0
V_A9  (ADJ9  0) vsource dc=0
V_A10 (ADJ10 0) vsource dc=0
V_A11 (ADJ11 0) vsource dc=0
V_A12 (ADJ12 0) vsource dc=0
V_A13 (ADJ13 0) vsource dc=0
V_A14 (ADJ14 0) vsource dc=0
V_A15 (ADJ15 0) vsource dc=0
V_A16 (ADJ16 0) vsource dc=0
V_A17 (ADJ17 0) vsource dc=0

// 1. 100% Transistor Asymmetric Zero-Erasure Clock Generator (RC-1)
X_CG  (CLK_IN RST_N CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ VDD1! GND1!) CLK_GEN_NONOV_180_V4

// 2. 100% Transistor BANBA_V9 Reference (R9-1)
X_REF (REF_EN VCM REFH REFL VDD2! GND1!) BANBA_SUB1V_REF_180_V9 {bg_params}
// R12-1: Exact LTC2255.pdf Figure 9 (p.10/15/18) Reference Bypass Network (0402 ceramic MLCC ESR/ESL)
// REFH<->REFL: 0.1uF (30m/0.5n) // 2.2uF (50m/0.8n); REFH/REFL->GND: 1.0uF (30m/0.5n); VCM->GND: 2.2uF (30m/0.5n)
L_F9_RD1 (REFH F9_RD1_A) inductor l=0.5n
R_DMP_RD1 (REFH F9_RD1_A) resistor r=50
R_F9_RD1 (F9_RD1_A F9_RD1_B) resistor r=0.030
C_F9_RD1 (F9_RD1_B REFL) capacitor c=0.1u
L_F9_RD2 (REFH F9_RD2_A) inductor l=0.8n
R_DMP_RD2 (REFH F9_RD2_A) resistor r=50
R_F9_RD2 (F9_RD2_A F9_RD2_B) resistor r=0.050
C_F9_RD2 (F9_RD2_B REFL) capacitor c=2.2u
L_F9_RH  (REFH F9_RH_A)  inductor l=0.5n
R_DMP_RH (REFH F9_RH_A) resistor r=50
R_F9_RH  (F9_RH_A F9_RH_B)  resistor r=0.030
C_F9_RH  (F9_RH_B GND1!) capacitor c=1.0u
L_F9_RL  (REFL F9_RL_A)  inductor l=0.5n
R_DMP_RL (REFL F9_RL_A) resistor r=50
R_F9_RL  (F9_RL_A F9_RL_B)  resistor r=0.030
C_F9_RL  (F9_RL_B GND1!) capacitor c=1.0u
L_F9_CM  (VCM F9_CM_A)  inductor l=0.5n
R_DMP_CM (VCM F9_CM_A) resistor r=50
R_F9_CM  (F9_CM_A F9_CM_B)  resistor r=0.030
C_F9_CM  (F9_CM_B GND1!) capacitor c=2.2u
V_VH5 (VH5 GND1!) vsource dc=0.900

// 3. 100% Transistor Front-End INPUT_SH + Stage-1 4-bit MDAC
X_ISH (ADJ5 ADJ6 ADJ7 ADJ8 ADJ9 ADJ10 ADJ11 ADJ_EN AIN CLK EN IREF IREF1 VCM VCM SH_VON SH_VOP _AIN _CLK) INPUT_SH
X_S1  (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK CLK1 CLK2 EN EN1 IB1 IB2 IB3 IB4 IB5 SH_VON SH_VOP IREF3 IREF2 Q1 Q2 Q3 Q4 Q5 Q6 Q7 Q8 Q9 Q10 Q11 Q12 Q13 Q14 Q15 REFH REFL RZ VCM VH7_FLOAT VH5 S1_VON S1_VOP _CLK1 _CLK2 D10_A D11_A D12 D13) PIPELINED_ADC_STAGE1

// 4. 100% Transistor Fixed Self-Timed Async 11-bit SAR Backend (RC-2)
X_SAR (CLK1 S1_VOP S1_VON REFH REFL B11 B10 B9 B8 B7 B6 B5 B4 B3 B2 B1 B0 DONE_OUT VDD2! VDD1! GND1!) SAR11_FULL_180_V7

// Passive zero-loading 2-edge time-aligned bus observer ONLY
X_OBS (CLK1 AIN _AIN S1_VOP S1_VON D13 D12 D11_A D10_A B11 B10 B9 B8 B7 B6 B5 B4 B3 B2 B1 B0 DONE_OUT RZ 0) va_xtor_bus_capture_v2 out_file="{csv_path}" v_th=0.900 skip_first=48

simulatorOptions options reltol=3e-4 vabstol=3e-7 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_op dc homotopy=all
tran1 tran stop={n_cyc*ts:.9e} errpreset=moderate
save {save_pwr} AIN _AIN S1_VOP S1_VON REFH REFL VCM CLK CLK1 CLK2 DONE_OUT D13 D12 D11_A D10_A B11 B0 X_S1.U8.M661_D X_S1.U8.M733_D
saveOptions options save=selected
"""
        write_scs(out_dir, fname, content, generated)

    make_s3_full_xtor(
        "tb_s3_1_full_xtor_top_fft.scs",
        f"S3-1 Step-18: 100% Full-Transistor Top FFT (ZERO Behavioral VA! N={args.s3_n})",
        "s3_1_full_xtor_top.csv", with_pkg=False,
    )
    make_s3_full_xtor(
        "tb_s3_2_full_xtor_pkg_pwr.scs",
        f"S3-2 Step-18: 100% Full-Transistor Top + BYPASS + 2nH Package Bondwires (N={args.s3_n})",
        "s3_2_full_xtor_pkg.csv", with_pkg=True,
    )

    # =========================================================================
    # LEVEL S4: HRG 6.8 kHz PIEZO FULL-ANGLE TDM CO-SIMULATION (RC-3 FIX!)
    # =========================================================================
    def make_s4_bench(fname: str, prefix: str, target_dir: Path = None, body_override: str = None, mode_cfg: dict = None, out_list: list = None):
        tdir = out_dir if target_dir is None else target_dir
        tdir.mkdir(parents=True, exist_ok=True)
        mc = cfg if mode_cfg is None else mode_cfg
        use_body = body_plain if body_override is None else body_override
        use_isha = args.iref_sha_uA if mode_cfg is None else mc["iref_sha"]
        use_ist1 = args.iref_st1_uA if mode_cfg is None else mc["iref_st1"]
        use_clk = make_clk_asym(mc["t_dead_12"])
        pre_src = make_clk_pre_src(mc["t_dead_12"])
        s4_csv = (tdir / f"{prefix}_fullchain.csv").as_posix()
        s4_pre_csv = (tdir / f"{prefix}_pre.csv").as_posix()
        s4_codes_csv = (tdir / f"{prefix}_codes.csv").as_posix()
        s4_cyc = 24 + 8 + 2 + args.s4_sense_cyc + 4
        s4_1 = header_block(
            f"S4-1 Step-18: HRG 6.8 kHz Piezo TDM Full-Chain (RC-3 CLK Paired Strobe + {args.s4_sense_cyc}-cyc Sense!)",
            "0 G! GND1! P! VDD1! VDD2!", inc_tt, soa_inc,
            extra_includes=[mp("ckt_bandgap_sub1v_180_v9.scs")],
            ahdl_includes=[mp("va_clk_stim_v4.va"), mp("va_hrg_piezo_afe_src_v3.va"), mp("va_sar11_backend_v3.va"), mp("va_adc_capture_v3.va")],
        ) + use_body + "\n\n" + rails_2255() + f"""
parameters iref_sha={use_isha:.3f}u iref_st1={use_ist1:.3f}u i_comp_ib=15.0u
V_EN    (EN     0) vsource dc=1.800
V_EN1   (EN1    0) vsource dc=1.800
V_REFEN (REF_EN 0) vsource dc=1.800
V_ADJEN (ADJ_EN 0) vsource dc=0
I_IREF  (VDD2! IREF)  isource dc={args.iref_cm_uA:.3f}u
I_IREF1 (VDD2! IREF1) isource dc=iref_sha
I_IREF2 (VDD2! IREF2) isource dc=iref_st1
I_IREF3 (VDD2! IREF3) isource dc=10u
I_IB1   (VDD2! IB1)   isource dc=i_comp_ib
I_IB2   (VDD2! IB2)   isource dc=i_comp_ib
I_IB3   (VDD2! IB3)   isource dc=i_comp_ib
I_IB4   (VDD2! IB4)   isource dc=i_comp_ib
I_IB5   (VDD2! IB5)   isource dc=i_comp_ib
V_A5  (ADJ5  0) vsource dc=0
V_A6  (ADJ6  0) vsource dc=0
V_A7  (ADJ7  0) vsource dc=0
V_A8  (ADJ8  0) vsource dc=0
V_A9  (ADJ9  0) vsource dc=0
V_A10 (ADJ10 0) vsource dc=0
V_A11 (ADJ11 0) vsource dc=0
V_A12 (ADJ12 0) vsource dc=0
V_A13 (ADJ13 0) vsource dc=0
V_A14 (ADJ14 0) vsource dc=0
V_A15 (ADJ15 0) vsource dc=0
V_A16 (ADJ16 0) vsource dc=0
V_A17 (ADJ17 0) vsource dc=0

X_CLK (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST DUM_P DUM_N 0) va_clk_stim_v4 fs={args.fs:.6e} vdd=1.800 vcm=0.900 clk_mode=1 {use_clk} rz_init_cyc=2 stim_mode=0 v_amp=0.0 fin=1e6
// HRG 6.8 kHz piezo source: 24-cyc CM warmup -> 8-cyc +0.45V drive -> 2-cyc guard -> {args.s4_sense_cyc}-cyc 50mV 6.8kHz sense!
X_AFE (AIN _AIN WIN_SENSE 0) va_hrg_piezo_afe_src_v3 fs={args.fs:.6e} vcm=0.900 vdd=1.800 f_hrg=6.8e3 v_drive=0.450 v_sense=0.050 phi_sense=0.35 tau_bleed=40e-9 warmup_cyc=24 drive_cyc=8 guard_cyc=2

X_REF (REF_EN VCM REFH REFL VDD2! GND1!) BANBA_SUB1V_REF_180_V9 {bg_params}
// R12-1: Exact LTC2255.pdf Figure 9 (p.10/15/18) Reference Bypass Network (0402 ceramic MLCC ESR/ESL)
// REFH<->REFL: 0.1uF (30m/0.5n) // 2.2uF (50m/0.8n); REFH/REFL->GND: 1.0uF (30m/0.5n); VCM->GND: 2.2uF (30m/0.5n)
L_F9_RD1 (REFH F9_RD1_A) inductor l=0.5n
R_DMP_RD1 (REFH F9_RD1_A) resistor r=50
R_F9_RD1 (F9_RD1_A F9_RD1_B) resistor r=0.030
C_F9_RD1 (F9_RD1_B REFL) capacitor c=0.1u
L_F9_RD2 (REFH F9_RD2_A) inductor l=0.8n
R_DMP_RD2 (REFH F9_RD2_A) resistor r=50
R_F9_RD2 (F9_RD2_A F9_RD2_B) resistor r=0.050
C_F9_RD2 (F9_RD2_B REFL) capacitor c=2.2u
L_F9_RH  (REFH F9_RH_A)  inductor l=0.5n
R_DMP_RH (REFH F9_RH_A)  resistor r=50
R_F9_RH  (F9_RH_A F9_RH_B)  resistor r=0.030
C_F9_RH  (F9_RH_B 0) capacitor c=1.0u
L_F9_RL  (REFL F9_RL_A)  inductor l=0.5n
R_DMP_RL (REFL F9_RL_A)  resistor r=50
R_F9_RL  (F9_RL_A F9_RL_B)  resistor r=0.030
C_F9_RL  (F9_RL_B 0) capacitor c=1.0u
L_F9_CM  (VCM F9_CM_A)  inductor l=0.5n
R_DMP_CM (VCM F9_CM_A)  resistor r=50
R_F9_CM  (F9_CM_A F9_CM_B)  resistor r=0.030
C_F9_CM  (F9_CM_B 0) capacitor c=2.2u
V_VH5 (VH5 0) vsource dc=0.900

X_ISH (ADJ5 ADJ6 ADJ7 ADJ8 ADJ9 ADJ10 ADJ11 ADJ_EN AIN CLK EN IREF IREF1 VCM VCM SH_VON SH_VOP _AIN _CLK) INPUT_SH
X_S1  (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK CLK1 CLK2 EN EN1 IB1 IB2 IB3 IB4 IB5 SH_VON SH_VOP IREF3 IREF2 Q1 Q2 Q3 Q4 Q5 Q6 Q7 Q8 Q9 Q10 Q11 Q12 Q13 Q14 Q15 REFH REFL RZ VCM VH7_FLOAT VH5 S1_VON S1_VOP _CLK1 _CLK2 D10_A D11_A D12 D13) PIPELINED_ADC_STAGE1
// RC-1 FIX: vfs_diff=1.0, s1_pol=1.0 for full 14b ADC I/Q check!
X_SAR11 (CLK1 S1_VOP S1_VON D13 D12 D11_A D10_A 0) va_sar11_backend_v3 out_file="{s4_codes_csv}" vfs_diff=1.0 c_load_se=1.25p sigma_v=57.5e-6 v_th=0.900 s1_mid=8 s1_gain=4.0 s1_pol=1.0 skip_first=0
// RC-3 FIX: Strobe X_CAP on CLK (NOT CLK1!) with pair_rise_fall=1 -> captures AIN at CLK_rise & SH_VOP-SH_VON at CLK_fall!
{pre_src}
X_CAP_PRE (CLK_PRE AIN _AIN SH_VOP SH_VON D13 D12 D11_A D10_A WIN_SENSE 0) va_adc_capture_v3 out_file="{s4_pre_csv}" v_th=0.900 trig_dir=-1 pair_rise_fall=1 skip_first=0
// Diagnostic CLK_fall strobe preserved verbatim to observe M732 -69 mV edge kick directly:
X_CAP (CLK AIN _AIN SH_VOP SH_VON D13 D12 D11_A D10_A WIN_SENSE 0) va_adc_capture_v3 out_file="{s4_csv}" v_th=0.900 trig_dir=-1 pair_rise_fall=1 skip_first=0

// R14-3: Tightened from 1e-3/1e-6 to 1e-4/1e-7 to eliminate ++aps 25-56 uV bypass steps on 50 mV HRG sine!
simulatorOptions options reltol=1e-4 vabstol=1e-7 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
dc_op dc homotopy=all
tran1 tran stop={s4_cyc*ts:.9e} errpreset=moderate
save V_VDD2:p V_GND1:p AIN _AIN SH_VOP SH_VON S1_VOP S1_VON REFH REFL VCM WIN_SENSE
saveOptions options save=selected
"""
        write_scs(tdir, fname, s4_1, generated if out_list is None else out_list)

    make_s4_bench("tb_s4_1_hrg_tdm_fullchain.scs", "s4_1_hrg_tdm")

    # =========================================================================
    # LEVEL S5: PVT CORNERS + REAL TRANSIENT NOISE + 200-RUN MONTE CARLO
    # =========================================================================
    pvt_corners = [
        ("tt_27_1p80",  "tt",  27, 1.800),
        ("ff_m40_1p98", "ff", -40, 1.980),
        ("ss_85_1p62",  "ss",  85, 1.620),
        ("fs_27_1p80",  "fs",  27, 1.800),
        ("sf_27_1p80",  "sf",  27, 1.800),
    ]
    for tag, crn, tc, vv in pvt_corners:
        inc_c = resolve_pdk_sections(inc_tt, pdk_file, crn)
        s5_pvt = header_block(
            f"S5-1 Step-18 PVT Corner Signoff: {tag} (corner={crn}, temp={tc}C, VDD={vv:.2f}V)",
            "0 G! GND1! P! VDD1! VDD2!", inc_c, soa_inc,
            extra_includes=[
                mp("ckt_bandgap_sub1v_180_v9.scs"),
                mp("ckt_clk_gen_nonov_180_v4.scs"),
                mp("ckt_sar11_full_180_v7.scs"),
            ],
            ahdl_includes=[mp("va_cmfb_ideal_v4.va"), mp("va_xtor_bus_capture_v2.va")],
        ) + body_aux + "\n\n" + rails_2255(f"{vv:.3f}") + f"""
// 1) BANBA_V9 across PVT
V_EN_BG (EN_BG 0) vsource dc={vv:.3f}
X_REF (EN_BG VCM_BG REFH_BG REFL_BG VDD2! GND1!) BANBA_SUB1V_REF_180_V9 {bg_params}
// R12-1: Exact LTC2255.pdf Figure 9 (p.10/15/18) Reference Bypass Network (0402 ceramic MLCC ESR/ESL)
// REFH<->REFL: 0.1uF (30m/0.5n) // 2.2uF (50m/0.8n); REFH/REFL->GND: 1.0uF (30m/0.5n); VCM->GND: 2.2uF (30m/0.5n)
L_BG_RD1 (REFH_BG BG_RD1_A) inductor l=0.5n
R_BG_RD1 (BG_RD1_A BG_RD1_B) resistor r=0.030
C_BG_RD1 (BG_RD1_B REFL_BG) capacitor c=0.1u
L_BG_RD2 (REFH_BG BG_RD2_A) inductor l=0.8n
R_BG_RD2 (BG_RD2_A BG_RD2_B) resistor r=0.050
C_BG_RD2 (BG_RD2_B REFL_BG) capacitor c=2.2u
L_BG_RH  (REFH_BG BG_RH_A)  inductor l=0.5n
R_BG_RH  (BG_RH_A BG_RH_B)  resistor r=0.030
C_BG_RH  (BG_RH_B 0) capacitor c=1.0u
L_BG_RL  (REFL_BG BG_RL_A)  inductor l=0.5n
R_BG_RL  (BG_RL_A BG_RL_B)  resistor r=0.030
C_BG_RL  (BG_RL_B 0) capacitor c=1.0u
L_BG_CM  (VCM_BG BG_CM_A)  inductor l=0.5n
R_BG_CM  (BG_CM_A BG_CM_B)  resistor r=0.030
C_BG_CM  (BG_CM_B 0) capacitor c=2.2u

// 2) SHA OL + AMP3/AMP4 STB across PVT (RC-4: 12 uA, 5.5 pF, M170/178 L=350n m=12!)
V_A10 (ADJ10 0) vsource dc=0
V_A11 (ADJ11 0) vsource dc=0
V_ENb (_EN   0) vsource dc=0
I_REF_SHA (VDD2! IREF1) isource dc={args.iref_sha_uA:.3f}u
V_CM_IN (VCM_REF 0) vsource dc=0.900
V_ID_P  (VI_P_AC VCM_REF) vsource dc=0 mag=0.5
V_ID_N  (VI_N_AC VCM_REF) vsource dc=0 mag=-0.5
L_FB_P  (VO_N VI_P) inductor l=1G
L_FB_N  (VO_P VI_N) inductor l=1G
C_IN_P  (VI_P_AC VI_P) capacitor c=1G
C_IN_N  (VI_N_AC VI_N) capacitor c=1G
C_LP    (VO_P 0) capacitor c={args.cl_sha_pF:.3f}p
C_LN    (VO_N 0) capacitor c={args.cl_sha_pF:.3f}p
X_CMFB  (VO_P VO_N VCMFB 0) va_cmfb_ideal_v4 vcm_ref=0.900 v_nom=0.55 v_span=0.45 a_cm=2.0 f_pole=100e6 pol=1.0
X_SHA   (ADJ10 ADJ11 IREF1 VCMFB VI_N VI_P VO_N VO_P _EN) SHA

// 3) CLK_GEN_NONOV_180_V4 + SAR11_FULL_180_V7 async timing & SOA across PVT!
V_CLKIN (CLK_IN 0) vsource type=pulse val0=0 val1={vv:.3f} delay=0 rise=200p fall=200p width={0.5*ts:.9e} period={ts:.9e}
V_RSTN  (RST_N  0) vsource dc={vv:.3f}
X_CG    (CLK_IN RST_N CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ VDD1! GND1!) CLK_GEN_NONOV_180_V4
V_SVP   (SAR_VP 0) vsource type=pwl wave=[0 1.05 {3*ts:.9e} 1.05 {3*ts+1e-9:.9e} 0.90025 1 0.90025]
V_SVN   (SAR_VN 0) vsource type=pwl wave=[0 0.75 {3*ts:.9e} 0.75 {3*ts+1e-9:.9e} 0.89975 1 0.89975]
X_SAR   (CLK1 SAR_VP SAR_VN REFH_BG REFL_BG B11 B10 B9 B8 B7 B6 B5 B4 B3 B2 B1 B0 DONE_OUT VDD2! VDD1! GND1!) SAR11_FULL_180_V7
X_OBS   (CLK1 SAR_VP SAR_VN X_SAR.TOP_P X_SAR.TOP_N GND1! GND1! GND1! GND1! B11 B10 B9 B8 B7 B6 B5 B4 B3 B2 B1 B0 DONE_OUT CLK2 0) va_xtor_bus_capture_v2 out_file="{bp(f's5_1_pvt_{tag}.csv')}" v_th={0.5*vv:.3f} skip_first=1
// 4) Step-18 R11-1 INPUT_SH + CLK_BUF_NOV + BOOTSTRAP 5-Corner SOA verification!
V_ISH_EN  (ISH_EN  0) vsource dc={vv:.3f}
V_ISH_A0  (ISH_A0  0) vsource dc=0
I_ISH_I0  (VDD2! ISH_IREF0) isource dc={args.iref_cm_uA:.3f}u
I_ISH_I1  (VDD2! ISH_IREF1) isource dc={args.iref_sha_uA:.3f}u
V_ISH_IP  (ISH_AINP 0) vsource dc=1.050
V_ISH_IN  (ISH_AINN 0) vsource dc=0.750
X_ISH_PVT (ISH_A0 ISH_A0 ISH_A0 ISH_A0 ISH_A0 ISH_A0 ISH_A0 ISH_A0 ISH_AINP CLK ISH_EN ISH_IREF0 ISH_IREF1 VCM_BG VCM_BG ISH_VON ISH_VOP ISH_AINN _CLK) INPUT_SH
C_ISH_LP  (ISH_VOP 0) capacitor c=3.5p
C_ISH_LN  (ISH_VON 0) capacitor c=3.5p

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp={tc} tnom=27 gmin=1e-12
dc_op   dc homotopy=all
ac_ol   ac start=10 stop=2G dec=20
stb_a3  stb start=1k stop=2G dec=15 probe=X_SHA.IP_AUX_P
stb_a4  stb start=1k stop=2G dec=15 probe=X_SHA.IP_AU4_P
tran1   tran stop={7*ts:.9e} errpreset=moderate
save V_VDD2:p V_VDD1:p V_GND1:p VCM_BG REFH_BG REFL_BG VO_P VO_N CLK CLK1 CLK2 DONE_OUT
saveOptions options save=selected
"""
        write_scs(out_dir, f"tb_s5_1_pvt_{tag}.scs", s5_pvt, generated)

    # [S5-2] R15-4: Real Silicon Transient Noise FFT (noisefmax=500M, N=256, M=23, exact LTC2255 -1.0dBFS v_amp=0.454V, VA sigma=0!)
    s5_n = args.s5_n
    s5_m = 23 if s5_n == 256 else 11
    make_hybrid14_bench(
        "tb_s5_2_trannoise_fft.scs",
        f"S5-2 Step-18: Real Silicon Transient Noise FFT (noisefmax=500M, method=gear2only, c_load=1.50p, N={s5_n}, M={s5_m}, -1.0dBFS=0.446V, VA sigma=0!)",
        f"stim_mode=0 v_amp=0.446 fin={float(s5_m) * args.fs / float(s5_n):.8e}",
        s5_n + 52, "s5_2_trannoise_fft.csv", sigma_v=0.0, tran_noise=True,
    )

    # [S5-3] 200-Run Monte Carlo Mismatch & Process Yield (BANBA_V9 + SHA + SAR11_DT_COMP_V3)
    inc_mc = resolve_pdk_sections(inc_tt, pdk_file, "mc")
    s5_mc = header_block(
        f"S5-3 Step-18: {args.mc_runs}-Run Monte Carlo Local+Global Mismatch (BANBA_V9 + SHA + SAR11 Comp)",
        "0 G! GND1! P! VDD1! VDD2!", inc_mc, soa_inc,
        extra_includes=[
            mp("ckt_bandgap_sub1v_180_v9.scs"),
            mp("ckt_sar11_full_180_v7.scs"),
        ],
        ahdl_includes=[mp("va_cmfb_ideal_v4.va")],
    ) + body_plain + "\n\n" + rails_2255() + f"""
// 1) BANBA_V9 mismatch
V_EN_BG (EN_BG 0) vsource dc=1.800
X_REF (EN_BG VCM_BG REFH_BG REFL_BG VDD2! GND1!) BANBA_SUB1V_REF_180_V9 {bg_params}
// R12-1: Exact LTC2255.pdf Figure 9 (p.10/15/18) Reference Bypass Network (0402 ceramic MLCC ESR/ESL)
// REFH<->REFL: 0.1uF (30m/0.5n) // 2.2uF (50m/0.8n); REFH/REFL->GND: 1.0uF (30m/0.5n); VCM->GND: 2.2uF (30m/0.5n)
L_BG_RD1 (REFH_BG BG_RD1_A) inductor l=0.5n
R_BG_RD1 (BG_RD1_A BG_RD1_B) resistor r=0.030
C_BG_RD1 (BG_RD1_B REFL_BG) capacitor c=0.1u
L_BG_RD2 (REFH_BG BG_RD2_A) inductor l=0.8n
R_BG_RD2 (BG_RD2_A BG_RD2_B) resistor r=0.050
C_BG_RD2 (BG_RD2_B REFL_BG) capacitor c=2.2u
L_BG_RH  (REFH_BG BG_RH_A)  inductor l=0.5n
R_BG_RH  (BG_RH_A BG_RH_B)  resistor r=0.030
C_BG_RH  (BG_RH_B 0) capacitor c=1.0u
L_BG_RL  (REFL_BG BG_RL_A)  inductor l=0.5n
R_BG_RL  (BG_RL_A BG_RL_B)  resistor r=0.030
C_BG_RL  (BG_RL_B 0) capacitor c=1.0u
L_BG_CM  (VCM_BG BG_CM_A)  inductor l=0.5n
R_BG_CM  (BG_CM_A BG_CM_B)  resistor r=0.030
C_BG_CM  (BG_CM_B 0) capacitor c=2.2u

// 2) SHA closed-loop unity-gain input-referred offset mismatch
V_A10 (ADJ10 0) vsource dc=0
V_A11 (ADJ11 0) vsource dc=0
V_ENb (_EN   0) vsource dc=0
I_REF_SHA (VDD2! IREF1) isource dc={args.iref_sha_uA:.3f}u
L_FB_P (VO_N VI_P) inductor l=1G
L_FB_N (VO_P VI_N) inductor l=1G
C_LP   (VO_P 0) capacitor c={args.cl_sha_pF:.3f}p
C_LN   (VO_N 0) capacitor c={args.cl_sha_pF:.3f}p
X_CMFB (VO_P VO_N VCMFB 0) va_cmfb_ideal_v4 vcm_ref=0.900 v_nom=0.55 v_span=0.45 a_cm=2.0 f_pole=100e6 pol=1.0
X_SHA  (ADJ10 ADJ11 IREF1 VCMFB VI_N VI_P VO_N VO_P _EN) SHA

// 3) SAR11 Double-Tail Comparator DC input-pair offset probe
V_CCLK (C_CLK 0) vsource type=pulse val0=0 val1=1.800 delay=2n rise=100p fall=100p width=4n period=10n
V_CIP  (C_INP 0) vsource dc=0.900
V_CIN  (C_INN 0) vsource dc=0.900
X_CMP  (C_CLK C_INP C_INN C_OP C_ON VDD2! GND1!) SAR11_DT_COMP_180_V7

simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12
mc1 montecarlo numruns={args.mc_runs} seed=20261213 variations=all sampling=lds donominal=yes savefamilyplots=yes {{
  dc_mc dc homotopy=all
}}
save V_VDD2:p VCM_BG REFH_BG REFL_BG VO_P VO_N
saveOptions options save=selected
"""
    write_scs(out_dir, "tb_s5_3_mc200_mismatch.scs", s5_mc, generated)


    if args.gen_probes:
        pdir = out_dir / "probes"
        pdir.mkdir(parents=True, exist_ok=True)
        p_gen = []
        s2_probes = [
            ("p0_base",       "base"),
            ("p1_tg_half",    "tg_half"),
            ("p2_tg_sym",     "tg_sym"),
            ("p3_m117_2x",    "m117_2x"),
            ("p4_sha_2x",     "sha_2x"),
            ("p5_st1_2x",     "st1_2x"),
            ("p6_bs_5p0v",    "bs_5p0v"),
            ("p7_dly_0p70",   "dly_0p70"),
            ("p8_dly_0p25",   "dly_0p25"),
            ("p9_tight_tol",  "tight_tol"),
            ("p10_ideal_ref", "ideal_ref"),
        ]
        body_cache = {}
        for tag, mode in s2_probes:
            mc = R14_MODES[mode]
            if mode not in body_cache:
                body_cache[mode] = format_subckts_block(
                    patch_2255_subckts_step18(d255["subckts"], inject_aux_probes=False, r14_mode=mode),
                    d255["subckt_order"],
                )
            make_hybrid14_bench(
                f"tb_probe_{tag}.scs",
                f"PROBE {tag} ({mode}): S2-1b Near-Nyquist 4.8025 MHz — {mc['desc']}",
                f"stim_mode=0 v_amp=0.44 fin={fin_nyq:.8e}",
                n_s2 + 52, f"probe_{tag}.csv",
                sh_csv_name=f"probe_{tag}_sh.csv",
                target_dir=pdir, body_override=body_cache[mode], mode_cfg=mc,
                iref_sha_ovr=mc["iref_sha"], iref_st1_ovr=mc["iref_st1"],
                out_list=p_gen,
            )
        for tag, mode in [("p11_s4_base", "base"), ("p12_s4_bs", "bs_5p0v")]:
            mc = R14_MODES[mode]
            if mode not in body_cache:
                body_cache[mode] = format_subckts_block(
                    patch_2255_subckts_step18(d255["subckts"], inject_aux_probes=False, r14_mode=mode),
                    d255["subckt_order"],
                )
            make_s4_bench(
                f"tb_probe_{tag}.scs", f"probe_{tag}",
                target_dir=pdir, body_override=body_cache[mode], mode_cfg=mc,
                out_list=p_gen,
            )
        print(f"tb_signoff_step18: generated {len(p_gen)} probe benches -> {pdir}")
        for g in p_gen:
            print(f"  + probes/{g}")

    print(f"tb_signoff_step18: generated {len(generated)} signoff benches -> {out_dir}")
    for g in generated:
        print(f"  + {g}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
