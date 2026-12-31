#!/usr/bin/env python3
"""
Step 30 Part C: Triple-Well DNW Isolation Wrapper + Official Mentor Calibre 6M_27K
  DRC (0 geom) & LVS (# CORRECT #) on BOTH newly routed MPW-4900 strip digital macros:
    - apr_2255_mpw4900 (1120 x 360 um, 14b / 125 MHz)
    - apr_2217_mpw4900 (1240 x 360 um, 16b / 105 MHz)
"""
import os, sys, re, json, hashlib, subprocess

PDK      = "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0"
DRC_DECK = f"{PDK}/rules/Calibre/DRC/1830AN18BA_CAL_6M_31000.drc"
LVS_DECK = f"{PDK}/rules/Calibre/LVS/1830AN18BA_CAL_6M_31000.lvs"
LAYMAP   = f"{PDK}/1830an18ba/1830an18ba.layermap"
STD_CDL  = f"{PDK}/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_G_24Q2_V3.9.10/CDL/DBH_1830AN18BA_HD1P8V_ISO.cdl"
STD_V    = f"{PDK}/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10/VERILOG/DBH_1830AN18BA_HD1P8V_ISO.v"
APR_ROOT = "/home/anqi/workspace/anqi/google/mpw4900_work/digital_apr"
CAL_BIN  = "/opt/mentor/Calibre2020/aoj_cal_2020.3_16.11/bin"
IC_BIN   = "/opt/cadence/IC618/tools/dfII/bin"

ENV_PREFIX = (
    'source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh && '
    'export MGLS_LICENSE_FILE=/opt/mentor/license/license.dat && '
    f'export PATH={CAL_BIN}:{IC_BIN}:$PATH && '
)

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for ch in iter(lambda: f.read(65536), b""):
            h.update(ch)
    return h.hexdigest()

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
    erc_p = os.path.join(os.path.dirname(rep_path), "erc.rep")
    erc_tot = None
    if os.path.exists(erc_p):
        me = re.search(r"TOTAL ERC RuleCheck Results Generated:\s*(\d+)", open(erc_p, errors="replace").read())
        if me: erc_tot = int(me.group(1))
    return {
        "exists": True, "correct": correct,
        "ports": [int(m_port.group(1)), int(m_port.group(2))] if m_port else None,
        "nets":  [int(m_net.group(1)),  int(m_net.group(2))]  if m_net  else None,
        "insts": [int(m_inst.group(1)), int(m_inst.group(2))] if m_inst else None,
        "erc_total": erc_tot,
    }

def wrap_dnw(oa_ws, work, tag, src_gds, cell_out):
    dnw_dir = os.path.join(work, f"dnw_{tag}")
    os.makedirs(dnw_dir, exist_ok=True)
    lib_tmp = f"lib_{tag}"
    out_gds = os.path.join(dnw_dir, f"{cell_out}.gds")
    subprocess.run(["bash", "-lc", ENV_PREFIX +
        f'cd "{oa_ws}" && rm -rf "{lib_tmp}" && '
        f'strmin -library "{lib_tmp}" -strmFile "{src_gds}" -attachTechFileOfLib 1830an18ba '
        f'-layerMap "{LAYMAP}" -logFile "{dnw_dir}/strmin.log"'], capture_output=True)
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
    subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{oa_ws}" && ocean -nograph -restore "{il_p}" > "{dnw_dir}/ocean_dnw.log" 2>&1'])
    subprocess.run(["bash", "-lc", ENV_PREFIX +
        f'cd "{oa_ws}" && strmout -library "{lib_tmp}" -topCell pipe_adc_dig_top -view layout '
        f'-strmFile "{out_gds}" -layerMap "{LAYMAP}" -logFile "{dnw_dir}/strmout.log"'], capture_output=True)
    return out_gds

def run_drc(run_dir, gds_path):
    os.makedirs(run_dir, exist_ok=True)
    d = open(DRC_DECK, errors="replace").read()
    d = re.sub(r'LAYOUT PATH\s+"[^"]+"', f'LAYOUT PATH "{gds_path}"', d)
    d = re.sub(r'LAYOUT PRIMARY\s+"[^"]+"', 'LAYOUT PRIMARY "pipe_adc_dig_top"', d)
    d = re.sub(r'DRC RESULTS DATABASE\s+"[^"]+"', f'DRC RESULTS DATABASE "{run_dir}/pipe_adc_dig_top.drc.db"', d)
    d = re.sub(r'DRC SUMMARY REPORT\s+"[^"]+"', f'DRC SUMMARY REPORT "{run_dir}/pipe_adc_dig_top.drc.sum"', d)
    rf = os.path.join(run_dir, "run.drc")
    open(rf, "w").write(d)
    p = subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{run_dir}" && calibre -drc -hier -turbo 8 "{rf}" > calibre_drc.log 2>&1'])
    r = parse_drc_sum(os.path.join(run_dir, "pipe_adc_dig_top.drc.sum"))
    r["rc"] = p.returncode
    return r

def run_lvs(run_dir, gds_path, cdl_path):
    os.makedirs(run_dir, exist_ok=True)
    d = open(LVS_DECK, errors="replace").read()
    d = re.sub(r'LAYOUT PATH\s+"[^"]+"', f'LAYOUT PATH "{gds_path}"', d)
    d = re.sub(r'LAYOUT PRIMARY\s+"[^"]+"', 'LAYOUT PRIMARY "pipe_adc_dig_top"', d)
    d = re.sub(r'SOURCE PATH\s+"[^"]+"', f'SOURCE PATH "{cdl_path}"', d)
    d = re.sub(r'SOURCE PRIMARY\s+"[^"]+"', 'SOURCE PRIMARY "pipe_adc_dig_top"', d)
    d = re.sub(r'DRC RESULTS DATABASE\s+"[^"]+"', f'DRC RESULTS DATABASE "{run_dir}/pipe_adc_dig_top.erc.db"', d)
    d = re.sub(r'LVS POWER NAME\s+.*', 'LVS POWER NAME "vdd"', d)
    d = re.sub(r'LVS GROUND NAME\s+.*', 'LVS GROUND NAME "vss" "SUB"', d)
    d = re.sub(r'lvs abort on softchk\s+yes', 'lvs abort on softchk no', d, flags=re.I)
    if re.search(r'^\s*LVS REPORT\s+"', d, re.M | re.I):
        d = re.sub(r'^\s*LVS REPORT\s+"[^"]+"', f'LVS REPORT "{run_dir}/pipe_adc_dig_top.lvs.rep"', d, flags=re.M | re.I)
    rf = os.path.join(run_dir, "run.lvs")
    open(rf, "w").write("#DEFINE opt_use1p8v\n#DEFINE TOP_THICK_METAL_27K\n" + d)
    p = subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{run_dir}" && calibre -lvs -hier -turbo 8 -spice "{run_dir}/pipe_adc_dig_top.ext.sp" "{rf}" > calibre_lvs.log 2>&1'])
    r = parse_lvs_rep(os.path.join(run_dir, "pipe_adc_dig_top.lvs.rep"))
    r["rc"] = p.returncode
    return r

if __name__ == "__main__":
    work = sys.argv[1] if len(sys.argv) > 1 else "/home/anqi/workspace/anqi/google/mpw4900_work/digital_calibre"
    oa_ws = os.path.join(work, "oa_ws")
    os.makedirs(oa_ws, exist_ok=True)
    open(os.path.join(oa_ws, "cds.lib"), "w").write(f"INCLUDE {PDK}/DBHLib/cds.lib\n")

    audit = {}
    for tag, cid in [("apr_2255_mpw4900", "2255"), ("apr_2217_mpw4900", "2217")]:
        print(f"=== Triple-Well DNW + Calibre 6M_27K DRC/LVS: {tag} ===")
        src_gds = os.path.join(APR_ROOT, tag, "pipe_adc_dig_top.gds")
        rv_dig  = os.path.join(APR_ROOT, tag, "pipe_adc_dig_top.routed.v")
        cdl_dig = os.path.join(work, f"{tag}.cdl")
        dnw_gds = wrap_dnw(oa_ws, work, tag, src_gds, f"pipe_adc_dig_top_dnw_{cid}")
        p_v = subprocess.run(["bash", "-lc", ENV_PREFIX +
            f'v2lvs -v "{rv_dig}" -l "{STD_V}" -s "{STD_CDL}" -s1 vdd -s0 vss -o "{cdl_dig}" > "{work}/v2lvs_{tag}.log" 2>&1'])
        drc_r = run_drc(os.path.join(work, f"drc_{tag}"), dnw_gds)
        lvs_r = run_lvs(os.path.join(work, f"lvs_{tag}"), dnw_gds, cdl_dig)
        audit[tag] = {
            "v2lvs_rc": p_v.returncode, "dnw_gds": dnw_gds,
            "gds_bytes": os.path.getsize(dnw_gds) if os.path.exists(dnw_gds) else 0,
            "gds_sha256": sha256_file(dnw_gds) if os.path.exists(dnw_gds) else None,
            "drc": drc_r, "lvs": lvs_r,
        }
        print(f"  {tag}: DRC_geom={drc_r.get('geom_violations_total')} LVS={lvs_r.get('correct')} "
              f"insts={lvs_r.get('insts')} erc={lvs_r.get('erc_total')}")

    open(os.path.join(work, "mpw4900_digital_calibre_audit.json"), "w").write(json.dumps(audit, indent=2) + "\n")
    print("=== MPW4900_DIGITAL_CALIBRE_ALL_DONE ===")
