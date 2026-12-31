#!/usr/bin/env python3
"""
Step 30 Part D & E: Assemble BOTH 4900x1100 um (5000x1200 um w/ 100um scribe)
  Full-Chip OA Layouts & GDSIIs (CHIP_2217_MPW4900_TOP & CHIP_2255_MPW4900_TOP)
  + Official DBH Foundry Dummy_Fill_Util (1830AN18BA_CAL_M6_27K_3900.dumfillutil)
  + Official Full-Chip Mentor Calibre 6M_27K DRC Verification on BOTH chips!
"""
import os, sys, re, json, hashlib, subprocess

PDK      = "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0"
DRC_DECK = f"{PDK}/rules/Calibre/DRC/1830AN18BA_CAL_6M_31000.drc"
DUM_DECK = f"{PDK}/rules/Calibre/Dummy_Fill_Util/1830AN18BA_CAL_M6_27K_3900.dumfillutil"
LAYMAP   = f"{PDK}/1830an18ba/1830an18ba.layermap"
IO_GDS   = f"{PDK}/IP/DBH_IO_1830AN18BA_AN18GPIO5V_ISO_MINI_G_24Q2_V3.9.04/GDS/DBH_1830AN18BA_AN18GPIO5V_ISO_MINI_6M_INLINE_75P.gds"
ANA_OA   = "/home/anqi/workspace/anqi/google/mpw4900_work/analog_pcells/oa_ws/mypipe_mpw4900_ana"
DIG_CAL  = "/home/anqi/workspace/anqi/google/mpw4900_work/digital_calibre"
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
        "nonzero_rules_count": len(rules),
        "geom_rules_count": len(geom_rules),
        "geom_violations_total": sum(geom_rules.values()),
        "geom_rules_top15": dict(sorted(geom_rules.items(), key=lambda x: -x[1])[:15]),
        "density_or_chiplevel_rules": {k: rules[k] for k in dens_keys},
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

def run_dummy_fill_and_merge(work, gds_in, top_cell):
    fdir = os.path.join(work, f"dumfill_{top_cell}")
    os.makedirs(fdir, exist_ok=True)
    df_txt = open(DUM_DECK, errors="replace").read()
    # Enable BOTH Dummy_DIFF_POLY and Dummy_METAL inside 0..4900 x 0..1100 active die!
    df_txt = df_txt.replace("//   #DEFINE Dummy_DIFF_POLY", "#DEFINE Dummy_DIFF_POLY")
    df_txt = df_txt.replace("//   #DEFINE Dummy_METAL",     "#DEFINE Dummy_METAL")
    df_txt = re.sub(r'POLYGON\s+x1\s+y1\s+x2\s+y2\s+BOUNDARY', 'POLYGON 0 0 4900 1100 BOUNDARY', df_txt)
    df_txt = re.sub(r'LAYOUT PATH\s+gdsname', f'LAYOUT PATH "{gds_in}"', df_txt)
    df_txt = re.sub(r'LAYOUT PRIMARY\s+topname', f'LAYOUT PRIMARY "{top_cell}"', df_txt)
    df_txt = re.sub(r'DRC SUMMARY REPORT\s+top\.rpt', f'DRC SUMMARY REPORT "{fdir}/{top_cell}_dum.rpt"', df_txt)
    dum_gds = os.path.join(fdir, f"{top_cell}_dumfill.gds")
    df_txt = re.sub(r'DRC RESULTS DATABASE\s+top_mdp\.gds\s+GDSII', f'DRC RESULTS DATABASE "{dum_gds}" GDSII', df_txt)
    rf = os.path.join(fdir, "run.dumfill")
    open(rf, "w").write(df_txt)
    p = subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{fdir}" && calibre -drc -hier -turbo 8 "{rf}" > dumfill.log 2>&1'])

    merged_gds = os.path.join(work, f"{top_cell}_FILLED.gds")
    if os.path.exists(dum_gds) and os.path.getsize(dum_gds) > 0:
        # Merge original full-chip GDS + foundry dummy fill GDS cleanly via calibredrv Tcl!
        mtcl = os.path.join(fdir, "merge_fill.tcl")
        open(mtcl, "w").write(f"""
set L1 [layout create "{gds_in}" -dt_expand -preservePaths -preserveTextAttributes -preserveProperties]
set L2 [layout create "{dum_gds}" -dt_expand]
set top1 [$L1 topcell]
set top2 [$L2 topcell]
if {{$top2 eq $top1}} {{
    $L2 cellname $top2 "${{top2}}_DUMFILL_CELL"
    set top2 "${{top2}}_DUMFILL_CELL"
}}
$L1 import layout $L2 FALSE rename
$L1 create ref $top1 $top2 0 0 0 0 1
$L1 gdsout "{merged_gds}"
""")
        pm = subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{fdir}" && MGC_HOME=/opt/mentor/Calibre2020/aoj_cal_2020.3_16.11 calibredrv -a "{mtcl}" > merge.log 2>&1'])
        merge_rc = pm.returncode
    else:
        merge_rc = -1
    return {
        "dumfill_rc": p.returncode,
        "dumfill_gds_bytes": os.path.getsize(dum_gds) if os.path.exists(dum_gds) else 0,
        "merge_rc": merge_rc,
        "merged_gds": merged_gds if os.path.exists(merged_gds) else None,
        "merged_gds_bytes": os.path.getsize(merged_gds) if os.path.exists(merged_gds) else 0,
        "merged_gds_sha256": sha256_file(merged_gds) if os.path.exists(merged_gds) else None,
    }

if __name__ == "__main__":
    work = sys.argv[1] if len(sys.argv) > 1 else "/home/anqi/workspace/anqi/google/mpw4900_work/fullchip_top"
    oa_ws = os.path.join(work, "oa_ws")
    os.makedirs(oa_ws, exist_ok=True)
    open(os.path.join(oa_ws, "cds.lib"), "w").write(
        f"INCLUDE {PDK}/DBHLib/cds.lib\n"
        f"DEFINE mypipe_mpw4900_ana {ANA_OA}\n"
    )

    gds_dig_2217 = f"{DIG_CAL}/dnw_apr_2217_mpw4900/pipe_adc_dig_top_dnw_2217.gds"
    gds_dig_2255 = f"{DIG_CAL}/dnw_apr_2255_mpw4900/pipe_adc_dig_top_dnw_2255.gds"

    print("=== [1/4] Importing V3.9.04 ISO MINI IO + Triple-Well 2217 & 2255 Digital Macros into OA ===")
    for lib_n, gds_p in [
        ("mypipe_mpw4900_io",      IO_GDS),
        ("mypipe_mpw4900_dig2217", gds_dig_2217),
        ("mypipe_mpw4900_dig2255", gds_dig_2255),
    ]:
        subprocess.run(["bash", "-lc", ENV_PREFIX +
            f'cd "{oa_ws}" && rm -rf "{lib_n}" && '
            f'strmin -library "{lib_n}" -strmFile "{gds_p}" -attachTechFileOfLib 1830an18ba '
            f'-layerMap "{LAYMAP}" -logFile "{work}/strmin_{lib_n}.log"'])

    print("=== [2/4] Assembling BOTH 4900x1100 um Full-Chip OA Layouts + strmout GDSII ===")
    il_src = os.path.join(work, "build_mpw4900_fullchip_pair.il")
    p_b = subprocess.run(["bash", "-lc", ENV_PREFIX +
        f'cd "{oa_ws}" && ocean -nograph -restore "{il_src}" > "{work}/build_top.log" 2>&1'])
    print("  OA full-chip build rc =", p_b.returncode)

    audit = {}
    for top_cell in ["CHIP_2217_MPW4900_TOP", "CHIP_2255_MPW4900_TOP"]:
        gds_raw = os.path.join(work, f"{top_cell}.gds")
        subprocess.run(["bash", "-lc", ENV_PREFIX +
            f'cd "{oa_ws}" && strmout -library mypipe_mpw4900_top -topCell {top_cell} -view layout '
            f'-strmFile "{gds_raw}" -layerMap "{LAYMAP}" -logFile "{work}/strmout_{top_cell}.log"'])

        # Verify exact GDS bounding box via calibredrv!
        btcl = os.path.join(work, f"bbox_{top_cell}.tcl")
        open(btcl, "w").write(f'set L [layout create "{gds_raw}"]; puts "GDS_BBOX=[$L bbox [$L topcell]]"\n')
        pb = subprocess.run(["bash", "-lc", ENV_PREFIX + f'MGC_HOME=/opt/mentor/Calibre2020/aoj_cal_2020.3_16.11 calibredrv -a "{btcl}"'], capture_output=True, text=True)
        m_bb = re.search(r"GDS_BBOX=(.*)", pb.stdout)
        bbox_str = m_bb.group(1).strip() if m_bb else ""

        print(f"=== [3/4] Official Calibre 6M_27K DRC (Pre-Fill): {top_cell} (bbox={bbox_str}) ===")
        drc_raw = run_calibre_drc(os.path.join(work, f"drc_raw_{top_cell}"), gds_raw, top_cell)
        print(f"  {top_cell} PRE-FILL DRC: geom={drc_raw.get('geom_violations_total')} "
              f"dens_rules={len(drc_raw.get('density_or_chiplevel_rules', {}))} top={drc_raw.get('geom_rules_top15')}")

        print(f"=== [4/4] Official DBH Dummy_Fill_Util + Post-Fill Calibre 6M_27K DRC: {top_cell} ===")
        df_res = run_dummy_fill_and_merge(work, gds_raw, top_cell)
        drc_filled = None
        if df_res.get("merged_gds"):
            drc_filled = run_calibre_drc(os.path.join(work, f"drc_filled_{top_cell}"), df_res["merged_gds"], top_cell)
            print(f"  {top_cell} POST-FILL DRC: geom={drc_filled.get('geom_violations_total')} "
                  f"dens_rules={len(drc_filled.get('density_or_chiplevel_rules', {}))} top={drc_filled.get('geom_rules_top15')}")

        audit[top_cell] = {
            "raw_gds": gds_raw,
            "raw_gds_bytes": os.path.getsize(gds_raw) if os.path.exists(gds_raw) else 0,
            "raw_gds_sha256": sha256_file(gds_raw) if os.path.exists(gds_raw) else None,
            "gds_bbox_dbu": bbox_str,
            "drc_pre_fill": drc_raw,
            "dummy_fill": df_res,
            "drc_post_fill": drc_filled,
        }

    open(os.path.join(work, "mpw4900_fullchip_signoff_audit.json"), "w").write(json.dumps(audit, indent=2) + "\n")
    print("=== MPW4900_FULLCHIP_SIGNOFF_ALL_DONE ===")
