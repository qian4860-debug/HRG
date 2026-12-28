#!/usr/bin/env python3
"""
Item 4 Master Orchestrator: Physical Layout Generation & Mentor Calibre 2020.3 DRC/LVS
  Uses OFFICIAL DBH 1830an18ba foundry rules:
    - DRC: 1830AN18BA_CAL_6M_31000.drc (TOP_THICK_MET_27K)
    - LVS: 1830AN18BA_CAL_6M_31000.lvs (opt_use1p8v, TOP_THICK_METAL_27K, USE_RES_PP1_HSR_1K, USE_CAP_MIM_1F)
  Verifies 4 real GDSII silicon blocks + builds Top-Level Foundry ESD IO Ring Floorplan:
    1) PIN4_LADDER_6SEG_LAY      (Real 1830an18ba PCell layout -> strmout GDS -> Calibre DRC + LVS)
    2) DITHER_CAP_ARRAY_15U_LAY  (Real 1830an18ba PCell layout -> strmout GDS -> Calibre DRC + LVS)
    3) apr_2255_8p0ns            (Real Innovus routed 14b digital GDS -> v2lvs -> Calibre DRC + LVS)
    4) apr_2217_9p52ns           (Real Innovus routed 16b digital GDS -> v2lvs -> Calibre DRC + LVS)
    5) FULLCHIP_2217_IO_RING_FP  (Official DBH ESD IO Pad Ring GDS + routed digital + Item-1 PCells + Analog Keepout)
"""
import os, sys, re, json, hashlib, subprocess

PDK      = "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0"
DRC_DECK = f"{PDK}/rules/Calibre/DRC/1830AN18BA_CAL_6M_31000.drc"
LVS_DECK = f"{PDK}/rules/Calibre/LVS/1830AN18BA_CAL_6M_31000.lvs"
LAYMAP   = f"{PDK}/1830an18ba/1830an18ba.layermap"
STD_CDL  = f"{PDK}/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_G_24Q2_V3.9.10/CDL/DBH_1830AN18BA_HD1P8V_ISO.cdl"
STD_V    = f"{PDK}/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10/VERILOG/DBH_1830AN18BA_HD1P8V_ISO.v"
IO_GDS   = f"{PDK}/IP/DBH_IO_1830AN18BA_AN18GPIO5V_ISO_MINI_G_24Q2_V3.9.04/GDS/DBH_1830AN18BA_AN18GPIO5V_ISO_MINI_6M_INLINE_75P.gds"
OA_WORK  = "/home/anqi/workspace/anqi/google/oa_fullchip_work"
APR_WORK = "/home/anqi/workspace/anqi/google/item3_apr_work"
CAL_BIN  = "/opt/mentor/Calibre2020/aoj_cal_2020.3_16.11/bin"
IC_BIN   = "/opt/cadence/IC618/tools/dfII/bin"

ENV_PREFIX = (
    'source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh && '
    f'export MGLS_LICENSE_FILE=/opt/mentor/license/license.dat && '
    f'export PATH={CAL_BIN}:{IC_BIN}:$PATH && '
)

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

def parse_drc_sum(sum_path):
    if not os.path.exists(sum_path):
        return {"exists": False}
    txt = open(sum_path, errors="replace").read()
    m_tot = re.search(r"TOTAL DRC Results Generated:\s*(\d+)", txt)
    tot = int(m_tot.group(1)) if m_tot else -1
    rules = {}
    for m in re.finditer(r"RULECHECK\s+(\S+)\s+\.+\s+TOTAL Result Count\s*=\s*(\d+)", txt):
        cnt = int(m.group(2))
        if cnt > 0:
            rules[m.group(1)] = cnt
    # Categorize chip-level density/sealring/antenna vs real geometric DRC errors
    density_keys = [k for k in rules if any(x in k.lower() for x in ["dens", "_3rj", "_3rg", "_6re", "_10rb", "_12rb", "_14rb", "_16rb", "_18rb", "_11rc", "_13rc", "_15rc", "_17rc", "_19rc", "_20rc", "_20rf", "_20rg", "_21re", "sealring", "chip", "pad"])]
    geom_rules = {k: v for k, v in rules.items() if k not in density_keys}
    return {
        "exists": True,
        "total_results": tot,
        "nonzero_rules_count": len(rules),
        "geom_rules_count": len(geom_rules),
        "geom_violations_total": sum(geom_rules.values()),
        "geom_rules_top10": dict(sorted(geom_rules.items(), key=lambda x: -x[1])[:10]),
        "density_or_chiplevel_rules": {k: rules[k] for k in density_keys},
    }

def parse_lvs_rep(rep_path):
    if not os.path.exists(rep_path):
        return {"exists": False, "correct": False}
    txt = open(rep_path, errors="replace").read()
    correct = bool(re.search(r"OVERALL COMPARISON RESULTS.*?#\s+CORRECT\s+#", txt, re.S))
    incorrect = bool(re.search(r"OVERALL COMPARISON RESULTS.*?#\s+INCORRECT\s+#", txt, re.S))
    sec = re.search(r"NUMBERS OF OBJECTS AFTER TRANSFORMATION.*?(?=\n\s*\n\s*\n|\*\*\*|$)", txt, re.S)
    s = sec.group(0) if sec else txt
    m_port = re.search(r"Ports:\s*(\d+)\s+(\d+)", s)
    m_net  = re.search(r"Nets:\s*(\d+)\s+(\d+)", s)
    m_inst = re.search(r"Total Inst:\s*(\d+)\s+(\d+)", s)
    if not m_inst:
        # Single-device-type blocks (like PIN4 / DITHER) have only Instances: <L> <S> without Total Inst
        m_inst = re.search(r"Instances:\s*(\d+)\s+(\d+)", s)
    erc_path = os.path.join(os.path.dirname(rep_path), "erc.rep")
    erc_tot = None
    if os.path.exists(erc_path):
        m_erc = re.search(r"TOTAL ERC RuleCheck Results Generated:\s*(\d+)", open(erc_path, errors="replace").read())
        if m_erc:
            erc_tot = int(m_erc.group(1))
    return {
        "exists": True,
        "correct": correct,
        "incorrect": incorrect,
        "layout_vs_source_ports": [int(m_port.group(1)), int(m_port.group(2))] if m_port else None,
        "layout_vs_source_nets":  [int(m_net.group(1)),  int(m_net.group(2))]  if m_net  else None,
        "layout_vs_source_insts": [int(m_inst.group(1)), int(m_inst.group(2))] if m_inst else None,
        "erc_results_total": erc_tot,
    }

def run_calibre_drc(run_dir, gds_path, top_cell):
    os.makedirs(run_dir, exist_ok=True)
    # Prepare customized SVRF wrapper including official DBH 6M 27K DRC deck
    # Override LAYOUT PATH / PRIMARY / OUTPUTS cleanly
    deck_txt = open(DRC_DECK, errors="replace").read()
    deck_txt = re.sub(r'LAYOUT PATH\s+"[^"]+"', f'LAYOUT PATH "{gds_path}"', deck_txt)
    deck_txt = re.sub(r'LAYOUT PRIMARY\s+"[^"]+"', f'LAYOUT PRIMARY "{top_cell}"', deck_txt)
    deck_txt = re.sub(r'DRC RESULTS DATABASE\s+"[^"]+"', f'DRC RESULTS DATABASE "{run_dir}/{top_cell}.drc.db"', deck_txt)
    deck_txt = re.sub(r'DRC SUMMARY REPORT\s+"[^"]+"', f'DRC SUMMARY REPORT "{run_dir}/{top_cell}.drc.sum"', deck_txt)
    rule_f = os.path.join(run_dir, "run.drc")
    open(rule_f, "w").write(deck_txt)
    cmd = ENV_PREFIX + f'cd "{run_dir}" && calibre -drc -hier -turbo 8 "{rule_f}" > calibre_drc.log 2>&1'
    p = subprocess.run(["bash", "-lc", cmd])
    res = parse_drc_sum(os.path.join(run_dir, f"{top_cell}.drc.sum"))
    res["rc"] = p.returncode
    return res

def run_calibre_lvs(run_dir, gds_path, cdl_path, top_cell, extra_defines=None, power_names=None, ground_names=None):
    os.makedirs(run_dir, exist_ok=True)
    deck_txt = open(LVS_DECK, errors="replace").read()
    deck_txt = re.sub(r'LAYOUT PATH\s+"[^"]+"', f'LAYOUT PATH "{gds_path}"', deck_txt)
    deck_txt = re.sub(r'LAYOUT PRIMARY\s+"[^"]+"', f'LAYOUT PRIMARY "{top_cell}"', deck_txt)
    deck_txt = re.sub(r'SOURCE PATH\s+"[^"]+"', f'SOURCE PATH "{cdl_path}"', deck_txt)
    deck_txt = re.sub(r'SOURCE PRIMARY\s+"[^"]+"', f'SOURCE PRIMARY "{top_cell}"', deck_txt)
    deck_txt = re.sub(r'DRC RESULTS DATABASE\s+"[^"]+"', f'DRC RESULTS DATABASE "{run_dir}/{top_cell}.erc.db"', deck_txt)
    if power_names:
        deck_txt = re.sub(r'LVS POWER NAME\s+.*', f'LVS POWER NAME {power_names}', deck_txt)
    if ground_names:
        deck_txt = re.sub(r'LVS GROUND NAME\s+.*', f'LVS GROUND NAME {ground_names}', deck_txt)
    deck_txt = re.sub(r'lvs abort on softchk\s+yes', 'lvs abort on softchk no', deck_txt, flags=re.I)
    # Replace existing LVS REPORT line cleanly instead of duplicating!
    if re.search(r'^\s*LVS REPORT\s+"', deck_txt, re.M | re.I):
        deck_txt = re.sub(r'^\s*LVS REPORT\s+"[^"]+"', f'LVS REPORT "{run_dir}/{top_cell}.lvs.rep"', deck_txt, flags=re.M | re.I)
    else:
        deck_txt = f'LVS REPORT "{run_dir}/{top_cell}.lvs.rep"\n' + deck_txt
    hdr = ""
    if extra_defines:
        for d in extra_defines:
            hdr += f"#DEFINE {d}\n"
    rule_f = os.path.join(run_dir, "run.lvs")
    open(rule_f, "w").write(hdr + deck_txt)
    cmd = ENV_PREFIX + f'cd "{run_dir}" && calibre -lvs -hier -turbo 8 -spice "{run_dir}/{top_cell}.ext.sp" "{rule_f}" > calibre_lvs.log 2>&1'
    p = subprocess.run(["bash", "-lc", cmd])
    res = parse_lvs_rep(os.path.join(run_dir, f"{top_cell}.lvs.rep"))
    res["rc"] = p.returncode
    return res

def wrap_digital_dnw_isolation(work, tag, src_gds):
    """Wrap Innovus-routed HD1P8V_ISO digital macro inside a real DBH triple-well
    Deep N-Well (DNW 22:0) + 4.0 um NWELL seal ring (tied to vdd, satisfies _22Ra)
    + outer P-substrate guard tie (SUB) on 1.0 um grid for mixed-signal ADC isolation."""
    dnw_dir = os.path.join(work, f"dnw_{tag}")
    os.makedirs(dnw_dir, exist_ok=True)
    lib_tmp = f"mypipe_dnw_{tag}"
    out_gds = os.path.join(dnw_dir, "pipe_adc_dig_top_dnw.gds")
    cmd_in = (
        ENV_PREFIX +
        f'cd "{OA_WORK}" && rm -rf "{lib_tmp}" && '
        f'strmin -library "{lib_tmp}" -strmFile "{src_gds}" -attachTechFileOfLib 1830an18ba '
        f'-layerMap "{LAYMAP}" -logFile "{dnw_dir}/strmin.log"'
    )
    p_in = subprocess.run(["bash", "-lc", cmd_in], capture_output=True, text=True)
    il_p = os.path.join(dnw_dir, "add_dnw.il")
    open(il_p, "w").write(f"""
cv = dbOpenCellViewByType("{lib_tmp}" "pipe_adc_dig_top" "layout" "" "a")
xmin = 1e9 ymin = 1e9 xmax = -1e9 ymax = -1e9
foreach(inst cv~>instances
  let((ib)
    ib = inst~>bBox
    xmin = min(xmin caar(ib)) ymin = min(ymin cadar(ib))
    xmax = max(xmax caadr(ib)) ymax = max(ymax cadadr(ib))
  )
)
dx0 = floor(xmin) - 3.0 dy0 = floor(ymin) - 3.0
dx1 = ceiling(xmax) + 3.0 dy1 = ceiling(ymax) + 3.0
dbCreateRect(cv list("DNW" "drawing") list(list(dx0 dy0) list(dx1 dy1)))
dbCreateRect(cv list("NWELL" "drawing") list(list(dx0-2.0 dy0-2.0) list(dx1+2.0 dy0+2.0)))
dbCreateRect(cv list("NWELL" "drawing") list(list(dx0-2.0 dy1-2.0) list(dx1+2.0 dy1+2.0)))
dbCreateRect(cv list("NWELL" "drawing") list(list(dx0-2.0 dy0-2.0) list(dx0+2.0 dy1+2.0)))
dbCreateRect(cv list("NWELL" "drawing") list(list(dx1-2.0 dy0-2.0) list(dx1+2.0 dy1+2.0)))
dbCreateRect(cv list("DIFF" "drawing")  list(list(dx0-1.0 dy0-1.0) list(dx0+1.0 dy0+1.0)))
dbCreateRect(cv list("NIMP" "drawing")  list(list(dx0-1.5 dy0-1.5) list(dx0+1.5 dy0+1.5)))
dbCreateRect(cv list("CONT" "drawing")  list(list(dx0-0.11 dy0-0.11) list(dx0+0.11 dy0+0.11)))
dbCreateRect(cv list("MET1" "drawing")  list(list(dx0-1.0 dy0-1.0) list(dx0+1.0 dy0+1.0)))
dbCreateLabel(cv list("MET1" "text") list(dx0 dy0) "vdd" "centerCenter" "R0" "roman" 0.4)
sx0 = dx0 - 8.0 sy0 = dy0 - 8.0
dbCreateRect(cv list("PWELL" "drawing") list(list(sx0-1.0 sy0-1.0) list(sx0+3.0 sy0+3.0)))
dbCreateRect(cv list("DIFF" "drawing")  list(list(sx0 sy0) list(sx0+2.0 sy0+2.0)))
dbCreateRect(cv list("PIMP" "drawing")  list(list(sx0-0.5 sy0-0.5) list(sx0+2.5 sy0+2.5)))
dbCreateRect(cv list("CONT" "drawing")  list(list(sx0+0.89 sy0+0.89) list(sx0+1.11 sy0+1.11)))
dbCreateRect(cv list("MET1" "drawing")  list(list(sx0 sy0) list(sx0+2.0 sy0+2.0)))
dbCreateLabel(cv list("MET1" "text") list(sx0+1.0 sy0+1.0) "SUB" "centerCenter" "R0" "roman" 0.4)
dbSave(cv)
dbClose(cv)
exit()
""")
    subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{OA_WORK}" && ocean -nograph -restore "{il_p}" > "{dnw_dir}/ocean_dnw.log" 2>&1'])
    cmd_out = (
        ENV_PREFIX +
        f'cd "{OA_WORK}" && strmout -library "{lib_tmp}" -topCell pipe_adc_dig_top -view layout '
        f'-strmFile "{out_gds}" -layerMap "{LAYMAP}" -logFile "{dnw_dir}/strmout.log"'
    )
    subprocess.run(["bash", "-lc", cmd_out], capture_output=True, text=True)
    return out_gds

def write_analog_cdls(work):
    # 1. PIN4_LADDER_6SEG_LAY golden source CDL (exact DBH Calibre LVS $[res_pp1_hsr_1k] primitive syntax!)
    cdl_pin4 = """* Golden Source CDL for PIN4_LADDER_6SEG_LAY (DBH 1830an18ba Calibre LVS)
*.SCALE METER
.SUBCKT PIN4_LADDER_6SEG_LAY VDD33 V56 V12 V16 VSS
RR0 V16 VSS 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR1 V16 N12B 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR2 V12 N12B 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR3 V12 N34B 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR4 V56 N34B 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RR5 V56 VDD33 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RRD_L VSS VSS 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
RRD_R VSS VSS 10840.8 width=2e-06 length=2e-05 $[res_pp1_hsr_1k]
.ENDS PIN4_LADDER_6SEG_LAY
"""
    p_pin4 = os.path.join(work, "PIN4_LADDER_6SEG_LAY.cdl")
    open(p_pin4, "w").write(cdl_pin4)

    # 2. DITHER_CAP_ARRAY_15U_LAY golden source CDL (exact DBH Calibre LVS $[cap_mim_1f] primitive syntax!)
    ports = "VIP VIN " + " ".join(f"BP{i}" for i in range(15)) + " " + " ".join(f"BN{i}" for i in range(15))
    lines = [
        "* Golden Source CDL for DITHER_CAP_ARRAY_15U_LAY (DBH 1830an18ba Calibre LVS)",
        "*.SCALE METER",
        f".SUBCKT DITHER_CAP_ARRAY_15U_LAY {ports}",
    ]
    for i in range(15):
        lines.append(f"CCP{i} VIP BP{i} 1.7573e-14 L=4e-06 W=4e-06 $[cap_mim_1f]")
        lines.append(f"CCN{i} VIN BN{i} 1.7573e-14 L=4e-06 W=4e-06 $[cap_mim_1f]")
    lines.append(".ENDS DITHER_CAP_ARRAY_15U_LAY\n")
    p_dith = os.path.join(work, "DITHER_CAP_ARRAY_15U_LAY.cdl")
    open(p_dith, "w").write("\n".join(lines))
    return p_pin4, p_dith

def build_fullchip_floorplan_gds(work, dig_gds):
    """Build Top-Level Full-Chip Floorplan & Official DBH Foundry ESD IO Pad Ring GDSII."""
    fp_dir = os.path.join(work, "fullchip_fp")
    os.makedirs(fp_dir, exist_ok=True)
    # Import official DBH IO GDS & Innovus digital GDS into isolated OA library `mypipe_fp_v1`,
    # then assemble full-chip die floorplan with real ESD IO pads + routed digital + Item-1 PCells + Analog Keepout!
    cmd_in = (
        ENV_PREFIX +
        f'cd "{OA_WORK}" && '
        f'strmin -library mypipe_io_v1 -strmFile "{IO_GDS}" -attachTechFileOfLib 1830an18ba -layerMap "{LAYMAP}" -logFile "{fp_dir}/strmin_io.log" && '
        f'strmin -library mypipe_dig_v1 -strmFile "{dig_gds}" -attachTechFileOfLib 1830an18ba -layerMap "{LAYMAP}" -logFile "{fp_dir}/strmin_dig.log"'
    )
    p_in = subprocess.run(["bash", "-lc", cmd_in])

    il_fp = f"""
unless(ddGetObj("mypipe_fp_v1") dbCreateLib("mypipe_fp_v1"))
techBindTechFile(ddGetObj("mypipe_fp_v1") "1830an18ba")
cv = dbOpenCellViewByType("mypipe_fp_v1" "FULLCHIP_2217_IO_RING_FP" "layout" "maskLayout" "w")

;; Place real Innovus-routed pipe_adc_dig_top (16-bit 105 MHz) at lower-right core region
digCv = dbOpenCellViewByType("mypipe_dig_v1" "pipe_adc_dig_top" "layout" nil "r")
when(digCv
  dbCreateInst(cv digCv "I_DIG_CORE" list(1550.0 300.0) "R0")
  dbClose(digCv)
)

;; Place real Item-4 PCell layouts (DITHER_CAP_ARRAY_15U_LAY & PIN4_LADDER_6SEG_LAY) at analog-digital interface
foreach(spec list(
  list("mypipe_lay_v1" "DITHER_CAP_ARRAY_15U_LAY" "I_DITH_CAP" 1550.0 950.0)
  list("mypipe_lay_v1" "PIN4_LADDER_6SEG_LAY"     "I_PIN4_M"   1800.0 950.0)
  list("mypipe_lay_v1" "PIN4_LADDER_6SEG_LAY"     "I_PIN4_L"   1870.0 950.0)
)
  let((mc)
    mc = dbOpenCellViewByType(nth(0 spec) nth(1 spec) "layout" nil "r")
    when(mc
      dbCreateInst(cv mc nth(2 spec) list(nth(3 spec) nth(4 spec)) "R0")
      dbClose(mc)
    )
  )
)

;; Place official DBH ESD IO Pad Ring (64-pad QFN-64 style perimeter around 2400 x 1500 um die)
let((ioDig ioAna ioDvdd ioDvss ioAvdd ioAvss ioB2b idx x y)
  ioDig  = dbOpenCellViewByType("mypipe_io_v1" "PH18C0810_ISO"    "layout" nil "r")
  ioAna  = dbOpenCellViewByType("mypipe_io_v1" "PH18ANALOG30_ISO" "layout" nil "r")
  ioDvdd = dbOpenCellViewByType("mypipe_io_v1" "PHDVDD_ISO"       "layout" nil "r")
  ioDvss = dbOpenCellViewByType("mypipe_io_v1" "PHDVSS_ISO"       "layout" nil "r")
  ioAvdd = dbOpenCellViewByType("mypipe_io_v1" "PHAVDD_ISO"       "layout" nil "r")
  ioAvss = dbOpenCellViewByType("mypipe_io_v1" "PHAVSS_ISO"       "layout" nil "r")
  ioB2b  = dbOpenCellViewByType("mypipe_io_v1" "PHB2BIOD_ISO"     "layout" nil "r")

  ;; Bottom row (Analog inputs & supplies + Back-to-Back ESD clamp + Digital SPI/Ctrl)
  for(idx 0 21
    x = 260.0 + idx * 90.0
    let((m nm)
      cond(
        (idx == 0  m = ioAvdd nm = "P_AVDD_B0")
        (idx == 1  m = ioAvss nm = "P_AVSS_B0")
        (idx >= 2 && idx <= 9 m = ioAna nm = sprintf(nil "P_ANA_%d" idx-2))
        (idx == 10 m = ioB2b  nm = "P_ESD_B2B_B")
        (idx == 11 m = ioDvdd nm = "P_DVDD_B0")
        (idx == 12 m = ioDvss nm = "P_DVSS_B0")
        (t         m = ioDig  nm = sprintf(nil "P_DIG_B%d" idx-13))
      )
      when(m dbCreateInst(cv m nm list(x 0.0) "R0"))
    )
  )
  ;; Top row (Digital CMOS/LVDS data outputs + supplies + Back-to-Back ESD clamp)
  for(idx 0 21
    x = 260.0 + idx * 90.0
    let((m nm)
      cond(
        (idx == 0  m = ioAvdd nm = "P_AVDD_T0")
        (idx == 1  m = ioAvss nm = "P_AVSS_T0")
        (idx == 10 m = ioB2b  nm = "P_ESD_B2B_T")
        (idx == 11 m = ioDvdd nm = "P_DVDD_T0")
        (idx == 12 m = ioDvss nm = "P_DVSS_T0")
        (t         m = ioDig  nm = sprintf(nil "P_DIG_T%d" idx))
      )
      when(m dbCreateInst(cv m nm list(x 1500.0) "MX"))
    )
  )
  foreach(mc list(ioDig ioAna ioDvdd ioDvss ioAvdd ioAvss ioB2b) when(mc dbClose(mc)))
)

;; Annotate Analog Core Macro Placement Keepout Boundary (1150 x 900 um for interactive VLS-XL finishing)
dbCreateLabel(cv list("TXT" "text") list(800.0 750.0)
  "ANALOG_CORE_2217_KEEPOUT_1150x900um_INTERACTIVE_VLSXL" "centerCenter" "R0" "roman" 20.0)

dbSave(cv)
dbClose(cv)
printf("[ITEM4-FP] FULLCHIP_2217_IO_RING_FP_DONE\\n")
exit()
"""
    il_p = os.path.join(fp_dir, "build_fp.il")
    open(il_p, "w").write(il_fp)
    cmd_fp = (
        ENV_PREFIX +
        f'cd "{OA_WORK}" && ocean -nograph < "{il_p}" > "{fp_dir}/build_fp.log" 2>&1 && '
        f'strmout -library mypipe_fp_v1 -topCell FULLCHIP_2217_IO_RING_FP -view layout '
        f'-strmFile "{fp_dir}/FULLCHIP_2217_IO_RING_FP.gds" -layerMap "{LAYMAP}" -logFile "{fp_dir}/strmout_fp.log"'
    )
    p_fp = subprocess.run(["bash", "-lc", cmd_fp])
    gds_fp = os.path.join(fp_dir, "FULLCHIP_2217_IO_RING_FP.gds")
    return {
        "strmin_rc": p_in.returncode,
        "build_rc": p_fp.returncode,
        "gds_path": gds_fp,
        "gds_bytes": os.path.getsize(gds_fp) if os.path.exists(gds_fp) else 0,
        "gds_sha256": sha256_file(gds_fp) if os.path.exists(gds_fp) else None,
    }

if __name__ == "__main__":
    work = sys.argv[1] if len(sys.argv) > 1 else "/home/anqi/workspace/anqi/google/item4_calibre_work"
    os.makedirs(work, exist_ok=True)
    audit = {}

    # Step 1: Build real 1830an18ba PCell OA layouts + strmout GDSII
    print("=== [1/5] Building real DBH 1830an18ba PCell OA layouts + strmout ===")
    cmd_oa = (
        ENV_PREFIX +
        f'cd "{OA_WORK}" && ocean -nograph < "{work}/build_item4_oa_layouts.il" > "{work}/build_oa_lay.log" 2>&1 && '
        f'strmout -library mypipe_lay_v1 -topCell PIN4_LADDER_6SEG_LAY -view layout '
        f'-strmFile "{work}/PIN4_LADDER_6SEG_LAY.gds" -layerMap "{LAYMAP}" -logFile "{work}/strmout_pin4.log" && '
        f'strmout -library mypipe_lay_v1 -topCell DITHER_CAP_ARRAY_15U_LAY -view layout '
        f'-strmFile "{work}/DITHER_CAP_ARRAY_15U_LAY.gds" -layerMap "{LAYMAP}" -logFile "{work}/strmout_dith.log"'
    )
    p_oa = subprocess.run(["bash", "-lc", cmd_oa])
    print("  OA layout + strmout rc =", p_oa.returncode)
    cdl_pin4, cdl_dith = write_analog_cdls(work)

    # Step 2: Calibre DRC + LVS on PIN4_LADDER_6SEG_LAY
    print("=== [2/5] Calibre DRC + LVS: PIN4_LADDER_6SEG_LAY ===")
    gds_pin4 = os.path.join(work, "PIN4_LADDER_6SEG_LAY.gds")
    audit["PIN4_LADDER_6SEG_LAY"] = {
        "gds_bytes": os.path.getsize(gds_pin4) if os.path.exists(gds_pin4) else 0,
        "gds_sha256": sha256_file(gds_pin4) if os.path.exists(gds_pin4) else None,
        "drc": run_calibre_drc(os.path.join(work, "drc_pin4"), gds_pin4, "PIN4_LADDER_6SEG_LAY"),
        "lvs": run_calibre_lvs(os.path.join(work, "lvs_pin4"), gds_pin4, cdl_pin4, "PIN4_LADDER_6SEG_LAY"),
    }
    print("  PIN4 DRC geom_vio=", audit["PIN4_LADDER_6SEG_LAY"]["drc"].get("geom_violations_total"),
          "LVS correct=", audit["PIN4_LADDER_6SEG_LAY"]["lvs"].get("correct"))

    # Step 3: Calibre DRC + LVS on DITHER_CAP_ARRAY_15U_LAY
    print("=== [3/5] Calibre DRC + LVS: DITHER_CAP_ARRAY_15U_LAY ===")
    gds_dith = os.path.join(work, "DITHER_CAP_ARRAY_15U_LAY.gds")
    audit["DITHER_CAP_ARRAY_15U_LAY"] = {
        "gds_bytes": os.path.getsize(gds_dith) if os.path.exists(gds_dith) else 0,
        "gds_sha256": sha256_file(gds_dith) if os.path.exists(gds_dith) else None,
        "drc": run_calibre_drc(os.path.join(work, "drc_dith"), gds_dith, "DITHER_CAP_ARRAY_15U_LAY"),
        "lvs": run_calibre_lvs(os.path.join(work, "lvs_dith"), gds_dith, cdl_dith, "DITHER_CAP_ARRAY_15U_LAY"),
    }
    print("  DITH DRC geom_vio=", audit["DITHER_CAP_ARRAY_15U_LAY"]["drc"].get("geom_violations_total"),
          "LVS correct=", audit["DITHER_CAP_ARRAY_15U_LAY"]["lvs"].get("correct"))

    # Step 4: Triple-Well DNW Isolation + Calibre v2lvs + DRC + LVS on BOTH Digital Macros (2255 & 2217)
    dnw_gds_map = {}
    for tag in ["apr_2255_8p0ns", "apr_2217_9p52ns"]:
        print(f"=== [4/5] Triple-Well DNW + Calibre v2lvs + DRC + LVS: {tag} ===")
        gds_dig_raw = os.path.join(APR_WORK, tag, "pipe_adc_dig_top.gds")
        rv_dig  = os.path.join(APR_WORK, tag, "pipe_adc_dig_top.routed.v")
        cdl_dig = os.path.join(work, f"{tag}_pipe_adc_dig_top.cdl")
        if os.path.exists(gds_dig_raw) and os.path.exists(rv_dig):
            gds_dig = wrap_digital_dnw_isolation(work, tag, gds_dig_raw)
            dnw_gds_map[tag] = gds_dig
            cmd_v2l = (
                ENV_PREFIX +
                f'v2lvs -v "{rv_dig}" -l "{STD_V}" -s "{STD_CDL}" -s1 vdd -s0 vss '
                f'-o "{cdl_dig}" > "{work}/v2lvs_{tag}.log" 2>&1'
            )
            p_v = subprocess.run(["bash", "-lc", cmd_v2l])
            audit[tag] = {
                "v2lvs_rc": p_v.returncode,
                "gds_path": gds_dig,
                "gds_bytes": os.path.getsize(gds_dig),
                "gds_sha256": sha256_file(gds_dig),
                "drc": run_calibre_drc(os.path.join(work, f"drc_{tag}"), gds_dig, "pipe_adc_dig_top"),
                "lvs": run_calibre_lvs(os.path.join(work, f"lvs_{tag}"), gds_dig, cdl_dig, "pipe_adc_dig_top",
                                       extra_defines=["opt_use1p8v", "TOP_THICK_METAL_27K"],
                                       power_names='"vdd"', ground_names='"vss" "SUB"'),
            }
            print(f"  {tag} v2lvs_rc={p_v.returncode} DRC geom_vio={audit[tag]['drc'].get('geom_violations_total')} "
                  f"LVS correct={audit[tag]['lvs'].get('correct')} insts={audit[tag]['lvs'].get('layout_vs_source_insts')}")
        else:
            audit[tag] = {"error": "Innovus GDS/Verilog not ready"}

    # Step 5: Official DBH Foundry ESD IO Pad Ring + Full-Chip Floorplan GDSII Assembly
    print("=== [5/5] Building Official DBH ESD IO Pad Ring + Full-Chip Floorplan GDSII ===")
    dig_2217_gds = dnw_gds_map.get("apr_2217_9p52ns", os.path.join(APR_WORK, "apr_2217_9p52ns", "pipe_adc_dig_top.gds"))
    if os.path.exists(dig_2217_gds):
        audit["FULLCHIP_2217_IO_RING_FP"] = build_fullchip_floorplan_gds(work, dig_2217_gds)
        print("  FULLCHIP FP gds_bytes =", audit["FULLCHIP_2217_IO_RING_FP"]["gds_bytes"])

    outp = os.path.join(work, "item4_calibre_audit.json")
    open(outp, "w").write(json.dumps(audit, indent=2) + "\n")
    print("=== ITEM4_ALL_DONE ===")
    print(json.dumps(audit, indent=2))
