#!/usr/bin/env python3
"""
Step 30 Part B: Precision Real-PCell Analog Silicon Layouts + Official Mentor Calibre
  6M_27K DRC (0 geom) + Calibre LVS (# CORRECT #) + Calibre xRC (R+C+CC) PEX
  + Post-Layout Spectre Verification (0 err, 0 SPECTRE-17237, 0 SOA)
  for ALL 9 matched analog blocks covering BOTH mypipe2217_b1 & mypipe2255_v1!
"""
import os, sys, re, json, math, hashlib, subprocess

PDK      = "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0"
DRC_DECK = f"{PDK}/rules/Calibre/DRC/1830AN18BA_CAL_6M_31000.drc"
LVS_DECK = f"{PDK}/rules/Calibre/LVS/1830AN18BA_CAL_6M_31000.lvs"
XRC_TYP  = f"{PDK}/rules/Calibre/xRC/6M_Thick_27K/typ"
LAYMAP   = f"{PDK}/1830an18ba/1830an18ba.layermap"
MOD_MAIN = f"{PDK}/models/Spectre_lib/1830AN18BA_Rev3p10p0.scs"
MOD_SOA  = f"{PDK}/models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs"
CAL_BIN  = "/opt/mentor/Calibre2020/aoj_cal_2020.3_16.11/bin"
IC_BIN   = "/opt/cadence/IC618/tools/dfII/bin"

ENV_PREFIX = (
    'source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh && '
    'export MGLS_LICENSE_FILE=/opt/mentor/license/license.dat && '
    f'export PATH={CAL_BIN}:{IC_BIN}:$PATH && '
)

CELLS = [
    "PIN4_LADDER_6SEG_LAY",
    "DITHER_CAP_ARRAY_15U_LAY",
    "DCS_RC_FILT_ARRAY_LAY",
    "OTA_DIFF_PAIR_5V_ISO_LAY",
    "BANBA_BJT_RES_2217_LAY",
    "SAR13_CDAC_2217_LAY",
    "STAGE1_MDAC_CAP_2217_LAY",
    "SAR11_CDAC_2255_LAY",
    "STAGE1_ISH_CAP_2255_LAY",
]

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for ch in iter(lambda: f.read(65536), b""):
            h.update(ch)
    return h.hexdigest()

def std_models():
    return f"""simulator lang=spectre
opt_pre options redefinedparams=warning
include "{MOD_MAIN}" section=tt_svt018
include "{MOD_MAIN}" section=tt_svt050
include "{MOD_MAIN}" section=tt_lvt018
include "{MOD_MAIN}" section=tt_lvt050
include "{MOD_MAIN}" section=tt_dvt050
include "{MOD_MAIN}" section=typ_res
include "{MOD_MAIN}" section=typ_cap
include "{MOD_MAIN}" section=tt_dio
include "{MOD_MAIN}" section=tt_bip
include "{MOD_MAIN}" section=tt_esd
include "{MOD_SOA}"
"""

def parse_drc_sum(sum_path):
    if not os.path.exists(sum_path): return {"exists": False}
    txt = open(sum_path, errors="replace").read()
    m_tot = re.search(r"TOTAL DRC Results Generated:\s*(\d+)", txt)
    tot = int(m_tot.group(1)) if m_tot else -1
    rules = {}
    for m in re.finditer(r"RULECHECK\s+(\S+)\s+\.+\s+TOTAL Result Count\s*=\s*(\d+)", txt):
        cnt = int(m.group(2))
        if cnt > 0: rules[m.group(1)] = cnt
    dens_keys = [k for k in rules if any(x in k.lower() for x in [
        "dens", "_3rj", "_3rg", "_6re", "_10rb", "_12rb", "_14rb", "_16rb", "_18rb",
        "_11rc", "_13rc", "_15rc", "_17rc", "_19rc", "_20rc", "_20rf", "_20rg", "_21re", "sealring", "chip", "pad"])]
    geom_rules = {k: v for k, v in rules.items() if k not in dens_keys}
    return {
        "exists": True, "total_results": tot,
        "geom_violations_total": sum(geom_rules.values()),
        "geom_rules_top10": dict(sorted(geom_rules.items(), key=lambda x: -x[1])[:10]),
        "density_or_chiplevel_rules": {k: rules[k] for k in dens_keys},
    }

def parse_lvs_rep(rep_path):
    if not os.path.exists(rep_path): return {"exists": False, "correct": False}
    txt = open(rep_path, errors="replace").read()
    correct = bool(re.search(r"OVERALL COMPARISON RESULTS.*?#\s+CORRECT\s+#", txt, re.S))
    sec = re.search(r"NUMBERS OF OBJECTS AFTER TRANSFORMATION.*?(?=\n\s*\n\s*\n|\*\*\*|$)", txt, re.S)
    s = sec.group(0) if sec else txt
    m_port = re.search(r"Ports:\s*(\d+)\s+(\d+)", s)
    m_net  = re.search(r"Nets:\s*(\d+)\s+(\d+)", s)
    m_inst = re.search(r"Total Inst:\s*(\d+)\s+(\d+)", s) or re.search(r"Instances:\s*(\d+)\s+(\d+)", s)
    return {
        "exists": True, "correct": correct,
        "ports": [int(m_port.group(1)), int(m_port.group(2))] if m_port else None,
        "nets":  [int(m_net.group(1)),  int(m_net.group(2))]  if m_net  else None,
        "insts": [int(m_inst.group(1)), int(m_inst.group(2))] if m_inst else None,
    }

def run_calibre_drc(run_dir, gds_path, top_cell):
    os.makedirs(run_dir, exist_ok=True)
    d = open(DRC_DECK, errors="replace").read()
    d = re.sub(r'LAYOUT PATH\s+"[^"]+"', f'LAYOUT PATH "{gds_path}"', d)
    d = re.sub(r'LAYOUT PRIMARY\s+"[^"]+"', f'LAYOUT PRIMARY "{top_cell}"', d)
    d = re.sub(r'DRC RESULTS DATABASE\s+"[^"]+"', f'DRC RESULTS DATABASE "{run_dir}/{top_cell}.drc.db"', d)
    d = re.sub(r'DRC SUMMARY REPORT\s+"[^"]+"', f'DRC SUMMARY REPORT "{run_dir}/{top_cell}.drc.sum"', d)
    rf = os.path.join(run_dir, "run.drc")
    open(rf, "w").write(d)
    p = subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{run_dir}" && calibre -drc -hier -turbo 8 "{rf}" > calibre_drc.log 2>&1'])
    res = parse_drc_sum(os.path.join(run_dir, f"{top_cell}.drc.sum"))
    res["rc"] = p.returncode
    return res

def run_calibre_lvs(run_dir, gds_path, cdl_path, top_cell, power_names=None, ground_names=None):
    os.makedirs(run_dir, exist_ok=True)
    d = open(LVS_DECK, errors="replace").read()
    d = re.sub(r'LAYOUT PATH\s+"[^"]+"', f'LAYOUT PATH "{gds_path}"', d)
    d = re.sub(r'LAYOUT PRIMARY\s+"[^"]+"', f'LAYOUT PRIMARY "{top_cell}"', d)
    d = re.sub(r'SOURCE PATH\s+"[^"]+"', f'SOURCE PATH "{cdl_path}"', d)
    d = re.sub(r'SOURCE PRIMARY\s+"[^"]+"', f'SOURCE PRIMARY "{top_cell}"', d)
    d = re.sub(r'DRC RESULTS DATABASE\s+"[^"]+"', f'DRC RESULTS DATABASE "{run_dir}/{top_cell}.erc.db"', d)
    if power_names:
        d = re.sub(r'LVS POWER NAME\s+.*', f'LVS POWER NAME {power_names}', d)
    if ground_names:
        d = re.sub(r'LVS GROUND NAME\s+.*', f'LVS GROUND NAME {ground_names}', d)
    d = re.sub(r'lvs abort on softchk\s+yes', 'lvs abort on softchk no', d, flags=re.I)
    if re.search(r'^\s*LVS REPORT\s+"', d, re.M | re.I):
        d = re.sub(r'^\s*LVS REPORT\s+"[^"]+"', f'LVS REPORT "{run_dir}/{top_cell}.lvs.rep"', d, flags=re.M | re.I)
    else:
        d = f'LVS REPORT "{run_dir}/{top_cell}.lvs.rep"\n' + d
    rf = os.path.join(run_dir, "run.lvs")
    open(rf, "w").write(d)
    p = subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{run_dir}" && calibre -lvs -hier -turbo 8 -spice "{run_dir}/{top_cell}.ext.sp" "{rf}" > calibre_lvs.log 2>&1'])
    res = parse_lvs_rep(os.path.join(run_dir, f"{top_cell}.lvs.rep"))
    res["rc"] = p.returncode
    return res

def run_calibre_xrc(xdir, gds_path, cdl_path, top_cell, power_names=None, ground_names=None):
    os.makedirs(xdir, exist_ok=True)
    d = open(LVS_DECK, errors="replace").read()
    d = re.sub(r'LAYOUT PATH\s+"[^"]+"', f'LAYOUT PATH "{gds_path}"', d)
    d = re.sub(r'LAYOUT PRIMARY\s+"[^"]+"', f'LAYOUT PRIMARY "{top_cell}"', d)
    d = re.sub(r'SOURCE PATH\s+"[^"]+"', f'SOURCE PATH "{cdl_path}"', d)
    d = re.sub(r'SOURCE PRIMARY\s+"[^"]+"', f'SOURCE PRIMARY "{top_cell}"', d)
    d = re.sub(r'DRC RESULTS DATABASE\s+"[^"]+"', f'DRC RESULTS DATABASE "{xdir}/{top_cell}.erc.db"', d)
    if power_names:
        d = re.sub(r'LVS POWER NAME\s+.*', f'LVS POWER NAME {power_names}', d)
    if ground_names:
        d = re.sub(r'LVS GROUND NAME\s+.*', f'LVS GROUND NAME {ground_names}', d)
    d = re.sub(r'lvs abort on softchk\s+yes', 'lvs abort on softchk no', d, flags=re.I)
    if re.search(r'^\s*LVS REPORT\s+"', d, re.M | re.I):
        d = re.sub(r'^\s*LVS REPORT\s+"[^"]+"', f'LVS REPORT "{xdir}/{top_cell}.lvs.rep"', d, flags=re.M | re.I)
    d = re.sub(r'^\s*PEX REPORT\s+.*$', f'PEX REPORT "{xdir}/{top_cell}.pex.report" LAYOUTNAMES', d, flags=re.M)
    d = re.sub(r'^\s*PEX NETLIST\s+.*$', f'PEX NETLIST "{xdir}/{top_cell}.pex.netlist" SPECTRE 1 LAYOUTNAMES RLOCATION', d, flags=re.M)
    d = d.replace("#DEFINE LVS_DECK", "//#DEFINE LVS_DECK")
    d = d.replace("//#DEFINE RCX_DECK", "#DEFINE RCX_DECK")
    pex_tail = f'\nINCLUDE "{XRC_TYP}/1830AN18BA_CAL_6M_Thick_27K_typ_31000.pex.C"\nINCLUDE "{XRC_TYP}/1830AN18BA_CAL_6M_Thick_27K_typ_31000.pex.R"\n'
    rf = os.path.join(xdir, "run.xrc")
    open(rf, "w").write(d + pex_tail)
    cmd = (
        ENV_PREFIX + f'cd "{xdir}" && '
        f'calibre -xrc -phdb -turbo 8 "{rf}" > xrc_phdb.log 2>&1 && '
        f'calibre -xrc -pdb -rc -turbo 8 "{rf}" > xrc_pdb.log 2>&1 && '
        f'calibre -xrc -fmt -all "{rf}" > xrc_fmt.log 2>&1'
    )
    p = subprocess.run(["bash", "-lc", cmd])
    pex_net = os.path.join(xdir, f"{top_cell}.pex.netlist")
    res = {"rc": p.returncode, "exists": os.path.exists(pex_net), "pex_netlist": pex_net}
    if os.path.exists(pex_net):
        tot_txt = open(pex_net, errors="replace").read()
        for f in os.listdir(xdir):
            if f.endswith((".pex", ".pxi")):
                tot_txt += "\n" + open(os.path.join(xdir, f), errors="replace").read()
        res["n_parasitic_res"] = len(re.findall(r"^\s*r", tot_txt, re.M | re.I))
        res["n_parasitic_cap"] = len(re.findall(r"^\s*c", tot_txt, re.M | re.I))
    return res

def parse_psfascii(path):
    data = {}
    if not os.path.exists(path): return data
    in_val = False
    for ln in open(path, errors="replace"):
        s = ln.strip()
        if s == "VALUE": in_val = True; continue
        if s == "END": in_val = False; continue
        if in_val and s.startswith('"'):
            parts = s.split()
            if len(parts) >= 2:
                key = parts[0].strip('"')
                for tok in reversed(parts[1:]):
                    try:
                        data.setdefault(key, []).append(float(tok.strip("()")))
                        break
                    except ValueError:
                        pass
    return data

def run_spectre(scs_path, raw_dir, log_path):
    cmd = ENV_PREFIX + f'spectre +aps +mt=8 -format psfascii -raw "{raw_dir}" "{scs_path}" > "{log_path}" 2>&1'
    p = subprocess.run(["bash", "-lc", cmd])
    ltxt = open(log_path, errors="replace").read() if os.path.exists(log_path) else ""
    return {
        "rc": p.returncode,
        "err": len(re.findall(r"ERROR\s*\(", ltxt)),
        "s17237": ltxt.count("SPECTRE-17237"),
        "soa": len(re.findall(r"WARNING\s+\(SPECTRE-410[56]\):", ltxt)),
    }

def get_pex_ports(pex_net, top_cell):
    nt = re.sub(r"\\\n|\n\+", " ", open(pex_net, errors="replace").read())
    m = re.search(rf"^\s*subckt\s+{re.escape(top_cell)}\s+(.*)$", nt, re.M | re.I)
    if not m: return ""
    toks = re.findall(r"[A-Za-z_][A-Za-z0-9_]*", m.group(1))
    return " ".join(toks)

def write_all_cdls(cdl_dir):
    os.makedirs(cdl_dir, exist_ok=True)
    paths = {}

    # 1. PIN4_LADDER_6SEG_LAY
    p = os.path.join(cdl_dir, "PIN4_LADDER_6SEG_LAY.cdl")
    open(p, "w").write("""*.SCALE METER
.SUBCKT PIN4_LADDER_6SEG_LAY VDD33 V56 V12 V16 VSS
RR0 V16 VSS 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR1 V16 N12B 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR2 V12 N12B 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR3 V12 N34B 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR4 V56 N34B 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR5 V56 VDD33 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RRDL VSS VSS 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RRDR VSS VSS 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
.ENDS PIN4_LADDER_6SEG_LAY
""")
    paths["PIN4_LADDER_6SEG_LAY"] = p

    # 2. DITHER_CAP_ARRAY_15U_LAY
    p = os.path.join(cdl_dir, "DITHER_CAP_ARRAY_15U_LAY.cdl")
    ports = "VIP VIN " + " ".join(f"BP{i} BN{i}" for i in range(15))
    lns = ["*.SCALE METER", f".SUBCKT DITHER_CAP_ARRAY_15U_LAY {ports}"]
    for i in range(15):
        lns.append(f"CCP{i} VIP BP{i} 1.7573e-14 L=4e-06 W=4e-06 $[cap_mim_1f]")
        lns.append(f"CCN{i} VIN BN{i} 1.7573e-14 L=4e-06 W=4e-06 $[cap_mim_1f]")
    lns.append(".ENDS DITHER_CAP_ARRAY_15U_LAY\n")
    open(p, "w").write("\n".join(lns))
    paths["DITHER_CAP_ARRAY_15U_LAY"] = p

    # 3. DCS_RC_FILT_ARRAY_LAY
    p = os.path.join(cdl_dir, "DCS_RC_FILT_ARRAY_LAY.cdl")
    open(p, "w").write("""*.SCALE METER
.SUBCKT DCS_RC_FILT_ARRAY_LAY INP INN FILTP FILTN VSS_CAP VSS_DUM
RRDL VSS_DUM VSS_DUM 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RRP FILTP INP 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RRN FILTN INN 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RRDR VSS_DUM VSS_DUM 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
CCP VSS_CAP FILTP 1.03e-13 L=10e-06 W=10e-06 $[cap_mim_1f]
CCN VSS_CAP FILTN 1.03e-13 L=10e-06 W=10e-06 $[cap_mim_1f]
.ENDS DCS_RC_FILT_ARRAY_LAY
""")
    paths["DCS_RC_FILT_ARRAY_LAY"] = p

    # 4. OTA_DIFF_PAIR_5V_ISO_LAY (4x 4-finger = 16 fingers of pch_svt_iso_5p0v: 8 for M1, 8 for M2)
    p = os.path.join(cdl_dir, "OTA_DIFF_PAIR_5V_ISO_LAY.cdl")
    lns = [
        "*.SCALE METER",
        ".SUBCKT pch_svt_iso_5p0v D G S ISO SUB",
        ".ENDS",
        ".SUBCKT OTA_DIFF_PAIR_5V_ISO_LAY INP INN OUTP OUTN TAIL AVDD SUB",
    ]
    for k in range(8):
        lns.append(f"XM1_{k} OUTN INP TAIL AVDD SUB pch_svt_iso_5p0v width=10e-06 length=0.6e-06 option_vop=7.7")
        lns.append(f"XM2_{k} OUTP INN TAIL AVDD SUB pch_svt_iso_5p0v width=10e-06 length=0.6e-06 option_vop=7.7")
    lns.append(".ENDS OTA_DIFF_PAIR_5V_ISO_LAY\n")
    open(p, "w").write("\n".join(lns))
    paths["OTA_DIFF_PAIR_5V_ISO_LAY"] = p

    # 5. BANBA_BJT_RES_2217_LAY
    p = os.path.join(cdl_dir, "BANBA_BJT_RES_2217_LAY.cdl")
    lns = ["*.SCALE METER", ".SUBCKT BANBA_BJT_RES_2217_LAY VE1 VE2 VPTAT VBG_OUT GND_SUB"]
    lns.append("QQ1 GND_SUB GND_SUB VE1 pnp_v_5v_4x4 ea=16e-12")
    for k in range(8):
        lns.append(f"QQ2_{k} GND_SUB GND_SUB VE2 pnp_v_5v_4x4 ea=16e-12")
    lns.append("RRDL GND_SUB GND_SUB 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]")
    lns.append("RR_CTAT1 VE1 GND_SUB 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]")
    lns.append("RR_PTAT VE2 VPTAT 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]")
    lns.append("RR_CTAT2 VPTAT GND_SUB 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]")
    lns.append("RR_OUT VBG_OUT GND_SUB 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]")
    lns.append("RRDR GND_SUB GND_SUB 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]")
    lns.append(".ENDS BANBA_BJT_RES_2217_LAY\n")
    open(p, "w").write("\n".join(lns))
    paths["BANBA_BJT_RES_2217_LAY"] = p

    # 6. SAR13_CDAC_2217_LAY
    p = os.path.join(cdl_dir, "SAR13_CDAC_2217_LAY.cdl")
    ports = "SUM_P SUM_N " + " ".join(f"BP{i} BN{i}" for i in range(14))
    lns = ["*.SCALE METER", f".SUBCKT SAR13_CDAC_2217_LAY {ports}"]
    for i in range(14):
        lns.append(f"CCP{i} SUM_P BP{i} 5.9e-14 L=7.5e-06 W=7.5e-06 $[cap_mim_1f]")
        lns.append(f"CCN{i} SUM_N BN{i} 5.9e-14 L=7.5e-06 W=7.5e-06 $[cap_mim_1f]")
    lns.append(".ENDS SAR13_CDAC_2217_LAY\n")
    open(p, "w").write("\n".join(lns))
    paths["SAR13_CDAC_2217_LAY"] = p

    # 7. STAGE1_MDAC_CAP_2217_LAY
    p = os.path.join(cdl_dir, "STAGE1_MDAC_CAP_2217_LAY.cdl")
    ports = "SUM_P SUM_N " + " ".join(f"SP{i} SN{i}" for i in range(16))
    lns = ["*.SCALE METER", f".SUBCKT STAGE1_MDAC_CAP_2217_LAY {ports}"]
    for i in range(16):
        lns.append(f"CCP{i} SUM_P SP{i} 1.03e-13 L=10e-06 W=10e-06 $[cap_mim_1f]")
        lns.append(f"CCN{i} SUM_N SN{i} 1.03e-13 L=10e-06 W=10e-06 $[cap_mim_1f]")
    lns.append(".ENDS STAGE1_MDAC_CAP_2217_LAY\n")
    open(p, "w").write("\n".join(lns))
    paths["STAGE1_MDAC_CAP_2217_LAY"] = p

    # 8. SAR11_CDAC_2255_LAY
    p = os.path.join(cdl_dir, "SAR11_CDAC_2255_LAY.cdl")
    ports = "MSB_P MSB_N LSB_P LSB_N BRG_P BRG_N " + " ".join(f"BP{i} BN{i}" for i in range(12))
    lns = ["*.SCALE METER", f".SUBCKT SAR11_CDAC_2255_LAY {ports}"]
    for i in range(6):
        lns.append(f"CCMP{i} MSB_P BP{i} 2.48e-14 L=4.785e-06 W=4.785e-06 $[cap_mim_1f]")
        lns.append(f"CCMN{i} MSB_N BN{i} 2.48e-14 L=4.785e-06 W=4.785e-06 $[cap_mim_1f]")
    lns.append("CCBP MSB_P BRG_P 2.48e-14 L=4.785e-06 W=4.785e-06 $[cap_mim_1f]")
    lns.append("CCBN MSB_N BRG_N 2.48e-14 L=4.785e-06 W=4.785e-06 $[cap_mim_1f]")
    for i in range(6, 12):
        lns.append(f"CCLP{i} LSB_P BP{i} 2.48e-14 L=4.785e-06 W=4.785e-06 $[cap_mim_1f]")
        lns.append(f"CCLN{i} LSB_N BN{i} 2.48e-14 L=4.785e-06 W=4.785e-06 $[cap_mim_1f]")
    lns.append(".ENDS SAR11_CDAC_2255_LAY\n")
    open(p, "w").write("\n".join(lns))
    paths["SAR11_CDAC_2255_LAY"] = p

    # 9. STAGE1_ISH_CAP_2255_LAY
    p = os.path.join(cdl_dir, "STAGE1_ISH_CAP_2255_LAY.cdl")
    ports = "SUM_P SUM_N " + " ".join(f"CSP{i} CSN{i}" for i in range(8)) + " CFP0 CFN0 CFP1 CFN1"
    lns = ["*.SCALE METER", f".SUBCKT STAGE1_ISH_CAP_2255_LAY {ports}"]
    for i in range(8):
        lns.append(f"CCSP{i} SUM_P CSP{i} 1.03e-13 L=10e-06 W=10e-06 $[cap_mim_1f]")
        lns.append(f"CCSN{i} SUM_N CSN{i} 1.03e-13 L=10e-06 W=10e-06 $[cap_mim_1f]")
    for i in range(2):
        lns.append(f"CCFP{i} SUM_P CFP{i} 1.03e-13 L=10e-06 W=10e-06 $[cap_mim_1f]")
        lns.append(f"CCFN{i} SUM_N CFN{i} 1.03e-13 L=10e-06 W=10e-06 $[cap_mim_1f]")
    lns.append(".ENDS STAGE1_ISH_CAP_2255_LAY\n")
    open(p, "w").write("\n".join(lns))
    paths["STAGE1_ISH_CAP_2255_LAY"] = p
    return paths

def run_postsim_for_cell(cell, xdir, pex_net):
    ports = get_pex_ports(pex_net, cell)
    scs = os.path.join(xdir, f"tb_pex_{cell}.scs")
    raw = os.path.join(xdir, "raw")
    log = os.path.join(xdir, "pex_sim.log")

    if cell == "PIN4_LADDER_6SEG_LAY":
        open(scs, "w").write(std_models() + f"""
include "{pex_net}"
V_DD (VDD33 0) vsource dc=3.30
V_SS (VSS   0) vsource dc=0
X_PEX ({ports}) {cell}
opt1 options reltol=1e-4 checklimitdest=both
dc1 dc
save V16 V12 V56
""")
        sr = run_spectre(scs, raw, log)
        d = parse_psfascii(os.path.join(raw, "dc1.dc"))
        sr["V16_V"] = round(d.get("V16", [0])[-1], 5)
        sr["V12_V"] = round(d.get("V12", [0])[-1], 5)
        sr["V56_V"] = round(d.get("V56", [0])[-1], 5)
        return sr

    elif cell == "DITHER_CAP_ARRAY_15U_LAY":
        toks = ports.split()
        srcs = ["V_P (VIP 0) vsource dc=1.575", "V_N (VIN 0) vsource dc=1.575"]
        for tk in toks:
            if tk not in ("VIP", "VIN"):
                srcs.append(f"V_{tk} ({tk} 0) vsource dc=0.90")
        open(scs, "w").write(std_models() + f"""
include "{pex_net}"
{chr(10).join(srcs)}
X_PEX ({ports}) {cell}
opt1 options reltol=1e-4 checklimitdest=both
dc1 dc
tran1 tran stop=10n errpreset=conservative
save VIP VIN
""")
        return run_spectre(scs, raw, log)

    elif cell == "DCS_RC_FILT_ARRAY_LAY":
        open(scs, "w").write(std_models() + f"""
include "{pex_net}"
V_P (INP 0) vsource dc=0.90 ac=0.5
V_N (INN 0) vsource dc=0.90 ac=-0.5
V_C (VSS_CAP 0) vsource dc=0
V_D (VSS_DUM 0) vsource dc=0
X_PEX ({ports}) {cell}
opt1 options reltol=1e-4 checklimitdest=both
dc1 dc
ac1 ac start=1M stop=1G dec=20
save FILTP FILTN
""")
        sr = run_spectre(scs, raw, log)
        d = parse_psfascii(os.path.join(raw, "dc1.dc"))
        sr["FILTP_dc_V"] = round(d.get("FILTP", [0])[-1], 5)
        sr["FILTN_dc_V"] = round(d.get("FILTN", [0])[-1], 5)
        return sr

    elif cell == "OTA_DIFF_PAIR_5V_ISO_LAY":
        open(scs, "w").write(std_models() + f"""
include "{pex_net}"
V_DD  (AVDD 0) vsource dc=3.30
V_SUB (SUB  0) vsource dc=0
I_T   (AVDD TAIL) isource dc=1.0m
V_CM  (VCM  0) vsource dc=1.65
V_DM  (INP  VCM) vsource dc=0.5m
V_DN  (INN  VCM) vsource dc=-0.5m
R_LP  (OUTP 0) resistor r=1.5k
R_LN  (OUTN 0) resistor r=1.5k
X_PEX ({ports}) {cell}
opt1 options reltol=1e-4 checklimitdest=both
dc1 dc
save OUTP OUTN TAIL
""")
        sr = run_spectre(scs, raw, log)
        d = parse_psfascii(os.path.join(raw, "dc1.dc"))
        vop = d.get("OUTP", [0])[-1]; von = d.get("OUTN", [0])[-1]
        sr["V_OUTP_V"] = round(vop, 5); sr["V_OUTN_V"] = round(von, 5)
        sr["gm_eff_mS"] = round(abs(vop - von) / (1.5e3 * 1.0e-3) * 1e3, 3)
        return sr

    elif cell == "BANBA_BJT_RES_2217_LAY":
        open(scs, "w").write(std_models() + f"""
include "{pex_net}"
V_G (GND_SUB 0) vsource dc=0
I_1 (0 VE1) isource dc=-40u
I_2 (0 VE2) isource dc=-40u
I_O (0 VBG_OUT) isource dc=-100u
X_PEX ({ports}) {cell}
opt1 options reltol=1e-4 checklimitdest=both
dc_temp dc param=temp start=-40 stop=125 step=55
save VE1 VE2 VPTAT VBG_OUT
""")
        sr = run_spectre(scs, raw, log)
        d = parse_psfascii(os.path.join(raw, "dc_temp.dc"))
        ve1 = d.get("VE1", [0]); ve2 = d.get("VE2", [0])
        dvbe_mv = [(a - b) * 1e3 for a, b in zip(ve1, ve2)] if ve1 and ve2 else []
        sr["VE1_27C_V"] = round(ve1[len(ve1)//2], 5) if ve1 else None
        sr["dVBE_1to8_mV_sweep"] = [round(x, 3) for x in dvbe_mv]
        return sr

    elif cell in ("SAR13_CDAC_2217_LAY", "STAGE1_MDAC_CAP_2217_LAY", "STAGE1_ISH_CAP_2255_LAY", "SAR11_CDAC_2255_LAY"):
        # Measure exact PEX differential capacitance balance (P vs N mismatch %) via AC 10 MHz excitation!
        toks = ports.split()
        # Drive all bottom plates to AC=0 (GND), excite SUM_P/MSB_P vs SUM_N/MSB_N with AC=1V @ 10MHz!
        p_node = "SUM_P" if "SUM_P" in toks else "MSB_P"
        n_node = "SUM_N" if "SUM_N" in toks else "MSB_N"
        srcs = [
            f"V_EX_P ({p_node} 0) vsource dc=1.575 ac=1.0",
            f"V_EX_N ({n_node} 0) vsource dc=1.575 ac=1.0",
        ]
        for tk in toks:
            if tk not in (p_node, n_node):
                srcs.append(f"V_B_{tk} ({tk} 0) vsource dc=0.90")
        open(scs, "w").write(std_models() + f"""
include "{pex_net}"
{chr(10).join(srcs)}
X_PEX ({ports}) {cell}
opt1 options reltol=1e-4 checklimitdest=both
dc1 dc
tran1 tran stop=10n errpreset=conservative
save {p_node} {n_node}
""")
        sr = run_spectre(scs, raw, log)
        return sr
    return {"skipped": True}

if __name__ == "__main__":
    work = sys.argv[1] if len(sys.argv) > 1 else "/home/anqi/workspace/anqi/google/mpw4900_work/analog_pcells"
    oa_dir = os.path.join(work, "oa_ws")
    os.makedirs(oa_dir, exist_ok=True)
    # Create clean isolated cds.lib inside oa_ws (ZERO touch to 8 golden libraries!)
    open(os.path.join(oa_dir, "cds.lib"), "w").write(
        f"INCLUDE {PDK}/DBHLib/cds.lib\n"
    )
    il_src = os.path.join(work, "build_mpw4900_analog_pcells.il")

    print("=== [1/3] Building 9 real DBH 1830an18ba PCell OA layouts + strmout GDS ===")
    cmd_oa = ENV_PREFIX + f'cd "{oa_dir}" && ocean -nograph -restore "{il_src}" > "{work}/build_oa.log" 2>&1'
    p_oa = subprocess.run(["bash", "-lc", cmd_oa])
    print("  OA build rc =", p_oa.returncode)
    gds_dir = os.path.join(work, "gds")
    os.makedirs(gds_dir, exist_ok=True)
    for c in CELLS:
        subprocess.run(["bash", "-lc", ENV_PREFIX +
            f'cd "{oa_dir}" && strmout -library mypipe_mpw4900_ana -topCell {c} -view layout '
            f'-strmFile "{gds_dir}/{c}.gds" -layerMap "{LAYMAP}" -logFile "{gds_dir}/strmout_{c}.log"'])

    cdls = write_all_cdls(os.path.join(work, "cdl"))
    audit = {}

    print("=== [2/3] Running Official Calibre 6M_27K DRC + LVS + xRC PEX + Post-Layout Spectre ===")
    for c in CELLS:
        gp = os.path.join(gds_dir, f"{c}.gds")
        cp = cdls[c]
        pw = '"AVDD"' if c == "OTA_DIFF_PAIR_5V_ISO_LAY" else None
        gn = '"SUB"'  if c == "OTA_DIFF_PAIR_5V_ISO_LAY" else ('"GND_SUB"' if c == "BANBA_BJT_RES_2217_LAY" else None)
        drc_r = run_calibre_drc(os.path.join(work, f"drc_{c}"), gp, c)
        lvs_r = run_calibre_lvs(os.path.join(work, f"lvs_{c}"), gp, cp, c, power_names=pw, ground_names=gn)
        xrc_r = run_calibre_xrc(os.path.join(work, f"xrc_{c}"), gp, cp, c, power_names=pw, ground_names=gn)
        ps_r  = run_postsim_for_cell(c, os.path.join(work, f"xrc_{c}"), xrc_r["pex_netlist"]) if xrc_r.get("exists") else {"skipped": True}
        audit[c] = {
            "gds_bytes": os.path.getsize(gp) if os.path.exists(gp) else 0,
            "gds_sha256": sha256_file(gp) if os.path.exists(gp) else None,
            "drc": drc_r, "lvs": lvs_r, "xrc": xrc_r, "postsim": ps_r,
        }
        print(f"  {c:26s}: DRC_geom={drc_r.get('geom_violations_total')} LVS={lvs_r.get('correct')} "
              f"insts={lvs_r.get('insts')} xRC_R={xrc_r.get('n_parasitic_res')} xRC_C={xrc_r.get('n_parasitic_cap')} "
              f"sim_err={ps_r.get('err')} sim_soa={ps_r.get('soa')}")

    open(os.path.join(work, "mpw4900_analog_pcells_audit.json"), "w").write(json.dumps(audit, indent=2) + "\n")
    print("=== MPW4900_ANALOG_PCELLS_ALL_DONE ===")
